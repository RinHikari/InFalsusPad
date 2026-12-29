# InFalsusPad

[![Release](https://img.shields.io/badge/release-v2.027-00B8D4?style=flat-square)](../../releases/tag/v2.027)
[![License: MIT](https://img.shields.io/badge/license-MIT-4CAF50?style=flat-square)](LICENSE)
[![Windows](https://img.shields.io/badge/Windows-WinUI%203%20(.NET%208)-0078D4?style=flat-square)](#windows-端安装与使用)
[![Android](https://img.shields.io/badge/Android-Jetpack%20Compose%20M3-3DDC84?style=flat-square)](#android-端安装与使用)
[![Apple](https://img.shields.io/badge/iOS%20%2F%20iPadOS-SwiftUI%20%2B%20Liquid%20Glass-111111?style=flat-square)](#ios--ipados-端安装与使用)

**InFalsusPad** 是一款为 PC 音游《In Falsus》（双手 6K 地面轨 + 鼠标 X 轴天空轨）打造的三端纯原生低延迟有线/无线虚拟手台系统。无需 Root 或越狱，即可将 iPad、iPhone 或 Android 手机通过 USB 数据线直连 Windows 主机，获得接近实体街机手台的多指触控响应。

---

## 核心特性

- **三端纯原生架构**：
  - **Windows 主机端（`desktop/`）**：C# .NET 8 + **WinUI 3**（Fluent 2 + Mica Alt），Win32 `SendInput` 硬件扫描码低延迟注入、天空轨小数余数累加器、非阻塞同键瞬断重触（2–16 ms）、前台窗口焦点过滤、6K/天空轨实时监视器与自动 USB 隧道守护。
  - **Android 手台端（`android/`）**：Kotlin + Jetpack Compose **Material 3 Expressive**（Monet 动态取色 + 停靠式 Side Sheet + Pixel 分组卡片 + 悬浮连接工具栏），原生 `pointerInput` 0 ms 多指引擎、120 Hz 纯 X 轴发光天空轨、线性马达震动反馈与挖孔屏安全区适配。
  - **iOS / iPadOS 手台端（`apple/`）**：Swift + SwiftUI + UIKit，原生适配 **iPadOS 26 Liquid Glass**（低版本自动优雅降级为 `.ultraThinMaterial`），0 ms `CALayer` 6K 按键、`CADisplayLink` 120 Hz 无接缝 1D 天空轨光束、原生全屏与边缘防误触锁定。
- **统一 8 字节定长二进制协议**：移动端固定为 TCP Server（`0.0.0.0:23333`，`TCP_NODELAY = true`），Windows 端为 TCP Client，内置 Ping/Pong 心跳隔离，长条任意按住不断连、不吃音。
- **外观主题与自定义照片背景**：三端统一支持「跟随系统 / 浅色 / 深色」无断连平滑切换，以及四参数自定义照片壁纸（遮罩浓度/色调、模糊强度、填充模式、裁切对齐焦点）。

---

## 仓库目录结构

```text
InFalsusPad/
├── desktop/                 # Windows WinUI 3 管理与输入注入端 (.NET 8, win-x64)
├── android/                 # Android 纯原生触控手台 (Kotlin + Jetpack Compose M3)
├── apple/                   # iOS / iPadOS 纯原生触控手台 (Swift + SwiftUI + UIKit + XcodeGen)
├── docs/
│   └── PROTOCOL.md          # 8 字节 Little-Endian 二进制通信协议规范
├── scripts/
│   ├── fetch-tools.ps1      # Windows 有线工具链 (adb / iproxy) 自动拉取脚本
│   └── fetch-tools.bat
├── assets/                  # 应用图标源图
├── .github/                 # CI 工作流与 Issue 模板
├── LICENSE                  # MIT 开源协议
├── THIRD_PARTY_NOTICES.md   # 第三方工具与开源依赖声明
└── CHANGELOG.md             # 版本更新记录
```

---

## 最低系统要求

| 平台 | 最低兼容版本 | 架构 / 备注 |
| --- | --- | --- |
| **Windows** | Windows 10 1809+ / Windows 11 | `x64`（绿色自包含，免装 .NET / Windows App Runtime） |
| **Android** | Android 7.0 (API 24)+ | Android 12+ 启用 Monet 动态取色与硬件模糊 |
| **iOS / iPadOS** | iOS 15.0+ / iPadOS 15.0+ | iOS/iPadOS 26+ 启用原生 Liquid Glass，iOS/iPadOS 15–18 自动降级材质 |

---

## 安装与使用指南

前往 [Releases](../../releases/latest) 下载 `v2.027` 对应成品（可使用 `SHA256SUMS.txt` 校验文件完整性）：

### Windows 端安装与使用
1. 下载并解压 `InFalsusPad-v2.027-win-x64.zip` 至任意无中文/只读限制的目录，直接双击运行 `InFalsusPad.exe`。
2. **SmartScreen 提示**：本软件未购买商业 EV 代码签名证书，首次运行若弹出 Windows SmartScreen 蓝屏拦截，点击「更多信息」→「仍要运行」即可。
3. **管理员权限**：若目标游戏以管理员权限运行，请点击软件右上角 **`以管理员身份重启`**，否则 Windows UIPI 隔离机制会阻止 `SendInput` 向游戏窗口注入按键。
4. **端口与防火墙**：本程序通过本地回环端口 `127.0.0.1:23333`（USB 隧道）或局域网 `:23333`（Wi-Fi 备用）与移动端通信，若使用 Wi-Fi 直连请放行 TCP `23333` 端口。
5. **USB 工具链**：便携包已内置 `tools/`（含 `adb.exe` 与 `iproxy.exe`）；如需自行更新，可运行 `scripts/fetch-tools.bat`。

### Android 端安装与使用
1. 下载并直接安装 `InFalsusPad-v2.027-android.apk`。
2. **USB 有线直连（推荐）**：在手机「开发者选项」中开启 **USB 调试**，用数据线连接电脑并授权调试；在 Windows 端选择 **Android USB** 即可自动建立 `adb forward tcp:23333 tcp:23333` 隧道。
3. **防误触建议**：手台支持挖孔屏安全区避让与自定义防误触死区，建议在手机游戏助手中关闭三指截屏与侧滑手势误触。

### iOS / iPadOS 端安装与使用
1. `InFalsusPad-v2.027-ios-unsigned.ipa` 为**未签名安装包**（已清空残留 `_CodeSignature`），请使用 **SideStore、AltStore、Sideloadly** 或 **TrollStore** 自签安装至 iPhone / iPad。
2. **Windows 端 Apple 驱动**：在 Windows 10/11 上使用 iOS/iPadOS USB 有线直连前，请从 Microsoft Store 安装官方 **Apple Devices**（或传统版 iTunes）并至少启动一次，以确保系统 `usbmuxd` 服务就绪；连接数据线后在设备上点击「信任此电脑」。
3. **iPadOS 防误触建议**：系统已内置全屏锁定与边缘手势延迟；游玩时建议同时关闭系统设置中的「多任务与手势 → 轻扫角部 / 四指五指手势」，或在需要时开启「引导式访问」。

---

## 8 字节通信协议简述

每次触控变化与位移发送固定 **8 字节 Little-Endian** 二进制帧（完整契约见 [docs/PROTOCOL.md](docs/PROTOCOL.md)）：

| Offset | 0 | 1 | 2 | 3 | 4..7 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| **Field** | `0xAA` 魔数 | `keyMask` (6K + ESC/R) | `retriggerMask` (同键瞬断重触) | `flags` (滑条/Ping/Pong) | `deltaX` (`float32` LE) |

---

## 常见问题排查

- **连上但游戏内无按键反应**：请点击 Windows 端右上角「以管理员身份重启」，并确认在「高级功能」中未误配置前台窗口过滤关键字。
- **iOS / iPadOS USB 无法识别设备**：检查 `tools/idevice_id.exe` 与 `tools/iproxy.exe` 是否完整，确认已安装 Microsoft Store 版 **Apple Devices** 且已在设备端解锁并信任电脑。
- **Android USB 连接失败**：检查数据线是否支持数据传输（非纯充电线），重新插拔并确认手机弹出「允许 USB 调试」授权框。
- **Wi-Fi 模式延迟波动**：竞技打歌强烈优先使用 USB 有线直连；若使用 Wi-Fi 备用模式，请确保两端处于同一 5 GHz 局域网并关闭 AP 隔离。

---

## 关于开发方式与免责声明 / Development Note & Disclaimer

本项目的架构规划、多端交互设计与真机测试由作者主导完成，代码实现过程中广泛使用了 AI 辅助编程工具。软件按“原样（AS IS）”开源提供，仅用于本地触控输入转发，不读取或修改任何游戏进程与内存；三端成品均未购买商业代码签名证书，使用前请自行评估兼容性、安全提示与设备损耗风险。

The architecture, cross-platform interaction design, and real-device testing of this project were directed by the author, with extensive use of AI-assisted programming tools during code implementation. This software is provided open-source "AS IS" strictly for local touch-to-input forwarding without reading or modifying any game process or memory. None of the three platform builds carry commercial code-signing certificates; please evaluate compatibility, OS security prompts, and device wear risks before use.
