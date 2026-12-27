# 《物迹（SpotBox）》HarmonyOS NEXT 项目交接文档

> **文档版本**：v2.2（2026-12-25 同步，含方向 6 端侧离线语音管家）  
> **当前工程版本**：`AppScope/app.json5` 为 `1.1.1 / versionCode 1001001`。  
> **适用对象**：接手研发工程师、测试/上架负责人、架构维护人员  
> **工程根目录**：`WuUJI`（`bundleName: com.wuji.spotbox`）  
> **配套开发规范**：详细编码红线、分层边界与交付门禁见 [项目开发规范（docs/DEVELOPMENT_STANDARDS.md）](DEVELOPMENT_STANDARDS.md)

---

## 1. 项目概览与不可妥协的红线

### 1.1 产品定位
《物迹（SpotBox）》是一款面向家庭与个人收纳场景的 **纯离线 HarmonyOS NEXT 原生应用**。应用以「三级空间收纳 + 端侧离线 AI 抠图与贴纸工坊 + 空间实景地图打点 + NFC 一碰/批量连写与多尺寸热敏/A4 拼版标签 + 离线到期代理提醒与三类桌面万能卡片 + 生物识别私密锁 + `.sboxzip` v3 全量归档与系统整机备份」为核心能力，支持手机、平板与 2in1 桌面三栏工作台。

### 1.2 全局合规与工程红线（迭代期间严禁破坏）
| 维度 | 硬性要求 | 现状核验（2026-12-21） |
| :--- | :--- | :--- |
| **零联网纯单机** | `module.json5` 严禁声明 `ohos.permission.INTERNET`，不引入任何网络请求、云端 SDK、统计埋点、广告或支付组件 | 已严格满足（全仓 0 网络权限与网络调用） |
| **仅限 7 项本地权限 / 零敏感隐私权限** | 严禁申请 `CAMERA`、`READ_IMAGEVIDEO`、`WRITE_IMAGEVIDEO`、`READ_CALENDAR`、`WRITE_CALENDAR`。拍照选图走 `CameraPicker` / `PhotoViewPicker`，保存相册走 `SaveButton` 安全控件，归档/PDF 走 `DocumentViewPicker`，日历日程走 `calendarManager.editEvent()` 免权限系统页；语音收音仅前台内存流式转写 | `module.json5` 仅声明 7 项离线本地权限：`NFC_TAG`、`VIBRATE`、`PUBLISH_AGENT_REMINDER`（需 AGC 代理提醒审批）、`PRINT`、`ACCESS_BIOMETRIC`、`MICROPHONE`（动态权限，支持二次引导与文字降级）、`DETECT_GESTURE`（`system_grant`，智感握姿贴边） |
| **纯血 Stage + 严格 ArkTS** | `entry/src/main/ets` 全仓仅使用 `@kit.*` 标准模块导入（共 25 个 Kit）；严格静态类型，**0 处 `any` / `unknown`**，**0 处 `@ohos.` 导入** | 静态扫描 0 违规 |
| **首启零测试数据** | 严禁首次启动预置示例空间/箱盒/物品或提供「生成示例贴纸」按钮（华为应用市场审核指南 3.4 明确驳回项） | 已彻底移除示例数据，空态仅展示干净的新建入口与 4 页新手引导 |
| **私密数据零泄露** | 私密空间/收纳盒数据严禁暴露给桌面卡片、小艺全局意图、搜索结果、清单分享、碰一碰直享或宽屏跨盒拖拽；含私密内容的完整归档分享须验证身份 | 已在规则层、仓储层、卡片层与分享层多重拦截 |
| **多端适配** | 适配 `phone`、`tablet`、`2in1`；宽屏自动切换双栏/三栏工作台（`<760` / `760–959` / `>=960 vp`），2in1 支持键盘快捷键且禁用移动端全屏沉浸避让 | 已适配 |
| **特性门控基线** | 通过 `common/FeatureGate.ets`（21 个 `FeatureKeys`）集中预留后续版本/权益切点，当前版本全量免费放行（`isEnabled` 恒返回 `true`） | 已统一接入 |

---

## 2. 系统架构与核心数据流

全仓 `entry/src/main/ets/` 共 **120 个 `.ets` 文件**：`1` 个 `UIAbility`、`2` 个 `ExtensionAbility`（Form + Backup）、`1` 个 `InsightIntentExecutor`、`8` 个页面、`3` 类万能卡片、`33` 个组件、`29` 个服务、`3` 个数据层模块、`40` 个公共规则/模型文件。

```mermaid
flowchart TD
    subgraph ENTRY["系统入口与扩展层"]
        EA["EntryAbility\n(Want路由 / 主题 / 隐私锁 / 避让区 / 后台释放NFC)"]
        FA["SpotBoxFormAbility\n(3类万能卡片生命周期)"]
        BA["SpotBoxBackupExtensionAbility\n(系统整机备份 / 手机克隆恢复)"]
        IE["SpotBoxIntentExecutor\n(小艺与全局搜索意图执行)"]
        RD["RouteDispatcher\n(spotbox:// URI / NDEF / FormKit / QuickAction 路由)"]
    end

    subgraph UI["ArkUI 视图层 (8 Pages + 32 Components + 3 Widgets)"]
        IDX["Index.ets\n(空间/临期/搜索/备份 + 宽屏三栏 + 拖拽移动)"]
        BOX["BoxDetailPage.ets\n(箱盒透视贴纸 / 碰一碰分享 / 地图定位)"]
        EDIT["ItemEditPage.ets\n(抠图 / 贴纸工坊 / 离线OCR / 标签 / 附件 / 日历导出)"]
        TAG["TagStudioPage.ets\n(单标NFC写入与只读锁 / 多尺寸热敏与箱贴打印)"]
        LBAT["LabelBatchPage.ets\n(A4 2x4·3x5·4x6 拼版 / PNG·PDF·系统打印)"]
        NBAT["NfcBatchPage.ets\n(NFC 批量连写 / 重复UID拦截 / 只读锁定)"]
        SMAP["SpaceMapPage.ets\n(空间实景照片打点 / 缩放平移 / 图钉高亮)"]
        WGT["3 类桌面万能卡片\n(ExpiryWidget / BoxPeekWidget / QuickToolsWidget)"]
    end

    subgraph SVC["端侧离线服务层 (25 Services, 25 @kit.*)"]
        STK["StickerPipelineService + StickerRenderer\n(CoreVisionKit 抠图 + 7款手账模板 + 压缩底图)"]
        ATT["AttachmentService + SpaceMapService\n(原图/凭证附件与空间实景图两阶段落盘)"]
        OCR["ExpiryOcrService + CalendarExportService\n(离线OCR日期识别 + 免权限系统日历添加)"]
        REM["ExpiryReminderService + ExpirySyncCoordinator\n(代理提醒24日滚动对账 + 卡片协同刷新)"]
        NFC["NfcTagService + QrLabelService + LabelRenderService\n(NFC读写锁 + 二维码 + 热敏/A4/PDF/系统打印)"]
        PRV["UserAuthService + PrivacyLockPrefsService\n(生物/锁屏认证 + 5秒回前台重锁)"]
        SHR["KnockShareService + IntentShareService\n(华为碰一碰/系统分享 + 小艺固定入口注册)"]
        BAK["ArchiveBackupService + StartupMaintenance\n(.sboxzip v3 归档恢复/快照 + 启动维护单飞)"]
        FSY["FormSyncService + PrefsServices\n(3类卡片串行刷新 + 5个Preferences存储)"]
    end

    subgraph DATA["本地持久化与沙盒层"]
        GATE["OperationGate (FIFO 写闸门)"]
        REPO["SpotBoxRepository (事务CRUD/私密过滤/引用检查)"]
        RDB["RdbHelper (SQLite spotbox.db · 8张表)"]
        FS["沙盒文件系统\n(stickers / sticker_sources / attachments / maps / restore_snapshots)"]
    end

    EA --> RD --> IDX
    IE --> RD
    FA --> FSY --> WGT
    WGT -- "postCardAction(router)" --> EA
    BA --> RDB
    BA --> FSY
    IDX --> BOX --> EDIT
    BOX --> BATCH["BatchIntakePage"] --> STK
    BATCH --> OCR
    IDX & BOX --> TAG --> LBAT & NBAT
    IDX & BOX --> SMAP
    EDIT --> STK & ATT & OCR
    TAG & LBAT --> NFC
    NBAT --> NFC
    IDX & BOX --> SHR
    IDX & BOX & EDIT & SMAP --> PRV
    IDX --> BAK & REM
    REPO --> GATE --> RDB
    STK & ATT & BAK --> FS
    REPO --> REM --> FSY
```

---

## 3. 工程目录结构与模块职责清单

### 3.1 顶层结构
```text
WuUJI/
├── AppScope/app.json5                       # bundleName: com.wuji.spotbox, versionName: 1.1.1 (1001001)
├── build-profile.json5                      # targetSdkVersion 26.0.0 / compatible 6.1.1(24), default & release
├── code-linter.json5                        # ArkTS 静态检查（@performance + @typescript-eslint + @security）
├── hvigorfile.ts                            # 工程级 Hvigor 构建脚本
├── oh-package.json5                         # 工程元信息与测试依赖（@ohos/hypium, @ohos/hamock）
├── README.md                                # 工程快速入门说明
├── docs/
│   ├── HANDOFF.md                           # 本文档（项目全景交接文档）
│   ├── DEVELOPMENT_STANDARDS.md             # 项目开发规范与工程红线
│   ├── ReleaseNotes-1.1.0.md                # v1.1.0 发布说明（历史基线）
│   ├── 版本新特性-1.1.0.md                   # v1.1.0 用户向新特性
│   └── *报告.md                             # v1.1 各阶段交互、动效、转场与帮助改造历史报告
└── entry/                                   # 主业务模块（HAP）
```

### 3.2 系统入口、页面与卡片清单

开屏品牌动效由 `WujiSplashOverlay.ets`、`Motion.ets` 与 `Index.ets` 协同，D1 的外圈、内圈和定位点分层聚合，随后标志和文字缩放至首页左上角，收纳列表延后浮现。应用图标保持奶油暖橙版 D1，品牌文字无独立绿点。桌面侧栏同样按实际品牌位置接力，减少动效设置与深链启动沿用现有降级和跳过逻辑。

| 分层 | 文件路径 | 核心职责 |
| :--- | :--- | :--- |
| **主入口** | `entryability/EntryAbility.ets` | 初始化隐私锁、加载主题并监听系统深浅色切换、刷新 `Motion.reduced()` 缓存、注册小艺固定入口、分发冷/热启动 `Want`、启动维护单飞（`StartupMaintenance`）、管理非 2in1 沉浸式安全区、前后台触发私密锁状态与强制停止 NFC 前台读卡。 |
| **卡片扩展** | `formability/SpotBoxFormAbility.ets` | 响应 3 类卡片（`expiry_guard_widget` / `box_peek_widget` / `quick_tools_widget`）添加/更新/移除/事件回调，持久化 `form_bindings` 并触发 `FormSyncService` 刷新。 |
| **整机备份** | `backupextension/SpotBoxBackupExtensionAbility.ets` | 响应鸿蒙系统整机备份与手机克隆恢复：打开数据库触发自动升级迁移，并刷新全部桌面卡片。 |
| **小艺意图** | `insightintents/SpotBoxIntentExecutor.ets` | 前台执行 `SearchSpotBoxItem`、`ViewExpiringItems`、`OpenSpotBox` 三项意图；`OpenSpotBox` 严格核验目标盒子未上锁后才路由，搜索/临期仅跳转应用内且不回传物品数据。 |
| **页面** | `pages/Index.ets` | 应用主框架（4 Tab：空间 / 临期 / 搜索 / 备份），承载折叠卡片、长按共享元素菜单、排序模式、平板/2in1 双栏与三栏工作台、右栏跨盒拖拽、扫码/NFC 弹层、外观主题/分类管理/提醒设置/卡片绑定入口、碰一碰备份分享、快捷键与撤销提示条。 |
| **页面** | `pages/BoxDetailPage.ets` | 箱盒透视详情页：展示盒头部/私密锁保护、位置地图直达、碰一碰与「分享给家人」清单分享、物品贴纸网格与排序/长按操作。 |
| **页面** | `pages/BatchIntakePage.ets` | 盒内连拍、相册多选、一图多物勾选和批量保存。 |
| **页面** | `pages/ItemEditPage.ets` | 物品新增/编辑页：拍照/选图离线抠图、贴纸工坊换模板裁剪、离线 OCR 识日期、自定义分类与 `#标签`、提前提醒天数、免权限添加到系统日历、最多 4 张原图/凭证附件管理。 |
| **页面** | `pages/TagStudioPage.ets` | 单目标标签工坊：NFC 前台写入/换贴/解绑/只读锁定/模拟碰一碰；多尺寸热敏与箱贴模板渲染、相册保存、系统打印及跳转 A4 拼版/NFC 批量连写。 |
| **页面** | `pages/LabelBatchPage.ets` | A4 多宫格批量拼版页：勾选收纳盒、选择 `2×4` / `3×5` / `4×6` 与箱贴模板/色彩模式、分页预览裁剪线、单页 PNG 存相册、离线 PDF 导出与系统打印。 |
| **页面** | `pages/NfcBatchPage.ets` | NFC 批量连写流水线页：按收纳处筛选队列、支持连续贴标写入、拦截同轮重复 UID、二次确认永久只读锁定开关与逐条状态汇总。 |
| **页面** | `pages/SpaceMapPage.ets` | 收纳处实景地图页：上传/替换/清除房间或柜体照片、1×–3× 缩放平移、点图给收纳盒打点与拖动微调、图钉防重叠展开、定位高亮。 |
| **万能卡片** | `widget/pages/ExpiryWidgetCard.ets` | 临期提醒卡片（`2*2` / `2*4` / `4*4`）：展示已过期/临期统计与最多 3/5 条非私密物品明细，点击直达对应箱盒或临期 Tab。 |
| **万能卡片** | `widget/pages/BoxPeekWidgetCard.ets` | 收纳盒一览卡片（`2*4` / `4*4`）：展示所绑非私密收纳盒名称与最多 4 张贴纸缩略图（经 `memory://` 传入）；绑定私密盒仅显示锁定占位。 |
| **万能卡片** | `widget/pages/QuickToolsWidgetCard.ets` | 快捷工具卡片（`1*2` 搜索+扫码 / `2*2` 搜索+扫码+临期+备份）：一键拉起对应功能页。 |

### 3.3 数据层与核心服务层（`data/` 3 个 + `services/` 29 个）

| 分层 | 文件 | 核心职责 |
| :--- | :--- | :--- |
| **数据** | `data/RdbHelper.ets` | SQLite 单例连接、单飞初始化（`SingleFlight`）与关闭代际取消保护；建 8 张表与 8 个索引；单事务幂等升级旧库字段与分类种子。 |
| **数据** | `data/OperationGate.ets` | FIFO 串行写闸门：普通业务写入串行执行，备份/恢复独占入口前等待全部在途写入完成，期间拒绝新业务写入。 |
| **数据** | `data/SpotBoxRepository.ets` | 全量数据访问：空间/箱盒/物品/分类/卡片绑定 CRUD、4 SQL 首页快照、全局搜索与标签聚合、私密锁过滤（`listUnlockedBoxes` / `boxPeek`）、删除预览签名与事务级最近删除/恢复、统一媒体引用集合与清理队列、NFC 绑定迁移、全量恢复事务替换。 |
| **服务·启动与同步** | `services/StartupMaintenance.ets` | 启动单飞入口：按序执行建库迁移 → 未完成备份恢复补偿 → 媒体清理队列重试 → 异步卡片与到期提醒对账。 |
| **服务·启动与同步** | `services/ExpirySyncCoordinator.ets` | 统一收口数据变更后的两路同步：先刷新桌面卡片（`FormSyncService`），再对账代理提醒（`ExpiryReminderService`），互不阻塞。 |
| **服务·提醒与日历** | `services/ExpiryReminderRules.ets`、`ExpiryReminderService.ets`、`ReminderPrefsService.ets` | 按日聚合临期/当天/前 3 天三档提醒、最多滚动安排 24 个提醒日、FNV+DJB2 双哈希计划签名防重发布、测试提醒（5 秒定时）、错误码可读映射（201/1700001/1700002/1700003）。 |
| **服务·提醒与日历** | `services/CalendarExportService.ets`、`ExpiryOcrService.ets` | 免日历权限调用 `calendarManager.editEvent()` 创建全天日程；端侧 `textRecognition` 离线识别包装有效期。 |
| **服务·媒体与贴纸** | `services/StickerPipelineService.ets`、`StickerRenderer.ets` | CoreVision 串行队列执行主体分割、保留压缩底图（`sticker_sources/src_*.jpg`）、离屏 Canvas 渲染 7 款手账贴纸模板并两阶段暂存→校验提交。 |
| **服务·媒体与贴纸** | `services/AttachmentService.ets`、`SpaceMapService.ets` | 物品原图/凭证附件（`<=1600px / <=4MB` JPEG）与空间实景图（`<=1920px / <=4MB` JPEG）的拍照/选图压缩、暂存与替换释放旧文件。 |
| **服务·NFC 与标签** | `services/NfcTagService.ets`、`QrLabelService.ets`、`LabelRenderService.ets` | NFC 前台读卡/NDEF 读写与格式化/永久只读锁定/马达触觉；离线高容错 QR 生码与扫码；5 尺寸×4 模板热敏二值化渲染、A4 多宫格拼版、`@kit.PDFKit` PDF 导出与 `@kit.BasicServicesKit` `print.print` 系统打印。 |
| **服务·备份与删除** | `services/ArchiveBackupService.ets`、`BackupRules.ets`、`DeletionRules.ets` | `.sboxzip` v3（兼容 v1/v2）导出自检、中央目录预检、带校验值原子元数据恢复前快照、五阶段状态机恢复与回滚；最近删除校验与依赖阻止纯规则。 |
| **服务·卡片与偏好** | `services/FormSyncService.ets`、`ThemePrefsService.ets`、`HomeViewPrefsService.ets`、`OnboardingPrefsService.ets` | 3 类卡片串行刷新与贴纸 fd 安全释放；主题/深浅色运行时状态与应用色彩模式同步；首页折叠状态 380ms 防抖串行持久化；新手引导完成标记。 |
| **服务·隐私与分享** | `services/UserAuthService.ets`、`PrivacyLockPrefsService.ets`、`KnockShareService.ets`、`IntentShareService.ets` | ATL2 指纹/人脸/锁屏认证；应用锁与单次会话解锁管理（后台清空、5 秒重锁）；华为碰一碰与系统分享（文本清单 / `.sboxzip` 归档）；小艺固定入口注册与退避。 |
| **服务·端侧语音** | `services/VoiceSpeechService.ets`、`VoiceCommandService.ets`、`VoicePrefsService.ets`、`HoldingHandService.ets` | 端侧离线 `CoreSpeechKit` 语音识别（含公开热词与 `requestPermissionOnSetting` 二次授权引导）与播报、`AudioCapturer` 内存 PCM 分片与 `stopAll()` 释放、`NaturalLanguageKit` 按需离线时间解析、受控写确认与撤销回滚、智感握姿左右手监听。 |

### 3.4 公共规则与组件清单（`common/` 40 个 + `components/` 33 个）

- **公共规则层（`common/`，除 `Constants`/`Motion`/`RouteDispatcher`/`IconCatalog` 外其余纯规则零 `@kit.*` 依赖，可直接本地单测）**：
  - 核心类型与常量：`Types.ets`、`Constants.ets`、`FeatureGate.ets`、`ThemeCatalog.ets`、`IconCatalog.ets`、`DateUtil.ets`、`IdUtil.ets`、`TextPreviewUtil.ets`、`HelpCatalog.ets`
  - 路由与同步原语：`RouteDispatcher.ets`、`SingleFlight.ets`、`DataChangeSignal.ets`、`PageEntryGate.ets`、`AsyncRequestRules.ets`、`RdbSchemaRules.ets`
  - 交互与动效规则：`Motion.ets`、`CollapseRules.ets`、`CardMenuRules.ets`、`CardRefreshRules.ets`、`HomeCardModels.ets`、`InteractionTimingRules.ets`、`SharedElementRules.ets`、`SortOrderRules.ets`
  - 方向 1 纯规则包含 `InventoryRules`、`BatchIntakeRules`、`OcrV2Rules`。
  - 方向 3–5 领域纯规则：`CategoryTagRules.ets`、`StickerStyleRules.ets`、`AttachmentRules.ets`、`SpaceMapRules.ets`、`LabelLayoutRules.ets`、`NfcBatchRules.ets`、`PrivacyLockRules.ets`、`FormMatrixRules.ets`、`IntentRules.ets`、`ShareSummaryRules.ets`、`WideLayoutRules.ets`
  - 方向 6 端侧语音纯规则：`VoicePinyinRules.ets`、`VoiceCommandRules.ets`、`HoldingHandRules.ets`
- **可复用 UI 组件（`components/`，共 33 个）**：
  - 卡片与视觉：`SpaceCardItem`、`BoxCardItem`、`StickerCardItem`、`SharedCardVisuals`、`ExpiryBadge`、`WideBoxInspectorPanel`、`AttachmentsCard`、`IconPicker`、`PrivacySwitch`、`LabelOptionsPanel`
  - 弹窗与面板：`InventoryAuditSheet`、`SpaceEditDialog`、`BoxEditDialog`、`MoveBoxDialog`、`MoveItemDialog`、`DeleteConfirmDialog`、`NfcActionMenuSheet`、`AppearanceSettingsSheet`、`CategoryManagerSheet`、`ReminderSettingsSheet`、`StickerStudioSheet`、`WidgetBindingSheet`、`VoiceSearchPanel`
  - 浮层与系统辅助：`CardContextMenuOverlay`、`SortModeOverlay`、`RecentDeletedOverlay`、`PrivacyLockOverlay`、`TextDetailOverlay`、`HelpEntry`、`HelpOverlay`、`OnboardingOverlay`、`WujiSplashOverlay`、`UndoSnackBar`

---

## 4. 本地存储模型与沙盒规范

### 4.1 SQLite 数据库 Schema（`spotbox.db`，`SecurityLevel.S1`，8 张表）

```mermaid
erDiagram
    spaces ||--o{ boxes : "space_id"
    boxes ||--o{ items : "box_id"
    categories ||--o{ items : "category name"

    spaces {
        TEXT id PK
        TEXT name
        TEXT icon_key "20种空间图标键"
        TEXT accent_color
        INTEGER sort_order
        TEXT nfc_uid
        INTEGER nfc_bound_at
        INTEGER is_locked "0/1 私密锁"
        TEXT map_image_path "相对路径 maps/map_*.jpg"
        INTEGER created_at
        INTEGER updated_at
    }
    boxes {
        TEXT id PK
        TEXT space_id
        TEXT name
        TEXT code_label "如 B-01"
        TEXT color_tag
        TEXT location_note
        TEXT icon_key "19种箱盒图标键"
        REAL map_x "实景图归一化X (-1未打点)"
        REAL map_y "实景图归一化Y (-1未打点)"
        TEXT nfc_uid
        INTEGER nfc_bound_at
        INTEGER sort_order
        INTEGER is_locked "0/1 私密锁"
        INTEGER created_at
        INTEGER updated_at
    }
    items {
        TEXT id PK
        TEXT box_id
        TEXT name
        TEXT category "内置6类或自定义分类名"
        INTEGER quantity "0 表示已用完"
        INTEGER min_quantity
        INTEGER pao_months
        INTEGER opened_at
        INTEGER loan_status
        TEXT loan_to
        INTEGER loan_due_at
        TEXT sticker_path "stickers/item_*.png"
        INTEGER is_fallback_sticker
        TEXT sticker_style_json "7款模板/描边/底色/倾角/裁剪"
        TEXT sticker_source_path "sticker_sources/src_*.jpg"
        TEXT tags_json "最多10个归一化小写标签"
        TEXT attachments_json "最多4张原图/凭证元数据"
        INTEGER expiry_date "毫秒时间戳，0表示长期"
        INTEGER remind_days "1..365 默认30"
        TEXT note
        INTEGER sort_order
        INTEGER created_at
        INTEGER updated_at
    }
    categories {
        TEXT id PK
        TEXT name UK
        TEXT color
        TEXT icon_key
        INTEGER default_remind_days
        INTEGER is_builtin "1内置/0自定义"
        INTEGER sort_order
        INTEGER created_at
        INTEGER updated_at
    }
    form_bindings {
        TEXT form_id PK
        TEXT dimension "1*2 / 2*2 / 2*4 / 4*4"
        TEXT form_name "expiry_guard / box_peek / quick_tools"
        TEXT target_box_id
        TEXT target_space_id
        INTEGER updated_at
    }
    restore_jobs {
        TEXT task_id PK
        INTEGER created_at
        INTEGER updated_at
        TEXT snapshot_dir
        TEXT source_label
        TEXT new_sticker_paths
        TEXT cleanup_candidates
        INTEGER progress "0..4 状态机"
        TEXT error_message
    }
    deleted_records {
        TEXT id PK
        TEXT delete_type "space / box / item"
        TEXT target_id
        TEXT target_name
        TEXT parent_space_id
        TEXT parent_box_id
        INTEGER deleted_at
        INTEGER box_count
        INTEGER item_count
        INTEGER quantity_total
        TEXT sticker_paths_json
        TEXT payload_json
    }
    sticker_cleanup_queue {
        TEXT rel_path PK
        INTEGER created_at
    }
```

**索引设计（8 个）**：`idx_boxes_space_id`、`idx_boxes_space_sort`、`idx_items_box_id`、`idx_items_box_sort`、`idx_items_expiry`、`idx_items_name`、`idx_deleted_records_time`、`idx_deleted_records_target`。

**旧库平滑升级策略（`RdbHelper.migrateLegacySchema`，单事务 + 幂等）**：
- 通过 `PRAGMA table_info` 自动补齐 `spaces`（`nfc_uid`/`nfc_bound_at`/`sort_order`/`map_image_path`/`is_locked`）、`boxes`（`sort_order`/`icon_key`/`map_x`/`map_y`/`is_locked`）、`items`（`sort_order`/`tags_json`/`attachments_json`/`sticker_style_json`/`sticker_source_path`/`min_quantity`/`pao_months`/`opened_at`/`loan_status`/`loan_to`/`loan_due_at`）及 `form_bindings`（`form_name`/`target_box_id`/`target_space_id`）。
- 仅在缺少 `sort_order` 时按 `created_at + id` 回填旧排序，已存在则绝不覆盖用户排序。
- 自动初始化 6 个内置分类种子（药品默认提前 60 天、食品 7 天、其余 30 天），并将旧库物品中出现的历史分类名自动收编为 `legacy_*` 自定义分类。

### 4.2 Preferences 偏好存储清单（6 个独立库）

| 库名 | 维护服务 | 存储键与用途 |
| :--- | :--- | :--- |
| `spotbox_prefs` | `OnboardingPrefsService` | `onboarding_completed_v1`（4 页新手引导完成状态） |
| `spotbox_home_view_prefs` | `HomeViewPrefsService` | `expanded_space_ids_v1`、`expanded_box_ids_v1`（380ms 防抖 + 串行 flush + 600ms–5s 指数退避重试） |
| `spotbox_reminder_prefs` | `ReminderPrefsService` | `settings`、`reminderIds`、`lastPlanSignature`、`lastSyncReport`（到期提醒配置与对账元数据） |
| `spotbox_theme_prefs` | `ThemePrefsService` | `colorMode`（`system`/`light`/`dark`）、`themeId`（5 套主题） |
| `privacy_lock` | `PrivacyLockPrefsService` | `appLockEnabled`（应用私密锁开关；会话解锁仅驻留内存，进后台清空） |
| `spotbox_voice_prefs` | `VoicePrefsService` | `autoListenFromShortcut`（快捷直达自动开麦偏好） |

### 4.3 应用沙盒目录与系统备份范围

- **持久化媒体目录（数据库一律存相对路径，随 `.sboxzip` v3 与系统整机备份迁移）**：
  - `files/stickers/item_<uuid>.png`（512×512 PNG 成品贴纸）
  - `files/sticker_sources/src_<uuid>.jpg`（压缩贴纸底图，<= 4 MB，供贴纸工坊二次裁剪重渲染）
  - `files/attachments/att_<uuid>.jpg`（物品原图/说明书/发票/保修卡，单件上限 4 张，长边 <= 1600px，<= 4 MB）
  - `files/maps/map_<uuid>.jpg`（收纳处实景底图，长边 <= 1920px，<= 4 MB）
- **本机保护目录（不随 `.sboxzip` 与系统整机备份迁移）**：
  - `files/restore_snapshots/<taskId>/`（恢复前快照，含带完整性校验值的 `snapshot_meta.json`，保留全局最新有效快照及未完成任务引用快照）
  - 遗留旧目录 `files/stickers_bak/`、`files/stickers_staging/`：启动时按统一引用与像素/解码校验安全迁移后清理
- **临时缓存目录（`cache/`，排除在系统整机备份外，操作后或重启清理）**：
  - `sticker_stage/`、`attachment_stage/`、`map_stage/`、`a4_export_*.pdf`、`export_<ts>/`、`import_<taskId>.zip`、`import_extract_<taskId>/`、`selfcheck_<ts>/`

---

## 5. 核心协议与鸿蒙 `@kit.*` 集成规范

### 方向 1 录入与盘点

- `InventoryRules` 按本地日历加月，遇短月取月末。包装日期和开封后到期日取早。统计按盒和效期字段分组并共用本地自然日规则。早期测试库如有 `effective_date` 列则保留但不再读写。v3 可选字段为 minQuantity、paoMonths、openedAt、loanStatus、loanTo、loanDueAt，旧归档和旧删除快照按零或空串读取。
- 识别包装优先明确到期日，其次生产日期加保质期，再取其他日期中最晚者。只看到生产日期时保留手动核对。纯年月取月末，候选名和开封月数由用户采纳。
- 盒内与宽屏速览均可进入批量入库。相机与系统选图共用 20 件配额，单图最多 8 个主体。停止时取消队列并清空未提交草稿。复制前将目标路径持久登记到清理队列，与物品写入同一事务撤销登记。失败保留草稿，异常中断由启动维护按引用检查回收。批量删除按件恢复。盘点仅在应用时写入，在位会清空借出状态。
- 待补货包含零库存以及达到下限的物品。默认补到下限加一，受数量上限约束。已取出按逾期和归还日排序。两份清单均排除私密空间和盒，临时解锁也不展示。

### 5.1 统一路由、NFC 与小艺意图协议
1. **自定义 URI 规范**：
   - 箱盒直达：`spotbox://open?boxId=<uuid>` → `pages/BoxDetailPage`
   - 空间直达：`spotbox://open?spaceId=<uuid>` → `pages/Index` Tab 0 并自动展开聚焦该收纳处
2. **冷热启动路由解析优先级（`RouteDispatcher.dispatchFromWant`）**：
   1. 临期提醒专属组合（`targetTab === 1` 且可选 `boxId`）→ 切临期页，单件提醒继续打开对应收纳盒；
   2. `want.uri`（`spotbox://open?boxId=...` / `spaceId=...`）；
   3. FormKit `want.parameters['params']`（兼容对象或 JSON 字符串：`quickAction` / `searchKeyword` / `boxId` / `spaceId` / `targetTab`）；
   4. 顶层 `want.parameters`（`quickAction`：`search`/`scan`/`expiry`/`backup` 及 `boxId`/`spaceId`/`targetTab`）；
   5. `ohos.nfc.tag.action.TAG_FOUND` 携带的 NDEF URI 记录载荷。
3. **小艺与全局搜索意图（`entry/src/main/resources/base/profile/insight_intent.json`）**：
   - 声明 `SearchSpotBoxItem`、`ViewExpiringItems`、`OpenSpotBox` 三个前台意图。
   - `IntentShareService` 启动时仅分享固定功能入口，绝不向系统索引写入任何用户物品名、搜索历史、盒子 ID 或贴纸路径；执行 `OpenSpotBox` 时二次校验目标盒子未处于私密锁定态。

### 5.2 `.sboxzip` 离线归档协议（`schemaVersion: 3`，向下兼容 `v1 / v2`）
- **归档结构**：标准 ZIP 容器（重命名为 `.sboxzip`），包含 `manifest.json` 与 `stickers/`、`sticker_sources/`、`attachments/`、`maps/` 媒体目录（空目录带 `.keep` 哨兵）。
- **数据范围**：包含全部活跃 `spaces`、`boxes`、`items`、`categories` 及关联媒体文件；**不包含**本机外观偏好与「最近删除」记录。导入恢复时保留本机既有「最近删除」记录与受保护媒体文件。
- **全链路安全防护**：
  - 导入前拷贝为 `cacheDir/import_<taskId>.zip` 校验 ZIP 魔数与中央目录（上限 512 MB 归档、1 GB 解压体积、5000 条目、深度 8 层、拒绝路径穿越与歧义多 `manifest.json`）。
  - 校验 manifest 结构、ID/分类名唯一性、父子引用、NFC UID 冲突、全部受管媒体文件魔数（PNG/JPEG/WebP）与尺寸/总像素上限（16384px / 4000 万像素）。
  - 恢复前先写入带校验值、经 `fsync + renameSync` 原子落盘的 `pending` 快照元数据；SQLite 单事务替换活跃表并同步写入 `restore_jobs.progress = DB_COMMITTED`；提交确认后将快照有效化为 `valid` 再按统一引用清理旧文件。
  - **未加密声明**：完整 `.sboxzip` 文件未加密且含私密数据；备份页分享前若启用应用锁或存在私密内容，强制要求经 `PrivacyLockPrefsService.verify()` 通过生物/锁屏认证后才可调用系统分享（禁止碰一碰绕过验证）。

### 5.3 到期主动触达与日历协同协议（方向 2）
- **代理提醒（`@kit.BackgroundTasksKit`）**：默认关闭；开启前先引导确认系统通知授权（`@kit.NotificationKit`）。采用 `groupId = 'spotbox_expiry_digest'` 按本地自然日聚合，支持 3 档策略（仅临期 / 临期+到期当天 / 临期+前 3 天+当天），最多滚动发布 **24 个提醒日**，不补发已过期槽位；使用计划签名避免无变化重复取消重发。
- **错误码显式引导**：`201` 提示需在 AGC 开启代理提醒并重新生成 Profile、`1700001` 提示开启系统通知、`1700002` 提示系统提醒数达上限、`1700003`（已失效提醒）取消时静默跳过。
- **免权限系统日历（`@kit.CalendarKit`）**：`CalendarExportService.exportItemExpiry` 直接唤起系统日历日程编辑页（`editEvent`）预填标题、全天时间、提前提醒分钟数、位置与备注，由用户确认保存，无需 `READ_CALENDAR` / `WRITE_CALENDAR`。

### 5.4 多尺寸热敏标签、A4 拼版与 NFC 批量协议（方向 4）
- **单张标签渲染（`LabelRenderService`）**：支持 5 种尺寸（`classic_card` 60×80mm、`thermal_40x30`、`thermal_50x30`、`thermal_40x60`、`thermal_round_30` Φ30mm）× 4 款模板（经典二维码 / 可视四图箱贴 / 大字编号极简 / 家庭药箱警示）× 彩打/热敏纯黑白（像素灰度 `<150000` 严格二值化，保留圆外透明区域）。
- **A4 批量拼版（`LabelBatchPage`）**：固定 `1654×2339 px`（`595.28×841.89 pt`）、安全边距 `80 px`、间距 `16 px`，支持 `2×4` / `3×5` / `4×6` 三种网格及裁剪参考线；支持单页存相册 PNG、`@kit.PDFKit` 多页 PDF 生成并经 `DocumentViewPicker` 导出、`print.print` 调起系统打印。
- **NFC 批量连写与只读锁定（`NfcBatchPage` + `NfcTagService`）**：支持按收纳处筛选待写箱盒队列，同轮次自动拦截重复 UID；支持 `NDEF`（`canSetReadOnly` + `setReadOnly`）与 `NDEF_FORMATABLE`（`formatReadOnly`）永久只读锁定，须二次不可逆确认，写入结果带马达触觉反馈。

### 5.5 隐私锁、多卡片矩阵与碰一碰分享协议（方向 5）
- **私密锁（`PrivacyLockPrefsService` + `UserAuthService`）**：使用 `@kit.UserAuthenticationKit` `ATL2`（指纹/人脸/锁屏 PIN）；开启前校验设备至少有一种可用验证方式防自锁；进后台立即清空全部单次会话解锁并遮蔽私密页面；切回前台若离线时长 `>= 5000 ms`（或时钟异常）重新拉起应用锁遮罩。
- **3 类桌面卡片矩阵（`FormSyncService`）**：串行刷新队列防旧请求覆盖新绑定；`expiry_guard_widget` 自动排除私密空间/箱盒物品；`box_peek_widget` 读取贴纸 fd 经 `formImages` + `memory://` 传输并在 `finally` 关闭全部 fd，若绑定目标上锁则立即刷新为「私密收纳盒已锁定」且不传贴纸。
- **碰一碰与系统分享（`KnockShareService`）**：箱盒详情页分享纯文本清单（`PLAIN_TEXT`，上限 2000 字，上锁盒/空间无论本次是否解锁均拒绝分享）；备份页分享 `.sboxzip`（`ZIP_ARCHIVE`，存在私密内容或开启应用锁时禁止碰一碰直享，须点击按钮认证后分享）。

### 5.6 真机 vs 模拟器能力探测与降级对照

| 能力模块 | 真机能力 | 无硬件/模拟器降级 | 探测方式 |
| :--- | :--- | :--- | :--- |
| 端侧 AI 抠图 | `subjectSegmentation` 提取主体 + 7 款贴纸模板 | 降级为圆角拍立得相纸贴纸，仍支持模板与裁剪 | `canIUse('SystemCapability.AI.Vision.SubjectSegmentation')` |
| 包装效期 OCR | `textRecognition` 识别日期并自动回填 | 提示不支持离线 OCR，改为手动选日期 | `canIUse('SystemCapability.AI.OCR.TextRecognition')` |
| NFC 读写与批量 | 前台 `readerMode` 读写/格式化/只读锁，桌面一碰拉起 | 内置「模拟碰一碰」注入真实路由，或改用二维码标签 | `canIUse('SystemCapability.Communication.NFC.Tag')` + `isNfcOpen()` |
| 二维码扫码 | `scanBarcode.startScanForResult` 扫码直达 | 提示不支持扫码，离线生码与打印仍可用 | `canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')` |
| 代理提醒通知 | `reminderAgentManager` 24 日滚动离线通知 | 提示设备不支持 / 通知未开启 / 需 AGC Profile 授权 | `canIUse('SystemCapability.Notification.ReminderAgent')` + `isNotificationEnabledSync()` |
| 系统日历日程 | `calendarManager.editEvent()` 免权限创建日程 | 隐藏或提示设备不支持系统日历 | `canIUse('SystemCapability.Applications.CalendarData')` |
| 离线 PDF 导出 | `@kit.PDFKit` 合成 A4 多页 PDF 导出 | 提示不支持 PDF，保留单页 PNG 相册保存 | `canIUse('SystemCapability.OfficeService.PDFService.Core')` |
| 系统打印服务 | `@kit.BasicServicesKit` `print.print()` 调起系统打印 | 提示不支持系统打印，引导导出文件 | `canIUse('SystemCapability.Print.PrintFramework')` |
| 华为碰一碰 / 系统分享 | `harmonyShare.on('knockShare')` + `systemShare` | 碰一碰不可用时引导手动按钮系统分享；无系统分享时提示 | `canIUse('SystemCapability.Collaboration.HarmonyShare')` / `SystemShare` |
| 小艺意图注册 | `insightIntent.shareIntent()` 注册固定入口 | 遇 `1000101101/1000101201` 自动熔断，不影响主流程 | `canIUse('SystemCapability.AI.InsightIntent')` |
| 生物/锁屏认证 | `userAuth` ATL2 指纹/人脸/PIN 验证 | 无可用验证方式时禁止开启私密锁，防自锁 | `userAuth.getAvailableStatus(type, ATL2)` |
| 端侧离线语音与 NLP | `CoreSpeechKit` 离线 ASR + `AudioCapturer` 内存采集 + `NaturalLanguageKit` 相对时间抽取 | 不支持 ASR 或拒授 `MICROPHONE` 时自动退化为文字输入；热词按 UTF-8 ≤18 字节清洗并在异常时无热词重试；不支持 NLP 时回退本地正则 | `canIUse('SystemCapability.AI.SpeechRecognizer')` / `NaturalLanguage.TextProcessing` |

---

## 6. 构建、签名、AGC 权限配置与发版指南

### 6.1 环境要求
- **DevEco Studio**：支持 HarmonyOS SDK `6.1.1(24)` / `targetSdkVersion 26.0.0`（API 26）。
- **命令行必备环境变量**：
  - `DEVECO_SDK_HOME` 指向 DevEco Studio 安装目录下的 `sdk`；
  - `JAVA_HOME` 指向 DevEco Studio 自带 `jbr`，并将 `$JAVA_HOME\bin`、`tools\node`、`tools\hvigor\bin` 加入 `PATH`。

### 6.2 签名配置与 AGC 代理提醒能力状态（重点交接项）
`build-profile.json5` 配置了 `default`（调试签名）与 `release`（发布签名）双目标。
- **安全脱敏红线**：严禁将证书文件（`.p12` / `.cer` / `.p7b` / `.csr`）、密钥库口令或开发机绝对路径写入文档、Prompt、截图或版本库；换机研发请在 **Project Structure -> Signing Configs** 重新配置本机证书。
- **AGC 受限能力与 Profile 更新（当前待办）**：
  - 因新增 `ohos.permission.PUBLISH_AGENT_REMINDER`，须在华为开发者后台（AGC）针对 **`物迹收纳（com.wuji.spotbox）`** 申请并通过「开放能力管理 → 开放能力申请 → 代理提醒」，勾选保存后**重新生成并下载新版发布 Profile 与调试 Profile**，再重新签名打包，否则真机发布提醒会报 `201`。
  - **2026-12-21 进度**：已为 `物迹收纳 (com.wuji.spotbox)` 提交代理提醒申请（服务单号 `<AGC_TICKET_ID>`，当前审核中）；过审后需勾选开启代理提醒，并分别更新发布 Profile（绑定发布证书 `<RELEASE_CERT_NAME>`）与调试 Profile，验证 `.p7b` 载荷包含 `PUBLISH_AGENT_REMINDER` 后完成 Debug HAP 与 Release APP 双构建验证。

### 6.3 常用命令行验证（Windows PowerShell）
```powershell
# 1. 本地单元测试（当前基线：32 套测试 / 277 项用例全部通过）
hvigorw --mode module -p module=entry@default -p product=default test --no-daemon

# 2. 全量清理并构建调试签名 HAP
hvigorw clean assembleHap --no-daemon

# 3. 打包上架用发布签名 APP（发版前请先确认 versionName/versionCode 与新版 .p7b）
hvigorw clean assembleApp -p product=release -p buildMode=release --no-daemon

# 4. 红线静态扫描（须均为 0 命中）
Select-String -Path 'entry\src\main\ets\**\*.ets' -Pattern '\b(any|unknown)\b'
Select-String -Path 'entry\src\main\ets\**\*.ets' -Pattern '@ohos\.'
```

### 6.4 自动化测试资产清点
- **本地纯逻辑单测（`entry/src/test/`，32 套 + `List.test.ets`，共 277 项用例，2026-12-25 全量通过）**：
  - 基础与历史回归：`LocalUnit`、`BackupRules`、`DeletionRules`、`SortOrderRules`、`InteractionRules`、`StageTwoDataCompat`、`StageTwoFixRegression`、`StageThreeUiRules`、`StageThreeFixRegression`、`StageFourInteractionRegression`、`StageFiveSharedElementRegression`、`StageSixSharedElementPolish`、`HelpCatalog`
  - 方向 1 新增单测包含 `InventoryRules`、`BatchIntakeRules`、`OcrV2Rules`。
  - 方向 2–5 新增单测：`ExpiryReminderRules`、`ThemeCatalog`、`CategoryTagRules`、`StickerStyleRules`、`AttachmentRules`、`SpaceMapRules`、`LabelLayoutRules`、`NfcBatchRules`、`PrivacyLockRules`、`FormMatrixRules`、`IntentRules`、`ShareSummaryRules`、`WideLayoutRules`
  - 方向 6 新增单测：`VoicePinyinRules`、`VoiceCommandRules`、`HoldingHandRules`
- **设备端集成/故障注入测试（`entry/src/ohosTest/ets/test/`，需真机/模拟器执行）**：
  - `Ability.test.ets`、`BackupFaultInjection.test.ets`、`DeletionRecovery.test.ets`

---

## 7. 华为应用市场审核要点与关键专项沉淀

> 完整、可执行的代码约束与检查清单请统一以 [项目开发规范（docs/DEVELOPMENT_STANDARDS.md）](DEVELOPMENT_STANDARDS.md) 为准；以下保留关键业务背景与提审事项。

### 7.1 华为应用市场实测与提审须知
1. **NFC 硬件依赖提审必传真机演示录屏**：在 AGC 应用审核信息「自测文件」上传从冷启动开始的真机录屏，覆盖：干净空态创建收纳处/盒 → 拍照离线抠图与效期录入 → 实体 NFC 贴纸写入 → 退回桌面一碰直达 → 离线二维码生成/扫码与 `.sboxzip` 备份自检。
2. **权限最小化核验**：每次提审前务必复核 `entry/src/main/module.json5` 仅包含已批准的 5 项离线权限，无 `INTERNET`、`CAMERA`、相册或日历权限，且无首启示例数据。
3. **HarmonyOS 6.1 ArkUI 刷新铁律**：严禁向自定义 `@Builder` 按值传递响应式基础类型/数组；所有 `ForEach` 必须使用包含可变字段的复合 Key；异步查询须带递增序列防竞态覆盖。

### 7.2 P0-2 最近删除与第三轮并发/快照加固摘要
- **最近删除**：删除收纳处/盒/物品前读取最新影响范围与 `signature`，事务内二次比对签名防确认与执行间的数据变更误删；写入 `deleted_records` 快照并弹 9 秒撤销条；永久删除前置校验子级传递依赖，贴纸及受管媒体统一入 `sticker_cleanup_queue`，仅在活跃数据、最近删除、未完成恢复任务三处均无引用时才物理删除。
- **恢复前快照加固**：`writeSnapshotMeta` 采用临时文件 + `fsync` + 完整性校验值复核 + 原子 `renameSync` + 再次复核；数据库提交确认后先有效化快照为 `valid`，再清理旧媒体；`selectPrunableSnapshots` 始终保留全局最新有效快照与未完成任务引用快照。

### 7.3 v1.1 交互动效、转场与长文本规范摘要
- **折叠卡片、长按共享元素菜单与排序**：展开/折叠 240ms；长按按压 0.965 → 浮起 1.065 → 回落 1.05，独立模糊层与轻遮罩并行；页面转场统一整页滑入（Push 240ms）/ 滑出（Pop 200ms）+ 30% 视差，配合 `PageEntryGate` 错峰提交首屏异步明细，首页高频列表卡片与 Dock 不使用高成本实时 `.shadow()`。
- **长文本统一排版**：严禁使用固定字符切片或文字旁放置「全文」「详」胶囊；统一走 ArkUI 原生 `Text`（`maxLines` + `TextOverflow.Ellipsis` + `WordBreak.BREAK_ALL` + 右侧徽章 `flexShrink(0)`），长按受限文字弹出 `TextDetailOverlay` 查看全文并复制。
- **二级问号帮助系统**：全部说明收敛至 `common/HelpCatalog.ets`（15 个帮助主题），主界面保持简洁；新增功能说明同步维护至对应主题，不在页面散落长段常驻说明。

### 7.4 当前已知待验证与待收口项
1. **AGC 代理提醒 Profile 生效与真机实测**：待服务单 `<AGC_TICKET_ID>` 过审后重签 Profile，真机实测离线到期通知到达与点击跳箱盒/临期页。
2. **真机硬件端到端复核**：多主体分割、连拍、包装 OCR、批量失败回滚与盘点、热敏打印机/系统打印、PDF 导出、NFC 批量连写与只读锁定、华为碰一碰分享、小艺意图唤起、3 类桌面万能卡片添加与绑定、桌面长按快捷方式、端侧离线语音识别/播报（含飞行模式断网、拒授麦克风降级、切后台即时停麦与语音撤销）、生物识别私密锁 5 秒重锁、平板/2in1 三栏拖拽与 `ohosTest` 设备端故障注入用例（当前仅完成本地编译与 275/275 单元测试验证，尚未在真机全量跑通）。
3. **版本升级发版前动作**：同步升级 `AppScope/app.json5` 中的 `versionName` 与 `versionCode`，并新增对应版本发布说明。
