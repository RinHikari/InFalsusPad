using System;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace InFalsusPad.Models
{
    public enum ConnectionMode
    {
        AndroidUsb = 0,
        IosUsb = 1,
        Wifi = 2
    }

    public enum AppThemePreference
    {
        System = 0,
        Light = 1,
        Dark = 2
    }

    public enum BackgroundOverlayTint
    {
        FollowTheme = 0,
        Dark = 1,
        Light = 2
    }

    public enum BackgroundFillMode
    {
        Fill = 0,
        Fit = 1,
        Stretch = 2
    }

    public enum BackgroundAlignMode
    {
        Top = 0,
        Center = 1,
        Bottom = 2
    }

    public sealed class AppConfig
    {
        public ConnectionMode Mode { get; set; } = ConnectionMode.IosUsb;
        public string WifiIp { get; set; } = "192.168.1.100";
        public int Port { get; set; } = 23333;

        // 8 slots: 0=L-SIDE, 1=K1, 2=K2, 3=K3, 4=K4, 5=R-SIDE, 6=ESC, 7=R
        public ushort[] KeyVirtualCodes { get; set; } = new ushort[]
        {
            0xA0, // LShift
            0x41, // A
            0x53, // S
            0x44, // D
            0x46, // F
            0x20, // Space
            0x1B, // Esc
            0x52  // R
        };

        public double Sensitivity { get; set; } = 1.20;
        public int RetriggerGapMs { get; set; } = 5;
        public double Deadzone { get; set; } = 0.15;
        public bool InvertX { get; set; } = false;

        public bool FocusFilterEnabled { get; set; } = false;
        public string TargetProcessName { get; set; } = "InFalsus.exe";

        // Official Theme API preference (Default: Follow System)
        public AppThemePreference ThemePreference { get; set; } = AppThemePreference.System;

        // 4-Parameter Custom Photo Background settings
        public bool HasCustomBackground { get; set; } = false;
        public double BackgroundOverlayOpacity { get; set; } = 0.45; // 0.0 ~ 1.0 (45%)
        public BackgroundOverlayTint BackgroundOverlayTint { get; set; } = BackgroundOverlayTint.FollowTheme;
        public int BackgroundBlurRadius { get; set; } = 6; // 0 ~ 25
        public BackgroundFillMode BackgroundFillMode { get; set; } = BackgroundFillMode.Fill;
        public BackgroundAlignMode BackgroundAlignMode { get; set; } = BackgroundAlignMode.Center;

        private static readonly JsonSerializerOptions JsonOptions = new JsonSerializerOptions
        {
            WriteIndented = true,
            Converters = { new JsonStringEnumConverter() }
        };

        public static string ConfigPath => Path.Combine(AppContext.BaseDirectory, "config.json");
        public static string CustomBackgroundPath => Path.Combine(AppContext.BaseDirectory, "custom_bg.jpg");

        public static AppConfig CreateDefault() => new AppConfig();

        public void ResetBackgroundParams()
        {
            BackgroundOverlayOpacity = 0.45;
            BackgroundOverlayTint = BackgroundOverlayTint.FollowTheme;
            BackgroundBlurRadius = 6;
            BackgroundFillMode = BackgroundFillMode.Fill;
            BackgroundAlignMode = BackgroundAlignMode.Center;
        }

        public static AppConfig Load()
        {
            try
            {
                if (File.Exists(ConfigPath))
                {
                    string json = File.ReadAllText(ConfigPath);
                    var cfg = JsonSerializer.Deserialize<AppConfig>(json, JsonOptions);
                    if (cfg != null)
                    {
                        cfg.Sanitize();
                        return cfg;
                    }
                }
            }
            catch
            {
                // Fallback to defaults if config is corrupted
            }

            var defaults = CreateDefault();
            defaults.Save();
            return defaults;
        }

        public void Sanitize()
        {
            if (KeyVirtualCodes == null || KeyVirtualCodes.Length != 8)
            {
                KeyVirtualCodes = CreateDefault().KeyVirtualCodes;
            }
            if (Port <= 0 || Port > 65535) Port = 23333;
            Sensitivity = Math.Clamp(Sensitivity, 0.10, 5.00);
            RetriggerGapMs = Math.Clamp(RetriggerGapMs, 2, 16);
            Deadzone = Math.Clamp(Deadzone, 0.0, 5.0);
            BackgroundOverlayOpacity = Math.Clamp(BackgroundOverlayOpacity, 0.0, 1.0);
            BackgroundBlurRadius = Math.Clamp(BackgroundBlurRadius, 0, 25);
            if (string.IsNullOrWhiteSpace(WifiIp)) WifiIp = "192.168.1.100";
            if (string.IsNullOrWhiteSpace(TargetProcessName)) TargetProcessName = "InFalsus.exe";
            if (HasCustomBackground && !File.Exists(CustomBackgroundPath))
            {
                HasCustomBackground = false;
            }
        }

        public void Save()
        {
            try
            {
                Sanitize();
                string json = JsonSerializer.Serialize(this, JsonOptions);
                File.WriteAllText(ConfigPath, json);
            }
            catch
            {
                // Ignore IO errors
            }
        }
    }
}
