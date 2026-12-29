using System;
using System.Diagnostics;
using System.IO;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using InFalsusPad.Models;

namespace InFalsusPad.Services
{
    public enum ConnectionState
    {
        Disconnected,
        Connecting,
        Connected
    }

    public sealed class PadTcpClient : IDisposable
    {
        private const int ConnectTimeoutMs = 2500;
        private const int HeartbeatIntervalMs = 1000;
        private const int WatchdogTimeoutMs = 6000;

        private readonly AppConfig _config;
        private readonly TunnelManager _tunnelManager;
        private readonly NativeInputEngine _inputEngine;
        private readonly DeviceLogService _log;

        private CancellationTokenSource? _runCts;
        private Task? _workerTask;

        private volatile ConnectionState _state = ConnectionState.Disconnected;
        private volatile string _statusMessage = "未连接，点击“开始连接”启动手台守护";
        private volatile string _deviceSummary = "等待连接";
        private volatile int _currentPps;
        private volatile int _currentRttMs = -1;
        private long _totalFrames;

        private long _lastPingSentTicks;
        private long _lastReceivedTicks;
        private int _framesInSecondWindow;
        private long _ppsWindowStartTicks = Stopwatch.GetTimestamp();

        public PadTcpClient(
            AppConfig config,
            TunnelManager tunnelManager,
            NativeInputEngine inputEngine,
            DeviceLogService log)
        {
            _config = config;
            _tunnelManager = tunnelManager;
            _inputEngine = inputEngine;
            _log = log;
        }

        public ConnectionState State => _state;
        public string StatusMessage => _statusMessage;
        public string DeviceSummary => _deviceSummary;
        public int CurrentPps => _currentPps;
        public int CurrentRttMs => _currentRttMs;
        public long TotalFrames => Interlocked.Read(ref _totalFrames);
        public bool IsRunning => _runCts != null && !_runCts.IsCancellationRequested;

        public void Start()
        {
            if (IsRunning) return;

            _runCts = new CancellationTokenSource();
            var token = _runCts.Token;
            _state = ConnectionState.Connecting;
            _statusMessage = "正在初始化连接隧道...";
            _log.Info($"启动连接守护（模式: {_config.Mode}, 端口: {_config.Port}, 心跳: {HeartbeatIntervalMs}ms, 看门狗: {WatchdogTimeoutMs}ms）");
            _workerTask = Task.Run(() => RunLoopAsync(token), token);
        }

        public void Stop()
        {
            var cts = _runCts;
            _runCts = null;
            if (cts != null)
            {
                try { cts.Cancel(); } catch { }
                cts.Dispose();
            }

            _tunnelManager.StopTunnels();
            _inputEngine.ReleaseAllKeys();

            _state = ConnectionState.Disconnected;
            _currentPps = 0;
            _currentRttMs = -1;
            _statusMessage = "已手动断开连接";
            _deviceSummary = "未连接";
            _log.Info("已断开连接并释放全部按键状态");
        }

        public void RestartIfRunning()
        {
            if (!IsRunning) return;
            Stop();
            Start();
        }

        private async Task RunLoopAsync(CancellationToken ct)
        {
            while (!ct.IsCancellationRequested)
            {
                _state = ConnectionState.Connecting;
                _currentPps = 0;
                _currentRttMs = -1;

                TunnelPrepareResult prep;
                try
                {
                    prep = await _tunnelManager.PrepareAsync(_config.Mode, _config.WifiIp, _config.Port, ct)
                        .ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    break;
                }

                _deviceSummary = prep.DeviceSummary;
                _statusMessage = prep.Message;

                if (!prep.Success)
                {
                    await SafeDelayAsync(1000, ct).ConfigureAwait(false);
                    continue;
                }

                using var client = new TcpClient
                {
                    NoDelay = true,
                    ReceiveBufferSize = 4096,
                    SendBufferSize = 1024
                };
                try
                {
                    client.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
                }
                catch
                {
                    // Best-effort OS keep-alive
                }

                string? sessionAbortReason = null;

                try
                {
                    // Strictly scope connectCts to ConnectAsync so its timer is immediately disposed after handshake
                    using (var connectCts = CancellationTokenSource.CreateLinkedTokenSource(ct))
                    {
                        connectCts.CancelAfter(ConnectTimeoutMs);
                        await client.ConnectAsync(prep.Host, prep.Port, connectCts.Token).ConfigureAwait(false);
                    }

                    long connectedAt = Stopwatch.GetTimestamp();
                    _state = ConnectionState.Connected;
                    _statusMessage = $"已连接 · {prep.Host}:{prep.Port}（低延迟直连中）";
                    _log.Success($"TCP 直连成功: {prep.Host}:{prep.Port} ({prep.DeviceSummary})");

                    Volatile.Write(ref _ppsWindowStartTicks, connectedAt);
                    Volatile.Write(ref _lastReceivedTicks, connectedAt);
                    Volatile.Write(ref _lastPingSentTicks, 0);
                    Interlocked.Exchange(ref _framesInSecondWindow, 0);

                    using NetworkStream stream = client.GetStream();
                    // Never set a short ReadTimeout on an idle TCP stream; dead links are handled by the 6000ms watchdog
                    stream.ReadTimeout = Timeout.Infinite;
                    stream.WriteTimeout = 3000;

                    using var writeLock = new SemaphoreSlim(1, 1);
                    using var sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);

                    Task pingTask = HeartbeatLoopAsync(
                        stream,
                        writeLock,
                        sessionCts,
                        reason => Interlocked.CompareExchange(ref sessionAbortReason, reason, null));

                    try
                    {
                        await ReceiveLoopAsync(stream, writeLock, sessionCts.Token).ConfigureAwait(false);
                    }
                    finally
                    {
                        sessionCts.Cancel();
                        try { await pingTask.ConfigureAwait(false); } catch { }
                    }
                }
                catch (OperationCanceledException) when (ct.IsCancellationRequested)
                {
                    break;
                }
                catch (OperationCanceledException ex) when (sessionAbortReason != null)
                {
                    _statusMessage = $"连接超时或写入中断（{sessionAbortReason}），1秒后自动重连...";
                    _log.Error($"会话主动断开 [{sessionAbortReason}] (TokenCancelled: {ex.Message})");
                }
                catch (Exception ex)
                {
                    string summary = ShortError(ex);
                    string detail = FormatDetailedException(ex);
                    _statusMessage = $"连接中断（{summary}），1秒后自动重连...";
                    _log.Error($"连接断开详细原因: {detail}");
                }
                finally
                {
                    _inputEngine.ReleaseAllKeys();
                    _currentPps = 0;
                    _currentRttMs = -1;
                }

                if (!ct.IsCancellationRequested)
                {
                    _state = ConnectionState.Connecting;
                    await SafeDelayAsync(1000, ct).ConfigureAwait(false);
                }
            }
        }

        private async Task ReceiveLoopAsync(NetworkStream stream, SemaphoreSlim writeLock, CancellationToken ct)
        {
            byte[] readBuf = new byte[2048];
            byte[] accBuf = new byte[4096];
            int accLen = 0;
            byte[] echoBuf = new byte[ProtocolFrame.FrameSize];

            while (!ct.IsCancellationRequested)
            {
                int bytesRead = await stream.ReadAsync(readBuf.AsMemory(0, readBuf.Length), ct).ConfigureAwait(false);
                if (bytesRead <= 0)
                {
                    throw new IOException("EOF: 移动端或 USB 隧道关闭了 TCP 连接 (ReadAsync 返回 0 字节)");
                }

                if (accLen + bytesRead > accBuf.Length)
                {
                    _log.Warn($"接收缓冲区溢出重置 (accLen={accLen}, bytesRead={bytesRead})");
                    accLen = 0;
                }
                Buffer.BlockCopy(readBuf, 0, accBuf, accLen, bytesRead);
                accLen += bytesRead;

                int offset = 0;
                while (accLen - offset >= ProtocolFrame.FrameSize)
                {
                    if (accBuf[offset] != ProtocolFrame.MagicByte)
                    {
                        int nextMagic = Array.IndexOf(accBuf, ProtocolFrame.MagicByte, offset + 1, accLen - offset - 1);
                        if (nextMagic < 0)
                        {
                            offset = accLen;
                            break;
                        }
                        offset = nextMagic;
                        continue;
                    }

                    if (TryParseAt(accBuf, offset, out ProtocolFrame frame))
                    {
                        // Refresh watchdog timestamp on EVERY valid 8-byte frame (including heartbeat PING/PONG)
                        Volatile.Write(ref _lastReceivedTicks, Stopwatch.GetTimestamp());

                        if (frame.IsHeartbeat)
                        {
                            // Heartbeat/RTT frames MUST NEVER enter NativeInputEngine
                            if (frame.IsHeartbeatPong)
                            {
                                long pingSent = Volatile.Read(ref _lastPingSentTicks);
                                if (pingSent > 0)
                                {
                                    long rttMs = (Stopwatch.GetTimestamp() - pingSent) * 1000 / Stopwatch.Frequency;
                                    if (rttMs >= 0 && rttMs < 5000)
                                    {
                                        _currentRttMs = (int)rttMs;
                                    }
                                    Volatile.Write(ref _lastPingSentTicks, 0);
                                }
                            }
                            else
                            {
                                // Mobile-initiated PING -> immediately reply with aligned 8-byte PONG (flags | 0x04)
                                Buffer.BlockCopy(accBuf, offset, echoBuf, 0, ProtocolFrame.FrameSize);
                                echoBuf[3] = (byte)(echoBuf[3] | ProtocolFrame.FlagHeartbeatPong);
                                await WriteFrameCheckedAsync(stream, writeLock, echoBuf, ct).ConfigureAwait(false);
                            }

                            RecordFrameMetric();
                            offset += ProtocolFrame.FrameSize;
                            continue;
                        }

                        _inputEngine.ProcessFrame(in frame);
                        RecordFrameMetric();
                    }

                    offset += ProtocolFrame.FrameSize;
                }

                int remaining = accLen - offset;
                if (remaining > 0 && offset > 0)
                {
                    Buffer.BlockCopy(accBuf, offset, accBuf, 0, remaining);
                }
                accLen = remaining;
            }
        }

        private static bool TryParseAt(byte[] buffer, int offset, out ProtocolFrame frame)
        {
            return ProtocolFrame.TryParse(new ReadOnlySpan<byte>(buffer, offset, ProtocolFrame.FrameSize), out frame);
        }

        private static async Task WriteFrameCheckedAsync(
            NetworkStream stream,
            SemaphoreSlim writeLock,
            byte[] packet,
            CancellationToken ct)
        {
            await writeLock.WaitAsync(ct).ConfigureAwait(false);
            try
            {
                await stream.WriteAsync(packet.AsMemory(0, packet.Length), ct).ConfigureAwait(false);
            }
            finally
            {
                writeLock.Release();
            }
        }

        private async Task HeartbeatLoopAsync(
            NetworkStream stream,
            SemaphoreSlim writeLock,
            CancellationTokenSource sessionCts,
            Action<string> reportAbortReason)
        {
            CancellationToken ct = sessionCts.Token;
            byte[] pingPacket = new byte[ProtocolFrame.FrameSize];
            ProtocolFrame.WriteHeartbeat(pingPacket);

            while (!ct.IsCancellationRequested)
            {
                await SafeDelayAsync(HeartbeatIntervalMs, ct).ConfigureAwait(false);
                if (ct.IsCancellationRequested) break;

                long now = Stopwatch.GetTimestamp();
                long lastRx = Volatile.Read(ref _lastReceivedTicks);
                long silentMs = (now - lastRx) * 1000 / Stopwatch.Frequency;
                if (silentMs >= WatchdogTimeoutMs)
                {
                    reportAbortReason($"WatchdogTimeout: 连续 {silentMs}ms 未收到移动端心跳或数据帧");
                    sessionCts.Cancel();
                    break;
                }

                try
                {
                    Volatile.Write(ref _lastPingSentTicks, Stopwatch.GetTimestamp());
                    await WriteFrameCheckedAsync(stream, writeLock, pingPacket, ct).ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    break;
                }
                catch (Exception ex)
                {
                    reportAbortReason($"HeartbeatWriteError ({ex.GetType().Name}): {ex.Message}");
                    sessionCts.Cancel();
                    break;
                }

                UpdatePpsIfWindowElapsed();
            }
        }

        private void RecordFrameMetric()
        {
            Interlocked.Increment(ref _totalFrames);
            Interlocked.Increment(ref _framesInSecondWindow);
            UpdatePpsIfWindowElapsed();
        }

        private void UpdatePpsIfWindowElapsed()
        {
            long now = Stopwatch.GetTimestamp();
            long start = Volatile.Read(ref _ppsWindowStartTicks);
            double elapsedSec = (double)(now - start) / Stopwatch.Frequency;
            if (elapsedSec >= 1.0)
            {
                int count = Interlocked.Exchange(ref _framesInSecondWindow, 0);
                Volatile.Write(ref _ppsWindowStartTicks, now);
                _currentPps = (int)Math.Round(count / elapsedSec);
            }
        }

        private static string ShortError(Exception ex)
        {
            if (ex is OperationCanceledException) return "连接超时";
            if (ex is SocketException se) return $"SocketError.{se.SocketErrorCode}";
            if (ex is IOException && ex.InnerException is SocketException ise) return $"SocketError.{ise.SocketErrorCode}";
            string msg = ex.Message;
            return msg.Length > 60 ? msg[..60] : msg;
        }

        private static string FormatDetailedException(Exception ex)
        {
            string inner = ex.InnerException != null
                ? $" | Inner: {ex.InnerException.GetType().Name}: {ex.InnerException.Message}"
                : string.Empty;
            string stackTop = string.Empty;
            if (!string.IsNullOrWhiteSpace(ex.StackTrace))
            {
                string firstLine = ex.StackTrace.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)[0].Trim();
                stackTop = $" | At: {firstLine}";
            }
            return $"{ex.GetType().Name}: {ex.Message}{inner}{stackTop}";
        }

        private static async Task SafeDelayAsync(int ms, CancellationToken ct)
        {
            try
            {
                await Task.Delay(ms, ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // Ignore
            }
        }

        public void Dispose()
        {
            Stop();
        }
    }
}
