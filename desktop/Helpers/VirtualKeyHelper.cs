using Windows.System;

namespace InFalsusPad.Helpers
{
    public static class VirtualKeyHelper
    {
        public static ushort FromWinUiKey(VirtualKey key)
        {
            return key switch
            {
                VirtualKey.LeftShift => 0xA0,
                VirtualKey.RightShift => 0xA1,
                VirtualKey.Shift => 0xA0, // Default to LShift if OS reports generic Shift
                VirtualKey.LeftControl => 0xA2,
                VirtualKey.RightControl => 0xA3,
                VirtualKey.Control => 0xA2,
                VirtualKey.LeftMenu => 0xA4,
                VirtualKey.RightMenu => 0xA5,
                VirtualKey.Menu => 0xA4,
                VirtualKey.LeftWindows => 0x5B,
                VirtualKey.RightWindows => 0x5C,
                _ => (ushort)key
            };
        }

        public static string GetDisplayName(ushort vk)
        {
            return vk switch
            {
                0xA0 => "LShift",
                0xA1 => "RShift",
                0x10 => "Shift",
                0xA2 => "LCtrl",
                0xA3 => "RCtrl",
                0x11 => "Ctrl",
                0xA4 => "LAlt",
                0xA5 => "RAlt",
                0x12 => "Alt",
                0x20 => "Space",
                0x1B => "Esc",
                0x0D => "Enter",
                0x09 => "Tab",
                0x08 => "Back",
                0x14 => "Caps",
                0x25 => "Left",
                0x26 => "Up",
                0x27 => "Right",
                0x28 => "Down",
                0x2D => "Ins",
                0x2E => "Del",
                0x24 => "Home",
                0x23 => "End",
                0x21 => "PgUp",
                0x22 => "PgDn",
                0xBA => ";",
                0xBB => "=",
                0xBC => ",",
                0xBD => "-",
                0xBE => ".",
                0xBF => "/",
                0xC0 => "`",
                0xDB => "[",
                0xDC => "\\",
                0xDD => "]",
                0xDE => "'",
                >= 0x30 and <= 0x39 => ((char)vk).ToString(),
                >= 0x41 and <= 0x5A => ((char)vk).ToString(),
                >= 0x70 and <= 0x87 => $"F{vk - 0x6F}",
                >= 0x60 and <= 0x69 => $"Num{vk - 0x60}",
                _ => $"VK_{vk:X2}"
            };
        }
    }
}
