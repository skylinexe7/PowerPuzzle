<p align="center">
  <img src="docs/logo.png" width="220" alt="PowerPuzzle">
</p>

<h1 align="center">PowerPuzzle 1.2.0</h1>

<p align="center">风扇控制新增可调温度曲线：40–90°C，左右风扇同步。</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.2.0-2ea44f?style=flat-square&amp;labelColor=333" alt="Version 1.2.0">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20Universal-6e7781?style=flat-square&amp;labelColor=333" alt="macOS 14+ · Universal">
  <img src="https://img.shields.io/badge/tests-262%20passed-0969da?style=flat-square&amp;labelColor=333" alt="262 tests passed">
</p>

<p align="center">
  <img src="docs/screenshots/flow.png" width="860" alt="PowerPuzzle 1.2.0 功率流">
</p>

## 1.2.0 新增

- 风扇控制新增**温度曲线**模式：x 轴 40–90°C，每 10°C 一个温度点和刻度；y 轴为风扇转速，使用左右风扇共同支持的同步范围。
- 曲线 y 轴补充 25% / 50% / 75% 的平均小刻度标签；拖动圆点调整 RPM，松开后立即应用。
- 曲线模式下左右风扇同步使用同一个目标 RPM；曲线不使用温度触发阈值，其他预设/自定义档位保持原逻辑。
- 自测增加到 **262 项**，覆盖曲线端点、插值、夹紧、兼容解码和曲线策略。

## 1.2.0 修复

- 自定义风扇 RPM 改为**本地输入 + 「确认」/ 回车**提交：输入过程中不再按上下限打断；确认时再按该风扇最小–最大 RPM 检查并夹紧，超界显示提示。
- 自定义保持时长的输入框改为本地文本 + **回车 / 「应用」** 提交；不再依赖焦点提交，也不会在输入过程中反复重启。
- 自定义分钟写入配置（`screenHoldCustomMinutes` / `lidHoldCustomMinutes`），重启后仍保留。
- 增加独立于界面刷新定时器的精确到期检查，避免自定义保持漏掉释放。
- 已验证 1 分钟自定义保持：开始后 60 秒自动记录「定时结束：保持屏幕」。
- 自测 **262 项全部通过**；构建为 **1.2.0 / Build 8**，Universal。

## 这次更新（1.1.0 起）

### 菜单栏：点击 / 悬停两种打开方式

设置里新增 **「鼠标悬停打开菜单栏面板」** 开关，默认关闭。

| 方式 | 行为 |
|---|---|
| 点击打开 | 保持原来的手动逻辑：点击打开，再次点击或点击外部关闭，不会因鼠标离开自动收起 |
| 悬停打开 | 鼠标停留在未打开的菜单栏图标上 **0.3 秒**自动打开；焦点离开面板 **1.2 秒**后自动收起 |
| 右键 | 保留原生菜单，不改变 |

悬停打开的面板如果被手动点击关闭，鼠标需要先离开菜单栏图标再重新进入，才会再次悬停打开；不会刚关掉就立刻弹回来。

### 临时保持：自定义 1–1440 分钟

「保持屏幕」和「合盖不睡眠」的时长菜单新增 **「自定义」**：

- 选择后直接出现分钟输入框，单位分钟；输入后按回车或点「应用」生效。
- 下限 **1 分钟**，上限 **1440 分钟（24 小时）**；超出范围自动夹紧。
- 自定义时长同样显示倒计时与进度条，到期、暂停、退出或低电量强制保护时自动释放。
- 两项保持各自记住自己的自定义分钟数，并随配置保存。

<p align="center">
  <img src="docs/screenshots/custom-duration.png" width="36%" alt="自定义保持时长">
</p>
<p align="center"><sub>自定义保持时长：输入 1–1440 分钟，按回车或点「应用」生效</sub></p>

### 功率流：实测 / 软件推算

功率流右上角新增「软件推算」开关：

- 关闭：只显示系统真实读数；读不到时显示「未提供」。
- 打开：缺失值使用软件估算并带 `≈`；有系统读数时仍优先显示实测。
- 内屏按当前亮度估算；外接设备按外接 USB 设备类别粗估。软件推算不是实测，外接显示器自身功耗仍无法读取。

### Universal：Intel + Apple Silicon

- 应用、`powerpuzzle-helper` 和 `PowerPuzzleWatchdog` 均构建为 **Universal 二进制**，包含 `x86_64` 与 `arm64` 两个切片。
- Intel 侧已完成构建与功能验证；Apple Silicon 侧完成了 arm64 交叉编译、合并和 `lipo` 校验，未做实体机功能验收。
- 风扇控制与芯片分项依赖 SMC 键，Apple Silicon 上是否可用取决于机型。

### 其他

- 自测扩展到 **262 项**，新增自定义时长边界/进度和菜单栏悬停设置解码等断言。
- README、技术说明与测试记录同步更新。
- 菜单栏仍然只显示单色线条 logo，不显示文字。

## 安装与升级

从 Releases 下载 `PowerPuzzle-1.2.0-universal.zip`，解压后把 `PowerPuzzle.app` 拖入「应用程序」。

- 目标：macOS 14+；Universal（Intel x86_64 + Apple Silicon arm64）。
- 本地 ad-hoc 签名，未做 Apple Developer ID 公证；首次打开可能需要右键「打开」或移除 quarantine。
- 助手协议仍为 **v3**。从 1.0.0 升级且已安装 v3 助手时，无需重新授权；从 v2 或更早版本升级时，请按应用提示重新安装一次助手。Apple Silicon 上从 1.0.0 升级时，如需使用原生 arm64 助手，可重新安装一次本地权限组件。
- 配置中的 `menuBarHoverOpen` 是新增可选字段；旧配置缺少时默认关闭，不影响现有规则。

## 验证

- **262 项自测全部通过**。
- 构建产物通过 `lipo -info` 校验，应用、helper、watchdog 均为 `x86_64 arm64`。
- Intel MacBook Pro 15,1 上完成启动、规则匹配、功率流、临时保持、风扇策略与界面路径验证。
- 尚未专门验收：每风扇自定义 RPM 的真实 SMC 写入、真实合盖/拔插电源/拔插显示器、真实低电量强制睡眠、看门狗恢复、系统重启后的登录自启、Apple Silicon 实体机运行。

## 下载校验

```text
PowerPuzzle-1.2.0-universal.zip
b7d9f567b58e360eb06ac1a03ca6fe57c6d1132c8a33eb3d97ea86af6ccbcbe4
```

## 已知限制

- 软件推算不是实测；外接显示器自身功耗无法读取。
- Apple Silicon 上 SMC 风扇/芯片分项的支持取决于机型，尚未实体机验收。
- 应用为 ad-hoc 签名，未做 Apple 公证。
- 首次安装/升级助手需要管理员密码。

---

<div align="center">

<img src="docs/builder-avatar.png" width="92" alt="Builder: Skyline">

### Builder: Skyline

<a href="https://x.com/fdhynyy93448"><img src="docs/XLogoBlue.svg" width="18" alt="X"> X @fdhynyy93448</a>
&nbsp;·&nbsp;
<a href="https://github.com/skylinexe7"><img src="docs/GitHubLogoBlue.svg" width="18" alt="GitHub"> GitHub @skylinexe7</a>

</div>

## License

本项目采用 **MIT OR Apache-2.0** 双协议开源，任选其一：[LICENSE-MIT](LICENSE-MIT) 或 [LICENSE-APACHE](LICENSE-APACHE)。
