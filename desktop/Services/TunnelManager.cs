using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Threading;
using System.Threading.Tasks;
using InFalsusPad.Models;

namespace InFalsusPad.Services
{
    public sealed class ToolReadinessStatus
    {
        public bool HasAdb { get; init; }
        public bool HasIproxy { get; init; }
        public bool HasUsbmuxd { get; init; }
        public string ToolsDirectory { get; init; } = string.Empty;
    }

    public sealed class TunnelPrepareResult
    {
        public bool Success { get; init; }
        public string Host { get; init; } = "127.0.0.1";
        public int Port { get; init; } = 23333;
        public string DeviceSummary { get; init; } = "未检测到设备";
        public string Message { get; init; } = string.Empty;
    }

    public sealed class TunnelManager : IDisposable
    {
        private readonly object _procLock = new object();
        private readonly DeviceLogService _log;
        private Process? _iproxyProcess;
        private int _iproxyPort;
        private string? _iproxyUdid;

        public TunnelManager(DeviceLogService log)
        {
            _log = log;
            AppDomain.CurrentDomain.ProcessExit += (_, _) => StopTunnels();
        }

        public string ResolveToolsDirectory()
        {
            string baseTools = Path.Combine(AppContext.BaseDirectory, "tools");
            if (Directory.Exists(baseTools)) return baseTools;

            string devTools = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "tools"));
            if (Directory.Exists(devTools)) return devTools;

            return baseTools;
        }

        public ToolReadinessStatus CheckReadiness()
        {
            string dir = ResolveToolsDirectory();
            bool hasAdb = File.Exists(Path.Combine(dir, "adb.exe"));
            bool hasIproxy = File.Exists(Path.Combine(dir, "iproxy.exe")) &&
                             File.Exists(Path.Combine(dir, "idevice_id.exe"));
            bool hasUsbmuxd = DetectUsbmuxdRunning();

            return new ToolReadinessStatus
            {
                HasAdb = hasAdb,
                HasIproxy = hasIproxy,
                HasUsbmuxd = hasUsbmuxd,
                ToolsDirectory = dir
            };
        }

        public async Task<TunnelPrepareResult> PrepareAsync(ConnectionMode mode, string wifiIp, int port, CancellationToken ct)
        {
            if (mode == ConnectionMode.Wifi)
            {
                StopTunnels();
                string ip = string.IsNullOrWhiteSpace(wifiIp) ? "192.168.1.100" : wifiIp.Trim();
                return new TunnelPrepareResult
                {
                    Success = true,
                    Host = ip,
                    Port = port,
                    DeviceSummary = $"Wi-Fi 直连 {ip}:{port}",
                    Message = $"准备直连局域网 {ip}:{port}..."
                };
            }

            if (mode == ConnectionMode.AndroidUsb)
            {
                StopTunnels();
                return await PrepareAndroidUsbAsync(port, ct).ConfigureAwait(false);
            }

            return await PrepareIosUsbAsync(port, ct).ConfigureAwait(false);
        }

        private async Task<TunnelPrepareResult> PrepareAndroidUsbAsync(int port, CancellationToken ct)
        {
            string adbPath = Path.Combine(ResolveToolsDirectory(), "adb.exe");
            if (!File.Exists(adbPath))
            {
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = "缺少 adb.exe",
                    Message = "未找到 tools\\adb.exe，请先运行 scripts\\fetch-tools.bat 拉取工具。"
                };
            }

            var devicesResult = await RunProcessCaptureAsync(adbPath, "devices -l", 3500, ct).ConfigureAwait(false);
            if (!devicesResult.Success)
            {
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = "ADB 执行失败",
                    Message = $"adb devices 异常: {devicesResult.Error}"
                };
            }

            string? deviceSerial = null;
            string deviceModel = "Android 设备";

            foreach (string rawLine in devicesResult.Output.Split('\n', StringSplitOptions.RemoveEmptyEntries))
            {
                string line = rawLine.Trim();
                if (line.StartsWith("List of devices", StringComparison.OrdinalIgnoreCase) || string.IsNullOrEmpty(line))
                    continue;

                if (line.Contains("\tunauthorized") || line.Contains(" unauthorized"))
                {
                    return new TunnelPrepareResult
                    {
                        Success = false,
                        DeviceSummary = "Android 未授权调试",
                        Message = "请在手机屏幕勾选“一律允许”并点击“允许 USB 调试”。"
                    };
                }

                string[] parts = line.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length >= 2 && parts[1] == "device")
                {
                    deviceSerial = parts[0];
                    var modelToken = parts.FirstOrDefault(p => p.StartsWith("model:", StringComparison.OrdinalIgnoreCase));
                    if (modelToken != null)
                    {
                        deviceModel = modelToken["model:".Length..].Replace('_', ' ');
                    }
                    break;
                }
            }

            if (string.IsNullOrEmpty(deviceSerial))
            {
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = "等待 Android USB 设备",
                    Message = "未检测到已开启 USB 调试的 Android 设备，正在等待接入..."
                };
            }

            var fwdResult = await RunProcessCaptureAsync(adbPath, $"-s {deviceSerial} forward tcp:{port} tcp:{port}", 3500, ct).ConfigureAwait(false);
            if (!fwdResult.Success)
            {
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = $"{deviceModel} ({deviceSerial})",
                    Message = $"adb forward 失败: {fwdResult.Error}"
                };
            }

            _log.Success($"Android USB 隧道就绪: {deviceModel} ({deviceSerial}) -> tcp:{port}");
            return new TunnelPrepareResult
            {
                Success = true,
                Host = "127.0.0.1",
                Port = port,
                DeviceSummary = $"{deviceModel} (USB · {deviceSerial})",
                Message = $"Android USB 隧道就绪 (127.0.0.1:{port} → 手机:{port})"
            };
        }

        private async Task<TunnelPrepareResult> PrepareIosUsbAsync(int port, CancellationToken ct)
        {
            string dir = ResolveToolsDirectory();
            string ideviceIdPath = Path.Combine(dir, "idevice_id.exe");
            string iproxyPath = Path.Combine(dir, "iproxy.exe");

            if (!File.Exists(ideviceIdPath) || !File.Exists(iproxyPath))
            {
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = "缺少 libimobiledevice 工具",
                    Message = "未找到 tools\\iproxy.exe 或 idevice_id.exe，请先运行 scripts\\fetch-tools.bat。"
                };
            }

            var idResult = await RunProcessCaptureAsync(ideviceIdPath, "-l", 3500, ct).ConfigureAwait(false);
            string? udid = idResult.Output
                .Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
                .Select(s => s.Trim())
                .FirstOrDefault(s => s.Length >= 16);

            if (string.IsNullOrEmpty(udid))
            {
                StopTunnels();
                bool hasDriver = DetectUsbmuxdRunning();
                return new TunnelPrepareResult
                {
                    Success = false,
                    DeviceSummary = hasDriver ? "等待 iOS / iPadOS 设备" : "未检测到 Apple USB 驱动",
                    Message = hasDriver
                        ? "未检测到 iOS/iPadOS USB 设备，请插入数据线并在设备上点选“信任此电脑”。"
                        : "未检测到 usbmuxd 服务，请从 Microsoft Store 安装“Apple Devices”并启动一次。"
                };
            }

            string shortUdid = udid.Length > 12 ? $"{udid[..6]}...{udid[^4..]}" : udid;
            string deviceLabel = $"Apple USB ({shortUdid})";

            string ideviceInfoPath = Path.Combine(dir, "ideviceinfo.exe");
            if (File.Exists(ideviceInfoPath))
            {
                var nameRes = await RunProcessCaptureAsync(ideviceInfoPath, $"-u {udid} -k DeviceName", 2000, ct).ConfigureAwait(false);
                if (nameRes.Success && !string.IsNullOrWhiteSpace(nameRes.Output))
                {
                    deviceLabel = $"{nameRes.Output.Trim()} (USB · {shortUdid})";
                }
            }

            bool newlyStarted = EnsureIproxyRunning(iproxyPath, udid, port);
            if (newlyStarted)
            {
                // Poll briefly until iproxy opens local listening port (or exits on bind failure)
                bool ready = await WaitForLocalPortListeningAsync(port, 600, ct).ConfigureAwait(false);
                if (!ready && IsIproxyExited())
                {
                    return new TunnelPrepareResult
                    {
                        Success = false,
                        DeviceSummary = deviceLabel,
                        Message = $"iproxy 启动失败或端口 {port} 被占用，请查看设备日志。"
                    };
                }
            }

            return new TunnelPrepareResult
            {
                Success = true,
                Host = "127.0.0.1",
                Port = port,
                DeviceSummary = deviceLabel,
                Message = $"iOS/iPadOS USB 隧道就绪 (iproxy -l -u {shortUdid} → 127.0.0.1:{port})"
            };
        }

        private bool IsIproxyExited()
        {
            lock (_procLock)
            {
                return _iproxyProcess == null || _iproxyProcess.HasExited;
            }
        }

        private bool EnsureIproxyRunning(string iproxyPath, string udid, int port)
        {
            lock (_procLock)
            {
                if (_iproxyProcess != null &&
                    !_iproxyProcess.HasExited &&
                    _iproxyPort == port &&
                    string.Equals(_iproxyUdid, udid, StringComparison.OrdinalIgnoreCase))
                {
                    return false;
                }

                StopTunnelsLocked();

                // Bind explicitly to USB local device (-l) and specific UDID (-u) to prevent Wi-Fi/multi-device hijacking
                string args = $"-l -u {udid} {port} {port}";
                var psi = new ProcessStartInfo
                {
                    FileName = iproxyPath,
                    Arguments = args,
                    WorkingDirectory = Path.GetDirectoryName(iproxyPath) ?? AppContext.BaseDirectory,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                };

                var proc = new Process { StartInfo = psi, EnableRaisingEvents = true };
                proc.OutputDataReceived += (_, e) =>
                {
                    if (!string.IsNullOrWhiteSpace(e.Data))
                    {
                        _log.Info($"[iproxy] {e.Data.Trim()}");
                    }
                };
                proc.ErrorDataReceived += (_, e) =>
                {
                    if (!string.IsNullOrWhiteSpace(e.Data))
                    {
                        _log.Warn($"[iproxy stderr] {e.Data.Trim()}");
                    }
                };
                proc.Exited += (_, _) =>
                {
                    try
                    {
                        _log.Warn($"[iproxy] 进程已退出 (ExitCode={proc.ExitCode})");
                    }
                    catch
                    {
                        // Process may already be disposed during intentional shutdown
                    }
                };

                proc.Start();
                proc.BeginOutputReadLine();
                proc.BeginErrorReadLine();

                _iproxyProcess = proc;
                _iproxyPort = port;
                _iproxyUdid = udid;
                _log.Info($"已拉起 iproxy 进程 (PID={proc.Id}, 参数: {args})");
                return true;
            }
        }

        private async Task<bool> WaitForLocalPortListeningAsync(int port, int timeoutMs, CancellationToken ct)
        {
            var sw = Stopwatch.StartNew();
            while (sw.ElapsedMilliseconds < timeoutMs && !ct.IsCancellationRequested)
            {
                if (IsIproxyExited()) return false;
                try
                {
                    var listeners = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners();
                    if (listeners.Any(ep => ep.Port == port))
                    {
                        return true;
                    }
                }
                catch
                {
                    // Fallback to short sleep
                }
                await Task.Delay(40, ct).ConfigureAwait(false);
            }
            return !IsIproxyExited();
        }

        public void StopTunnels()
        {
            lock (_procLock)
            {
                StopTunnelsLocked();
            }
        }

        private void StopTunnelsLocked()
        {
            if (_iproxyProcess != null)
            {
                try
                {
                    _iproxyProcess.EnableRaisingEvents = false;
                    if (!_iproxyProcess.HasExited)
                    {
                        int pid = _iproxyProcess.Id;
                        _iproxyProcess.Kill(entireProcessTree: true);
                        _iproxyProcess.WaitForExit(1000);
                        _log.Info($"已干净终止 iproxy 子进程 (PID={pid})");
                    }
                }
                catch
                {
                    // Best-effort cleanup
                }
                finally
                {
                    _iproxyProcess.Dispose();
                    _iproxyProcess = null;
                    _iproxyPort = 0;
                    _iproxyUdid = null;
                }
            }
        }

        private static bool DetectUsbmuxdRunning()
        {
            try
            {
                var listeners = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners();
                if (listeners.Any(ep => ep.Port == 27015))
                {
                    return true;
                }
            }
            catch
            {
                // Fallback
            }

            try
            {
                return Process.GetProcessesByName("AppleMobileDeviceService").Length > 0 ||
                       Process.GetProcessesByName("AppleMobileDeviceProcess").Length > 0 ||
                       Process.GetProcessesByName("usbmuxd").Length > 0;
            }
            catch
            {
                return false;
            }
        }

        private static async Task<(bool Success, string Output, string Error)> RunProcessCaptureAsync(
            string fileName,
            string arguments,
            int timeoutMs,
            CancellationToken ct)
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = fileName,
                    Arguments = arguments,
                    WorkingDirectory = Path.GetDirectoryName(fileName) ?? AppContext.BaseDirectory,
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                };

                using var proc = new Process { StartInfo = psi };
                proc.Start();

                var stdoutTask = proc.StandardOutput.ReadToEndAsync(ct);
                var stderrTask = proc.StandardError.ReadToEndAsync(ct);

                using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                timeoutCts.CancelAfter(timeoutMs);

                try
                {
                    await proc.WaitForExitAsync(timeoutCts.Token).ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    try { if (!proc.HasExited) proc.Kill(entireProcessTree: true); } catch { }
                    return (false, string.Empty, "命令执行超时");
                }

                string stdout = await stdoutTask.ConfigureAwait(false);
                string stderr = await stderrTask.ConfigureAwait(false);
                return (proc.ExitCode == 0, stdout, string.IsNullOrWhiteSpace(stderr) ? stdout : stderr.Trim());
            }
            catch (Exception ex)
            {
                return (false, string.Empty, ex.Message);
            }
        }

        public void Dispose()
        {
            StopTunnels();
        }
    }
}
