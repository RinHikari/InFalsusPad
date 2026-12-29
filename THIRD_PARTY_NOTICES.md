# Third-Party Notices

InFalsusPad incorporates or interacts with the following third-party open-source software and runtime tools. Each component remains subject to its respective license terms.

---

## 1. Bundled / External USB Tunneling Tools (`tools/` in Windows Portable Package)

InFalsusPad launches these standalone command-line utilities as external child processes for USB port forwarding and does **not** statically link their source code into the InFalsusPad executable.

### Android SDK Platform-Tools (`adb.exe`, `AdbWinApi.dll`, `AdbWinUsbApi.dll`)
- **Project**: Android Open Source Project (AOSP) / Google Android SDK Platform-Tools
- **License**: Apache License 2.0 (see https://www.apache.org/licenses/LICENSE-2.0)
- **Official Source**: https://developer.android.com/tools/releases/platform-tools

### libimobiledevice / libusbmuxd Windows Binaries (`iproxy.exe`, `idevice_id.exe`, `ideviceinfo.exe`, `idevicepair.exe`, and companion DLLs)
- **Project**: libimobiledevice / libusbmuxd (`libimobiledevice-win32/imobiledevice-net` Windows x64 distribution)
- **License**:
  - `libimobiledevice`, `libusbmuxd`, `libplist`: GNU Lesser General Public License v2.1 (LGPL-2.1)
  - Companion CLI tools (`iproxy`, `idevice_id`, etc.): GNU General Public License v2.0 (GPL-2.0) / LGPL-2.1 as distributed upstream
  - Companion runtime libraries (`OpenSSL`, `libcurl`, `libxml2`, `libusb`, `zlib`, `libzip`, `libiconv`, `pthreads`, `pcre`, `bzip2`, `xz/lzma`, `readline`): subject to their respective upstream licenses
- **Official Sources**:
  - https://libimobiledevice.org/
  - https://github.com/libimobiledevice/libusbmuxd
  - https://github.com/libimobiledevice/libimobiledevice
  - https://github.com/libimobiledevice-win32/imobiledevice-net

---

## 2. Core Open-Source Frameworks & Build Dependencies

### Windows Host (`desktop/`)
- **.NET 8 Runtime & Libraries** — MIT License (https://github.com/dotnet/runtime)
- **Windows App SDK / WinUI 3 (`Microsoft.WindowsAppSDK`)** — MIT License / Microsoft Software License Terms (https://github.com/microsoft/WindowsAppSDK)
- **Microsoft.Windows.SDK.BuildTools** — Microsoft Software License Terms

### Android Controller (`android/`)
- **Kotlin Standard Library & kotlinx.coroutines** — Apache License 2.0 (https://github.com/JetBrains/kotlin, https://github.com/Kotlin/kotlinx.coroutines)
- **AndroidX Core / Activity Compose / Jetpack Compose / Material 3** — Apache License 2.0 (https://developer.android.com/jetpack/compose)

### Apple Controller (`apple/`)
- **Apple SDK Frameworks (`SwiftUI`, `UIKit`, `Network`, `PhotosUI`, `CoreHaptics`, `QuartzCore`)** — System frameworks provided by iOS / iPadOS
- **XcodeGen** (build-time project generator) — MIT License (https://github.com/yonaskolb/XcodeGen)
