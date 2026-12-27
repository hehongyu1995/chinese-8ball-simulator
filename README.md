<p align="center">
  <img src="godot/assets/icon_android.png" width="76" height="76" alt="中式八球模拟器图标" />
</p>

<h1 align="center">中式八球模拟器 · Chinese 8-Ball Simulator</h1>

<p align="center">
  高拟真 <strong>中式八球（Chinese 8-Ball）</strong> 3D 物理模拟器 · 15 关单球教学学院 · <strong>PVE AI 对战</strong> · <strong>LAN PVP 局域网联机对战</strong> · 3D 陪练助教 · 线性马达触感与四阶自适应配乐 · 实验性 Quest 2 VR
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Godot-4.7.2--stable-478cbf?logo=godot-engine&logoColor=white" alt="Godot 4.7.2-stable" />
  <img src="https://img.shields.io/badge/Physics-C%2B%2B20_Event--Driven-00599c?logo=c%2B%2B&logoColor=white" alt="C++20 Physics" />
  <img src="https://img.shields.io/badge/Platform-macOS_%7C_Android_arm64_%7C_Quest_2_VR_(exp)-2ea44f" alt="Platform macOS / Android arm64 / Quest 2 VR" />
  <img src="https://img.shields.io/badge/Version-v1.2.1_%7C_1.0.0--vr-f59e0b" alt="Version v1.2.1 | 1.0.0-vr" />
</p>

<p align="center">
  <img src="docs/screenshots/05_orbit_emerald_cloth.jpg" width="100%" alt="中式八球模拟器 · PVE AI 对战翠绿台呢环绕视角" />
</p>

---

## 实机截图预览

> 以下截图均在 **macOS（Apple M4 · Metal 4.0）** 实机渲染采集（手机端界面使用 `--rendering-method mobile -- --mobile-preview` 预览）。

| 场景 | 预览 | 场景 | 预览 |
| :---: | :---: | :---: | :---: |
| **主菜单（四大模式）** | ![主菜单](docs/screenshots/01_main_menu.jpg) | **湖蓝台呢 · 自由开球** | ![自由练球瞄准](docs/screenshots/02_aiming_blue_cloth.jpg) |
| **局域网联机大厅（建房规则与扫描）** | ![局域网联机大厅](docs/screenshots/08_lan_pvp_lobby.jpg) | **LAN PVP 硬核对局（无辅助·禁俯视）** | ![LAN PVP 实战](docs/screenshots/09_lan_pvp_match.jpg) |
| **手感火热 · 连杆飘带与火焰母球** | ![火球连杆](docs/screenshots/03_fireball_streak.jpg) | **PVE AI 对战（大师难度）** | ![PVE AI 对战](docs/screenshots/04_pve_match_green.jpg) |
| **15 关教学学院 · 俯视沙盘与黑话** | ![教学学院沙盘](docs/screenshots/06_academy_sandtable.jpg) | **Android 手机端 · 横屏触控 UI** | ![手机端触控界面](docs/screenshots/07_mobile_touch_ui.jpg) |

---

## 核心特色一览

- **拟真 C++20 中式八球物理引擎**：零依赖事件驱动连续碰撞求解器（`core/`），通过轻量原生 GDExtension C ABI（`gdext/`）桥接 Godot，完整建模库边反弹、圆弧袋角切入、扎杆抬杆（Massé / Jump）、旋转与 CIT 齿轮效应（Throw / Swirl），详见 [docs/PHYSICS_SPEC.md](docs/PHYSICS_SPEC.md)。
- **15 关单球教学学院 + 自由练球 + PVE AI 对战**：内置 15 关单球课题、沙盘俯瞰叠加层（`SandTableOverlay`）与 21 条黑话/物理科普词典（`BilliardGlossary`）；内置完整 CBSA 中式八球 **PVE AI 对战模式**（`MatchMode`）与三档难度 **AI 对手**（`AiPlayer`：Easy / Medium / Hard，调用 C++ `SimBridge` 预演寻优）。
- **LAN PVP 局域网联机对战（跨平台零分叉）**：支持 **Android ↔ Android** 及 **Android ↔ macOS** 同 Wi-Fi / 手机热点直连对局（`LanProtocol` + `LanDiscovery` + `LanSession` + `LanLobbyModal`）。房主一键建房自动 UDP 广播（含 Android 原生 `WifiManager.MulticastLock` 守护）并展示本机 IP 支持直连兜底；建房可预设并进局锁定 **辅助瞄准档位**（简洁实战 / 教学详解 / 基础瞄准 / 关闭）与 **俯视视角开关**（允许 / 禁用拟真，自由球自动改切 3D 环绕视角）；对手瞄准/调塞/拉杆/摆球 **15Hz 实时观战同步**，出杆经房主 2ms 权威解算防漂移，轮到本机时联动 **「轮到你了」专属语音 + 醒目横幅 + Android 线性马达双脉冲击掌提醒**，支持局终协商「再来一局」自动换先手。
- **现代 PBR 渲染与移动端 60 FPS 管线**：烘焙 30 张 `1024×512` PBR 贴图，打包 16 球实时接触 AO，支持湖蓝 / 翠绿双色台呢实时切换与画质设置菜单；针对 Vulkan Mobile 渲染器深度优化（全 `CPUParticles3D`、阴影裁剪、ETC2/BPTC 贴图压缩、`TableReflectionProbe` 防溢出），适配 **小米 15 Pro（3200×1440）极致画质稳定 60 FPS**。
- **3D 陪练助教 + 89 条 Seed Audio 语音**：42K 三角面 / 23 骨骼 3D 助教（**12 段动画**含 Blender 烘焙 IK 对手回合与视线自动避让）；**89 条中文 OGG 语音**（40 条原版陪练 + 14 条情境进球反应 + 13 条赛事播报员 + 12 条 PVE 对战 + **10 条 LAN PVP 联机回合/自由球/胜负提示**），严格走双段式 FIFO 队列——**先赛事播报、后陪练接话**，播音期间自动闪避配乐 `-7.5 dB`。
- **地平线式连杆飘带 + NBA Jam「手感火热」**：基于 `ShotCalloutClassifier` 实时判定 9 种进球方式与摔袋，配合连杆积分飘带、母球「手感火热」火球 / 蓝焰无双自定义 Shader 与火焰舌粒子，拉满击球正反馈。
- **全套 7 首 Google `Lyria 4` D 小调原创配乐**：4 首慢拍酒廊（`82–98 BPM` 轮播）+ 3 首火热进阶无缝循环曲目（`112 / 120 / 130 BPM`），配合 4 组预烘焙点火/熄灭 Stinger，实现四阶自适应动态配乐切换（可在设置中独立开关）。
- **PC 键鼠、手机触控与线性马达触感**：统一经由中间层 `InputRouter` 路由，`DESKTOP` 与 `MOBILE` 模式完全互斥；手机端提供横屏安全区适配、划屏粗瞄 + 游标精瞄 + 下拉力度条（横滑取消）、自由球实时拖拽预览与出界夹紧、旋塞/抬杆弹窗，以及 **Android 线性马达触感反馈**（`HapticsManager`：游标齿轮刻度、4 档碰撞脉冲、拉弓张力与滚球屈服反馈）。
- **实验性 Meta Quest 2 VR OpenXR 端口（`1.0.0-vr`）**：严格隔离在 `godot/scripts/vr/` 与 `quest_vr` feature flag 下，不影响 PC 与手机端；已在 **Meta Quest 2（Horizon OS v74, Android 12, Adreno 650）** 实机验证 **90 Hz**、`1.0x` 原生立体分辨率、`MSAA 4x`、温和低动态注视点渲染、零眩晕静态世界摇杆瞄准 + A/X 离散舒适转向、单/双手 Touch 手柄支持与 `1152×384` 2Hz 节流 3D 空间计分板。

---

## 目录结构概览

```text
game-dev/
├── core/                         # L1: 纯 C++20 物理引擎（零 Godot / UI / 规则依赖）
│   ├── include/billiards/        #   物理核心头文件
│   ├── src/                      #   碰撞、杆头击打、运动、库边袋角几何、求解器、JSON 编解码
│   └── tests/                    #   物理核心单元测试（test_physics.cpp）
├── gdext/                        # L2: 原生 GDExtension C ABI 桥接层 + Android 原生崩溃信号记录器
├── godot/                        # Godot 4.7.2 主工程
│   ├── openxr_action_map.tres    #   实验性 Quest 2 VR OpenXR 输入动作映射
│   ├── assets/                   #   音频（89 条语音 + 7 首配乐，含 CREDITS.md）、内置 NotoSansSC 字体、3D 模型、PBR 贴图、图标
│   ├── bin/                      #   billiards.gdextension 与编译产物（macOS / Android arm64）
│   ├── scenes/                   #   主场景 main.tscn
│   ├── scripts/
│   │   ├── core/                 #   L2: SimBridge、GraphicsSettings、CrashDiag、UiFont
│   │   ├── net/                  #   L2/L4: LanProtocol、LanDiscovery (UDP+MulticastLock)、LanSession (TCP 权威同步)
│   │   ├── rules/                #   L3: 游戏模式、MatchMode (PVE+PVP)、AiPlayer、进球评估与分类、15 关目录、科普词典、存档
│   │   ├── presentation/         #   L4: InputRouter、MobileControls、HapticsManager、LanLobbyModal、Music/VoiceManager、VFX 等
│   │   ├── vr/                   #   L4 (隔离): VrSessionManager、VrCueController、VrWorldUi、VrHandTracker
│   │   └── training/             #   教学辅助：AimAssist、SandTableOverlay、回放与历史栈
│   ├── shaders/                  #   母球 PBR/火焰、台呢、瞄准光带、鬼球、袋网、目标区 Shader
│   └── tests/                    #   自动化冒烟测试（25 个 Section）
├── tools/                        # PBR 贴图/图标烘焙、助教动画烘焙、Android 打包、AI 语音/配乐生成脚本
├── docs/                         # 架构与物理规格书（ARCHITECTURE.md / PHYSICS_SPEC.md）
├── dist/                         # 已签名导出的 Android arm64 APK 产物
├── Makefile                      # C++ 测试、双端 GDExtension 编译与贴图烘焙入口
└── AGENTS.md                     # AI 协同开发与架构宪章
```

> **提示**：全部 UI 文本统一使用内置 SIL OFL 字体 `NotoSansSC-Medium.otf`（Zero-Tofu 零乱码），严禁在界面文案中使用 Emoji。

---

## 快速开始（构建 / 运行 / 测试 / 打包）

### 环境依赖
- **Godot 4.7.2-stable**（CLI 位于 `godot`，如 `/opt/homebrew/bin/godot`）
- **macOS `clang++`**（支持 C++20）
- **Android 打包（可选）**：Android NDK `28.2.13676358` 与 `build-tools/35.0.1`（`apksigner`）

### 常用命令

```bash
# 1. 运行 C++20 物理核心单元测试 + 编译 macOS GDExtension
make test
make gdext

# 2. 编译 Android arm64 GDExtension 动态库（godot/bin/libbilliards_gdext.android.arm64.so）
make android-arm64

# 3. 烘焙 30 张 1024x512 球体/桌面 PBR 贴图（macOS CoreGraphics）
make textures

# 4. 刷新 Godot 资源导入缓存（新增脚本、贴图或音频后必跑）
godot --headless --path godot --import --quit

# 5. 运行完整 25 项自动化冒烟测试（交付门禁：必须 0 failure(s)）
godot --headless --path godot --script res://tests/smoke_test.gd

# 6. 本地桌面预览移动端 Vulkan 渲染效果（1600×720 横屏比例）
godot --path godot --rendering-method mobile --windowed --resolution 1600x720 -- --mobile-preview
```

### Android APK 打包与核验

可使用一键脚本（输出 `dist/Chinese8Ball-arm64.apk`）：

```bash
./tools/build_android_apk.sh
```

或按版本号导出并手动核验（当前 `godot/export_presets.cfg` 手机端 `[preset.0]` `"Android"` 为 `versionCode=18` / `versionName="1.2.1"`，非 Gradle 快速导出，已开启 `INTERNET` / `ACCESS_NETWORK_STATE` / `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE` / `VIBRATE` 权限）：

```bash
godot --headless --path godot --import --quit
godot --headless --path godot --export-release "Android" dist/Chinese8Ball-arm64-1.2.1.apk

# 核验包信息、网络权限与签名
aapt2 dump badging dist/Chinese8Ball-arm64-1.2.1.apk | head -n 5
aapt2 dump permissions dist/Chinese8Ball-arm64-1.2.1.apk
apksigner verify --verbose dist/Chinese8Ball-arm64-1.2.1.apk
```

### 实验性 Meta Quest 2 VR APK 构建（`1.0.0-vr`）

仓库的 `.gitignore` 排除了 `godot/android/` 与 `godot/addons/godotopenxrvendors/` 以保持精简。若需构建 `[preset.1]` `"Android Quest VR"`（`com.chinese8ball.simulator.vr`，Gradle + Khronos OpenXR 1.1 Loader）：

1. 解压 Godot **4.7.2-stable** 官方 `android_source.zip` 至 `godot/android/build/`；
2. 安装 **`GodotVR/godot_openxr_vendors` `5.2.1-stable`** 至 `godot/addons/godotopenxrvendors/`；
3. 导出：`godot --headless --path godot --export-release "Android Quest VR" dist/Chinese8Ball-QuestVR-arm64.apk`。

---

## PC & 手机核心操控速查表

### PC 端（键盘 + 鼠标）

| 操作 | 按键 / 手势 | 说明 |
| :--- | :--- | :--- |
| 水平瞄准 | `A` / `D` 或 左键拖拽 | 按住 `Shift` 进入低速精瞄；俯视视角支持点击直接指瞄 |
| 蓄力与击球 | 按住 `Space`（上下拖鼠调力）松开 / `Enter` | 右键或 `Esc` 取消蓄力；`W` / `S` 预调默认力度 |
| 杆头打点（塞/高低杆） | `I` / `J` / `K` / `L` 或 `E` + 鼠标移动 | `C` 一键回中 |
| 抬杆角度（扎杆/跳杆） | `Q` / `Z` | 实时调整球杆仰角 |
| 环绕镜头与缩放 | 右键拖拽 / 滚轮 | `Tab` 切换视角；`1` 瞄准 / `2` 俯视 / `3` 环绕 / `V` 切换击球镜头 |
| 自由球放置 | `B` 进入 → 鼠标移动 → 左键确认 | `Esc` 取消摆球 |
| 教学与快捷功能 | `R` 重打/撤销 · `T` 回放 · `G` 辅助线 · `F5` 教练示范 | `M` 切换台呢颜色 · `N` 切歌 · `F1–F3` 预设球型 · `H` 帮助 · `F10` 设置 |

### 手机端（触控 · `MOBILE` 模式）

| 操作 | 触控交互 | 说明 |
| :--- | :--- | :--- |
| 粗瞄 / 缩放 | 空白区域单指滑动 / 双指捏合 | 顺滑调整水平视角与镜头焦距 |
| 游标精瞄 | 拖动微调游标滚轮 | 超低灵敏度精密校准入射角 |
| 拉杆击球 | 下拉右侧力度条松手 | 回推至顶部或横向滑入取消区（`× 松手取消`）即可放弃出杆 |
| 加塞与抬杆 | 点击杆头控制图标打开弹窗 | 调整母球打点（支持`回中`）与球杆仰角，点击`完成`收起 |
| 自由球放置 | 拖动母球至目标位 | 点击底部`✓ 确认摆球`或`取消` |
| 顶部快捷栏 | 菜单 / 重打(撤销) / 视角 / 辅助线 / 预设 | 均已针对横屏刘海/挖孔安全区留边 |

---

## 版本演进记录

- **`v1.0-pc-complete`**（Git Tag `b2ff348`）：完成 C++20 连续碰撞物理核心、15 关单球教学学院、30 张 PBR 贴图烘焙、CC0 拟真球音与 PC 端全流程体验。
- **`v1.0.1 ~ v1.0.2`**：完成 Android `arm64-v8a` 移植、`InputRouter` + `MobileControls` 双端触控架构与 `CrashDiag` 诊断系统；修复 Godot 4.7 循环 WAV `loop_end` 越界导致的 SIGSEGV。
- **`v1.0.3 ~ v1.0.4`**：引入酒廊爵士配乐与移动端 Vulkan 60 FPS 深度优化（全 `CPUParticles3D`、阴影裁剪、打包 16 球接触 AO、2K 屏分辨率归一化、碰撞音效限流）。
- **`v1.0.5 ~ v1.0.6`**：加入 3D 陪练助教（23 骨骼、7 段动画、视线避让、ETC2/BPTC 贴图压缩）；修复 `TableReflectionProbe` 绿光溢出问题。
- **`v1.0.7`**：内置 SIL OFL 字体 `NotoSansSC-Medium.otf` 实现全库 Zero-Tofu 零乱码；新增 21 条中式八球黑话与物理科普词典。
- **`v1.0.8`**：上线地平线式进球方式判定与连杆积分飘带、NBA Jam 式母球「手感火热」火球 / 蓝焰无双 Shader，以及 13 条赛事播报员语音与双段式 FIFO 语音队列。
- **`v1.0.9 ~ v1.0.10`**：替换并升级为全套 7 首 Google `Lyria 4` D 小调原创配乐与四阶自适应动态配乐导演，补充 4 组点火/熄灭 Stinger 与设置开关。
- **`v1.0.11`**：升级单一事实源情境化陪练进球反应，新增 14 条情境进球语音（空心/袋角亲吻/晃袋/翻袋/传球/开球/火热）。
- **`v1.1.0`**：上线完整 CBSA 中式八球 **PVE AI 对战模式**（`MatchMode` + 三档 `AiPlayer` 调用 C++ `SimBridge` 预演寻优 + 12 条 PVE 语音 + 助教 12 段 IK 对手回合动画）。
- **`v1.1.1 ~ v1.1.3`**：上线 **Android 线性马达触感反馈**（`HapticsManager`：游标齿轮刻度、4 档碰撞脉冲、拉弓张力与滚球屈服反馈）及移动端自由球实时拖拽预览与出界夹紧；导出手机端签名包 `dist/Chinese8Ball-arm64-1.1.3.apk`。
- **`v1.2.0 ~ v1.2.1`（当前最新）**：上线跨平台 **LAN PVP 局域网联机对战**（`LanProtocol` + `LanDiscovery` 含 Android `MulticastLock` + `LanSession` TCP 2ms 房主权威同步 + 15Hz 观战同步 + `LanLobbyModal` 自动扫描与 IP 直连）；新增 **10 条 LAN PVP 专属中文语音**（含随机“轮到你了”与自由球送礼提示，总语音扩至 89 条）及线性马达回合双脉冲提醒；支持建房配置并进局锁定 **辅助瞄准档位**（4 档）与 **俯视视角开关**（禁俯视时自由球自动切 3D 环绕视角，离局还原单机偏好）；导出最新签名包 `dist/Chinese8Ball-arm64-1.2.1.apk`（`73.4 MiB`，`versionCode=18`，25 项冒烟测试全通过）。
- **`1.0.0-vr`（实验性 · 暂搁置）**：隔离于 `godot/scripts/vr/` 的 **Meta Quest 2 VR OpenXR** 端口（`quest_vr` feature flag），实机验证 **90 Hz**、1.0x 原生立体分辨率、`MSAA 4x`、低动态注视点渲染与零眩晕操控；导出 `dist/Chinese8Ball-QuestVR-arm64.apk`。

---

## 开发规范与 AI 协作文档指引

- [AGENTS.md](AGENTS.md)：AI 协同开发与架构宪章、开发红线、测试门禁、子 Agent 分工与 Android APK 分发流程
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)：四层解耦架构与各子系统职责设计
- [docs/PHYSICS_SPEC.md](docs/PHYSICS_SPEC.md)：中式八球物理规格、坐标系、参数与连续碰撞数学模型
- [godot/assets/audio/CREDITS.md](godot/assets/audio/CREDITS.md)：CC0 音效采样致谢与 7 首 D 小调原创配乐清单
