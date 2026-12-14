# 屏衡

屏衡多显示器状态控制与异常恢复软件，界面简称“屏衡”。

[![CI](https://github.com/huangzx8090/DisplayToggle/actions/workflows/ci.yml/badge.svg)](https://github.com/huangzx8090/DisplayToggle/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/huangzx8090/DisplayToggle)](https://github.com/huangzx8090/DisplayToggle/releases/latest)

macOS 菜单栏小工具：**接外屏时按需关掉 MacBook 内屏，拔线时保证你还有一块亮着的屏。**

不止是"一键关内屏"——它把这件事变成了有状态、有兜底的行为，用起来不需要惦记。

---

## 你可能也遇到过这些问题

**1. 拔掉外接线，内屏是黑的，机器等于砖头**

用命令行工具（比如 `displaytoggle off`）关掉内屏后，如果忘了先开回来就拔线，内屏不会自己亮。macOS 不会帮你恢复，因为它不知道你想恢复。

**2. 想"只用外屏"，每次都要手动关内屏、再手动开回来**

插上线 → 关内屏 → 拔线 → 摸黑开内屏。一天来回几次就烦了。

**3. 内屏关了，键盘背光还亮着**

内屏根本不亮，键盘灯却按环境光在亮，白耗电，看着也怪。

**4. 合盖用外屏时，内屏被意外点亮**

笔记本合着盖，内屏却在耗电发热；或者反过来，只掀开一点点盖子，内屏就亮起来刺眼。系统不给你这个粒度的控制。

**5. 装了虚拟屏 / 分辨率工具之后，"有没有外接屏"这个判断彻底失真**

这是最坑的一类：某些工具会在显示器拔掉后留一块**虚拟屏**顶替。所有靠"数一数有几个显示器"来判断的工具（包括这个项目的前几版）都会被骗——以为外接屏还在，于是永远不会帮你恢复内屏。

**6. 息屏、锁屏、睡眠唤醒后状态乱掉**

外接屏进入睡眠被误判成"拔线"，于是内屏被点亮；或者唤醒后系统把内屏重置成亮的，策略失效。

---

## 这个工具怎么处理

| 场景 | 行为 |
|---|---|
| 接上外接屏 | 按你选定的策略处理内屏（见下节），不是无脑关 |
| **拔掉全部外接屏** | **1.5 秒内点亮内屏**，不看当前策略、不看角度，安全网优先 |
| 外接屏还在但**没有画面**（虚拟屏/镜像坏掉/只连了个空壳） | 可选的第二道安全网，勾上后同样会点亮内屏 |
| 外接屏进入息屏睡眠 | 不当作拔线，内屏不动，避免你离开电脑时被点亮 |
| 盖子是合着的 | **默认绝不点亮内屏**，交回系统原生 clamshell 行为 |
| 唤醒后系统重置了显示状态 | 按策略重新生效 |
| 退出 / ⌘Q / 注销 / `SIGTERM` | 先把内屏恢复再走 |
| 内屏被外部手段关掉（CLI、别的工具） | App 接管这个状态，拔线时照样会救回来 |

判定的关键点：**只把"真正在出画的物理屏"算作外接屏**。离线幽灵、`1x1` 占位屏、虚拟屏、镜像从屏都被排除，所以第 5 条那种坑不会再踩。

---

## 三档「接外屏时」策略

菜单里三选一，互斥：

| 策略 | 行为 | 适合谁 |
|---|---|---|
| **按开盖角度切换**（默认） | 读盖子真实角度：≥ 阈值（默认 100°）认为你在用内屏 → 点亮；≤ 阈值−5° → 关内屏 | 平常合盖挂外屏办公，掀开盖子就用内屏的人 |
| **接外屏后关闭内屏** | 外接屏稳定 1 秒后就关内屏，拔线靠安全网恢复 | 想"插上就只用一个屏"的人 |
| **不自动切换** | 完全不动手，内屏开关全交给你（⌘D / ⌘O） | 讨厌工具自作主张的人 |

角度策略带 **5° 回差 + 0.8 秒稳定判定**，手扶盖子或临界角度不会反复闪。
阈值菜单 30°–135° 可调（5° 步长），想"掀开就亮"调低，想"掀再大也别亮"调高。

手动 ⌘D / ⌘O 之后有 **5 分钟手动优先期**，期间自动策略不会立刻把你刚做的选择推翻。

---

## 安全网：不会把自己关在黑屏里

这是这个项目和普通"一键关内屏"最大的区别：

- **看门狗**：每 0.4 秒检查状态；"内屏是黑的 + 没有正在出画的物理外接屏 + 系统没在息屏"持续 1.5 秒后首次尝试点亮。仅内屏时同样尊重系统息屏，避免反复唤醒。CLI 与菜单栏进程通过共享配置锁互斥，配置进行中不重复提交，成功后等待 2 秒让状态稳定；失败按 2、4、8、16、30 秒退避重试（最长 30 秒），拔线后需要反向点亮时立即允许尝试，手动操作也可立即重试。
- **合盖保护写在最底层**：拦截点在真正执行"点亮内屏"的那一层，不管从菜单、快捷键还是命令行进来都拦得住。合盖检测读不到状态时按"开盖"处理——黑屏比多亮一块屏严重得多。
- **内屏 ID 三级兜底**：内屏被关掉后会从在线列表里消失，所以用能列出"已关闭显示器"的私有接口查，再退到缓存和常见值，每个候选都真的试一遍并校验结果。
- **退出即还原**：正常退出、注销、`SIGTERM` 都会先恢复内屏。

---

## 键盘背光 & 原彩显示

- **键盘背光跟随内屏有没有画面**：内屏不出画时把背光按住不亮（含抑制系统的闲置变暗和自动调节顶回来），内屏重新出画立刻交还系统控制。合盖时不接管（此时键盘本身不可用）。亮度原值会被记录，异常退出后下次启动补恢复。
- **原彩显示（True Tone）自动切换**：内屏在出画时开启，只用外屏时关闭，减少你在两个屏幕间来回看时的色温落差。

## 外接屏设置

菜单里可以直接改外接屏的**分辨率 / 刷新率 / 旋转**，以及通过 **DDC/CI** 调显示器自己的**亮度、对比度**等硬件控制。通过菜单或滑块调整显示模式、唯一外屏的亮度和对比度时，超时未确认会尝试自动还原。

- **亮度键**：默认开启，可在「设置 → 外接显示器」关闭。内屏关闭时，用键盘的亮度减、增键调节支持 DDC/CI 的外接主屏（每步 5%，下限 10%）。按键先通过系统 OSD 显示目标值，在后台合并连续操作、写入并回读。系统提示接口不可用时可能退回屏衡提示。硬件未确认时会提示失败并尝试还原。外接 Magic Keyboard 若只上报实体 F1/F2，请在外接显示器页打开「输入监控」，允许屏衡后重启或点「重试」。硬件监听只订阅 Apple 键盘的 F1/F2，不拦截原按键。若这些键用于其他快捷操作，可关闭此功能。避免同时启用多个亮度键工具。
- **刷新率**：切换普通分辨率与 HiDPI 时优先保留当前刷新率。在「设置 → 外接显示器 → 刷新率」可预览系统设置未列出的档位。「约」表示候选值来自 SkyLight，实际支持情况以切换回读为准。屏衡不会改写 macOS 的刷新率列表。

---

## 安装

到 [Releases](https://github.com/huangzx8090/DisplayToggle/releases/latest) 下载
`DisplayToggle-vX.Y.Z-macos-universal.zip`（Apple Silicon 与 Intel 通用），解压后把
`DisplayToggle.app` 放进 `~/Applications` 或 `/Applications`。

首次打开若被 Gatekeeper 拦下（未签名，ad-hoc），执行一次：

```bash
xattr -cr /Applications/DisplayToggle.app
```

或者右键 → 打开。

菜单栏图标：笔记本（不带斜杠）= 内屏在出画；带斜杠 = 内屏已关。

建议在菜单里打开 **开机自动启动**，否则重启后没有守护进程，拔线就没有安全网了。

## 原生设置窗口

从菜单栏点击 **设置…**，可集中调整显示策略、角度阈值、无画面恢复、
合盖保持、原彩和登录启动；设置与原菜单共用同一套状态与执行逻辑。
关闭设置窗口后，菜单栏应用继续运行。

“显示与策略”页中的 MacBook 示意随真实角度读数开合，底座保持固定。
合盖状态优先于滞后的角度读数；没有有效角度时明确显示不可用，
不会把中性示意姿态当成实际角度。动画遵循系统“减少动态效果”设置。
设备外观采用 akshatmittal 的现成 MacBook Pro 14 模型，使用原生 SceneKit
按需渲染，不另行绘制机身。模型、纹理及环境素材随应用离线打包。

“外接显示器”页列出后台已读取的分辨率、刷新率及硬件控制，
沿用原有预览、确认和还原保护；DDC 滑块在松开后才发送调整。
“通用与诊断”页提供登录启动、日志、诊断报告和更新入口。

### 工作区与控制中心

从程序坞启动或再次点按屏衡可打开设置。关闭设置窗口后菜单栏仍可用。登录启动使用 `--background`，不会主动显示设置。

左键点菜单栏图标打开控制中心，右键或按住 Control 点按展开原菜单。工作区首页也可以打开控制中心。点按排列图中的某块屏幕将鼠标移到其中心，顶部白线标记主屏。点「排列显示器」可前往系统设置，调整好后到场景编辑器记录排列。

- 「记住工作区」默认关闭。打开后按外接屏组合记录已读取的显示模式、亮度、色彩、内屏状态和排列。接回或唤醒时优先执行匹配的规则。已确认的接口关联可用于记忆匹配，无法唯一确认的设备不自动绑定。
- 滚动菜单栏图标调整外接主屏，内屏为主屏时选第一块可用外屏。「同步外屏亮度」可让亮度键和滚轮一起调整其他支持硬件亮度的外接屏。音量联动需开启媒体键监听，系统音量也可能随之改变。
- 支持 DDC 的外屏可尝试切换 DP、HDMI 输入或单独待机。仅在另一块独立屏幕可用时发送，操作前需要确认。接口编号使用常见 MCCS 值，显示器是否接受取决于型号和当前连接，必要时使用显示器实体按钮恢复。

### 自动化与桌面工具

在「自动化」中选择连接、唤醒、时间、供电变化、开盖角度、环境光、应用启动或全局快捷键。规则可附加外屏和接电条件。相同事件执行第一条匹配规则，设备忙时跳过。应用退出时可指定恢复场景，默认尝试恢复启动前采集的显示配置。每天定时仅在应用运行且系统唤醒时生效。光照规则依赖可用的环境光读数，跨过阈值后冷却 30 秒。

全局快捷键可选 ⌥⌘、⌃⌥ 或 ⇧⌘ 配数字 1–9，直接打开控制中心、切换内屏、调整外屏亮度或刷新率、找回窗口、恢复布局，也可绑定场景。发生键位冲突时请换一个组合。

桌面工具支持软件调暗和暖色覆盖、限时保持唤醒、隐藏指定应用、保存及恢复窗口布局。隐藏应用不会阻止通知、重新打开窗口或系统录屏。窗口操作需要辅助功能权限，仅处理可访问的普通窗口，按应用标识和窗口顺序匹配。窗口顺序变化、跨空间、全屏、最小化和应用自身尺寸限制可能影响还原。保存的布局不含窗口标题。

导出 JSON 包含场景、场景引用的布局和自动化规则，可能包含设备标识、应用标识和色彩文件路径。导入时校验、确认再替换，导入的规则默认关闭，可恢复导入前副本。系统权限、独立的工作区记忆、未绑定场景的窗口快照和显示器本身的 ICC 文件不随备份迁移。

### 场景预设

在 **设置 → 场景预设** 中从当前设置或日间、夜间模板新建。为每块显示器选择
要保存的硬件亮度和色彩描述文件，保存后可从设置页或菜单栏直接应用。
可同时指定外屏分辨率和刷新率、内屏状态、主屏和排列、桌面柔光、防休眠和隐藏的应用。需要恢复窗口时，先在工作区保存布局，再在场景编辑器勾选。保存预设不会立即切换，应用时按当前硬件重新匹配模式。唯一外屏更改模式仍需在预览期内确认。

换接口后优先识别已关联的 UUID。旧预设或序列号为 0 的外屏首次遇到新接口时，
请核对名称后选择「关联此接口」。应用时确认的关联会同步给使用原 UUID 的其他预设。
多个候选无法区分时会跳过，可在编辑中移除离线目标并选择当前设备。

硬件亮度使用 Mac 内屏或外屏 DDC/CI 可读写的控制。色彩选项使用支持
ICC 的外接显示器及系统已安装的显示描述文件。应用时按设备匹配，
当前不可用的显示器会被跳过并列在结果中。调整唯一可用外屏的硬件亮度时，
请在预览提示出现后确认保留，超时将尝试还原。

也可以直接打开应用并显示设置窗口：

    open /Applications/DisplayToggle.app --args --settings

## 更新

- 菜单里有 **检查更新…（v当前版本）**，会拉取 GitHub 最新 Release；
- 启动后如果距上次检查超过 24 小时，会静默检查一次，有新版本才弹窗；
- 弹窗里会列出**这个版本改了什么**（Release 说明），确认后自动下载、校验包标识，
  然后由一个独立脚本完成替换：**旧版本先备份，新版本启动失败会自动回滚**，不会把自己更新成砖头；
- 更新源可以在 `Updater.swift` 的 `repository` 里改成自己的 fork。

从源码构建（需要 Xcode Command Line Tools）：

```bash
git clone https://github.com/huangzx8090/DisplayToggle.git
cd DisplayToggle
./build.sh
cp -R build/DisplayToggle.app ~/Applications/
xattr -cr ~/Applications/DisplayToggle.app
open ~/Applications/DisplayToggle.app
```

构建脚本支持自定义包标识与版本号：

```bash
DISPLAYTOGGLE_BUNDLE_ID=com.example.mine DISPLAYTOGGLE_VERSION=2.0.0 ./build.sh
```

命令行入口（可选）：

```bash
cat > ~/.local/bin/displaytoggle <<'EOF'
#!/bin/bash
exec "$HOME/Applications/DisplayToggle.app/Contents/MacOS/DisplayToggle" "$@"
EOF
chmod +x ~/.local/bin/displaytoggle
```

```bash
displaytoggle status      # 内屏开关 / 外接屏数量 / 盖子状态
displaytoggle on|off|toggle
displaytoggle lid         # 只读合盖状态
displaytoggle lid-angle   # 盖子角度
displaytoggle true-tone   # 原彩状态
displaytoggle diagnose    # 拓扑与判定详情
displaytoggle hidpi-list  # 可用显示模式
displaytoggle ddc-status  # 显示器硬件控制支持情况
```

---

## 已知限制与风险

- **依赖多个 macOS 私有接口**：`SkyLight`（`SLSConfigureDisplayEnabled` / `SLSGetDisplayList`）、`CoreBrightness`（键盘背光）、`I2C`（DDC/CI）。系统大版本升级后可能失效，行为以实测为准。
- **不是 App Store 分发**，使用 ad-hoc 签名，首次运行需要 `xattr -cr` 或右键打开。
- **合盖保护默认开启**：合盖状态下内屏不会亮，除非在菜单里显式打开「合盖时保持内屏点亮」。
- **显示器 ID 不稳定**：重新插拔、换线、分辨率变化都会让 ID 变化，代码里所有缓存都只作为兜底，不做唯一依据。
- 角度传感器依赖 Apple 的 HID Feature Report，非 Apple 设备或传感器不可用时角度策略会暂停，不会偷偷降级成别的策略。

## 开发与测试

```bash
tests/run.sh          # 纯逻辑单测（策略、协议解析、模式目录等），不需要 GUI
```

调试开关（都会写日志到 `~/Library/Logs/DisplayToggle.log`）：

```bash
DT_DEBUG=1 <app>/Contents/MacOS/DisplayToggle     # 日志同时输出到 stderr
DT_DEV=1  <app>/Contents/MacOS/DisplayToggle      # 打开下面这些伪造钩子
```

只有在 `DT_DEV=1` 时才生效的自测钩子：

```bash
touch /tmp/dt_no_external                 # 假装外接屏消失了（验证拔线自动恢复）
DT_FAKE_LID=closed|open|unknown ...       # 假装合盖状态
DT_FAKE_LID_FILE=/tmp/dt_lid ...          # 从文件读合盖状态，可动态改
DT_FAKE_ANGLE=120 ...                     # 假装盖子角度
```

## 目录结构

```
main.swift              菜单栏 App、状态机、CLI、旧版本迁移
SettingsModel.swift     设置窗口状态与动作桥接
SettingsWindow.swift    原生设置窗口、策略及外接屏控件
LidGeometry.swift       角度读数展示规则与原素材旋转校准
LidIllustration.swift   原生 SceneKit 模型、材质和开合动画
Assets/MacBook/         第三方设备模型、原始纹理、摄影棚环境和来源清单
tools/prepare-macbook.swift 固定版本的原模型转换工具（非应用运行代码）
Updater.swift           GitHub Release 检查 / 下载 / 原子替换
Version.swift           版本号比较
DisplayPolicy.swift     三档外屏策略定义
AnglePolicy.swift       角度判定（回差 + 稳定）
LidAngle.swift          盖子角度传感器
KeyboardBacklight.swift CoreBrightness 桥接与背光保持
HiDPI.swift             显示模式读取 / 切换
DeskCoordinator.swift   场景触发、工作区记忆与备份
DeskServices.swift      窗口、显示排列、快捷键与电源服务
DeskViews.swift         工作区、自动化和控制中心界面
WorkspacePolicy.swift   规则条件、布局和备份校验
SystemHUD.swift / .h    系统亮度提示桥接（私有接口）
DDCService.swift        DDC/CI 硬件控制
DDCProtocol.swift       DDC 报文编解码
TrueToneService.swift   原彩切换
build.sh                构建 .app（swiftc + iconset + Info.plist）
tests/                  纯逻辑单测
.github/workflows/      CI 与 tag 触发的自动发布
```

## 许可与致谢

MIT，见 [LICENSE](LICENSE)。

设置窗口的设备模型 **2021 Macbook Pro 14" (M1 Pro / M1 Max)** 由
[akshatmittal](https://sketchfab.com/3d-models/2021-macbook-pro-14-m1-pro-m1-max-f6b0b940fb6a4286b18a674ef32af2d3)
创作，采用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)；
已转换资源格式、设置铰链并调整屏幕材质。摄影棚环境来自 Poly Haven 的
[Studio Small 09](https://polyhaven.com/a/studio_small_09)，采用 CC0。
完整署名、改动说明和许可证见 [THIRD_PARTY_LICENSES/MacBook-ATTRIBUTION.md](THIRD_PARTY_LICENSES/MacBook-ATTRIBUTION.md)。
这些第三方美术资源不适用本项目代码的 MIT 许可，不作为本项目原创源程序。

角度读取参考 [LidAngleSensor](https://github.com/samhenrigold/LidAngleSensor)；
键盘背光桥接与抑制状态处理参考 [Dim Keys](https://github.com/dmartoon/MacBook-Keyboard-Backlight-Limiter) 与
[LidSleepToggle](https://github.com/Sufxx/LidSleepToggle)；
DDC/CI 协议实现参考 [AppleSiliconDDC](https://github.com/waydabber/BetterDisplay) 与
[Hammerspoon](https://github.com/Hammerspoon/hammerspoon)。
各自的 MIT 许可原文保存在 `THIRD_PARTY_LICENSES/`。

## 诊断报告

菜单中的“导出诊断报告…”可保存当前显示拓扑、内外屏活动/息屏状态和应用版本；报告不包含显示器序列号、个人目录或日志正文。也可从应用可执行文件运行 `diagnose-json` 输出同样的 JSON。该命令只读取状态，不执行显示配置、旧版本迁移或键盘背光操作。
