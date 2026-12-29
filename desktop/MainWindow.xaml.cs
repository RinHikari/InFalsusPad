using System;
using System.IO;
using System.Numerics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using InFalsusPad.Helpers;
using InFalsusPad.Models;
using InFalsusPad.Services;
using Microsoft.UI;
using Microsoft.UI.Composition;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Hosting;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics;
using Windows.Storage.Pickers;
using Windows.System;
using Windows.UI;
using WinRT.Interop;

namespace InFalsusPad
{
    public sealed partial class MainWindow : Window
    {
        private static readonly string[] SlotNames =
        {
            "L-SIDE", "K1", "K2", "K3", "K4", "R-SIDE", "ESC", "R"
        };

        private readonly AppConfig _config;
        private readonly DeviceLogService _logService;
        private readonly NativeInputEngine _inputEngine;
        private readonly TunnelManager _tunnelManager;
        private readonly PadTcpClient _tcpClient;
        private readonly Microsoft.UI.Dispatching.DispatcherQueueTimer _uiTimer;

        private readonly Border[] _monitorBorders;
        private readonly TextBlock[] _monitorLabels;
        private readonly Button[] _bindButtons;

        private bool _isInitializing = true;
        private int _rebindingSlot = -1;
        private double _smoothedDeltaX;
        private long _lastRenderedLogVersion = -1;
        private bool? _isTwoColumnLayout;
        private bool? _isTwoColPhysics;
        private SubclassProcDelegate? _minMaxSubclassProc;
        private IntPtr _subclassedHwnd;
        private const nuint MinMaxSubclassId = 20261;
        private long _themeTransitionToken;

        private CancellationTokenSource? _bgRenderCts;

        private static readonly SolidColorBrush BrushTransparent = new SolidColorBrush(Colors.Transparent);

        public MainWindow()
        {
            InitializeComponent();

            ExtendsContentIntoTitleBar = true;
            SetTitleBar(AppTitleBar);
            ConfigureInitialWindowBoundsAndMinimums();
            string appIconPath = Path.Combine(AppContext.BaseDirectory, "Assets", "AppIcon.ico");
            if (File.Exists(appIconPath))
            {
                AppWindow.SetIcon(appIconPath);
            }

            _config = AppConfig.Load();
            _logService = new DeviceLogService();
            _inputEngine = new NativeInputEngine(_config);
            _tunnelManager = new TunnelManager(_logService);
            _tcpClient = new PadTcpClient(_config, _tunnelManager, _inputEngine, _logService);

            _monitorBorders = new[] { MonKey0, MonKey1, MonKey2, MonKey3, MonKey4, MonKey5 };
            _monitorLabels = new[] { MonKeyLabel0, MonKeyLabel1, MonKeyLabel2, MonKeyLabel3, MonKeyLabel4, MonKeyLabel5 };
            _bindButtons = new[] { BindBtn0, BindBtn1, BindBtn2, BindBtn3, BindBtn4, BindBtn5, BindBtn6, BindBtn7 };

            _logService.Info("InFalsusPad v2.027 (WinUI 3 + Mica Alt) 已启动");

            ApplyConfigToUi();
            ApplyTheme(_config.ThemePreference);
            UpdateAdminBadge();
            RefreshToolReadiness();
            TxtConfigPath.Text = AppConfig.ConfigPath;
            _isInitializing = false;

            ApplyBackgroundOverlayAndLayout();
            if (_config.HasCustomBackground && File.Exists(AppConfig.CustomBackgroundPath))
            {
                _ = ScheduleBackgroundBitmapRenderAsync(debounceMs: 0);
            }

            Closed += MainWindow_Closed;

            _uiTimer = DispatcherQueue.CreateTimer();
            _uiTimer.Interval = TimeSpan.FromMilliseconds(16);
            _uiTimer.Tick += UiTimer_Tick;
            _uiTimer.Start();
        }

        private Brush ResolveThemeBrush(string key, Color fallback)
        {
            if (Application.Current.Resources.TryGetValue(key, out object? res) && res is Brush b)
            {
                return b;
            }
            return new SolidColorBrush(fallback);
        }

        private void ApplyConfigToUi()
        {
            RbConnectionMode.SelectedIndex = (int)_config.Mode;
            UpdateWifiBoxState();

            TxtWifiIp.Text = _config.WifiIp;
            TxtPort.Text = _config.Port.ToString();

            SldSensitivity.Value = _config.Sensitivity;
            SldSensitivitySub.Value = _config.Sensitivity;
            SldRetriggerGap.Value = _config.RetriggerGapMs;
            SldDeadzone.Value = _config.Deadzone;
            SldDeadzoneSub.Value = _config.Deadzone;

            LblSensitivity.Text = $"{_config.Sensitivity:0.00}x";
            LblSensitivitySub.Text = $"{_config.Sensitivity:0.00}x";
            LblRetriggerGap.Text = $"{_config.RetriggerGapMs} ms";
            LblDeadzone.Text = $"{_config.Deadzone:0.00}";
            LblDeadzoneSub.Text = $"{_config.Deadzone:0.00}";

            TglInvertX.IsOn = _config.InvertX;
            TglInvertXSub.IsOn = _config.InvertX;
            TglFocusFilter.IsOn = _config.FocusFilterEnabled;
            TxtTargetProcess.Text = _config.TargetProcessName;

            RbTheme.SelectedIndex = (int)_config.ThemePreference;

            // Custom background UI controls
            int opacityPct = (int)Math.Round(_config.BackgroundOverlayOpacity * 100.0);
            SldBgOverlayOpacity.Value = opacityPct;
            LblBgOverlayOpacity.Text = $"{opacityPct}%";

            SldBgBlurRadius.Value = _config.BackgroundBlurRadius;
            LblBgBlurRadius.Text = _config.BackgroundBlurRadius.ToString();

            RbBgOverlayTint.SelectedIndex = (int)_config.BackgroundOverlayTint;
            CmbBgFillMode.SelectedIndex = (int)_config.BackgroundFillMode;
            CmbBgAlignMode.SelectedIndex = (int)_config.BackgroundAlignMode;

            UpdateBackgroundStatusText();
            RefreshKeyBindLabels();
        }

        private void ApplyTheme(AppThemePreference pref)
        {
            RootGrid.RequestedTheme = pref switch
            {
                AppThemePreference.Light => ElementTheme.Light,
                AppThemePreference.Dark => ElementTheme.Dark,
                _ => ElementTheme.Default
            };

            SyncTitleBarTheme();
            ApplyBackgroundOverlayAndLayout();
            RefreshKeyBindLabels();
        }

        /// <summary>
        /// Smooth 220ms dark/light theme cross-dissolve using official WinUI 3 RenderTargetBitmap snapshot
        /// + Microsoft.UI.Composition ScalarKeyFrameAnimation (with automatic fallback to RequestedTheme + BrushTransition).
        /// Never blocks TCP or SendInput background threads.
        /// </summary>
        private async Task ApplyThemeWithTransitionAsync(AppThemePreference pref)
        {
            long token = Interlocked.Increment(ref _themeTransitionToken);

            try
            {
                if (RootGrid.ActualWidth < 16 || RootGrid.ActualHeight < 16 || RootGrid.XamlRoot == null)
                {
                    ApplyTheme(pref);
                    return;
                }

                // Temporarily hide any in-flight snapshot before capturing the current visual state
                ThemeTransitionHost.Visibility = Visibility.Collapsed;
                ImgThemeSnapshot.Source = null;

                var snapshot = new RenderTargetBitmap();
                await snapshot.RenderAsync(RootGrid);

                if (token != Interlocked.Read(ref _themeTransitionToken))
                {
                    return;
                }

                Visual snapVisual = ElementCompositionPreview.GetElementVisual(ImgThemeSnapshot);
                Compositor compositor = snapVisual.Compositor;

                snapVisual.StopAnimation("Opacity");
                snapVisual.Opacity = 1.0f;
                ImgThemeSnapshot.Source = snapshot;
                ThemeTransitionHost.Visibility = Visibility.Visible;

                // Switch RequestedTheme immediately underneath the frozen snapshot (DWM Mica Alt transitions natively)
                ApplyTheme(pref);

                CompositionScopedBatch batch = compositor.CreateScopedBatch(CompositionBatchTypes.Animation);
                ScalarKeyFrameAnimation fadeAnim = compositor.CreateScalarKeyFrameAnimation();
                fadeAnim.InsertKeyFrame(0.0f, 1.0f);
                fadeAnim.InsertKeyFrame(
                    1.0f,
                    0.0f,
                    compositor.CreateCubicBezierEasingFunction(new Vector2(0.4f, 0.0f), new Vector2(0.2f, 1.0f)));
                fadeAnim.Duration = TimeSpan.FromMilliseconds(220);

                snapVisual.StartAnimation("Opacity", fadeAnim);
                batch.End();

                batch.Completed += (_, _) =>
                {
                    DispatcherQueue.TryEnqueue(() =>
                    {
                        if (token == Interlocked.Read(ref _themeTransitionToken))
                        {
                            ImgThemeSnapshot.Source = null;
                            ThemeTransitionHost.Visibility = Visibility.Collapsed;
                        }
                    });
                };
            }
            catch
            {
                // Seamless fallback to direct RequestedTheme + XAML BrushTransition
                ImgThemeSnapshot.Source = null;
                ThemeTransitionHost.Visibility = Visibility.Collapsed;
                ApplyTheme(pref);
            }
        }

        private void RootGrid_ActualThemeChanged(FrameworkElement sender, object args)
        {
            SyncTitleBarTheme();
            ApplyBackgroundOverlayAndLayout();
            RefreshToolReadiness();
            RefreshKeyBindLabels();
        }

        private void SyncTitleBarTheme()
        {
            try
            {
                AppWindowTitleBar titleBar = AppWindow.TitleBar;
                bool isLight = RootGrid.ActualTheme == ElementTheme.Light;

                // Synchronize Win32 DWM immersive dark mode attribute for crisp Mica Alt & border tint
                IntPtr hwnd = WindowNative.GetWindowHandle(this);
                int darkFlag = isLight ? 0 : 1;
                DwmSetWindowAttribute(hwnd, 20, ref darkFlag, sizeof(int));

                // Synchronize TitleBar caption button colors for high contrast in Light & Dark modes
                titleBar.ButtonBackgroundColor = Colors.Transparent;
                titleBar.ButtonInactiveBackgroundColor = Colors.Transparent;
                if (isLight)
                {
                    titleBar.ButtonForegroundColor = Color.FromArgb(255, 24, 24, 24);
                    titleBar.ButtonHoverForegroundColor = Color.FromArgb(255, 0, 0, 0);
                    titleBar.ButtonHoverBackgroundColor = Color.FromArgb(24, 0, 0, 0);
                    titleBar.ButtonPressedForegroundColor = Color.FromArgb(255, 0, 0, 0);
                    titleBar.ButtonPressedBackgroundColor = Color.FromArgb(40, 0, 0, 0);
                    titleBar.ButtonInactiveForegroundColor = Color.FromArgb(140, 24, 24, 24);
                }
                else
                {
                    titleBar.ButtonForegroundColor = Color.FromArgb(255, 240, 244, 255);
                    titleBar.ButtonHoverForegroundColor = Color.FromArgb(255, 255, 255, 255);
                    titleBar.ButtonHoverBackgroundColor = Color.FromArgb(26, 255, 255, 255);
                    titleBar.ButtonPressedForegroundColor = Color.FromArgb(255, 255, 255, 255);
                    titleBar.ButtonPressedBackgroundColor = Color.FromArgb(42, 255, 255, 255);
                    titleBar.ButtonInactiveForegroundColor = Color.FromArgb(140, 240, 244, 255);
                }
            }
            catch
            {
                // Best-effort on older Windows 10 builds
            }
        }

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref int pvAttribute, int cbAttribute);

        [DllImport("user32.dll")]
        private static extern uint GetDpiForWindow(IntPtr hwnd);

        private delegate IntPtr SubclassProcDelegate(
            IntPtr hWnd,
            uint uMsg,
            IntPtr wParam,
            IntPtr lParam,
            nuint uIdSubclass,
            nuint dwRefData);

        [DllImport("comctl32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetWindowSubclass(
            IntPtr hWnd,
            SubclassProcDelegate pfnSubclass,
            nuint uIdSubclass,
            nuint dwRefData);

        [DllImport("comctl32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool RemoveWindowSubclass(
            IntPtr hWnd,
            SubclassProcDelegate pfnSubclass,
            nuint uIdSubclass);

        [DllImport("comctl32.dll")]
        private static extern IntPtr DefSubclassProc(
            IntPtr hWnd,
            uint uMsg,
            IntPtr wParam,
            IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT
        {
            public int x;
            public int y;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MINMAXINFO
        {
            public POINT ptReserved;
            public POINT ptMaxSize;
            public POINT ptMaxPosition;
            public POINT ptMinTrackSize;
            public POINT ptMaxTrackSize;
        }

        private const uint WM_GETMINMAXINFO = 0x0024;
        private const double MinWindowWidthDip = 920.0;
        private const double MinWindowHeightDip = 620.0;

        private void ConfigureInitialWindowBoundsAndMinimums()
        {
            try
            {
                IntPtr hwnd = WindowNative.GetWindowHandle(this);
                uint dpi = GetDpiForWindow(hwnd);
                double scale = dpi >= 96 ? dpi / 96.0 : 1.0;

                const double defaultWidthDip = 1180.0;
                const double defaultHeightDip = 760.0;

                int desiredW = (int)Math.Round(defaultWidthDip * scale);
                int desiredH = (int)Math.Round(defaultHeightDip * scale);

                DisplayArea display = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary);
                RectInt32 work = display.WorkArea;

                int maxW = Math.Max(640, work.Width - 32);
                int maxH = Math.Max(480, work.Height - 32);
                int targetW = Math.Min(desiredW, maxW);
                int targetH = Math.Min(desiredH, maxH);

                // Install Win32 WM_GETMINMAXINFO subclass hook to enforce 920x620 DIP minimum window size
                _minMaxSubclassProc = MinMaxWindowSubclassProc;
                if (SetWindowSubclass(hwnd, _minMaxSubclassProc, MinMaxSubclassId, 0))
                {
                    _subclassedHwnd = hwnd;
                }

                int posX = work.X + Math.Max(0, (work.Width - targetW) / 2);
                int posY = work.Y + Math.Max(0, (work.Height - targetH) / 2);
                AppWindow.MoveAndResize(new RectInt32(posX, posY, targetW, targetH));
            }
            catch
            {
                AppWindow.Resize(new SizeInt32(1180, 760));
            }
        }

        private IntPtr MinMaxWindowSubclassProc(
            IntPtr hWnd,
            uint uMsg,
            IntPtr wParam,
            IntPtr lParam,
            nuint uIdSubclass,
            nuint dwRefData)
        {
            if (uMsg == WM_GETMINMAXINFO && lParam != IntPtr.Zero)
            {
                IntPtr ret = DefSubclassProc(hWnd, uMsg, wParam, lParam);
                uint dpi = GetDpiForWindow(hWnd);
                double scale = dpi >= 96 ? dpi / 96.0 : 1.0;

                MINMAXINFO mmi = Marshal.PtrToStructure<MINMAXINFO>(lParam);
                int minW = (int)Math.Round(MinWindowWidthDip * scale);
                int minH = (int)Math.Round(MinWindowHeightDip * scale);
                if (mmi.ptMinTrackSize.x < minW) mmi.ptMinTrackSize.x = minW;
                if (mmi.ptMinTrackSize.y < minH) mmi.ptMinTrackSize.y = minH;
                Marshal.StructureToPtr(mmi, lParam, false);
                return ret;
            }
            return DefSubclassProc(hWnd, uMsg, wParam, lParam);
        }

        private void RootGrid_Loaded(object sender, RoutedEventArgs e)
        {
            UpdateResponsiveConsoleLayout(MainContentScroll.ActualWidth);
            UpdatePhysicsParamsLayout(CardPhysics.ActualWidth);
        }

        private void MainContentScroll_SizeChanged(object sender, SizeChangedEventArgs e)
        {
            UpdateResponsiveConsoleLayout(e.NewSize.Width);
        }

        private void CardPhysics_SizeChanged(object sender, SizeChangedEventArgs e)
        {
            UpdatePhysicsParamsLayout(e.NewSize.Width);
        }

        private void UpdateResponsiveConsoleLayout(double scrollViewportWidth)
        {
            if (scrollViewportWidth <= 0) return;
            double contentWidth = Math.Max(0, scrollViewportWidth - 48.0);
            bool twoCol = contentWidth >= 860.0;
            if (_isTwoColumnLayout == twoCol) return;
            _isTwoColumnLayout = twoCol;

            if (twoCol)
            {
                ConsoleColLeft.Width = new GridLength(1.0, GridUnitType.Star);
                ConsoleColLeft.MinWidth = 320;
                ConsoleColLeft.MaxWidth = 380;
                ConsoleColRight.Width = new GridLength(1.6, GridUnitType.Star);
                ConsoleColRight.MinWidth = 480;

                Grid.SetRow(CardDevice, 0);
                Grid.SetColumn(CardDevice, 0);
                Grid.SetRow(RightColumnPanel, 0);
                Grid.SetColumn(RightColumnPanel, 1);

                MainConsoleGrid.ColumnSpacing = 16;
                MainConsoleGrid.RowSpacing = 0;
            }
            else
            {
                ConsoleColLeft.Width = new GridLength(1.0, GridUnitType.Star);
                ConsoleColLeft.MinWidth = 0;
                ConsoleColLeft.MaxWidth = double.PositiveInfinity;
                ConsoleColRight.Width = new GridLength(0, GridUnitType.Pixel);
                ConsoleColRight.MinWidth = 0;

                Grid.SetRow(CardDevice, 0);
                Grid.SetColumn(CardDevice, 0);
                Grid.SetRow(RightColumnPanel, 1);
                Grid.SetColumn(RightColumnPanel, 0);

                MainConsoleGrid.ColumnSpacing = 0;
                MainConsoleGrid.RowSpacing = 16;
            }
        }

        private void UpdatePhysicsParamsLayout(double cardWidth)
        {
            if (cardWidth <= 0) return;
            bool twoCol = cardWidth >= 440.0;
            if (_isTwoColPhysics == twoCol) return;
            _isTwoColPhysics = twoCol;

            if (twoCol)
            {
                PhysCol0.Width = new GridLength(1.0, GridUnitType.Star);
                PhysCol1.Width = new GridLength(1.0, GridUnitType.Star);
                PhysicsParamsGrid.ColumnSpacing = 20;

                Grid.SetRow(PhysItemSensitivity, 0);
                Grid.SetColumn(PhysItemSensitivity, 0);
                Grid.SetRow(PhysItemRetrigger, 0);
                Grid.SetColumn(PhysItemRetrigger, 1);
                Grid.SetRow(PhysItemDeadzone, 1);
                Grid.SetColumn(PhysItemDeadzone, 0);
                Grid.SetRow(PhysItemInvertX, 1);
                Grid.SetColumn(PhysItemInvertX, 1);

                FocusColStatus.Width = GridLength.Auto;
                Grid.SetRow(TxtFocusStatus, 0);
                Grid.SetColumn(TxtFocusStatus, 2);
                Grid.SetColumnSpan(TxtFocusStatus, 1);
                TxtFocusStatus.HorizontalAlignment = HorizontalAlignment.Right;
            }
            else
            {
                PhysCol0.Width = new GridLength(1.0, GridUnitType.Star);
                PhysCol1.Width = new GridLength(0, GridUnitType.Pixel);
                PhysicsParamsGrid.ColumnSpacing = 0;

                Grid.SetRow(PhysItemSensitivity, 0);
                Grid.SetColumn(PhysItemSensitivity, 0);
                Grid.SetRow(PhysItemRetrigger, 1);
                Grid.SetColumn(PhysItemRetrigger, 0);
                Grid.SetRow(PhysItemDeadzone, 2);
                Grid.SetColumn(PhysItemDeadzone, 0);
                Grid.SetRow(PhysItemInvertX, 3);
                Grid.SetColumn(PhysItemInvertX, 0);

                FocusColStatus.Width = new GridLength(0, GridUnitType.Pixel);
                Grid.SetRow(TxtFocusStatus, 1);
                Grid.SetColumn(TxtFocusStatus, 0);
                Grid.SetColumnSpan(TxtFocusStatus, 2);
                TxtFocusStatus.HorizontalAlignment = HorizontalAlignment.Left;
            }
        }

        private void UpdateBackgroundStatusText()
        {
            if (_config.HasCustomBackground && File.Exists(AppConfig.CustomBackgroundPath))
            {
                var fi = new FileInfo(AppConfig.CustomBackgroundPath);
                TxtBgStatus.Text = $"已启用自定义照片背景（{fi.Length / 1024} KB）";
                TxtBgPathHint.Text = AppConfig.CustomBackgroundPath;
            }
            else
            {
                TxtBgStatus.Text = "当前使用原生 Mica Alt 背景";
                TxtBgPathHint.Text = "支持 JPG / PNG / WebP / BMP，自动缩放至 ≤2560px 持久化保存";
            }
        }

        private void ApplyBackgroundOverlayAndLayout()
        {
            bool active = _config.HasCustomBackground && File.Exists(AppConfig.CustomBackgroundPath);
            CustomBgLayer.Visibility = active ? Visibility.Visible : Visibility.Collapsed;
            if (!active)
            {
                ImgCustomBg.Source = null;
                ImgBgThumb.Source = null;
                return;
            }

            ImgCustomBg.Stretch = _config.BackgroundFillMode switch
            {
                BackgroundFillMode.Fit => Stretch.Uniform,
                BackgroundFillMode.Stretch => Stretch.Fill,
                _ => Stretch.UniformToFill
            };

            ImgCustomBg.VerticalAlignment = _config.BackgroundAlignMode switch
            {
                BackgroundAlignMode.Top => VerticalAlignment.Top,
                BackgroundAlignMode.Bottom => VerticalAlignment.Bottom,
                _ => VerticalAlignment.Center
            };

            bool useLightTint = _config.BackgroundOverlayTint switch
            {
                BackgroundOverlayTint.Light => true,
                BackgroundOverlayTint.Dark => false,
                _ => RootGrid.ActualTheme == ElementTheme.Light
            };

            byte alpha = (byte)Math.Clamp(Math.Round(_config.BackgroundOverlayOpacity * 255.0), 0, 255);
            Color tintColor = useLightTint
                ? Color.FromArgb(alpha, 248, 250, 255)
                : Color.FromArgb(alpha, 7, 9, 14);
            RectCustomBgOverlay.Fill = new SolidColorBrush(tintColor);
        }

        private async Task ScheduleBackgroundBitmapRenderAsync(int debounceMs)
        {
            _bgRenderCts?.Cancel();
            _bgRenderCts?.Dispose();
            var cts = new CancellationTokenSource();
            _bgRenderCts = cts;
            CancellationToken ct = cts.Token;

            try
            {
                if (debounceMs > 0)
                {
                    await Task.Delay(debounceMs, ct);
                }

                if (!_config.HasCustomBackground || !File.Exists(AppConfig.CustomBackgroundPath))
                {
                    DispatcherQueue.TryEnqueue(() =>
                    {
                        CustomBgLayer.Visibility = Visibility.Collapsed;
                        ImgCustomBg.Source = null;
                        ImgBgThumb.Source = null;
                        UpdateBackgroundStatusText();
                    });
                    return;
                }

                int blurRadius = _config.BackgroundBlurRadius;
                RenderedBackgroundBuffer? buffer = await BackgroundImageService
                    .RenderBackgroundBufferAsync(AppConfig.CustomBackgroundPath, blurRadius, ct);

                if (ct.IsCancellationRequested || buffer == null) return;

                DispatcherQueue.TryEnqueue(() =>
                {
                    if (ct.IsCancellationRequested) return;
                    WriteableBitmap wb = BackgroundImageService.CreateWriteableBitmapOnUiThread(buffer);
                    ImgCustomBg.Source = wb;
                    ImgBgThumb.Source = wb;
                    ApplyBackgroundOverlayAndLayout();
                    UpdateBackgroundStatusText();
                });
            }
            catch (OperationCanceledException)
            {
                // Superseded by newer slider change
            }
            catch (Exception ex)
            {
                _logService.Warn($"自定义背景渲染失败: {ex.Message}");
            }
        }

        private void UpdateAdminBadge()
        {
            if (AdminHelper.IsRunAsAdmin())
            {
                BtnAdminRestart.Content = "管理员运行中";
                BtnAdminRestart.IsEnabled = false;
                _logService.Success("当前已以管理员权限运行（支持注入提权游戏窗口）");
            }
        }

        private void RefreshToolReadiness()
        {
            var status = _tunnelManager.CheckReadiness();
            TxtToolsPath.Text = status.ToolsDirectory;

            Brush ok = ResolveThemeBrush("StatusOkBrush", Color.FromArgb(255, 0, 210, 110));
            Brush warn = ResolveThemeBrush("StatusWarnBrush", Color.FromArgb(255, 255, 185, 0));
            Brush err = ResolveThemeBrush("StatusErrBrush", Color.FromArgb(255, 232, 17, 35));

            LedAdb.Fill = status.HasAdb ? ok : err;
            TxtLedAdb.Text = status.HasAdb ? "就绪" : "缺失";

            LedIproxy.Fill = status.HasIproxy ? ok : err;
            TxtLedIproxy.Text = status.HasIproxy ? "就绪" : "缺失";

            LedUsbmuxd.Fill = status.HasUsbmuxd ? ok : warn;
            TxtLedUsbmuxd.Text = status.HasUsbmuxd ? "运行中" : "未检测到";
        }

        private void RefreshKeyBindLabels()
        {
            Brush cyan = ResolveThemeBrush("TrackCyanBrush", Color.FromArgb(255, 0, 216, 235));
            Brush magenta = ResolveThemeBrush("TrackMagentaBrush", Color.FromArgb(255, 255, 42, 133));
            Brush warn = ResolveThemeBrush("StatusWarnBrush", Color.FromArgb(255, 255, 185, 0));

            for (int i = 0; i < 8; i++)
            {
                string keyName = VirtualKeyHelper.GetDisplayName(_config.KeyVirtualCodes[i]);
                if (i < 6)
                {
                    _monitorLabels[i].Text = keyName;
                }

                bool isCapturing = _rebindingSlot == i;
                var stack = new StackPanel
                {
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Spacing = 4
                };
                stack.Children.Add(new TextBlock
                {
                    Text = SlotNames[i],
                    FontSize = 11.5,
                    FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    Foreground = (i == 0 || i == 5) ? magenta : cyan,
                    HorizontalAlignment = HorizontalAlignment.Center
                });
                stack.Children.Add(new TextBlock
                {
                    Text = isCapturing ? "请按键..." : keyName,
                    FontSize = 15,
                    FontWeight = Microsoft.UI.Text.FontWeights.Bold,
                    HorizontalAlignment = HorizontalAlignment.Center
                });

                _bindButtons[i].Content = stack;
                _bindButtons[i].BorderBrush = isCapturing ? warn : null;
            }
        }

        private void UiTimer_Tick(Microsoft.UI.Dispatching.DispatcherQueueTimer sender, object args)
        {
            Brush ok = ResolveThemeBrush("StatusOkBrush", Color.FromArgb(255, 0, 210, 110));
            Brush warn = ResolveThemeBrush("StatusWarnBrush", Color.FromArgb(255, 255, 185, 0));
            Brush err = ResolveThemeBrush("StatusErrBrush", Color.FromArgb(255, 232, 17, 35));
            Brush cyan = ResolveThemeBrush("TrackCyanBrush", Color.FromArgb(255, 0, 216, 235));
            Brush magenta = ResolveThemeBrush("TrackMagentaBrush", Color.FromArgb(255, 255, 42, 133));
            Brush cyanActive = ResolveThemeBrush("TrackCyanActiveBgBrush", Color.FromArgb(140, 0, 216, 235));
            Brush magActive = ResolveThemeBrush("TrackMagentaActiveBgBrush", Color.FromArgb(140, 255, 42, 133));
            Brush cyanIdleBorder = ResolveThemeBrush("TrackCyanIdleBorderBrush", Color.FromArgb(110, 0, 216, 235));
            Brush magIdleBorder = ResolveThemeBrush("TrackMagentaIdleBorderBrush", Color.FromArgb(110, 255, 42, 133));
            Brush retriggerBg = ResolveThemeBrush("TrackRetriggerBgBrush", Color.FromArgb(200, 255, 224, 102));

            // 1. Connection & Telemetry
            switch (_tcpClient.State)
            {
                case ConnectionState.Connected:
                    TopStatusDot.Fill = ok;
                    TopStatusText.Text = "已连接";
                    break;
                case ConnectionState.Connecting:
                    TopStatusDot.Fill = warn;
                    TopStatusText.Text = "连接 / 重试中";
                    break;
                default:
                    TopStatusDot.Fill = err;
                    TopStatusText.Text = "未连接";
                    break;
            }

            int pps = _tcpClient.CurrentPps;
            int rtt = _tcpClient.CurrentRttMs;
            long totalFrames = _tcpClient.TotalFrames;

            TopPpsText.Text = $"{pps} PPS";
            string rttLabel = rtt < 0 ? "-- ms" : (rtt == 0 ? "<1 ms" : $"{rtt} ms");
            TopRttText.Text = rttLabel;
            StatPps.Text = pps.ToString();
            StatRtt.Text = rttLabel;
            StatFrames.Text = totalFrames >= 10000 ? $"{totalFrames / 1000.0:0.0}k" : totalFrames.ToString();

            TxtDeviceSummary.Text = _tcpClient.DeviceSummary;
            TxtStatusMessage.Text = _tcpClient.StatusMessage;
            BtnToggleConnect.Content = _tcpClient.IsRunning ? "断开连接（停止隧道守护）" : "开始连接（自动守护重连）";

            // 2. Foreground Focus Filter Status
            if (!_config.FocusFilterEnabled)
            {
                TxtFocusStatus.Text = "全局注入中";
                TxtFocusStatus.Foreground = ok;
            }
            else
            {
                bool allowed = _inputEngine.RefreshFocusStatus();
                if (allowed)
                {
                    TxtFocusStatus.Text = $"已命中: {_inputEngine.LastForegroundProcess}";
                    TxtFocusStatus.Foreground = ok;
                }
                else
                {
                    string fg = string.IsNullOrEmpty(_inputEngine.LastForegroundProcess) ? "其他窗口" : _inputEngine.LastForegroundProcess;
                    TxtFocusStatus.Text = $"已暂停（当前: {fg}）";
                    TxtFocusStatus.Foreground = warn;
                }
            }

            // 3. Realtime 6K + ESC/R Monitor
            byte keyMask = _inputEngine.CurrentKeyMask;
            for (int i = 0; i < 6; i++)
            {
                bool active = (keyMask & (1 << i)) != 0;
                bool retriggered = _inputEngine.WasRecentlyRetriggered(i);
                bool isOuter = i == 0 || i == 5;

                if (retriggered)
                {
                    _monitorBorders[i].Background = retriggerBg;
                    _monitorBorders[i].BorderBrush = isOuter ? magenta : cyan;
                }
                else if (active)
                {
                    _monitorBorders[i].Background = isOuter ? magActive : cyanActive;
                    _monitorBorders[i].BorderBrush = isOuter ? magenta : cyan;
                }
                else
                {
                    _monitorBorders[i].Background = BrushTransparent;
                    _monitorBorders[i].BorderBrush = isOuter ? magIdleBorder : cyanIdleBorder;
                }
            }

            bool escActive = (keyMask & (1 << 6)) != 0;
            PillEsc.BorderBrush = escActive ? magenta : magIdleBorder;
            PillEsc.Background = escActive ? magActive : BrushTransparent;

            bool rActive = (keyMask & (1 << 7)) != 0;
            PillR.BorderBrush = rActive ? cyan : cyanIdleBorder;
            PillR.Background = rActive ? cyanActive : BrushTransparent;

            // 4. Sky Track Bidirectional Velocity Ruler
            bool sliderActive = _inputEngine.IsSliderActive;
            PillSlider.BorderBrush = sliderActive ? cyan : cyanIdleBorder;
            PillSlider.Background = sliderActive ? cyanActive : BrushTransparent;
            TxtSliderActive.Text = sliderActive ? "SKY ACTIVE" : "SKY IDLE";

            double rawDelta = _inputEngine.ConsumeMonitorDeltaX();
            if (_config.InvertX) rawDelta = -rawDelta;
            _smoothedDeltaX = _smoothedDeltaX * 0.65 + rawDelta * 0.35;
            if (Math.Abs(_smoothedDeltaX) < 0.05) _smoothedDeltaX = 0;
            TxtDeltaX.Text = $"ΔX: {_smoothedDeltaX:+0.00;-0.00;0.00}";

            double halfWidth = Math.Max(0, (VelocityBarContainer.ActualWidth - 4) / 2.0);
            double normalized = Math.Clamp(Math.Abs(_smoothedDeltaX) / 25.0, 0.0, 1.0);
            double barPx = halfWidth * normalized;

            if (_smoothedDeltaX >= 0)
            {
                BarRight.Width = barPx;
                BarLeft.Width = 0;
            }
            else
            {
                BarLeft.Width = barPx;
                BarRight.Width = 0;
            }

            // 5. Refresh Device Logs only when version increments
            long logVer = _logService.Version;
            if (logVer != _lastRenderedLogVersion)
            {
                _lastRenderedLogVersion = logVer;
                TxtDeviceLogs.Text = _logService.GetSnapshotText();
            }
        }

        private void NavView_SelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
        {
            if (args.SelectedItem is not NavigationViewItem item || item.Tag is not string tag) return;

            PageConnection.Visibility = tag == "connection" ? Visibility.Visible : Visibility.Collapsed;
            PageKeymap.Visibility = tag == "keymap" ? Visibility.Visible : Visibility.Collapsed;
            PageSkyTrack.Visibility = tag == "skytrack" ? Visibility.Visible : Visibility.Collapsed;
            PageAdvanced.Visibility = tag == "advanced" ? Visibility.Visible : Visibility.Collapsed;
            PageLogs.Visibility = tag == "logs" ? Visibility.Visible : Visibility.Collapsed;
            PageSettings.Visibility = tag == "settings" ? Visibility.Visible : Visibility.Collapsed;
            PageAbout.Visibility = tag == "about" ? Visibility.Visible : Visibility.Collapsed;
        }

        private void RbConnectionMode_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_isInitializing) return;
            int idx = RbConnectionMode.SelectedIndex;
            if (idx < 0 || idx > 2) return;

            _config.Mode = (ConnectionMode)idx;
            UpdateWifiBoxState();
            _config.Save();
            _logService.Info($"切换连接模式为 {_config.Mode}");
            _tcpClient.RestartIfRunning();
        }

        private void UpdateWifiBoxState()
        {
            TxtWifiIp.IsEnabled = _config.Mode == ConnectionMode.Wifi;
        }

        private void TxtWifiIp_TextChanged(object sender, TextChangedEventArgs e)
        {
            if (_isInitializing) return;
            _config.WifiIp = TxtWifiIp.Text.Trim();
            _config.Save();
        }

        private void TxtTargetProcess_TextChanged(object sender, TextChangedEventArgs e)
        {
            if (_isInitializing) return;
            _config.TargetProcessName = TxtTargetProcess.Text.Trim();
            _config.Save();
        }

        private void SldSensitivity_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateSensitivity(e.NewValue);
        }

        private void SldSensitivitySub_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateSensitivity(e.NewValue);
        }

        private void UpdateSensitivity(double val)
        {
            _isInitializing = true;
            _config.Sensitivity = Math.Round(val, 2);
            SldSensitivity.Value = _config.Sensitivity;
            SldSensitivitySub.Value = _config.Sensitivity;
            LblSensitivity.Text = $"{_config.Sensitivity:0.00}x";
            LblSensitivitySub.Text = $"{_config.Sensitivity:0.00}x";
            _isInitializing = false;
            _config.Save();
        }

        private void SldRetriggerGap_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            _config.RetriggerGapMs = (int)Math.Round(e.NewValue);
            LblRetriggerGap.Text = $"{_config.RetriggerGapMs} ms";
            _config.Save();
        }

        private void SldDeadzone_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateDeadzone(e.NewValue);
        }

        private void SldDeadzoneSub_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateDeadzone(e.NewValue);
        }

        private void UpdateDeadzone(double val)
        {
            _isInitializing = true;
            _config.Deadzone = Math.Round(val, 2);
            SldDeadzone.Value = _config.Deadzone;
            SldDeadzoneSub.Value = _config.Deadzone;
            LblDeadzone.Text = $"{_config.Deadzone:0.00}";
            LblDeadzoneSub.Text = $"{_config.Deadzone:0.00}";
            _isInitializing = false;
            _config.Save();
        }

        private void TglInvertX_Toggled(object sender, RoutedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateInvertX(TglInvertX.IsOn);
        }

        private void TglInvertXSub_Toggled(object sender, RoutedEventArgs e)
        {
            if (_isInitializing) return;
            UpdateInvertX(TglInvertXSub.IsOn);
        }

        private void UpdateInvertX(bool invert)
        {
            _isInitializing = true;
            _config.InvertX = invert;
            TglInvertX.IsOn = invert;
            TglInvertXSub.IsOn = invert;
            _isInitializing = false;
            _config.Save();
        }

        private void TglFocusFilter_Toggled(object sender, RoutedEventArgs e)
        {
            if (_isInitializing) return;
            _config.FocusFilterEnabled = TglFocusFilter.IsOn;
            _config.Save();
        }

        // ==================== Theme & Custom Background Handlers ====================

        private void RbTheme_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_isInitializing) return;
            int idx = RbTheme.SelectedIndex;
            if (idx < 0 || idx > 2) return;
            _config.ThemePreference = (AppThemePreference)idx;
            _config.Save();
            _logService.Info($"切换外观主题为 {_config.ThemePreference}");
            _ = ApplyThemeWithTransitionAsync(_config.ThemePreference);
        }

        private async void BtnPickBackground_Click(object sender, RoutedEventArgs e)
        {
            try
            {
                var picker = new FileOpenPicker
                {
                    ViewMode = PickerViewMode.Thumbnail,
                    SuggestedStartLocation = PickerLocationId.PicturesLibrary
                };
                picker.FileTypeFilter.Add(".jpg");
                picker.FileTypeFilter.Add(".jpeg");
                picker.FileTypeFilter.Add(".png");
                picker.FileTypeFilter.Add(".webp");
                picker.FileTypeFilter.Add(".bmp");

                IntPtr hwnd = WindowNative.GetWindowHandle(this);
                InitializeWithWindow.Initialize(picker, hwnd);

                var file = await picker.PickSingleFileAsync();
                if (file == null) return;

                TxtBgStatus.Text = "正在后台缩放并缓存照片...";
                bool ok = await BackgroundImageService.ImportPhotoAsync(file);
                if (ok)
                {
                    _config.HasCustomBackground = true;
                    _config.Save();
                    _logService.Success($"已导入自定义背景照片: {file.Name}");
                    await ScheduleBackgroundBitmapRenderAsync(debounceMs: 0);
                }
                else
                {
                    _logService.Warn("导入背景照片失败，请检查图片格式");
                    UpdateBackgroundStatusText();
                }
            }
            catch (Exception ex)
            {
                _logService.Warn($"打开照片选择器失败: {ex.Message}");
            }
        }

        private void BtnResetBgParams_Click(object sender, RoutedEventArgs e)
        {
            _config.ResetBackgroundParams();
            _config.Save();

            _isInitializing = true;
            ApplyConfigToUi();
            _isInitializing = false;

            ApplyBackgroundOverlayAndLayout();
            if (_config.HasCustomBackground)
            {
                _ = ScheduleBackgroundBitmapRenderAsync(debounceMs: 0);
            }
            _logService.Info("已重置自定义背景参数（保留当前照片）");
        }

        private void BtnClearBackground_Click(object sender, RoutedEventArgs e)
        {
            _bgRenderCts?.Cancel();
            BackgroundImageService.DeleteCustomBackground();
            _config.HasCustomBackground = false;
            _config.Save();

            ApplyBackgroundOverlayAndLayout();
            UpdateBackgroundStatusText();
            _logService.Info("已清除自定义照片，恢复原生 Mica Alt 背景");
        }

        private void SldBgOverlayOpacity_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            int pct = (int)Math.Round(e.NewValue);
            _config.BackgroundOverlayOpacity = pct / 100.0;
            LblBgOverlayOpacity.Text = $"{pct}%";
            _config.Save();
            ApplyBackgroundOverlayAndLayout();
        }

        private void SldBgBlurRadius_ValueChanged(object sender, RangeBaseValueChangedEventArgs e)
        {
            if (_isInitializing) return;
            int r = (int)Math.Round(e.NewValue);
            _config.BackgroundBlurRadius = r;
            LblBgBlurRadius.Text = r.ToString();
            _config.Save();
            if (_config.HasCustomBackground)
            {
                _ = ScheduleBackgroundBitmapRenderAsync(debounceMs: 120);
            }
        }

        private void RbBgOverlayTint_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_isInitializing) return;
            int idx = RbBgOverlayTint.SelectedIndex;
            if (idx < 0 || idx > 2) return;
            _config.BackgroundOverlayTint = (BackgroundOverlayTint)idx;
            _config.Save();
            ApplyBackgroundOverlayAndLayout();
        }

        private void CmbBgFillMode_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_isInitializing) return;
            int idx = CmbBgFillMode.SelectedIndex;
            if (idx < 0 || idx > 2) return;
            _config.BackgroundFillMode = (BackgroundFillMode)idx;
            _config.Save();
            ApplyBackgroundOverlayAndLayout();
        }

        private void CmbBgAlignMode_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_isInitializing) return;
            int idx = CmbBgAlignMode.SelectedIndex;
            if (idx < 0 || idx > 2) return;
            _config.BackgroundAlignMode = (BackgroundAlignMode)idx;
            _config.Save();
            ApplyBackgroundOverlayAndLayout();
        }

        // ==================== Keybinding & Actions ====================

        private void KeyBindButton_Click(object sender, RoutedEventArgs e)
        {
            if (sender is Button btn && btn.Tag is string tagStr && int.TryParse(tagStr, out int slot))
            {
                _rebindingSlot = slot;
                TxtBindPrompt.Text = $"正在为 [{SlotNames[slot]}] 录键：请直接按下目标键盘按键（支持 LShift / RShift / Space / Esc）...";
                RefreshKeyBindLabels();
            }
        }

        private void RootGrid_PreviewKeyDown(object sender, KeyRoutedEventArgs e)
        {
            if (_rebindingSlot < 0) return;

            ushort vk = ResolveExactVk(e.Key);
            if (vk == 0) return;

            _config.KeyVirtualCodes[_rebindingSlot] = vk;
            _config.Save();

            string slotName = SlotNames[_rebindingSlot];
            string keyName = VirtualKeyHelper.GetDisplayName(vk);
            _rebindingSlot = -1;

            TxtBindPrompt.Text = $"已更新 [{slotName}] → {keyName}（已保存至 config.json）";
            _logService.Info($"键位映射更新: {slotName} -> {keyName} (0x{vk:X2})");
            RefreshKeyBindLabels();
            e.Handled = true;
        }

        private static ushort ResolveExactVk(VirtualKey key)
        {
            if (key == VirtualKey.Shift)
            {
                if ((GetAsyncKeyState(0xA1) & 0x8000) != 0) return 0xA1;
                return 0xA0;
            }
            if (key == VirtualKey.Control)
            {
                if ((GetAsyncKeyState(0xA3) & 0x8000) != 0) return 0xA3;
                return 0xA2;
            }
            if (key == VirtualKey.Menu)
            {
                if ((GetAsyncKeyState(0xA5) & 0x8000) != 0) return 0xA5;
                return 0xA4;
            }
            return VirtualKeyHelper.FromWinUiKey(key);
        }

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private void BtnResetConfig_Click(object sender, RoutedEventArgs e)
        {
            var defaults = AppConfig.CreateDefault();
            _config.KeyVirtualCodes = defaults.KeyVirtualCodes;
            _config.Sensitivity = defaults.Sensitivity;
            _config.RetriggerGapMs = defaults.RetriggerGapMs;
            _config.Deadzone = defaults.Deadzone;
            _config.InvertX = defaults.InvertX;
            _config.FocusFilterEnabled = defaults.FocusFilterEnabled;
            _config.TargetProcessName = defaults.TargetProcessName;
            _config.Save();

            _rebindingSlot = -1;
            _isInitializing = true;
            ApplyConfigToUi();
            _isInitializing = false;
            TxtBindPrompt.Text = "已恢复全部默认键位与物理参数";
            _logService.Info("已恢复默认键位与物理参数");
        }

        private void BtnRefreshTools_Click(object sender, RoutedEventArgs e)
        {
            RefreshToolReadiness();
            _logService.Info("已刷新有线组件就绪状态");
        }

        private void BtnToggleConnect_Click(object sender, RoutedEventArgs e)
        {
            if (_tcpClient.IsRunning)
            {
                _tcpClient.Stop();
            }
            else
            {
                RefreshToolReadiness();
                _tcpClient.Start();
            }
        }

        private void BtnAdminRestart_Click(object sender, RoutedEventArgs e)
        {
            _tcpClient.Stop();
            _tunnelManager.StopTunnels();

            if (AdminHelper.RestartAsAdmin())
            {
                Close();
            }
            else
            {
                _logService.Warn("未获得管理员权限，提权重启已取消");
            }
        }

        private void BtnClearLogs_Click(object sender, RoutedEventArgs e)
        {
            _logService.Clear();
        }

        private void BtnCopyLogs_Click(object sender, RoutedEventArgs e)
        {
            var dp = new DataPackage();
            dp.SetText(_logService.GetSnapshotText());
            Clipboard.SetContent(dp);
        }

        private void MainWindow_Closed(object sender, WindowEventArgs args)
        {
            if (_subclassedHwnd != IntPtr.Zero && _minMaxSubclassProc != null)
            {
                try { RemoveWindowSubclass(_subclassedHwnd, _minMaxSubclassProc, MinMaxSubclassId); } catch { }
                _subclassedHwnd = IntPtr.Zero;
                _minMaxSubclassProc = null;
            }
            _bgRenderCts?.Cancel();
            _bgRenderCts?.Dispose();
            _uiTimer.Stop();
            _tcpClient.Dispose();
            _tunnelManager.Dispose();
            _inputEngine.Dispose();
        }
    }
}
