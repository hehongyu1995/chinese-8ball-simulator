# AGENTS.md — 中式八球模拟器（Chinese 8-Ball Simulator）AI 协同开发与架构宪章

> 本文件放在仓库根目录，供 Antigravity / T3 Code / 任何新会话自动加载。新开会话请先通读本文件，即可无缝衔接当前架构、开发红线、子 Agent 委派策略、测试门禁与安卓分发流程。

---

## 1. 项目概览与当前里程碑快照

- **项目路径**：`/Users/hehongyu/.t3/projects/game-dev`
- **项目目标**：高拟真 **中式八球（Chinese 8-Ball）** 3D 物理模拟器 + 15 关单球教学学院 + 自由练球 + **5 站球房踢馆 & PVE 抢局 AI 对战** + **幽灵清台（认证 / 本地每日双轨 / 练习）** + **LAN v4 抢局局域网联机对战** + 4 球台 × 4 球杆 × 3 皮头真实物理器材系统 + 3D 陪练助教 + 地平线式连杆爽感、Android 线性马达触感与动态原创配乐（含搁置保留的实验性 Meta Quest 2 VR 端口）。
- **目标平台**：
  - **桌面端**：macOS（Apple M4, Metal 4.0 Forward+, 4K 屏友好 UI 缩放）
  - **移动端**：Android `arm64-v8a`（Vulkan Mobile 渲染器，优先适配 **小米 15 Pro** `3200×1440` OLED，极致画质稳定 **60 FPS**，支持线性马达触感反馈）
  - **VR 实验端**：Meta Quest 2（Horizon OS v74 / Android 12 / Adreno 650，独立 `quest_vr` feature flag + Godot 4.7 原生 Khronos OpenXR 1.1 Loader，实机验证 **90 Hz**）
- **核心技术栈**：
  - **游戏引擎**：Godot **4.7.2-stable**（`/opt/homebrew/bin/godot`）
  - **物理内核**：独立零依赖 **C++20 事件驱动连续碰撞物理引擎**（`core/`，详见 [docs/PHYSICS_SPEC.md](docs/PHYSICS_SPEC.md)）
  - **跨语言桥接**：原生 **GDExtension C ABI**（`gdext/`，不依赖臃肿第三方绑定，编译生成 `.dylib` 与 Android `.so`）
- **当前版本与 Git 状态**：
  - Git `main` 分支里程碑 Tag：`v1.0-pc-complete`（`b2ff348`）→ `v1.1.3-mobile-pve-vr`（`0605079`）→ `v1.2.1-lan-pvp` → `v1.3.0-feel-equipment`（`2ff8cc4`）→ `v1.3.1-tour-ghost-lan4`（`ff1aa93`）→ `v1.3.2-feel-dramatic`（`d6dee3d`）→ `v1.3.3-playtest-polish`（`192a068`）→ `v1.3.5-tour-opponents`（`a45a538`）→ `v1.4.0-neon-street`（`82bdf2e`）→ `v1.4.1-lobby-ost`（`f5433ab`）→ **`v1.4.2-cue-rack-3d`**（当前最新）：
    - `v1.0.1 ~ v1.0.2`：Android arm64 移植、触控中间层 `InputRouter` + `MobileControls`、崩溃诊断 `CrashDiag` + 原生信号崩溃记录器（`gdext/src/android_crash_logger.hpp`）+ 修复 Godot 4.7 WAV `loop_end` 越界 SIGSEGV。
    - `v1.0.3 ~ v1.0.4`：初始爵士 BGM + 移动端 GPU/CPU 60 FPS 深度优化（全 `CPUParticles3D`、阴影裁剪、打包 16 球接触 AO、2K 屏分辨率归一化、碰撞音效限流）。
    - `v1.0.5 ~ v1.0.6`：3D 陪练助教（`CoachAvatarController`，42K 三角面、`23` 骨骼、视线自动避让、ETC2/BPTC 贴图压缩）+ 修复 `TableReflectionProbe` 绿光溢出问题。
    - `v1.0.7`：内置 SIL OFL 字体 `NotoSansSC-Medium.otf`（全库零乱码 Zero-Tofu）+ 21 条中式八球黑话与物理科普词典 `BilliardGlossary` & `GlossaryModal`。
    - `v1.0.8`：地平线式进球方式判定与连杆积分飘带（9 种进球 + 摔袋）+ NBA Jam 式母球「手感火热」火球 / 蓝焰无双 Shader & 火焰舌粒子 + 13 条 Seed Audio 播报员语音与双段式 FIFO 语音队列。
    - `v1.0.9 ~ v1.0.10`：全套 **7 首 Google `Lyria 4` D 小调原创原声带**（4 首慢拍酒廊 `82–98 BPM` + 3 首火热进阶 `112/120/130 BPM`）+ 四阶自适应动态配乐导演 + 4 组预烘焙点火/熄灭 Stinger + 独立 `dynamic_hot_music` 设置开关。
    - `v1.0.11`：单一事实源情境化陪练进球反馈，新增 **14 条** 情境进球语音（空心/袋角亲吻/晃袋/翻袋/传球/开球/火热类别）。
    - `v1.1.0`：完整 CBSA 中式八球 **PVE AI 对战模式**（`MatchMode` + 三档 `AiPlayer` Easy/Medium/Hard 调用 C++ `SimBridge` 预演寻优 + **12 条** PVE 语音 + 助教 **12 段** IK 对手回合动画，经 `tools/bake_coach_billiard_anims.py` 烘焙）。
    - `v1.1.1 ~ v1.1.3`：**Android 线性马达触感反馈**（`HapticsManager`：游标齿轮刻度、4 档碰撞脉冲、拉弓张力刻度/蓄力保持、滚球屈服反馈、独立设置开关）+ 移动端自由球实时拖拽预览与出界夹紧优化。
    - `v1.2.0 ~ v1.2.1`：**跨平台 LAN PVP 局域网联机对战**（Android ↔ Android / Android ↔ macOS）：独立网络层 `godot/scripts/net/` + 10 条 LAN PVP 专属中文语音（总语音 89 条）+ 线性马达双脉冲回合唤醒 + Android 5 项权限齐全。
    - `v1.3.0`（`v1.3a` + `v1.3c`）：
      - **去答案纯几何瞄准与练习闭环**：默认 `geometric_pro`（零实时 `preview_shot()`、中性 `0.16m` 短方向线、贴球/贴库/袋角/薄切渐隐/高抬隐藏）、独立临时趴台低机位、`ShotAnalysis` 三层因果误差复盘、`ShotPracticeSandbox` 零污染「重打此杆」隔离沙盒、教学关二周目「大师无辅金章」；
      - **多型号真实物理器材系统**：`EquipmentCatalog`（4 球台 `91/85/84/81mm` 含顺逆毛 `mu_nap` × 4 球杆不同让点/质量/杆径避障 × 3 皮头 `S/M/H` 共 48 组合）、13 张 Nano Banana ETC2/BPTC 材质贴图（`godot/assets/textures/equipment/`）、`MatchPhysicsProfile` 原子快照与回滚、`AiPlayer` 同源 `k_squirt / mu_r / mu_nap` 适配、`EquipmentModal`。
    - `v1.3.1`（`v1.3b-1` + `v1.3b-2` + `v1.3b-3`）：
      - **5 站球房踢馆、战前选杆与多局抢分**：`TourCatalog` 5 站递增锁定真实物理球台与 AI 球风、`PreMatchModal`（首次简报选杆/再战一键直开）、`SeriesState` + 显式 `MatchStage` 抢局生命周期与严格交替开球、统一 `SessionRulePolicy` 显式白名单、CBSA 严格炸清/接清判定；
      - **幽灵清台（Playing the Ghost）与完整六阶成长档案**：`GhostLayoutGenerator` 三级真实几何可解生成（`N=2..10` 零重复黑八、顺逆毛禁 X 镜像、保底模板全矩阵验证）、`GhostChallengeMode`（3–10 球抢 3 认证 / 双轨防刷本地每日挑战 / 练习残局与重练失败局）、`RankSystem` L1–L6 防宽袋跳级与 6 枚独立荣誉称号、`ProgressStore` v3 原子幂等账本、`ProfileModal` 3 页签（含 9 类神球图鉴与 `WeaknessDrillCatalog` 弱点专项练直达）、`BestShotTracker` 跨局零污染最佳神球回放；
      - **LAN v4 抢局联机**：`LanProtocol` 升至 `PROTOCOL_VERSION=2` / `PHYSICS_REVISION="c8b-phys-2"` / `RULES_SCHEMA_VERSION=4`（能力集 `["aim_mode_str_v2", "equipment_v1", "race_to_v1"]`）、`单局 / 抢2 / 抢3 / 抢5` 赛制配置与广播、称号名片透传、三级身份（`match_id / frame_index / shot_index`）迟到旧包拒接、双端异速 `frame_ready / frame_next` 局间准备屏障与中局断线 `ABORTED` 无损恢复。
    - `v1.3.2`（`v1.3d` + `v1.3e`）：
      - **校准版拟真直拉出杆与连续抓合衰减滑杆（`v1.3d`）**：C++20 `PhysicsConfig.enable_miscue`（默认关零回归）+ `C^1` 连续抓合衰减曲线（`grip_factor ∈ [0.28, 1.0]`，零 55% 断崖）、`ShotSummary` 透出 `miscued / grip_factor`、程序化干木滑杆音效与双脉冲触感、`StrikePad` 珊瑚琥珀警示外环与 `◆ 越界易滑杆`；`StrokeCalibrator`（局部触点原点 + 3 次自然拇指弧线学习/左右手镜像 + 抬指孤立跳点剔除 + 取消区清历史 + 仅 `yaw_error` 校准公式硬上限 `0.32°`）、`SettingsMenu` 独立第 5 页签「手感与操控」（绝不污染画质 `preset`）及第 7 枚独立荣誉「拟真出杆大师」（不卡 L1–L6 主段位）；
      - **非剧透戏剧慢镜与三时钟安全回放（`v1.3e`）**：`DramaticCameraDirector` 仅基于当下可观察危险度触发（黑八/决胜球进与擦角弹出同触发、绝不剧透结果），实战轻缓 `0.55x` / 大片 `0.45x` / 回放 `0.22x` / LAN `0.70x`；`ReplayController` 严格分离 `physics_time / playback_time / match_logic_time` 三时钟，支持 `skip_to_end(true)` 静默跳过剩余瞬时事件与严格单次结算保证；`CameraRig` 非侵入式后置平滑聚焦与 `100%` FOV/位置还原。
    - `v1.3.3`（小米 15 Pro 真机体验精修）：`CueVisual` 高抬杆（`>10.5°`）幽灵半透明（`alpha 0.22`）+ `CameraRig` 越过杆尾视线抬升；根除 AI 回合/沙盒/换杆导致的 `user_elevation_deg` 卡死泄漏（转开障碍立即回落 `3°`）；无塞自动避让高抬（`<=38°`）保留目标方向短箭头，真正扎杆隐藏时展示原因轻提示；幽灵清台直白规则提示与单杆练习沙盒 3/3 掌握结业返回弹窗。
    - `v1.3.5`（全 5 站踢馆个性对手阵容、2.5D 伪 3D 动态立绘与 AI 实测校准）：
      - **AI 准度实测标定**：`AiPlayer` 补齐直攻切球碰撞抛角（CIT）袋口微调并按真实 C++20 物理标定三档误差（`easy 0.18° / medium 0.10° / hard 0.045°`），第一关 91mm 休闲台可打球进球率由 ~25% 提至 `67.9%`（短/中袋 80–95%，大角度薄切保留 ~70% 失误）；
      - **踢馆全站隐藏 3D 助教**：`CoachAvatarController` 新增独立 `set_mode_hidden`（不受设置菜单覆盖），5 站踢馆全隐藏 3D 台球小妹并屏蔽其 PVE/待机/进球语音，教学/自由练习/LAN PVP/自由约战/主菜单自动恢复；
      - **全 5 位踢馆对手 2.5D 动态立绘 + 95 条专属玩梗语音**：`OpponentCatalog` 完整接入 5 位鲜明人设（第 1 站「黄毛阿强」、第 2 站「苏晚晴」、第 3 站「林子轩」、第 4 站「周爷」、第 5 站「陆霆」），每人 6 张像素级对齐（MAE `< 0.7%`）ETC2 压缩表情 + 1 张平滑无损 2.5D 深度图 + 19 条 Seed Audio 专属语音（`台呢/快呢/绒呢` 严格 `台尼/快尼/绒尼` 二声 `ní` 发音无误读）；`live_portrait_25d.gdshader` + `OpponentPortraitWidget` 实现深度视差、弹簧脉冲+径向微融丝滑换脸、眨眼、声浪点头、矢量漫画角标与打字机气泡；
      - **踢馆名册 & 战前简报升级**：`TourSelectModal` 与 `PreMatchModal` 展示 5 位对手头像框、风格标签、个性台词与真实四维属性条（准度/进攻/走位/防守）。
    - **`v1.4.0-neon-street`（Scheme B 霓虹街头潮玩移动端 UI 全面重制 + 5 站 3D 球房 + 90s 极速清台 + 5 对手 AI 大脑 + C++20 10.5× 加速）**：
      - **移动端 Scheme B 霓虹街头 UI 全面换血（macOS 零改动）**：新增 `MobileUiTheme` + 2 个 60 FPS 轻量化街头 Shader（`ui_street_panel` / `ui_skew_frame`）+ 32 枚 4× 超采样自绘矢量图标（`tools/bake_mobile_ui_icons.py`）与 2 张无缝街头肌理；彻底清零移动端 `◆★◎⚠●` 字符前缀、`(Esc)/(F10)/(R)` 桌面文案、弹窗透字鬼影与默认白点 `HSlider`；主菜单重构为 ZZZ 非对称街头海报大厅（隐藏大厅 3D 小妹释放 3D 球台视野），实战 HUD 升级电竞 VS 比分条（清晰 3D 立体微缩花色球槽）、工业滚花精瞄轮与实感球杆荧光充能拉弓槽；10 大二级弹窗全部换装（踢馆 5 站横排海报墙、器材分段能量槽、移动端精简设置页自动隐藏桌面窗口/VSync/MSAA8x、修复 `ProfileModal` `layer=31` 冲突）；
      - **5 站专属 3D 球房建筑环境与专业悬挂顶灯箱**：新增 `VenueEnvironmentBuilder` + `TableBuilder.apply_venue_theme`，5 站独立球房墙面/光带/挂杆架/8 格防眩顶灯箱（`TOP_DOWN` 自动避让、Draw Call 反降、0 新增阴影光源、0 `GPUParticles3D`）；
      - **赛级 PBR 球体釉面 + 顺逆毛微光泽 + 打击爽感全面强化**：升级 `ball_pbr.gdshader` 双层清漆与熔岩火球/蓝焰电弧、`cloth.gdshader` 顺逆毛各向异性光泽、`CueVisual` 高力微振与两段式随杆缓冲、`CameraRig.add_trauma_shake` 打击微震、`VfxManager` 巧克粉爆裂与三档袋口霓虹冲击波、`ProceduralAudio` 10 组预烘焙机能 UI 音效与 `HapticsManager` 5 项精细触感；
      - **全新「霓虹极速清台 90s（Neon Rush）」模式**：`NeonRushMode` + `NeonRushHud` + `ProgressStore` 幂等存档（90s 滚动停表倒计时、进袋 `+3s`/技巧 `+2s`/清台 `+10s` 升桌重摆、末 10s OVERDRIVE ×1.5、S+/S/A/B/C 街头评级战报卡）；
      - **5 对手真实 AI 性格大脑 + 3D 双轨战术复盘 + LAN 快捷弹幕/RTT + 内容扩编**：`AiPlayer` 解锁 2 步走位前瞻（林子轩）、真实藏球/贴库斯诺克防守（周爷）与一库翻袋/两球传球破局（陆霆）；`ShotAnalysis` + `SandTableOverlay` + `ReplayController` 新增 3D 科技青/酸橙双轨对比线与 0.25x–1.5x/单帧步进回放；`LanSession` 新增 8 条零 Emoji 快捷短语 + 实时 RTT 心跳 + Wi-Fi 抖动自愈；`WeaknessDrillCatalog` 7→12 项双台物理验证、`BilliardGlossary` 21→36 条全零缺字；
      - **C++20 物理内核 10.55× 加速**：安全飞行包络 + 活跃球集 + 零堆分配 `SmallBuf` + 无 `sqrt` 状态分类，AI 60 杆仿真从 `327ms` 降至 `29.8ms`（终态球位 100% 比特一致 `0.000e+00`），C++ 单测由 119 项扩充至 **158 项**（UBSan 全绿）。
    - **`v1.4.1-lobby-ost`（首页原创男女对唱中文主题曲唱片机 + 踢馆实战打磨）**：
      - **2 首 `Lyria 4` D 小调完整版原声中文说唱主题曲**：《一杆惊江湖》（国风江湖说唱 × 冷艳侠女女声 `2:44`，`bgm_lobby_01_jianghu.ogg`）与《八方清台》（岭南孟菲斯说唱 × 慵懒御姐女声 `2:45`，`bgm_lobby_02_memphis.ogg`），全部经全程盲听零错字验收，`-16.2 LUFS` 44.1kHz 立体声 OGG；
      - **大厅唱片机无缝同调切换**：`MusicManager` 新增 `LOBBY_TRACKS` 与 `set_lobby_mode / next_lobby_track / set_lobby_theme_mode`，主菜单默认双曲轮播（移动端右上角霓虹唱片切歌条一键切歌），进入任意对局 `1.2s` 同调无缝淡切回局内爵士/火热动态配乐（绝不干扰 184 条语音）；`SettingsMenu` 新增 4 档开关（`双曲轮播 / 一杆惊江湖 / 八方清台 / 仅纯爵士`，不污染画质 `preset`）；
      - **踢馆真机体验修复**：`VoiceManager` 与 `main.gd` 修复 AI 连杆/失误语音排队滞后（新杆出杆/没打进瞬间立即 `45ms` 打断残留吹牛语音、对手语音零堆队）；`MatchMode` / `MenuController` / `HudController` 全面动态透传 5 位踢馆对手真实姓名（彻底根除踢馆横幅与结算界面残留「小妹」文案）。
    - **`v1.4.2-cue-rack-3d`（全屏实时 3D 球杆架陈列室 + 移动端大字号战前/器材界面重制）**：
      - **全屏 3D 实木球杆架陈列室（`CueRackShowroomModal`，`layer=35`）**：独立 `SubViewport`（关闭 `UPDATE_DISABLED`、0 阴影光、0 `GPUParticles3D`、全部 Mesh 关阴影），奢华实木/黑金球杆架陈列全部 4 支 32 环面真实贴图 + 多层压制弧面巧克皮头 3D 球杆；全景支持 3D 投影属性铭牌、点击出架自转与实时切换软/中/硬皮头；二次点击或一键进入 **360° 放大检视模式**（`皮头与先角 / 前节材质 / 中轮接牙 / 全杆握把` 4 大微距特写 + 单指 360° 拖拽 + 双指捏合/按钮 `0.55x–1.90x` 缩放）；
      - **移动端战前页与器材工坊彻底升级（macOS 桌面端零改动）**：`PreMatchModal` 移动端移除拥挤内联 4 杆网格、全面升档 `15–30px` 大字号并改为横向 3D 圆柱质感球杆展示条 + 一键直达「3D 球杆架选杆」；`EquipmentModal` 移动端全面大字号升档、彻底淘汰平面 UV 拼贴方块改为立体圆柱球杆预览窗，并内置直达 3D 球杆架陈列室横幅入口。
    - `1.0.0-vr`（实验性 Meta Quest 2 VR OpenXR 端口，当前搁置保留）：严格隔离于 `godot/scripts/vr/` 与 `godot/openxr_action_map.tres`，实机验证 Quest 2 90 Hz。
  - **最新已签名导出的安卓包**（**158 项 C++ 单测 + 41 项 Godot 冒烟测试 + 10 套专项单测全部 `0 failure(s)`**）：
    - 手机端 `[preset.0]` `"Android"`：`dist/Chinese8Ball-arm64-1.4.2.apk`（`com.chinese8ball.simulator`，`versionCode=27`，`versionName="1.4.2"`，非 Gradle 快速导出，5 项权限齐全：`INTERNET` / `ACCESS_NETWORK_STATE` / `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE` / `VIBRATE`）。
    - 实验 VR 端 `[preset.1]` `"Android Quest VR"`：`dist/Chinese8Ball-QuestVR-arm64.apk`（`109.6 MiB`，`com.chinese8ball.simulator.vr`，`versionCode=1`，`versionName="1.0.0-vr"`，`custom_features="quest_vr"`，Gradle 构建 + `GodotVR/godot_openxr_vendors` `5.2.1-stable`）。

---

## 2. 主程角色定位与子 Agent 委派规范（强约束）

> **用户明确要求**：主对话智能体必须扮演 **架构师 & 主程（Architect / Lead Programmer）**——把控大方向、定架构与接口契约、拆分任务、对代码/画面/音质亲自把关验收；**不要一个人把所有实施活都干了**，应按难度把实施、测试、生成、截图、打包委派给合适的子 Agent。

### 子 Agent 选型分级（`invoke_subagent`, `TypeName="self"`）

| 子 Agent 模型 | 适用任务类型 | 典型示例 |
| :--- | :--- | :--- |
| **`Gemini Neon (High)`** | **高复杂度 / 核心设计 / 图形与状态机** | C++ 物理核心扩展、自定义 PBR/火焰 Shader、AgX 色调与光照排错、多状态机架构（如自适应动态配乐导演、3D 角色控制、AI 对战决策层） |
| **`Gemini Helium (High)`** | **常规编码 / 批量生成 / QA / 打包分发** | 常规 GDScript 功能与 UI 调整、冒烟测试编写、AI 语音/音乐批量生成脚本与 `ffmpeg` 母带剪辑、全库零乱码字形审计、Godot 资源导入、实机 GPU 截图采集、Android APK 签名导出与上传 |
| **`research`** | **大规模只读代码库/资料调研** | 需要大量检索文件或文档但不需要改动代码时 |

### 协同与验收规范
1. **并行拆解**：无文件写冲突的模块尽量并行委派（例如：Helium 生成音频/贴图资产，Neon 并行编写 Godot 系统代码）。
2. **清晰契约**：给子 Agent 的 Prompt 必须写明负责边界、禁碰文件、性能/字形红线、验证命令和汇报格式。
3. **主程亲自把关**：
   - 改 UI / Shader / 3D 特效 → 让 Helium 跑 Mobile 渲染器 `1600×720 --mobile-preview` 实拍截图，主程必须用 `read_file(MediaResolution="high")` 逐帧肉眼审核。
   - 新增音乐 / 语音 → 主程必须用 `read_file(AudioOptions=...)` 亲自试听，确认无杂音、无人声幻觉、情绪梯队正确。
   - 发现细节瑕疵 → 直接打回给 Neon/Helium 精修，严禁凑合交付。

---

## 3. 核心架构分层与开发红线

详见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 与 [docs/PHYSICS_SPEC.md](docs/PHYSICS_SPEC.md)。所有新功能必须严守 **四层解耦**：

```text
core/                        # L1: 纯 C++20 物理引擎（零 Godot/UI/规则依赖）
gdext/ + godot/scripts/core/ # L2: GDExtension ABI、android_crash_logger、SimBridge、GraphicsSettings、CrashDiag、UiFont
godot/scripts/net/           # L2/L4: LAN PVP 局域网协议、UDP 发现 (+Android MulticastLock)、TCP 权威会话
godot/scripts/rules/         # L3: 纯规则/数据（FreePlayMode、ChallengeMode、MatchMode(PVE+PVP)、AiPlayer、ShotEvaluator、ShotCalloutClassifier、BilliardGlossary）
godot/scripts/presentation/  # L4: 3D 表现、音频、触感、UI、联机大厅与输入路由（InputRouter、MobileControls、LanLobbyModal、HapticsManager、MusicManager、VoiceManager 等）
godot/scripts/vr/            # L4 (隔离): 实验性 Quest 2 OpenXR 表现层（quest_vr 专属：VrSessionManager、VrCueController、VrWorldUi、VrHandTracker）
godot/scripts/training/      #     教学辅助（AimAssist、SandTableOverlay、ReplayController、ShotHistory）
```

### 不可违背的工程红线
1. **底层物理与玩法解耦**：
   - 严禁把单球挑战、连杆积分、未来 AI 对战/街机规则写进 `core/` 或 `SimBridge`；规则判断全部放在 `godot/scripts/rules/`，消费物理引擎产出的 `ShotSummary` 与 `final_state`。
2. **PC 与 Android 双端互不干扰**：
   - 所有键鼠与触控输入统一走 `godot/scripts/presentation/input_router.gd`（`DESKTOP` / `MOBILE` 模式彻底互斥）。
   - 任何手机端 UI 适配不得破坏 PC 键鼠操作、快捷键或 4K 屏 `ui_scale` 缩放。
3. **移动端 Vulkan 60 FPS 性能红线**（已在 `smoke_test.gd` Section 17 自动回归）：
   - **严禁使用 `GPUParticles3D`**：所有粒子必须 100% `CPUParticles3D`（`gpu == 0`），避免 Adreno 移动端 Vulkan Compute/GMEM 掉帧。
   - **零新增阴影投射光源**：非球体静态球台几何体必须保持 `SHADOW_CASTING_SETTING_OFF`。
   - **贴图 VRAM 压缩**：新增 3D 贴图（角色/球台）必须在 `.import` 中确认启用 `compress/mode=2`（ETC2/BPTC），避免未压缩 RGBA 吃爆显存。
   - **ReflectionProbe 防溢出**：`TableReflectionProbe` 必须紧贴球台（`size.z < 2.0`，排除 3D 助教）、`box_projection=false`、`AMBIENT_DISABLED`、`intensity <= 0.50`，切换台呢颜色时重建防止旧色残留。
   - **Android 音频安全**：Godot 4.7 中循环 `AudioStreamWAV` 必须设 `loop_end = frames - 2`（防止 Android Scudo 内存保护页越界 SIGSEGV）。
4. **零乱码字形红线（Zero-Tofu Guarantee）**：
   - 全部 UI 字体统一由 `godot/scripts/core/ui_font.gd` 加载内置 SIL OFL 字体 `res://assets/fonts/NotoSansSC-Medium.otf`（30,890 字形，不依赖手机系统字体）。
   - **严禁在任何 `.gd` 界面文本中使用 Emoji**（如 `🔥⚡🎯🏆` 等），只允许使用已验证的 `NotoSansSC` 原生矢量符号：`★ ☆ ● ◉ ◎ ◆ ▶ ✓ × · — … ° ≥`。
   - 每次新增文案必须通过 `UiFont.find_missing_chars` 全库扫描确认 **`0` 缺失字形**。
5. **语音与动态音乐协同规范**：
   - `VoiceManager`（**89 条基础 OGG** + **95 条 5 位踢馆对手专属 OGG** = **184 条语音**）维持严格 FIFO 顺序队列：**进球播报员先完整播完（间隔 `0.16s`）→ 陪练小妹或踢馆对手后接话**，绝不截断重叠；播音期间 `MusicManager` 自动闪避 `-7.5 dB`，并向 `OpponentPortraitWidget` 实时提供语音包络电平。
   - `MusicManager` 维持统一 D 小调 7 曲原创配乐（4 首酒廊 `loop=false` 轮播 `-16.8 LUFS`；3 首热曲 `loop=true` 分别 `-16.0 / -15.6 / -15.0 LUFS`）+ `ProceduralAudio` 4 组预烘焙点火/熄灭 Stinger；设置项 `dynamic_hot_music`、`haptics_strength`、`haptics_roll_enabled` 变更均不得污染画质 `preset`。
6. **VR 隔离红线（`quest_vr`）**：
   - 所有 OpenXR 逻辑必须隔离在 `godot/scripts/vr/` 与 `godot/openxr_action_map.tres`，仅在 `openxr/enabled.quest_vr=true` 时启用，严禁污染 PC 桌面端或 Android 手机端构建；`godot/android/` 与 `godot/addons/godotopenxrvendors/` 保持在 `.gitignore` 中以控制仓库体积。
7. **密钥与隐私安全红线**：
   - 项目根目录 `.env` 存有 `ARK_API_KEY` 与 `GEMINI_API_KEY`（已在 `.gitignore` 中排除）。
   - **严禁在任何日志、终端输出、代码或聊天回复中打印、拼接或提交真实 Key 值**，脚本一律仅在内存中读取 `.env`。

---

## 4. 构建、测试与验证标准命令（DoD）

```bash
# 1. C++ 物理核心单元测试 + macOS GDExtension + Android arm64 GDExtension
make test
make gdext
make android-arm64

# 2. 新增任何 class_name 脚本、音频或贴图后，务必先导入刷新缓存！
godot --headless --path godot --import --quit

# 3. 完整 38 项自动化冒烟测试（交付硬门禁：必须 0 failure(s)）
godot --headless --path godot --script res://tests/smoke_test.gd

# 4. 移动端渲染器本地桌面预览（1600x720 模拟小米 15 Pro 横屏比例）
godot --path godot --rendering-method mobile --windowed --resolution 1600x720 -- --mobile-preview
```

> **测试扩展习惯**：每新增一个核心系统，都应在 `godot/tests/smoke_test.gd` 末尾追加新的测试 Section（目前已到 **Section 39**：Section 26–28 `v1.3a` 纯几何瞄准/因果复盘/沙盒/LAN v2、Section 29 `v1.3c` 48 组合器材与 13 张贴图、Section 30–31 `v1.3b-1` 踢馆/抢局/规则锁/6 阶段位/7 独立荣誉、Section 32–33 `v1.3b-2` 幽灵三级几何/双轨每日/弱点专练/最佳神球回放、Section 34 `v1.3b-3` LAN v4 抢局联机与异速屏障、Section 35 `v1.3d` 拟真直拉出杆/拇指校准/连续抓合滑杆与荣誉、Section 36 `v1.3e` 非剧透戏剧慢镜与三时钟回放、Section 37 `v1.3.3` 高抬杆半透明避让与幽灵沙盒结业、Section 38 `v1.3.5` 全 5 位踢馆对手 30 表情+5 深度图+95 语音与 AI 进球率校准、**Section 39 `v1.4.0` Scheme B 32 图标+Zero-Tofu、5 站 3D 球房与顶灯避让、AI 5 性格直连、Neon Rush 90s 端到端、镜头微震/UI 音效/袋口霓虹环、双轨复盘/12 项特训/36 词条/8 快捷弹幕全集成门禁**），并在 `GraphicsSettings` 新增非画质开关时务必验证它不破坏 `preset == "ultra"`。

---

## 5. AI 资产生产脚本规范（`tools/`）

| 脚本 | 用途 | 模型与接口要点 | 费用参考 |
| :--- | :--- | :--- | :--- |
| [tools/generate_voices.py](tools/generate_voices.py) | 陪练助教 / 情境进球 / PVE / LAN PVP 中文语音 | 火山方舟 `ARK_API_KEY`，`doubao-seed-audio-1-5-261128`，`reference_audio` 锚点克隆声纹，干声单声道 OGG | ~¥0.05/条 |
| [tools/generate_opponent_voices.py](tools/generate_opponent_voices.py) | 5 位踢馆对手（95 条）专属玩梗中文语音 | 同上 `doubao-seed-audio-1-5-261128`，5 组独立声纹锚点 + `台呢/快呢/绒呢→尼(ní)` 发音防错映射，`-16 LUFS` 干声单声道 OGG | ~¥0.11/条 |
| [tools/bake_portrait_assets.py](tools/bake_portrait_assets.py) | 5 位踢馆对手 30 张表情缩放对齐 + 5 张 2.5D 深度图烘焙 | `uv run tools/bake_portrait_assets.py`（Pillow/NumPy 通用人像前景分割 + 平滑头肩深度场，MAE `< 0.7%`） | 免费本地 |
| [tools/generate_callout_voices.py](tools/generate_callout_voices.py) | 13 条赛事播报员中文语音 | 火山方舟 `ARK_API_KEY`，`doubao-seed-audio-1-5-261128`，使用 `reference_audio` 锚点保证声纹一致，`ffmpeg` 去静音 + `-15.5 LUFS` 单声道 OGG | ~¥0.05/条 |
| [tools/generate_dynamic_bgm.py](tools/generate_dynamic_bgm.py) | 3 首火热进阶配乐（`112/120/130 BPM`） | Google `GEMINI_API_KEY`，`lyria-4` 走 `POST .../v1beta/interactions`（`Api-Revision: 2026-05-20`，直出无损 48kHz WAV），`ffmpeg` 按实测 BPM 整小节无缝循环折叠 + `-16.0/-15.6/-15.0 LUFS` 44.1kHz 立体声 OGG | $0.10/首 |
| [tools/generate_lounge_bgm.py](tools/generate_lounge_bgm.py) | 4 首慢拍酒廊配乐（`82–98 BPM`） | 同上 `lyria-4` 无损 WAV，`-16.8 LUFS`，末尾 `2.2s` 自然淡出供双卡座轮播交叉淡化 | $0.10/首 |
| [tools/bake_coach_billiard_anims.py](tools/bake_coach_billiard_anims.py) | 烘焙助教 5 段台球动画（共 12 段） | Blender 5.x 无头脚本，保留 23 骨骼 / 42K 三角面 / 贴图与原 7 段动画 | 免费本地 |
| [tools/bake_textures.mm](tools/bake_textures.mm) | 烘焙 30 张 1024×512 PBR 贴图 | `make textures`（macOS CoreGraphics/CoreText） | 免费本地 |
| [tools/bake_android_icon.mm](tools/bake_android_icon.mm) | 烘焙 Android 图标 | 本地 CoreGraphics | 免费本地 |
| [tools/build_android_apk.sh](tools/build_android_apk.sh) | 一键编译 arm64 `.so` + 导出 APK | 依赖 Android NDK `28.2.13676358` | 本地 |

---

## 6. Android 打包与 APK 分发传输规范

### 6.1 签名 APK 导出与核验
1. **手机端 `[preset.0]` `"Android"`**：递增 `godot/export_presets.cfg` 中的 `version/code`（当前 `26` → 下次 `27`）和 `version/name`（当前 `"1.4.1"`）；非 Gradle 快速导出，已开启 5 项权限：`permissions/internet=true`、`permissions/access_network_state=true`、`permissions/access_wifi_state=true`、`permissions/change_wifi_multicast_state=true`、`permissions/vibrate=true`。
   - **切勿修改** `package/unique_name="com.chinese8ball.simulator"` 与 debug/release keystore，否则手机无法覆盖安装。
2. 导出命令：
   ```bash
   godot --headless --path godot --import --quit
   godot --headless --path godot --export-release "Android" dist/Chinese8Ball-arm64-<ver>.apk
   ```
3. **实验 VR 端 `[preset.1]` `"Android Quest VR"`**（`com.chinese8ball.simulator.vr`，`versionCode=1`，`versionName="1.0.0-vr"`，`custom_features="quest_vr"`，Gradle 构建）：
   - 因 `godot/android/` 与 `godot/addons/godotopenxrvendors/` 已在 `.gitignore` 中排除以精简仓库，新环境首次构建 Quest VR APK 需先执行 **2 步恢复**：
     1. 解压 Godot **4.7.2-stable** 的 `android_source.zip` 至 `godot/android/build/`；
     2. 安装 **`GodotVR/godot_openxr_vendors` `5.2.1-stable`** 插件至 `godot/addons/godotopenxrvendors/`。
   - 导出命令：
     ```bash
     godot --headless --path godot --export-release "Android Quest VR" dist/Chinese8Ball-QuestVR-arm64.apk
     ```
4. 核验命令：
   - `aapt2 dump badging dist/Chinese8Ball-arm64-<ver>.apk | head -n 5`
   - `apksigner verify --verbose dist/Chinese8Ball-arm64-<ver>.apk`
   - `unzip -l dist/Chinese8Ball-arm64-<ver>.apk`（核验 `.oggvorbisstr` 数量、`libbilliards_gdext.android.arm64.so` 与 `NotoSansSC-Medium.otf`）。

### 6.2 分发方式 A：Google Drive（首选 · 官方 `gdrive` CLI）
- 当前 T3 Code 环境已绑定官方 `gdrive` CLI（`hehongyu1995@gmail.com`，token 支持自动续期；若新环境报 `Not logged in`，按 `~/.gemini/config/plugins/gdrive/skills/gdrive/SKILL.md` 启动 `gdrive auth login`，支持手机远程复制 `127.0.0.1` 回调链接粘贴完成授权）。
- **网盘目标文件夹**：`Chinese8Ball-APK`
  - Folder ID：`1swyOcjN70TSNo6enUqRI2_gj4bYHn2s3`
  - 链接：`https://drive.google.com/drive/folders/1swyOcjN70TSNo6enUqRI2_gj4bYHn2s3`
- **关键避坑（务必带上个人 GCP 配额项目！）**：
  - 不带 `--quota_project_id` 时，`gdrive` 默认使用 Antigravity 公共项目 `1071006060591`（全局 12,000 req/min），上传 70MB+ APK 高峰期极易触发 `403 RATE_LIMIT_EXCEEDED`。
  - 必须显式指定用户的个人 GCP 项目 ID **`tidal-beacon-467207-v7`**（项目编号 `923871383116`，需确保已在 GCP 控制台开启免费的 Google Drive API）：
    ```bash
    OUT=$(gdrive mutate upload dist/Chinese8Ball-arm64-<ver>.apk \
      --parent 1swyOcjN70TSNo6enUqRI2_gj4bYHn2s3 \
      --mime-type application/vnd.android.package-archive \
      --quota_project_id tidal-beacon-467207-v7)
    # 提取返回文本里的 "ID: <FILE_ID>" 后获取私有访问链接：
    gdrive readonly url <FILE_ID> --quota_project_id tidal-beacon-467207-v7
    ```
  - **注意**：若报 `dial tcp ...:443: i/o timeout`，通常是 Mac mini 代理/VPN 节点暂时掉线，告知用户检查网络即可；**不要**擅自执行 `gdrive mutate share --type anyone` 公开分享，除非用户明确要求。

### 6.3 分发方式 B：免登录临时高速直链（备用，需征得用户同意后使用）
- **GoFile.io**（推荐备用，无小额日限流，手机浏览器直下）：
  1. `SERVER=$(curl -fsS https://api.gofile.io/servers | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["servers"][0]["name"])')`
  2. `curl -fsS -F "file=@dist/Chinese8Ball-arm64-<ver>.apk" "https://${SERVER}.gofile.io/contents/uploadfile"` → 返回 `data.downloadPage`。
- **tmpfiles.org**（1 小时临时直链）：`curl -fsS -F "file=@..." https://tmpfiles.org/api/v1/upload`。
- **Litterbox (`litterbox.catbox.moe`)**：过去用过 `reqtype=fileupload&time=72h`，但单日多次上传 70MB+ 大包容易触发 `HTTP 412 Invalid uploader`，仅作备选。
- **原则**：切勿未经用户确认将 APK 上传至新的第三方网盘。

---

## 7. 后续演进建议（Next Milestones）

1. **魔鬼紧袋总决赛台（`masters_tight` 80/82mm）与涂装收藏**：补齐第 5 款魔鬼紧袋职业台（`station_rules_revision = 2`，老玩家 L6 荣誉自动保留并单记新台战绩）、专属台呢/球杆涂装收藏。
2. **3D 陪练助教精修**：微调脸部颧骨轮廓，增加火球/蓝焰模式下的专属惊呼/应援动作。
3. **LAN 联机进阶互动**：局内快捷黑话/语音互动、可选出杆倒计时、断线重连恢复。
4. **真机手感调优**：基于小米 15 Pro 实测拟真出杆长直球命中率，按需微调 `StrokeCalibrator` 触屏默认死区与 `DramaticCameraDirector` 慢镜触发距离。
