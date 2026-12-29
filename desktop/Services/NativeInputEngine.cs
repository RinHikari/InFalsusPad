using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using InFalsusPad.Models;

namespace InFalsusPad.Services
{
    public sealed class NativeInputEngine : IDisposable
    {
        private const uint INPUT_MOUSE = 0;
        private const uint INPUT_KEYBOARD = 1;

        private const uint MOUSEEVENTF_MOVE = 0x0001;

        private const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
        private const uint KEYEVENTF_KEYUP = 0x0002;
        private const uint KEYEVENTF_SCANCODE = 0x0008;

        private const uint MAPVK_VK_TO_VSC = 0;

        private readonly object _stateLock = new object();
        private readonly AppConfig _config;
        private readonly CancellationTokenSource?[] _retriggerCts = new CancellationTokenSource?[6];

        private byte _logicalKeyMask;
        private byte _injectedKeyMask;
        private double _mouseRemainder;
        private bool _disposed;

        // Cached foreground focus state (refreshed every ~50ms)
        private long _lastFocusCheckTicks;
        private bool _cachedFocusAllowed = true;
        private string _lastForegroundProcess = string.Empty;

        // Live telemetry for UI monitor
        private volatile int _monitorKeyMask;
        private volatile int _monitorSliderActive;
        private readonly long[] _retriggerFlashTicks = new long[6];
        private double _monitorDeltaX;

        public NativeInputEngine(AppConfig config)
        {
            _config = config;
            try
            {
                timeBeginPeriod(1);
            }
            catch
            {
                // Ignore if unavailable
            }
        }

        public byte CurrentKeyMask => (byte)_monitorKeyMask;
        public bool IsSliderActive => _monitorSliderActive != 0;
        public bool IsFocusAllowed => _cachedFocusAllowed;
        public string LastForegroundProcess => _lastForegroundProcess;

        public double ConsumeMonitorDeltaX()
        {
            lock (_stateLock)
            {
                double val = _monitorDeltaX;
                _monitorDeltaX = 0;
                return val;
            }
        }

        public bool WasRecentlyRetriggered(int trackIndex, int windowMs = 110)
        {
            if (trackIndex < 0 || trackIndex >= 6) return false;
            long last = Volatile.Read(ref _retriggerFlashTicks[trackIndex]);
            if (last == 0) return false;
            long elapsedMs = (Stopwatch.GetTimestamp() - last) * 1000 / Stopwatch.Frequency;
            return elapsedMs >= 0 && elapsedMs <= windowMs;
        }

        public void ProcessFrame(in ProtocolFrame frame)
        {
            // Defense-in-depth: heartbeat/RTT frames must NEVER alter keyMask or mouse state
            if (_disposed || frame.IsHeartbeat) return;

            _monitorKeyMask = frame.KeyMask;
            _monitorSliderActive = frame.IsSliderActive ? 1 : 0;

            bool focusAllowed = CheckFocusAllowed();

            lock (_stateLock)
            {
                _monitorDeltaX += frame.DeltaX;

                if (!focusAllowed)
                {
                    if (_injectedKeyMask != 0)
                    {
                        ReleaseAllKeysLocked();
                    }
                    _logicalKeyMask = frame.KeyMask;
                    _mouseRemainder = 0;
                    return;
                }

                byte newMask = frame.KeyMask;
                byte prevLogical = _logicalKeyMask;
                _logicalKeyMask = newMask;

                for (int i = 0; i < 8; i++)
                {
                    byte bit = (byte)(1 << i);
                    bool isDownNow = (newMask & bit) != 0;
                    bool wasInjectedDown = (_injectedKeyMask & bit) != 0;
                    bool isRetrigger = i < 6 && (frame.RetriggerMask & bit) != 0;

                    if (isRetrigger && isDownNow)
                    {
                        Volatile.Write(ref _retriggerFlashTicks[i], Stopwatch.GetTimestamp());
                        TriggerNonBlockingRetriggerLocked(i);
                    }
                    else if (isDownNow && !wasInjectedDown)
                    {
                        CancelRetriggerLocked(i);
                        SendKeyVk(_config.KeyVirtualCodes[i], false);
                        _injectedKeyMask |= bit;
                    }
                    else if (!isDownNow && wasInjectedDown)
                    {
                        CancelRetriggerLocked(i);
                        SendKeyVk(_config.KeyVirtualCodes[i], true);
                        _injectedKeyMask &= (byte)~bit;
                    }
                    else if (!isDownNow && (prevLogical & bit) != 0)
                    {
                        CancelRetriggerLocked(i);
                    }
                }

                if (frame.DeltaX != 0f)
                {
                    double rawDelta = frame.DeltaX;
                    if (Math.Abs(rawDelta) >= _config.Deadzone)
                    {
                        if (_config.InvertX) rawDelta = -rawDelta;

                        double real = rawDelta * _config.Sensitivity + _mouseRemainder;
                        int injectInt = (int)Math.Truncate(real);
                        _mouseRemainder = real - injectInt;

                        if (injectInt != 0)
                        {
                            SendMouseRelativeX(injectInt);
                        }
                    }
                }
            }
        }

        public void ReleaseAllKeys()
        {
            lock (_stateLock)
            {
                ReleaseAllKeysLocked();
                _logicalKeyMask = 0;
                _mouseRemainder = 0;
                _monitorKeyMask = 0;
                _monitorSliderActive = 0;
                _monitorDeltaX = 0;
            }
        }

        private void ReleaseAllKeysLocked()
        {
            for (int i = 0; i < 6; i++)
            {
                CancelRetriggerLocked(i);
            }

            if (_injectedKeyMask == 0) return;

            for (int i = 0; i < 8; i++)
            {
                byte bit = (byte)(1 << i);
                if ((_injectedKeyMask & bit) != 0)
                {
                    SendKeyVk(_config.KeyVirtualCodes[i], true);
                }
            }

            _injectedKeyMask = 0;
        }

        private void CancelRetriggerLocked(int trackIndex)
        {
            if (trackIndex < 0 || trackIndex >= 6) return;
            var existing = _retriggerCts[trackIndex];
            if (existing != null)
            {
                try { existing.Cancel(); } catch { }
                existing.Dispose();
                _retriggerCts[trackIndex] = null;
            }
        }

        private void TriggerNonBlockingRetriggerLocked(int trackIndex)
        {
            CancelRetriggerLocked(trackIndex);

            byte bit = (byte)(1 << trackIndex);
            ushort vk = _config.KeyVirtualCodes[trackIndex];
            int gapMs = Math.Clamp(_config.RetriggerGapMs, 2, 16);

            SendKeyVk(vk, true);
            _injectedKeyMask &= (byte)~bit;

            var cts = new CancellationTokenSource();
            _retriggerCts[trackIndex] = cts;
            var token = cts.Token;

            _ = Task.Run(async () =>
            {
                try
                {
                    await PreciseDelayAsync(gapMs, token).ConfigureAwait(false);
                    if (token.IsCancellationRequested || _disposed) return;

                    lock (_stateLock)
                    {
                        if (token.IsCancellationRequested || _disposed) return;
                        if (!CheckFocusAllowed()) return;

                        if ((_logicalKeyMask & bit) != 0)
                        {
                            SendKeyVk(_config.KeyVirtualCodes[trackIndex], false);
                            _injectedKeyMask |= bit;
                        }
                    }
                }
                catch (OperationCanceledException)
                {
                    // Cancelled by key release or newer retrigger
                }
            }, token);
        }

        private static async Task PreciseDelayAsync(int milliseconds, CancellationToken token)
        {
            long start = Stopwatch.GetTimestamp();
            long targetTicks = start + (milliseconds * Stopwatch.Frequency / 1000);

            if (milliseconds > 2)
            {
                await Task.Delay(milliseconds - 1, token).ConfigureAwait(false);
            }

            var spinner = new SpinWait();
            while (Stopwatch.GetTimestamp() < targetTicks)
            {
                if (token.IsCancellationRequested) return;
                spinner.SpinOnce();
            }
        }

        public bool RefreshFocusStatus() => CheckFocusAllowed();

        private bool CheckFocusAllowed()
        {
            if (!_config.FocusFilterEnabled)
            {
                _cachedFocusAllowed = true;
                return true;
            }

            long now = Stopwatch.GetTimestamp();
            long elapsedMs = (now - _lastFocusCheckTicks) * 1000 / Stopwatch.Frequency;
            if (_lastFocusCheckTicks != 0 && elapsedMs < 50)
            {
                return _cachedFocusAllowed;
            }

            _lastFocusCheckTicks = now;
            try
            {
                IntPtr hwnd = GetForegroundWindow();
                if (hwnd == IntPtr.Zero)
                {
                    _lastForegroundProcess = string.Empty;
                    _cachedFocusAllowed = false;
                    return false;
                }

                GetWindowThreadProcessId(hwnd, out uint pid);
                if (pid == 0)
                {
                    _lastForegroundProcess = string.Empty;
                    _cachedFocusAllowed = false;
                    return false;
                }

                using var proc = Process.GetProcessById((int)pid);
                string procName = proc.ProcessName;
                _lastForegroundProcess = procName + ".exe";

                string target = (_config.TargetProcessName ?? string.Empty).Trim();
                if (target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
                {
                    target = target[..^4];
                }

                _cachedFocusAllowed = !string.IsNullOrEmpty(target) &&
                    string.Equals(procName, target, StringComparison.OrdinalIgnoreCase);
                return _cachedFocusAllowed;
            }
            catch
            {
                _cachedFocusAllowed = false;
                return false;
            }
        }

        private static void SendKeyVk(ushort vk, bool keyUp)
        {
            ushort scanCode = ResolveScanCode(vk);
            uint flags = KEYEVENTF_SCANCODE;
            if (IsExtendedKey(vk)) flags |= KEYEVENTF_EXTENDEDKEY;
            if (keyUp) flags |= KEYEVENTF_KEYUP;

            INPUT[] inputs = new INPUT[1];
            inputs[0].type = INPUT_KEYBOARD;
            inputs[0].U.ki = new KEYBDINPUT
            {
                wVk = 0,
                wScan = scanCode,
                dwFlags = flags,
                time = 0,
                dwExtraInfo = IntPtr.Zero
            };

            SendInput(1, inputs, Marshal.SizeOf<INPUT>());
        }

        private static void SendMouseRelativeX(int dx)
        {
            INPUT[] inputs = new INPUT[1];
            inputs[0].type = INPUT_MOUSE;
            inputs[0].U.mi = new MOUSEINPUT
            {
                dx = dx,
                dy = 0,
                mouseData = 0,
                dwFlags = MOUSEEVENTF_MOVE,
                time = 0,
                dwExtraInfo = IntPtr.Zero
            };

            SendInput(1, inputs, Marshal.SizeOf<INPUT>());
        }

        private static ushort ResolveScanCode(ushort vk)
        {
            switch (vk)
            {
                case 0xA0: return 0x2A; // VK_LSHIFT
                case 0xA1: return 0x36; // VK_RSHIFT
                case 0xA2: return 0x1D; // VK_LCONTROL
                case 0xA3: return 0x1D; // VK_RCONTROL
                case 0xA4: return 0x38; // VK_LMENU
                case 0xA5: return 0x38; // VK_RMENU
            }

            uint mapped = MapVirtualKey(vk, MAPVK_VK_TO_VSC);
            return (ushort)(mapped & 0xFF);
        }

        private static bool IsExtendedKey(ushort vk)
        {
            return vk switch
            {
                0xA3 => true,
                0xA5 => true,
                0x21 => true,
                0x22 => true,
                0x23 => true,
                0x24 => true,
                0x25 => true,
                0x26 => true,
                0x27 => true,
                0x28 => true,
                0x2C => true,
                0x2D => true,
                0x2E => true,
                0x5B => true,
                0x5C => true,
                0x5D => true,
                0x6F => true,
                0x90 => true,
                _ => false
            };
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            ReleaseAllKeys();
            try
            {
                timeEndPeriod(1);
            }
            catch
            {
                // Ignore
            }
        }

        #region Win32 Interop

        [StructLayout(LayoutKind.Sequential)]
        private struct INPUT
        {
            public uint type;
            public INPUTUNION U;
        }

        [StructLayout(LayoutKind.Explicit)]
        private struct INPUTUNION
        {
            [FieldOffset(0)] public MOUSEINPUT mi;
            [FieldOffset(0)] public KEYBDINPUT ki;
            [FieldOffset(0)] public HARDWAREINPUT hi;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MOUSEINPUT
        {
            public int dx;
            public int dy;
            public uint mouseData;
            public uint dwFlags;
            public uint time;
            public IntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct KEYBDINPUT
        {
            public ushort wVk;
            public ushort wScan;
            public uint dwFlags;
            public uint time;
            public IntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct HARDWAREINPUT
        {
            public uint uMsg;
            public ushort wParamL;
            public ushort wParamH;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern uint SendInput(uint nInputs, [In] INPUT[] pInputs, int cbSize);

        [DllImport("user32.dll")]
        private static extern uint MapVirtualKey(uint uCode, uint uMapType);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("winmm.dll")]
        private static extern uint timeBeginPeriod(uint uPeriod);

        [DllImport("winmm.dll")]
        private static extern uint timeEndPeriod(uint uPeriod);

        #endregion
    }
}
