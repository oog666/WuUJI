# 物迹（SpotBox）第三轮 UI 与动效专项修复报告

- 项目：WuUJI（物迹 / SpotBox）
- 平台：HarmonyOS NEXT、ArkTS、ArkUI
- 修复范围：Dock 胶囊实际渲染对齐、父子卡片手势冲突、折叠卡片数据刷新、长按浮起/回位动画、折叠状态持久化
- 保留项：折叠式卡片、长按菜单、Dock 动效、原有暖色系设计与编辑/移动/排序/NFC/备份等业务功能
- 报告依据：本轮实际修改代码、单元测试结果文件与 HAP 构建日志

## 一、修复结果总览

| 问题 | 根本原因 | 修复结果 | 验证情况 |
| --- | --- | --- | --- |
| Dock 胶囊垂直偏移约 9vp | 胶囊窗格 `Stack` 使用 `Alignment.Start` 已执行垂直居中，又叠加 `dockPillTopY()` 下移，造成重复偏移 | 全部改为 `Alignment.TopStart`，统一按实测局部坐标定位，消除重复居中计算，增加渲染位置诊断与规则测试 | 规则单测通过（中心偏差 ≤1vp）；真机渲染/横屏/窄窗待验证 |
| 父子卡片手势冲突 | 收纳处整个外层容器绑定按压缩放、长按与右键菜单，展开后的子收纳盒手势会向上冒泡/竞争 | 收纳处手势仅绑定顶部摘要区域；收纳盒独立管理摘要与展开内容区域手势；编辑/组件/NFC/箭头均为独立兄弟事件区域 | HAP 编译通过；交互流真机待验证 |
| 同级收纳盒变化首页不刷新 | 外层 `ForEach` Key 未包含子收纳盒内容与顺序；盒数与物品总数不变时复用旧组件 | 新增 `CardRefreshRules`，外层 Key 覆盖子收纳盒完整快照、顺序与排序/贴纸/临期字段；内层 ForEach 共用同一稳定 Key | 新增 Key 回归测试通过；真机刷新体验待验证 |
| 长按浮起/回位跳动 | 旧动画仅按宽度算缩放、按左上角差值算位移，折叠摘要与预览高度不同产生跳动 | 改用原始触发矩形与预览矩形中心差计算位移，宽高分别缩放且缩放原点为预览中心；紧凑摘要预览、贴纸延迟解码、布局缓存与动画令牌 | 几何规则测试通过；真机动画流畅度待验证 |
| 折叠持久化频繁写盘 | 每次展开/折叠同步编码并分别写入两类偏好，可能与动画争抢主线程 | 380ms 防抖合并，按收纳处/收纳盒独立 dirty 标记只写变化项；页面隐藏/组件销毁/应用后台立即 flush；加载后清理无效 ID | 规则测试通过；真机重启恢复/后台落盘待验证 |

## 二、各项修复实现

### 1. P1：彻底修复 Dock 椭圆对齐

**涉及文件**：`Index.ets`、`CardMenuRules.ets`、`Motion.ets`

- `FloatingBottomDock` 中轨道外层 Stack、左侧裁剪窗格、右侧裁剪窗格统一由 `Alignment.Start` 改为 `Alignment.TopStart`，以容器左上角为定位原点。
- `dockPillTopY()` 统一使用 `DockAlignmentRules.pillTop(实测按钮垂直中心, Motion.dockPillHeight())`；胶囊高度与圆角改由 `Motion.dockPillHeight()=48`、`Motion.dockPillRadius()=24` 提供，消除原先垂直居中 + 位移的重复计算。
- 胶囊水平继续使用测量后的轨道局部坐标：
  - 左窗格局部 X = 按钮轨道中心 X − 胶囊宽度 / 2；
  - 右窗格局部 X = 按钮轨道中心 X − 右窗格原点 X − 胶囊宽度 / 2；
  - 右窗格原点与左右窗格宽度来自中央 NFC 槽及轨道实际测量值。
- 保留左右窗格独立位移、缩放、透明度、裁剪及跨 NFC 收缩/出现逻辑；缩放中心固定 `50% / 50%`，拉伸与回落过程中胶囊中心不偏移。
- 窗口/横屏/安全区变化由轨道、按钮、中央槽 `onAreaChange` 重新测量并校准。
- `DockAlignmentRules` 新增 `renderedCenterX/renderedCenterY`、`maxHorizontalDeviation`、`maxVerticalDeviation`、`withinAlignmentTolerance`，用于校验 TopStart 渲染后的胶囊中心与按钮中心偏差不超过 1vp。
- `Index.applyDockMetrics()` 校准后延迟 32ms 通过 `getComponentUtils().getRectangleById` 读取 `dock_pill_left/right` 与当前 `dock_nav_i` 的渲染矩形，偏差超过 `Motion.dockAlignmentTolerance()=1vp` 时输出诊断警告；诊断定时器在页面销毁时清理。

### 2. P1：修复父子卡片长按手势冲突

**涉及文件**：`SpaceCardItem.ets`、`BoxCardItem.ets`、`Index.ets`

- `SpaceCardItem`：
  - 移除整个外层卡片的 `onTouch`、`onMouse`、`LongPressGesture` 与按压缩放；
  - 仅顶部摘要主区域绑定 `onTouch`、`onMouse`、`LongPressGesture`，按压 0.97 缩放也仅作用于摘要区域；
  - 独立箭头、NFC、编辑、`+ 盒` 均作为摘要区域的兄弟节点，拥有独立点击处理，不参与摘要长按判定；
  - 长按使用 `space_summary_<id>` 实测矩形回调 `onLongPressSpace`，不再把整个展开容器作为动画起点；
  - `onRectChange` 同样上报摘要区域矩形。
- `BoxCardItem`：
  - 移除整个外层卡片手势；主体摘要区域与展开内容区域分别绑定按压/长按/右键手势，各自记录触发区域矩形（`box_header_<id>` / `box_detail_<id>`）；
  - 折叠箭头与 `···` 编辑按钮为独立兄弟事件区域，直接执行切换/编辑；
  - 长按回调传递实际触发区域矩形，折叠态即为紧凑摘要区域；
  - 外层仅保留按压缩放、阴影和容器样式。
- 滑动取消按压：两组件在 `TouchType.Move` 超过 `CARD_LONG_PRESS_MOVE_VP` 或 `TouchType.Cancel`/`Up` 时立即取消按压态并阻止长按触发；`longPressFired` 仅用于拦截长按后补发的点击。
- 由于收纳处手势不再覆盖展开区域，展开后的收纳盒子卡片手势不会与父级竞争，单次长按只触发目标卡片。

### 3. P1：修复折叠卡片数据刷新遗漏

**涉及文件**：`CardRefreshRules.ets`（新增）、`Index.ets`、`SpaceCardItem.ets`

- 根因：`Index.spaceRenderKey()` 仅包含收纳处自身字段、盒数量与物品总数，未包含子收纳盒内容快照与顺序；当盒数量、物品总数不变但名称、排序、贴纸或临期状态变化时，外层 `ForEach` 复用旧组件并持有旧 `@Prop space`。
- 新增 `CardRefreshRules`：
  - `boxFingerprint()` 覆盖收纳盒 `id/sortOrder/updatedAt/name/codeLabel/colorTag/locationNote/nfcBoundAt/itemCount/alertCount/previewStickers`；
  - `spaceChildFingerprint()` 按当前顺序拼接全部子收纳盒快照；
  - `spaceKey()` 在收纳处自身字段与焦点状态之外拼接 `spaceChildFingerprint()`。
- `Index.spaceRenderKey()`、`boxRenderKey()` 与 `SpaceCardItem` 内层 `ForEach` 均改用 `CardRefreshRules`。
- 未变化收纳处的 Key 保持稳定继续复用；仅内容变化的收纳处重新构建，内层 ForEach 按完整盒子 Key 只更新受影响收纳盒子卡片。
- 展开状态仍由 `Index.expandedSpaceIds/expandedBoxIds` 按 ID 独立维护，不随卡片重建丢失；首页滚动位置由 `homeScroller` 与 `homeScrollY` 保留。

### 4. P2：进一步优化长按浮起与回位动画

**涉及文件**：`CardContextMenuOverlay.ets`、`CardMenuRules.ets`、`Motion.ets`、`Types.ets`、`Index.ets`、`BoxDetailPage.ets`

- **统一动画坐标**：
  - `CardMenuRules.previewTransform()` 根据原始触发矩形与目标预览矩形计算：
    - `offsetX = 原始中心 X - 预览中心 X`，`offsetY = 原始中心 Y - 预览中心 Y`；
    - `scaleX = clamp(原始宽 / 预览宽)`，`scaleY = clamp(原始高 / 预览高)`；
  - 预览层外层负责 `position + translate`，内层固定预览尺寸并以 `centerX/centerY: 50%` 缩放，确保宽高比例差异与缩放原点处理一致；
  - 关闭时还原同一组中心位移与宽高比例，准确回到原始触发矩形。
- **预览内容**：
  - 新增 `CompactBoxPreview`：折叠收纳盒或小窗口下优先展示编号、名称、临期状态、NFC 状态、位置备注、物品数与贴纸摘要，避免内容溢出；
  - `CardMenuTarget` 新增 `imageWarm` 标记：展开收纳盒与物品卡片贴纸已呈现直接复用；折叠收纳盒未缓存贴纸，在浮起动画完成后（约 180ms + 20ms 兜底）再设置 `imageReady=true` 加载图片；
  - 空间预览、展开收纳盒预览、物品预览保持原视觉体系，并补充临期文字等摘要信息。
- **渲染开销**：
  - 菜单项数组与布局在 `prepareInteractionCache()` 中一次计算，整次交互复用，不在 build/进入/退出重复计算；
  - 保持单层固定 `BlurStyle.Thin` 模糊，仅遮罩透明度过渡；
  - 动画主要更新 `translate/scale/opacity`；
  - 新增单调递增 `motionToken` 作为进入/退出动画版本令牌，所有定时器与 `animateTo.onFinish` 均校验令牌，旧退出/进入回调不会关闭新打开菜单；
  - 减弱动效模式下跳过定时器与过渡，立即呈现完整菜单/预览/模糊，关闭时立即释放。

### 5. P2：优化折叠状态持久化

**涉及文件**：`HomeViewPrefsService.ets`、`CollapseRules.ets`、`Index.ets`、`EntryAbility.ets`

- `CollapseRules` 新增：
  - `PERSIST_DEBOUNCE_MS = 380`（位于 300–500ms 要求区间）；
  - `sameIds()` 顺序敏感比较，避免无变化重复写盘；
  - `prune(ids, validIds)` 清理不存在/重复/空 ID。
- `HomeViewPrefsService` 重写为内存合并 + 防抖落盘：
  - 收纳处与收纳盒分别维护 `dirtySpaces/dirtyBoxes`、待写入列表与上次已保存列表；
  - `scheduleExpandedSpaces/Boxes()` 仅当该类别状态相对已保存/待保存状态变化时入队，并重置 380ms 防抖定时器；
  - 连续展开/折叠只保留最后一次快照，定时器到期统一 `putSync` 实际变化项并 `flush()`；
  - 新增 `flushNow()` 立即落盘尚未保存偏好。
- `Index`：
  - 切换收纳处仅调度收纳处偏好，切换收纳盒仅调度收纳盒偏好；
  - `onPageHide()`、`aboutToDisappear()` 调用 `flushNow()`；
  - 新增 `@StorageProp('backgroundPulse')`，`EntryAbility.onBackground()` 递增该脉冲，`Index.onBackgroundPulse()` 立即落盘；
  - `reloadAll()` 成功加载数据后调用 `reconcileCollapseState()`，结合删除/备份恢复后的最新收纳处与收纳盒 ID 清理失效展开 ID；`onForegroundPulse()` 也执行一次清理；
  - 清理变化只调度对应类别，不影响有效展开状态。
- 首次加载仍通过 `loadExpandedSpaces/loadExpandedBoxes` 恢复上次展开状态。

## 三、实际修改文件

### 新增文件

| 文件 | 说明 |
| --- | --- |
| `entry/src/main/ets/common/CardRefreshRules.ets` | 首页折叠卡片稳定 Key 与子收纳盒完整快照指纹规则。 |
| `entry/src/test/StageThreeFixRegression.test.ets` | 本轮 5 项回归测试。 |

### 修改文件

| 文件 | 主要修改 |
| --- | --- |
| `entry/src/main/ets/pages/Index.ets` | Dock TopStart 定位与渲染诊断；折叠偏好定向防抖/清理/后台落盘；引用 `CardRefreshRules`；菜单目标携带 `imageWarm`。 |
| `entry/src/main/ets/common/CardMenuRules.ets` | 预览中心几何/宽高比例缩放规则、紧凑盒预览判定、Dock 渲染中心验证规则。 |
| `entry/src/main/ets/common/Motion.ets` | Dock 胶囊高度/圆角/对齐容差常量；贴纸延迟展示时长与预览缩放接口。 |
| `entry/src/main/ets/components/SpaceCardItem.ets` | 手势/按压仅绑定顶部摘要区域；摘要矩形采集；动作按钮独立事件区域；内层 Key 改用公共规则。 |
| `entry/src/main/ets/components/BoxCardItem.ets` | 摘要/展开内容分别独立手势与实际触发区域；箭头/编辑独立；滑动取消按压。 |
| `entry/src/main/ets/components/CardContextMenuOverlay.ets` | 中心坐标/宽高缩放动画；紧凑摘要预览；贴纸延迟加载；布局缓存；动画版本令牌；减弱动效即时完成。 |
| `entry/src/main/ets/services/HomeViewPrefsService.ets` | 380ms 防抖合并、按类别只写变化项、立即 flush、失败降级。 |
| `entry/src/main/ets/common/CollapseRules.ets` | 防抖常量、ID 清理 `prune`、顺序比较 `sameIds`。 |
| `entry/src/main/ets/common/Types.ets` | `CardMenuTarget` 增加 `imageWarm`。 |
| `entry/src/main/ets/pages/BoxDetailPage.ets` | 物品长按目标补齐 `imageWarm: true`。 |
| `entry/src/main/ets/entryability/EntryAbility.ets` | 增加 `backgroundPulse` 并写入 AppStorage 供首页后台落盘。 |
| `entry/src/test/List.test.ets` | 注册本轮回归测试，原有测试全部保留。 |

## 四、单元测试结果

执行命令：

```powershell
$de="$env:LOCALAPPDATA\Programs\DevEco Studio"
$env:DEVECO_SDK_HOME="$de\sdk"
$env:JAVA_HOME="$de\jbr"
$env:PATH="$env:JAVA_HOME\bin;$de\tools\node;$de\tools\hvigor\bin;"+$env:PATH
Set-Location <PROJECT_ROOT>\WuUJI
& "$de\tools\hvigor\bin\hvigorw.bat" --mode module -p module=entry@default -p product=default test --no-daemon
```

结果：

- `hvigor BUILD SUCCESSFUL in 29 s 374 ms`
- 结果文件 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`：

```text
Tests run: 89, Failure: 0, Error: 0, Pass: 89, Ignore: 0
```

- 原有 84 项测试全部保留并通过。
- 新增 5 项 `StageThreeFixRegression` 测试全部通过：
  1. `dockTopStartRenderingAlignsPillCentersWithinOneVp`：360/400/720 宽度下 TopStart 渲染中心与按钮中心偏差 ≤1vp，并验证旧双重垂直偏移 9vp 会被判定失败。
  2. `collapsePruneHandlesDeletedRestoredIdsAndDebounceWindow`：清理删除/备份恢复后无效展开 ID、去重、顺序比较、防抖窗口在 300–500ms。
  3. `spaceRenderKeyUpdatesWhenChildBoxesChangeWithSameCountsAndTotals`：盒数/物品总数不变时改名、同级排序、贴纸替换、临期变化及焦点变化都会更新 Key，无变化时 Key 稳定。
  4. `cardMenuCenterGeometryMatchesFoldedAndExpandedTriggerRects`：折叠盒、展开盒、收纳处摘要的中心位移与宽高比例缩放计算，以及关闭回位几何一致。
  5. `smallWindowLayoutKeepsPreviewInsideScreenAndUsesCompactBoxPreview`：240×360 小窗口预览/菜单不越界、使用紧凑盒预览并按真实宽高比例缩放。

## 五、HAP 构建结果

执行命令：`hvigorw.bat --mode module -p module=entry@default -p product=default assembleHap --no-daemon`

- 结果：`hvigor BUILD SUCCESSFUL in 34 s 624 ms`，退出码 0。
- 任务：33 tasks（27 executed，6 up-to-date）。
- 产物（`entry/build/default/outputs/default/`）：
  - `entry-default-signed.hap`：5,252,564 bytes（2026-12-19 09:15:44）
  - `entry-default-unsigned.hap`：5,181,240 bytes（2026-12-19 09:15:41）
- 无编译错误；本轮修改文件未产生新增 ArkTS 警告，构建日志仅保留项目既有警告（异常处理提示、既有页面弃用 API 提示等）。

## 六、真机验证情况与待验证事项

已执行设备检查：`hdc list targets` 输出 `[Empty]`，当前无可用真机/模拟器。以下验收项**均未执行真机实测，标记为待验证**：

1. 连续长按并关闭菜单 30 次：响应速度、掉帧、状态释放、无残留预览/模糊层。
2. 展开包含大量收纳盒的收纳处后，长按任意子卡片：仅目标收纳盒浮起、无父级收纳处缩放或卡顿。
3. 连续快速展开、折叠卡片：240ms 动画、箭头旋转、子内容透明度过渡、下方卡片让位与快速切换稳定性。
4. 编辑、移动及排序后首页数据同步：同级盒数量与总物品数不变时名称、排序、贴纸、临期状态仍即时刷新，且展开状态与滚动位置保留。
5. 首页 → 收纳盒详情 → 返回、搜索 → 物品详情 → 返回等路径下长按预览/折叠状态/列表位置一致性。
6. Dock 四个按钮的胶囊水平与垂直对齐（代码规则≤1vp 与运行时渲染诊断已加入），不同屏幕宽度、横屏、分屏、窄窗口以及安全区变化后的对齐与最终停靠。
7. 首次长按与后续长按的性能差异（贴纸缓存复用与延迟加载效果）。
8. 应用重启后的折叠状态恢复；连续快速点击后仅最后状态落盘；页面隐藏/应用切后台后偏好是否完整写入。
9. 系统减弱动效模式：菜单立即呈现/立即关闭、折叠动画时长 0。
10. 长按触觉反馈实际效果。
11. 使用 DevEco Profiler 检查长按动画期间主线程耗时、掉帧、图片解码、模糊层渲染开销（当前无真机，未采集性能数据）。

## 七、仍然存在的问题与风险说明

1. **真机渲染验证缺失**：Dock 对齐、TopStart 定位、运行时 `getRectangleById` 读数与安全区/横屏/分屏行为仅有规则测试与编译验证，需真机确认；当前诊断只输出警告不自动二次校正，若真机仍有偏移需根据日志继续调整。
2. **动画变换真机表现**：预览采用外层 translate + 内层中心 scale 分层处理，逻辑上避免变换顺序影响中心定位，但实际帧率、阴影随缩放表现、折叠摘要到预览的视觉过渡仍需真机观察。
3. **延迟贴纸解码**：`imageWarm` 依据当前卡片是否已渲染贴纸判断，展开收纳盒与物品卡片直接复用；折叠盒在小窗口/首次长按时延迟加载，实际解码耗时需 Profiler 验证。
4. **后台 flush 时序**：`flushNow()` 使用 `putSync` + 异步 `flush()`，应用立即被系统冻结时异步刷盘完成时机仍需真机验证。
5. **卡片刷新重建范围**：外层 Key 覆盖子收纳盒快照后，受影响的整个收纳处组件会重建（未变化的收纳处保持复用）；展开状态和滚动位置已独立保存，但重建瞬间的按压/焦点细节仍需真机确认。
6. **手势区域变化**：收纳处长按仅作用于顶部摘要区域（符合“仅收纳处摘要浮起”的设计），展开的收纳盒区域点击/长按由子卡片独立处理；若真机发现概览空白区域点击意图不明确，可按实际反馈调整。