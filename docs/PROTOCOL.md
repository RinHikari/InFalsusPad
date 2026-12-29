# InFalsusPad v2.027 二进制通信协议规范 (`PROTOCOL.md`)

本文档定义 **InFalsusPad v2.027** 纯原生三端（Android Kotlin / Apple Swift / Windows WinUI 3）共享的低延迟通信架构与定长二进制帧契约。该协议与 1.x 系列完全兼容，并固化了经实机验证的 **Ping/Pong 心跳隔离机制**，确保长条按住任意时长绝不掉键。

---

## 1. 传输层角色锁定（无 Root / 无越狱统一方案）

由于 iOS / iPadOS 的 `usbmuxd` / `iproxy` 仅支持 PC 主动连接移动端监听端口，三端强制锁定如下角色：

| 端侧 | TCP 角色 | 监听 / 目标地址 | Socket 调优 |
| --- | --- | --- | --- |
| **移动端**（Android `ServerSocket` / Apple `NWListener`） | **TCP Server** | `0.0.0.0:23333` | `TCP_NODELAY = true`，支持新连接平滑接管与断线即连 |
| **Windows 管理端**（.NET 8 `TcpClient`） | **TCP Client** | USB 隧道：`127.0.0.1:23333`<br>Wi-Fi 备用：`<局域网IP>:23333` | `NoDelay = true`、`KeepAlive = true`、`SemaphoreSlim` 串行写入、1s 自动守护重连 |

### 1.1 USB 隧道映射
- **Android USB**：`tools/adb.exe -s <serial> forward tcp:23333 tcp:23333`
- **iOS / iPadOS USB**：`tools/idevice_id.exe -l` 检测设备后拉起隐藏子进程 `tools/iproxy.exe 23333 23333`（依赖 Windows 11 微软商店版 Apple Devices 提供的 `usbmuxd` 服务）。Windows 端退出或切模式时必须干净终止自启的 `iproxy.exe`。

---

## 2. 8 字节定长二进制帧结构（Little-Endian）

每帧固定 **8 字节（64 bits）**，所有多字节数值均采用 **小端序（Little-Endian）**，严禁使用 JSON 传输实时触控操作：

| 字节偏移 | 字段名 | 类型 | 说明 |
| :---: | --- | --- | --- |
| `0` | `magic` | `uint8` | 固定帧头魔数 **`0xAA`**，用于流同步与错位自恢复 |
| `1` | `keyMask` | `uint8` | 当前按键按住状态位掩码（Bit 0~7） |
| `2` | `retriggerMask` | `uint8` | 同键瞬断重触脉冲位掩码（Bit 0~5） |
| `3` | `flags` | `uint8` | 控制与状态标志位 |
| `4..7` | `deltaX` | `float32` (LE) | 天空轨本事件横向相对位移（归一化后 `× 1000.0`） |

### 2.1 `keyMask` 位定义（Byte 1）

| Bit | 掩码 | 轨道 / 功能 | Windows 默认映射 |
| :---: | :---: | --- | --- |
| `0` | `0x01` | `L-SIDE`（左侧边轨） | `LShift` |
| `1` | `0x02` | `K1`（中左 1） | `A` |
| `2` | `0x04` | `K2`（中左 2） | `S` |
| `3` | `0x08` | `K3`（中右 3） | `D` |
| `4` | `0x10` | `K4`（中右 4） | `F` |
| `5` | `0x20` | `R-SIDE`（右侧边轨） | `Space` |
| `6` | `0x40` | `ESC`（暂停 / 返回） | `Esc` |
| `7` | `0x80` | `R`（快速重开） | `R` |

### 2.2 `retriggerMask` 位定义（Byte 2）
- 仅使用 **Bit 0~5**（对应 6 条地面轨），Bit 6~7 保留为 `0`。
- 移动端为每条地面轨维护活跃指针 ID 的引用计数集合 `Set`。当新手指落入（或跨键滑入）已被按住的轨道 `i` 时，保持 `keyMask` 第 `i` 位为 `1`，同时置位 `retriggerMask |= (1 << i)`。
- Windows 端收到 `retriggerMask` 第 `i` 位为 `1` 时，在非阻塞高精度异步任务中执行 `KeyUp(key_i) → RetriggerGapMs (2~16ms, 默认 5ms) → 若逻辑态仍按下则 KeyDown(key_i)`。

### 2.3 `flags` 位定义（Byte 3）

| Bit | 掩码 | 常量名 | 含义 |
| :---: | :---: | --- | --- |
| `0` | `0x01` | `FLAG_SLIDER_ACTIVE` | 当前至少有一根手指归属天空轨并处于按住状态 |
| `1` | `0x02` | `FLAG_HEARTBEAT_PING` | 心跳 / RTT 探测帧（**严禁送入键位/鼠标注入引擎**） |
| `2` | `0x04` | `FLAG_HEARTBEAT_PONG` | 心跳应答标志（与 `0x02` 组合为 `0x06`，彻底隔离双端心跳相位） |
| `3..7` | `0xF8` | 保留 | 必须置 `0` |

### 2.4 `deltaX` 归一化与小数余数累加（Byte 4~7）
- **移动端**：
  $$\text{deltaX} = \frac{\Delta x_{\text{logical}}}{\text{playableWidth}_{\text{logical}}} \times 1000.0$$
  每根天空轨手指独立记录上一帧 `lastX`，新增或抬起任意一根接力手指都不产生坐标跳变；滑出上半区边界后未抬起前持续计算并发送增量，绝不截断。
- **Windows 端**：
  - 若 `|deltaX| < Deadzone`，丢弃微抖动；若开启 `InvertX`，取反。
  - 小数余数累加：
    $$\text{real} = \text{deltaX} \times \text{sensitivity} + \text{remainder}, \quad \text{inject} = \text{trunc}(\text{real}), \quad \text{remainder} = \text{real} - \text{inject}$$
  - 非零时通过 Win32 `SendInput` 注入相对鼠标移动（`MOUSEEVENTF_MOVE`, `dx = inject`, `dy = 0`）。

---

## 3. TCP 粘包 / 拆包处理与长条防断连约束

1. 接收端维护线形/滑动缓冲区，按 `0xAA` 魔数对齐消费每 8 字节定长帧；若头部非 `0xAA` 则向前搜索下一个 `0xAA` 丢弃脏字节。
2. **心跳绝对隔离约束**：任何 `(flags & 0x02) != 0` 的帧仅用于保活与 RTT 计算，**严禁更新 `keyMask`、`sliderActive` 或 `deltaX`**，确保长条长按期间永不因心跳回包意外释放。
3. **写锁串行化**：Windows 端对同一 `NetworkStream` 的心跳探测与心跳应答必须经 `SemaphoreSlim(1, 1)` 串行写入，防止并发写引发流异常断连。
4. **断线与失焦保护**：TCP 断开、应用退后台或前台焦点过滤命中失焦时，立即释放所有已注入按下的键位并清零鼠标余数，防止卡键。
