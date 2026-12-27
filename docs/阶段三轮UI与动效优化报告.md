# 物迹（SpotBox）第三轮卡片交互与界面动效专项优化报告

- 项目：WuUJI（物迹 / SpotBox）
- 技术栈：HarmonyOS NEXT、ArkTS、ArkUI
- 优化范围：长按动画卡顿、首页收纳处/收纳盒折叠式卡片、底部 Dock 胶囊对齐
- 保留项：原有 80 项单元测试、暖色系视觉风格、编辑/移动/排序/NFC/备份等业务功能
- 报告依据：本轮实际源码、`hvigorw` 单元测试结果文件与 `assembleHap` 构建记录

## 一、优化结果概览

| 优化项 | 状态 | 验证结果 |
| --- | --- | --- |
| 卡片长按动画节奏、触觉反馈与关闭释放 | 已完成代码实现 | 编译通过；时长纯规则单测通过；真机流畅度与触觉待验证 |
| 收纳处/收纳盒折叠式卡片与状态持久化 | 已完成代码实现 | 折叠规则单测通过；UI 展开动画、恢复与重启持久化待真机验证 |
| 底部 Dock 胶囊实际测量对齐 | 已修复 | 对齐公式/缩放中心/窗口变化单测通过；真机多尺寸/横屏/分屏待验证 |
| 单元测试与 HAP 构建 | 已完成 | 84 项单测全部通过；HAP 构建成功 |

当前没有连接的可调试设备（`hdc list targets` 返回 `[Empty]`），因此所有依赖真机渲染、触觉、系统设置及手势的验收项均标记为**待验证**。

## 二、实际修改文件清单

### 新增文件

| 文件 | 说明 |
| --- | --- |
| `entry/src/main/ets/common/CollapseRules.ets` | 折叠状态纯规则：ID 数组 JSON 编解码容错、去重、按唯一 ID 切换/展开、数量上限保护。 |
| `entry/src/main/ets/services/HomeViewPrefsService.ets` | 使用 Preferences 持久化收纳处/收纳盒展开 ID，应用重启恢复上次折叠状态；读写失败安全降级。 |
| `entry/src/main/ets/common/InteractionTimingRules.ets` | 第三轮交互动效时长/缩放/折叠区间纯常量规则，便于单测与报告核对。 |
| `entry/src/main/ets/components/SpaceCardItem.ets` | 可折叠收纳处卡片组件：紧凑摘要、独立展开箭头、垂直子卡片层级、长按菜单、NFC/编辑/新建入口。 |
| `entry/src/test/StageThreeUiRules.test.ets` | 第三轮新增 4 项规则测试（折叠状态、Dock 对齐、Dock 响应式宽度、动效时长/预览高度）。 |

### 修改文件

| 文件 | 主要修改 |
| --- | --- |
| `entry/src/main/ets/common/Motion.ets` | 调整长按动画参数；新增即时触觉反馈、折叠动画与折叠内容转场、减弱动效即时呈现支持。 |
| `entry/src/main/ets/common/CardMenuRules.ets` | 折叠收纳盒长按预览最小可读高度；新增 `DockAlignmentRules` 对齐纯规则。 |
| `entry/src/main/ets/components/CardContextMenuOverlay.ets` | 长按悬浮层动画节奏重构、菜单整体淡入上移、同步退出释放、背景模糊透明度过渡、减弱动效无延迟。 |
| `entry/src/main/ets/components/BoxCardItem.ets` | 重写为可折叠收纳盒卡片：折叠摘要 / 展开贴纸预览与备注统计 / 独立箭头 / 主体进入详情 / 长按触觉。 |
| `entry/src/main/ets/components/StickerCardItem.ets` | 长按触发即时轻触觉反馈，保持按压缩放由悬浮层接管视觉。 |
| `entry/src/main/ets/pages/Index.ets` | 首页改用可折叠 `SpaceCardItem`；展开状态加载/切换/持久化；Dock 轨道/按钮/中央 NFC 槽实际测量与胶囊对齐计算。 |
| `entry/src/main/module.json5` | 增加 `ohos.permission.VIBRATE` 权限供长按轻触觉反馈使用。 |
| `entry/src/test/List.test.ets` | 注册第三轮规则测试，保留原有 80 项测试。 |

## 三、长按动画优化

### 1. 实现方式

- **按压反馈**：卡片按下立即缩放至 0.97，时长由 130ms 缩短为 80ms；长按触发时保持按压反馈直至抬手，不提前弹回。
- **触觉反馈**：长按识别成功即时调用 `Motion.cardLongPressHaptic()`（12ms 轻振动，`usage: touch`），失败静默忽略，不阻塞菜单打开。
- **独立悬浮层**：继续由 `CardContextMenuOverlay` 全屏覆盖层渲染；预览直接复用原卡片 `CardMenuTarget` 数据及既有的贴纸文件 URI，不查询数据库、不重新加载贴纸资源、不重建底层列表。
- **属性动画**：预览层使用 `scale`、`translate`、`opacity`；菜单层使用 `opacity`、`translate（y: 8→0）`；背景层固定 `BlurStyle.Thin` 模糊半径，仅通过遮罩层透明度做柔和淡入淡出，未叠加多个模糊层。
- **重叠节奏**：卡片浮起与背景模糊同时 180ms；菜单延迟 20ms 启动、持续 160ms，与浮起同时结束（总计约 180ms，不逐项等待）；移除了逐项错峰行动画。
- **关闭与释放**：点击空白或返回键时模糊层、菜单与预览同步 200ms 退出，预览沿原卡片位置（含让位平移与等比缩小计算）平滑回位；`onFinish`/兜底定时器只执行一次释放状态并通知父页面销毁悬浮层；关闭过程中重复点击被忽略；退出中再次打开可从当前视觉状态平滑接续进入。
- **减弱动效**：`Motion.reduced()` 下跳过进入/退出过渡与等待定时器，立即呈现完整菜单、模糊遮罩与预览；关闭时直接结束并释放。

### 2. 动画参数

| 阶段 | 参数 | 时长/数值 |
| --- | --- | --- |
| 按压反馈 | `CARD_PRESS_SCALE` / `CARD_PRESS_MS` | 0.97 / 80ms |
| 长按触发 | `Motion.cardLongPressHaptic()` | 即时，12ms 振动 |
| 卡片浮起 | `CARD_POP_MS` / `CARD_PREVIEW_POP_SCALE` | 180ms / 1.02 |
| 背景模糊 | `CARD_MENU_BACKDROP_MS` | 180ms（固定模糊半径，透明度过渡） |
| 操作菜单 | `CARD_MENU_ENTER_MS` / `CARD_MENU_START_DELAY_MS` | 160ms / 延迟 20ms（与浮起同时结束） |
| 菜单位移 | `CARD_MENU_ENTER_OFFSET_Y` | 8vp → 0（轻微上移） |
| 关闭菜单 | `CARD_MENU_EXIT_MS` / `cardMenuExitAllDuration()` | 200ms（模糊/菜单/预览同步） |
| 菜单预览高度 | `COMPACT_BOX_PREVIEW_HEIGHT` | 折叠收纳盒预览最小 148vp |

### 3. 性能检查（代码层面）

- 长按入口 `openSpaceMenu` / `openBoxMenu` 仅读取内存中的 `BoxSummary`/`SpaceWithBoxes`，无数据库查询、无文件读取。
- 悬浮层贴纸 Image 复用既有 `stickerUri`，依赖系统图片缓存；菜单行无逐项错峰动画与多余状态更新。
- 动画期间仅更新 `scale/translate/opacity` 相关状态，不修改列表数据结构；预览内部使用固定宽高与绝对定位，不触发布局重新计算。
- 背景仅保留一个固定半径模糊层；低性能设备与减弱动效下关闭模糊，退化为轻量遮罩。
- 关闭动画结束或组件消失时统一清除进入/菜单/退出定时器并释放 `mounted/scrimAlpha/previewAlpha/menuShown/pressedAction` 状态。

## 四、收纳处与收纳盒折叠式卡片

### 1. 收纳处卡片

- 折叠态：紧凑展示收纳处图标、名称、`N 个收纳盒 · M 件物品`、临期数量徽标、NFC 绑定状态（已绑定绿色 NFC 胶囊 / 未绑定灰色 NFC 入口）、编辑、+盒与展开指示箭头。
- 展开态：保留摘要头部，下方以 0.5vp 分隔线及垂直子卡片列表展示所属收纳盒，保持明确父子层级；支持多个收纳处/收纳盒同时展开。
- 交互：点击独立箭头或标题区域切换展开/折叠；NFC、编辑、+盒按钮保持独立点击；长按继续打开统一卡片菜单；NFC/扫码定位收纳处时自动展开并持久化。

### 2. 收纳盒卡片

- 折叠态：单行紧凑布局展示编号、名称、物品数、临期状态（`X 临期` 或 `无临期`）、NFC 状态（`NFC` 或 `未绑NFC`）、编辑入口与独立展开箭头。
- 展开态：额外展示收纳位置备注、物品与临期统计、NFC 绑定状态、物品贴纸预览（复用 `previewStickers` 文件 URI）、`进入详情` 入口。
- 交互：点击卡片主体或“进入详情”进入原有详情页；点击独立箭头切换展开/折叠；长按继续触发操作菜单；展开状态下移动、编辑、排序后按唯一 ID 保留展开状态。

### 3. 折叠动画与状态管理

- 展开/折叠时长统一为 **240ms**（`Motion.COLLAPSE_MS`，落在 220–280ms 设计区间；低性能设备按 85% 缩短，减弱动效 0ms）。
- 箭头使用 `chevron_down`，展开时同步旋转 180°（`Motion.collapseArrowAnimation()`）。
- 子内容通过 `Motion.collapseTransition()` 做透明度 0→1 与轻微位移（-6vp→0），父页面用 `animateTo(Motion.collapseAnimation())` 包裹状态切换，让下方卡片平滑让出空间或向上收拢。
- 纯规则 `CollapseRules` 以唯一 ID 数组管理展开状态，返回新数组支持连续快速切换；`HomeViewPrefsService` 将收纳处与收纳盒展开 ID 分别写入 `spotbox_home_view_prefs` 的 `expanded_space_ids_v1` / `expanded_box_ids_v1`，应用重启时在 `aboutToAppear` 恢复。
- 返回首页、切换 Dock、编辑卡片、移动位置、拖拽排序等操作均不重置展开数组，仅修改界面展示状态，不触碰数据库结构、排序字段与父子关系。

## 五、底部 Dock 胶囊对齐修复

### 1. 根本原因

- 旧实现仅根据 Dock 外容器宽度减固定 padding 后等分估算槽位，胶囊垂直位置未按按钮中心计算（胶囊默认贴在 Stack 顶部），且水平中心依赖估算槽宽，实际布局存在内边距/中央 NFC 槽/窗口变化误差。
- 胶囊缩放未显式指定以中心为原点，缺少对实际按钮矩形的测量与窗口尺寸变化后的重新计算。

### 2. 修复实现

- 在 Dock 轨道 Stack、中央 NFC 槽及 4 个 `NavItem` 根节点设置稳定 ID，并通过 `onAreaChange` 记录全局矩形：
  - `dock_track_area`：轨道实际位置与宽高；
  - `dock_center_slot`：中央 NFC 入口实际位置与宽度；
  - `dock_nav_0` ～ `dock_nav_3`：每个按钮实际宽高与位置。
- `Index.applyDockMetrics()` 将按钮矩形换算到轨道局部坐标系，计算每个按钮中心：
  - `胶囊左坐标 = 按钮中心 X - 胶囊宽度 / 2`；
  - `胶囊上坐标 = 按钮中心 Y - 胶囊高度 / 2`；
  - 左窗格原点为轨道 0，右窗格原点为中央 NFC 槽实际右边缘；窗格宽度由实际测量得到，左右对称；
  - 胶囊宽度取 4 个实际按钮最小宽度经 `DockAlignmentRules.pillWidthForSlot` 统一推导，所有 Tab 保持统一视觉宽度、高度（48vp）、圆角（24vp）。
- 胶囊左右窗格各自绑定独立的位移/缩放/透明度状态；缩放显式指定 `centerX: '50%'`、`centerY: '50%'`；拉伸结束后准确回到目标按钮中心。
- 窗口尺寸/横屏/分屏变化触发轨道或按钮 `onAreaChange` 后自动重新计算指标并即时校准胶囊位置；安全区由外层 Dock 容器 padding 承载，测量与计算均在轨道局部坐标系内完成，避免安全区导致整体偏移。
- 保留同侧连续滑动、跨 NFC 原胶囊收缩淡出/目标胶囊平滑出现、快速切换弹簧衔接的 Telegram 风格切换动效与现有布局、临期角标与 NFC 入口。

### 3. 对齐纯规则

`CardMenuRules.ets` 新增 `DockAlignmentRules`：`centerX/centerY`、`pillLeft/pillTop`、`pillWidthForSlot`、`paneOrigin`、`localPillLeft`、`scaledCenterX`、`horizontallyCentered`、`uniformVerticalCenter`，页面实际调用来计算胶囊宽度与局部坐标，并由单元测试覆盖。

## 六、测试结果

### 1. 执行命令

```powershell
$de="$env:LOCALAPPDATA\Programs\DevEco Studio"
$env:DEVECO_SDK_HOME="$de\sdk"
$env:JAVA_HOME="$de\jbr"
$env:PATH="$env:JAVA_HOME\bin;$de\tools\node;$de\tools\hvigor\bin;"+$env:PATH
& "$de\tools\hvigor\bin\hvigorw.bat" --mode module -p module=entry@default -p product=default test --no-daemon
```

### 2. 结果

- 构建输出：`hvigor BUILD SUCCESSFUL in 23 s 10 ms`
- 结果文件 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`：

```text
Tests run: 84, Failure: 0, Error: 0, Pass: 84, Ignore: 0
```

- 原有 80 项测试全部保留并通过（LocalUnit 3、BackupRules 24、DeletionRules 23、SortOrderRules 7、InteractionRules 5、StageTwoDataCompat 6、StageTwoFixRegression 11）。
- 新增 4 项测试（`StageThreeUiRules`）：
  1. `collapseStateRoundTripsDeduplicatesAndTogglesById`：折叠状态 JSON 往返/去重/异常数据安全处理、按 ID 独立切换与快速连续切换。
  2. `dockPillCentersAlignWithMeasuredButtonRectsInLocalCoordinates`：基于实际按钮矩形计算胶囊中心、左右窗格局部原点、统一垂直中心、拉伸中心不变。
  3. `dockPillWidthIsUniformAndRecalculatedForResizedWindow`：统一视觉宽度、窗口变化后中心重算、小宽度安全处理。
  4. `thirdRoundTimingMatchesDesignAndStagesOverlap`：长按 80/180/160/180/200ms 参数、重叠进入终态一致、折叠时长区间与折叠收纳盒预览最小高度。

## 七、HAP 构建结果

- 命令：`hvigorw.bat --mode module -p module=entry@default -p product=default assembleHap --no-daemon`
- 结果：`hvigor BUILD SUCCESSFUL in 1 min 20 s 400 ms`（33 tasks：29 executed，4 up-to-date），退出码 0。
- 产物（`entry/build/default/outputs/default/`，2026-12-19 08:56 生成）：
  - `entry-default-signed.hap`：5,183,992 bytes
  - `entry-default-unsigned.hap`：5,107,548 bytes
- 编译无错误；仅见项目既有 ArkTS 警告（异常处理提示、2in1 不可用 API 提示等）。

## 八、真机验收与待验证事项

已执行设备检查：`hdc list targets` 输出 `[Empty]`，当前无可用真机/模拟器，以下项目均**未执行真机实测，标记为待验证**：

1. 连续长按并关闭卡片菜单 20 次：响应速度、掉帧、悬浮层节点释放、状态无残留。
2. 大量贴纸图片场景下长按动画流畅度（含折叠/展开收纳盒卡片预览）。
3. 连续快速展开、折叠多个收纳处及收纳盒：高度展开/收拢动画是否连续、箭头 180° 旋转、透明度过渡、下方卡片让位是否平滑。
4. 展开状态下移动、编辑、拖拽排序卡片后折叠状态保留及数据/层级正确。
5. 快速切换所有 Dock 页面（同侧、跨 NFC、连续快速切换）胶囊对齐、残影、抖动、二次跳动。
6. 不同屏幕尺寸、横屏、分屏、折叠屏下 Dock 胶囊对齐与安全区处理，以及窗口尺寸变化后重算准确性。
7. 从二级页面返回后的折叠状态与首页滚动位置保留。
8. 系统减弱动效模式下长按菜单立即呈现、折叠切换无动画延迟及低性能设备降级表现。
9. 长按触觉反馈在真机上的实际效果及 `ohos.permission.VIBRATE` 授权表现。
10. 应用重启后 Preferences 中展开状态恢复（需真机/模拟器实际进程重启验证）。

## 九、仍然存在的问题与风险说明

1. **折叠高度动画依赖 ArkUI 运行时**：当前采用 `animateTo` 包裹展开状态切换，子内容配合 `TransitionEffect` 透明度/位移转场；具体高度插值流畅度与是否出现轻微跳动需真机确认，如个别设备仍有跳变，可在实机上按测量内容高度进一步改为显式高度动画。
2. **Dock 实际测量依赖 `onAreaChange` 上报值**：已在本地按 vp 局部坐标完成规则测试与 HAP 编译，但分屏/折叠屏切换时的回调时序、单位与首帧对齐仍需真机观察；当前逻辑在未完成测量前保留估算回退，测量完成后自动校准。
3. **触觉反馈**：`vibrator.startVibration` 已处理异常与权限声明，实际设备振动马达差异及权限弹窗/静默策略待真机验证。
4. **长按背景模糊性能**：单层固定模糊与透明度过渡已实现，但大量贴纸长按的帧率仍需真机性能工具（如 DevEco Profiler）确认；低性能/减弱动效走无模糊降级路径。
5. **偏好持久化**：展开状态读写通过 Preferences 服务实现并编译通过，崩溃/强杀后 flush 落盘时机及重启恢复需真机验证。