# Changelog

All notable changes to **InFalsusPad** are documented in this file.

## [v2.027] - 2026-12-29

### Added
- **Pure Native Three-Platform Architecture**:
  - **Windows (`desktop/`)**: Native C# .NET 8 + WinUI 3 (`Fluent 2` + `Mica Alt`) portable controller host with adaptive single/two-column layout, Win32 `SendInput` hardware scancode injection, fractional mouse remainder accumulator, non-blocking same-key retrigger pulse (`2~16 ms`), foreground window focus guard, live 6K/Sky-Track monitor, device logs, and automatic USB tunnel management (`adb` / `iproxy`).
  - **Android (`android/`)**: Native Kotlin + Jetpack Compose **Material 3 Expressive** controller with Monet dynamic color (`API 31+`) + `260 ms` smooth theme interpolation, cutout-safe floating connected toolbar (`ESC | R | 设置`), docked right Material 3 Side Sheet with Pixel-style expressive grouped cards, raw `pointerInput` 0 ms 6K touch engine, and pure 1D horizontal glowing Sky Track beam.
  - **iOS / iPadOS (`apple/`)**: Native Swift + SwiftUI + UIKit controller with iPadOS 26 **Liquid Glass** top bar & right full-height sliding glass drawer (graceful `.ultraThinMaterial` fallback on iOS/iPadOS 15–18), 5 independently color-coded native capsule sliders, single-source `UIWindow.overrideUserInterfaceStyle` theme sync, 0 ms `CALayer` 6K keys, 120 Hz `CADisplayLink` zero-seam 1D Sky Track beam, and `Network.framework` TCP Server.
- **Appearance & Custom Photo Wallpaper (All 3 Platforms)**:
  - Follow System / Light / Dark theme switching with zero Activity recreation and zero TCP drop.
  - 4-parameter custom photo background system: local resized image cache (`custom_bg.jpg`), overlay opacity (`0% ~ 100%`) & tint mode, blur radius (`0 ~ 25`), fill mode (`Fill` / `Fit` / `Stretch`), and crop alignment (`Top` / `Center` / `Bottom`).
- **8-Byte Binary Protocol (`docs/PROTOCOL.md`)**:
  - Fixed 8-byte Little-Endian frame (`0xAA` magic, `keyMask`, `retriggerMask`, `flags`, `float32 deltaX`) over `TCP_NODELAY` with isolated Ping/Pong heartbeat (`0x02`/`0x04`) preventing long-hold drops.
- **Portable Packaging & Compliance**:
  - Automated Windows portable locale & diagnostic trimming (retains `zh-CN` & `en-us`, strips `.pdb` / dump tools) and bundled `THIRD_PARTY_NOTICES.md`.
