<p align="center">
  <img src="docs/logo.png" width="240" alt="PowerPuzzle">
</p>

<h1 align="center">PowerPuzzle</h1>

<p align="center">本地运行的 macOS 电源与风扇控制台</p>

<p align="center">
  <a href="https://github.com/skylinexe7/PowerPuzzle/releases">
    <img src="https://img.shields.io/github/v/release/skylinexe7/PowerPuzzle?style=flat-square&amp;labelColor=333&amp;color=2ea44f" alt="Release">
  </a>
  <a href="https://github.com/skylinexe7/PowerPuzzle/stargazers">
    <img src="https://img.shields.io/github/stars/skylinexe7/PowerPuzzle?style=flat-square&amp;labelColor=333&amp;color=e3b341" alt="Stars">
  </a>
  <a href="https://github.com/skylinexe7/PowerPuzzle/releases">
    <img src="https://img.shields.io/github/downloads/skylinexe7/PowerPuzzle/total?style=flat-square&amp;labelColor=333&amp;color=0969da" alt="Downloads">
  </a>
  <a href="LICENSE-MIT">
    <img src="https://img.shields.io/badge/license-MIT%20OR%20Apache--2.0-6e7781?style=flat-square&amp;labelColor=333" alt="License">
  </a>
  <a href="#-说明与限制">
    <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20Intel%20x86__64-6e7781?style=flat-square&amp;labelColor=333" alt="Platform">
  </a>
</p>

<p align="center">
  <img src="docs/screenshots/strategy.png" width="860" alt="PowerPuzzle 主界面">
</p>

## ✨ 特性

- 拼出 **8 种**供电/盖子/外接屏组合，在合盖前预判睡眠动作。
- 用 **5 档**时长临时保持屏幕或合盖不睡眠，到期自动恢复规则。
- 查看适配器、电池、整机与芯片分项的实时功率流。
- 配置 **5 档温度触发 + 5 档百分比 + 每风扇独立自定义 RPM**。
- 在低电量时发送预警，并在强制阈值下恢复睡眠策略。
- 把菜单栏收成一个线条 logo：左键弹层、右键原生菜单。

## 📸 界面

<p align="center">
  <img src="docs/screenshots/flow.png" width="88%" alt="实时功率流">
</p>
<p align="center"><sub>实时功率流：适配器、电池、整机负载与芯片分项</sub></p>

<p align="center">
  <img src="docs/screenshots/custom-rpm.png" width="92%" alt="每风扇独立自定义 RPM">
</p>
<p align="center"><sub>自定义 RPM：每台风扇一个输入框，显示各自的最小–最大范围，超出范围自动夹紧</sub></p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="32%" alt="菜单栏弹层">
</p>
<p align="center"><sub>菜单栏弹层：紧凑功率流、临时保持、暂停 / 主界面 / 退出</sub></p>

## 🚀 快速开始

### 安装

从 [Releases](https://github.com/skylinexe7/PowerPuzzle/releases) 下载 `PowerPuzzle-1.0.0-x86_64.zip`，解压后把 `PowerPuzzle.app` 拖入「应用程序」文件夹。

> 当前交付构建为 **Intel x86_64**；使用本地 ad-hoc 签名，没有 Apple Developer ID 公证。  
> 如果系统提示无法验证开发者，请在 Finder 中右键应用选择「打开」，或执行：

```bash
xattr -dr com.apple.quarantine "/Applications/PowerPuzzle.app"
```

首次打开后，点击「安装本地权限组件」并输入一次管理员密码。之后切换策略不再询问密码。

本版本助手协议为 **v3**，用于把每台风扇的自定义 RPM 分别写入 SMC。若之前安装过 v2 助手，请按应用提示重新授权一次；未重新安装时，风扇控制会提示「需要更新权限组件」。

### 从源码构建

需要 macOS 14+、Swift 5.10 命令行工具；**不需要 Xcode**。

```bash
git clone https://github.com/skylinexe7/PowerPuzzle.git
cd PowerPuzzle
./Scripts/build-app.sh
```

输出：

- `dist/PowerPuzzle.app`
- `dist/PowerPuzzle-1.0.0-x86_64.zip`

## 📖 使用

1. 在「策略」页拼出组合，选择睡眠/关屏/网络唤醒策略并保存。
2. 需要临时保持时，在右侧「临时保持」卡片中选择时长并打开。
3. 在「功率流」页查看实时功耗；在「风扇」页配置温度触发和转速。
4. 需要每台风扇独立控制时，把转速切到「自定义」，分别填写 RPM。
5. 右键菜单栏图标可暂停规则、打开主界面或退出；退出时恢复系统基准电源策略。

### 拼图式电源规则

- 把「外置显示器 / 供电 / 盖子」三列积木拖进规则槽，拼出 `2 × 2 × 2 = 8` 种组合。
- 每条规则可配置：睡眠（永不 / 闲置 N 分钟 / 合盖立即睡眠）、关屏（永不 / 闲置 N 分钟）、网络唤醒。
- 拼出已有组合会**自动载入规则**；重复保存直接更新，不再弹出冲突提示。
- 顶部一条**合盖预演**，在合盖前显示「现在合盖将：立即睡眠 / 永不睡眠 / 系统默认」。
- 8 格覆盖总览：哪些组合已被规则覆盖、当前命中哪一格、哪些仍走系统默认，一眼看清。

### 临时保持

- 两项独立保持：**保持屏幕**、**合盖不睡眠**。
- 可选 30 分钟 / 1 小时 / 2 小时 / 4 小时 / 不限时。
- 保持中显示倒计时与进度条；到期、暂停、退出、权限组件丢失或低电量强制保护时自动释放。
- 不影响规则优先级；结束后自动回到当前规则。

### 实时功率流

- 展示适配器输入、电池充放电、整机负载、芯片分项和未计量功率。
- 数据来自本机 `IOPowerSources`、`AppleSmartBattery` 和 `AppleSMC` 只读接口。
- 主界面「功率流」页与菜单栏弹层共享同一份实时样本。
- 来源会明确标注「本机实测」或「读取中」。

### 风扇控制 · 每风扇独立

- 温度触发 5 档：**常开 / 40°C / 50°C / 60°C / 80°C+**。
- 风扇转速 6 档：**默认 / 25% / 50% / 75% / 100% / 自定义**。
- 预设百分比会让所有风扇同步到同一档；**自定义档位每台风扇独立输入 RPM**。
- 每台风扇显示自己的最小–最大范围，输入超出范围会自动夹紧；助手写入时再夹紧一次。
- 2°C 回差；回落后交还系统自动控制；暂停、退出或心跳中断时恢复自动。
- 默认关闭；未启用时不会改动系统或其他风扇工具的设置。

### 低电量保护与暂停

- 电池供电、低于预警阈值且规则可能阻止睡眠时：系统通知 + 应用内提醒。
- 低于强制阈值时：强制恢复睡眠策略并请求系统睡眠，接电或回升后解除。
- 一键暂停所有规则并恢复系统基准；暂停状态持久化。

### 菜单栏与日志

- 菜单栏只显示**单色线条版 logo**：拼图轮廓 + 内嵌闪电，不显示文字。
- 左键打开弹层；右键保留原生菜单作为兼容 fallback。
- 暂停、警告、合盖主机、临时保持等状态在悬停提示、弹层和主界面显示，不再替换菜单栏图标。
- 日志按天写入，保留最近 7 天；界面可搜索、筛选类别。

<p align="center">
  <img src="docs/screenshots/menubar-icon.png" alt="菜单栏只显示线条 logo" width="150">
</p>
<p align="center"><sub>实际菜单栏只显示线条 logo；上方首图是带字标的 README 品牌图。</sub></p>

## 🛡️ 权限与隐私

- **不联网**：没有账号、遥测、统计 SDK、自动更新或远程请求。
- **固定权限边界**：本地助手以 root 身份运行在 `/Library/PrivilegedHelperTools/com.powerpuzzle.helper`，sudoers 只允许执行这个固定程序。
- **固定操作**：助手只接受电源设置、清除禁睡、立即睡眠、系统自动风扇、百分比风扇和每风扇自定义 RPM 目标；没有任意 shell、任意文件读取或任意程序执行入口。
- **上下限**：自定义 RPM 在应用输入时按该风扇的 min–max 夹紧，助手写入前再校验/夹紧一次。
- **可卸载**：运行 `sudo bash Resources/uninstall-privilege.sh` 可移除助手与 sudoers 白名单；卸载后规则仍可在无权限路径下运行，但不会写入系统设置。

完整边界与实现细节见 [TECHNICAL.md](TECHNICAL.md)。

## 🏗️ 架构

| 模块 | 职责 |
|---|---|
| `PowerPuzzleCore` | 规则模型、策略引擎、设置持久化、电源/风扇遥测、SMC 控制、助手协议 |
| `PowerPuzzle` | SwiftUI / AppKit 主界面、菜单栏弹层、状态图标、监听、权限/后台项 |
| `PowerPuzzleHelper` | 本地 root 助手：固定 pmset 操作与逐风扇 SMC 写入 |
| `PowerPuzzleWatchdog` | 心跳看门狗：主应用异常退出时恢复禁睡与已接管风扇 |
| `PowerPuzzleSelfTest` | 可执行自测程序（无 XCTest 依赖） |
| `Resources` / `Scripts` | 图标、Builder 资源、权限脚本、构建与图标生成 |
| `docs` | README 截图与品牌资源 |

技术栈：**Swift 5.10**、**SwiftUI**、**AppKit**、**IOKit**、**SwiftPM**；无第三方运行时依赖。

## 🧪 测试

```bash
swift build --product PowerPuzzleSelfTest
.build/debug/PowerPuzzleSelfTest
```

当前自测：**231 项全部通过**。覆盖规则/策略、组合匹配、临时保持、低电量、权限协议、风扇策略、每风扇自定义 RPM 目标、JSON 严格校验与实际遥测。

- 测试记录：[TEST_RECORD.md](TEST_RECORD.md)
- 技术细节：[TECHNICAL.md](TECHNICAL.md)

本机已验证风扇/温度读取与策略回差；每风扇自定义 RPM 的**真实 SMC 写入**需要先安装 v3 助手，作为现场验收项记录在测试文档中。

## ⚠️ 说明与限制

- 当前构建目标为 Intel `x86_64`；Apple Silicon 构建/运行未验证。
- 应用为本地 ad-hoc 签名，未做 Apple 公证；首次打开可能需要右键「打开」或移除 quarantine。
- 风扇控制依赖 Intel SMC 键；不是所有 Mac 都暴露可写风扇。
- 首次安装/升级助手需要管理员密码；升级协议后需要重新授权一次。
- 菜单栏只显示线条 logo；暂停/警告/合盖主机/临时保持状态在悬停提示和弹层中。

---

<div align="center">

<img src="docs/builder-avatar.png" width="92" alt="Builder: Skyline">

### Builder: Skyline

<a href="https://x.com/fdhynyy93448"><img src="docs/XLogoBlue.svg" width="18" alt="X"> X @fdhynyy93448</a>
&nbsp;·&nbsp;
<a href="https://github.com/skylinexe7"><img src="docs/GitHubLogoBlue.svg" width="18" alt="GitHub"> GitHub @skylinexe7</a>

</div>

## 📄 License

本项目采用 **MIT OR Apache-2.0** 双协议，任选其一：[LICENSE-MIT](LICENSE-MIT) 或 [LICENSE-APACHE](LICENSE-APACHE)。
