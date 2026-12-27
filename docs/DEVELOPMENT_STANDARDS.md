# 《物迹（SpotBox）》项目开发规范

> **适用范围**：`WuUJI` HarmonyOS NEXT 工程全部业务代码（`entry/src/main/ets`）、配置文件、资源文件、测试代码（`test` / `ohosTest`）及工程文档。任何后续开发者或 AI 编码助手在修改代码前必须遵守本规范。  
> **配套交接文档**：架构全景、目录明细、表结构、协议与 AGC 配置状态见 [项目交接文档（docs/HANDOFF.md）](HANDOFF.md)。

开始任务前，先核对 `AppScope/app.json5`、`entry/src/main/module.json5` 与 `entry/src/main/resources/base/profile/main_pages.json`。改动须收敛在任务涉及范围，不触碰无关本地变更；凡调整数据模型、权限、对外归档协议、系统配置或页面交互行为，必须同步更新交接文档、本规范与对应自动化测试。

---

## 一、不可妥协的工程与合规红线

1. **纯血鸿蒙 Stage 模型与严格 ArkTS**
   - 仅使用 HarmonyOS NEXT Stage 模型与 ArkTS，**严禁引入 C++/NDK/CMake 或第三方网络/UI/图像封装库**，全部端侧能力必须直接调用系统原生 `@kit.*`。
   - `entry/src/main/ets` 下全部系统模块必须使用 **`@kit.*` 标准导入**，严禁使用旧版 `@ohos.*` 导入（仅 `entry/src/test`、`entry/src/ohosTest` 的 `@ohos/hypium`、`@ohos/hamock` 例外）。
   - **严禁出现 `any`、`unknown`**、隐式参数/返回类型或无接口声明的对象字面量；所有类成员、函数签名、数组元素类型须显式标注（ArkUI `build()` 等框架约定签名按工程写法）。
2. **绝对零联网与最小化离线权限**
   - `entry/src/main/module.json5` **严禁声明 `ohos.permission.INTERNET`** 或任何网络、推送云通道、定位、统计埋点、广告与内购相关权限或 SDK。
   - **严禁申请敏感隐私权限**：`CAMERA`、`READ_IMAGEVIDEO`、`WRITE_IMAGEVIDEO`、`READ_CALENDAR`、`WRITE_CALENDAR`。对应交互必须严格走鸿蒙零权限安全通道：
     - 拍照 / 选图：`@kit.CameraKit` `cameraPicker.pick` / `@kit.MediaLibraryKit` `PhotoViewPicker`
     - 保存图片到相册：ArkUI 安全控件 `SaveButton` 临时授权 + `photoAccessHelper.MediaAssetChangeRequest`
     - `.sboxzip` 归档与 PDF 导入导出：`@kit.CoreFileKit` `picker.DocumentViewPicker`
     - 添加到期日程至系统日历：`@kit.CalendarKit` `calendarManager.editEvent()`（免日历权限拉起系统编辑页）
   - 当前仅允许声明以下 **7 项本地离线权限**，增减任何权限必须先做合规评审并同步更新文档与 AGC Profile：
     - `ohos.permission.NFC_TAG`（NFC 前台读写与一碰拉起）
     - `ohos.permission.VIBRATE`（长按菜单与 NFC 写入触觉反馈）
     - `ohos.permission.PUBLISH_AGENT_REMINDER`（受限 ACL 能力，离线到期代理提醒，需 AGC 审批并重签 Profile）
     - `ohos.permission.PRINT`（单张箱贴与 A4 拼版系统打印）
     - `ohos.permission.ACCESS_BIOMETRIC`（应用与空间/箱盒生物识别及锁屏认证）
     - `ohos.permission.MICROPHONE`（端侧离线语音指令前台采集，普通动态权限，拒权支持 `requestPermissionOnSetting` 二次引导，音频仅内存分片喂入离线识别器，严禁落盘与后台占麦）
     - `ohos.permission.DETECT_GESTURE`（`system_grant` 普通权限，智感握姿感知左右手持自动切换悬浮语音按钮贴边，前台订阅、后台成对释放）
3. **首启零测试数据与特性门控基线**
   - 严禁首次启动预置示例收纳处/收纳盒/物品或提供「生成示例贴纸」按钮（华为应用市场审核指南 3.4 驳回项）。空态仅允许展示简洁事实文案、新建入口与 4 页引导。
   - 后续潜在增值功能切点统一收敛在 `common/FeatureGate.ets`（`FeatureKeys`），当前版本全量免费返回 `true`；严禁绕过 `FeatureGate` 在页面硬编码付费拦截，亦不得在未立项前引入支付或广告 SDK。
4. **构建配置稳定与凭据脱敏红线**
   - 默认保持 `bundleName: com.wuji.spotbox`、设备类型 `phone / tablet / 2in1`、`targetSdkVersion: 26.0.0`、`compatibleSdkVersion: 6.1.1(24)`、`default` 与 `release` 双 product 稳定。
   - 严禁手动编辑 `build/`、`.hvigor/`、`oh_modules/` 等构建生成目录；严禁将 `.p12` / `.cer` / `.p7b` / `.csr` 证书、密钥库口令或本机绝对签名路径写入文档、截图、Prompt、日志或版本库。

---

## 二、目录分层与代码命名规范

### 2.1 模块分层边界（禁止反向依赖）

| 目录 | 职责边界 | 允许依赖 |
| :--- | :--- | :--- |
| `ets/common/` | 类型、常量、特性门控、主题/图标/帮助目录、路由分发与全部业务纯规则（`*Rules.ets`） | 除 `RouteDispatcher`、`Motion`、`Constants`、`IconCatalog` 外，**全部纯规则文件严禁依赖任何 `@kit.*`、`AppStorage` 或 UI 组件**，确保可直接进入本地单测 |
| `ets/data/` | `RdbHelper`（建库与迁移）、`OperationGate`（FIFO 写闸门）、`SpotBoxRepository`（全量事务仓储） | 依赖 `common/`、`services/BackupRules`、`services/DeletionRules`、`@kit.ArkData`、`@kit.CoreFileKit`、`@kit.AbilityKit`；**严禁依赖 `pages/`、`components/` 或 `router`** |
| `ets/services/` | 端侧离线服务（抠图贴纸、附件/地图、NFC/标签/打印/PDF、OCR/日历/提醒、备份归档、卡片同步、隐私锁、碰一碰/意图、各类 Prefs） | 依赖 `common/`、`data/` 与 `@kit.*`；**严禁反向依赖 `pages/` 或 `components/`** |
| `ets/components/` | 可复用 ArkUI 展示组件、弹窗、面板与浮层 | 通过 `@Prop` / `@Link` / `@StorageProp` 与回调与宿主页面通信；**严禁直接操作 `RdbHelper`** |
| `ets/pages/` | 8 个 `@Entry` 页面编排、状态协调、转场错峰、宽屏布局与快捷键响应 | 统一编排 `common/`、`data/`、`services/`、`components/` |
| `ets/widget/pages/` | 3 类桌面万能卡片 UI（`ExpiryWidgetCard`、`BoxPeekWidgetCard`、`QuickToolsWidgetCard`） | 仅使用 FormKit 卡片安全子集（禁用 `wordBreak` 等不支持属性），必须声明 `const storage = new LocalStorage(); @Entry(storage)` |
| `ets/entryability/` | 主 Ability 生命周期、窗口沉浸安全区、主题/深浅色同步、启动维护单飞、后台释放 NFC 与隐私锁切后台保护 | 协调 `common/`、`services/` 与 `AppStorage` |
| `ets/formability/`、`backupextension/`、`insightintents/` | 卡片生命周期、系统整机备份恢复、小艺前台意图执行 | 仅编排 `common/`、`data/`、`services/`，严禁直接渲染页面或泄漏私密数据 |

### 2.2 命名与静态检查约定
- **文件命名**：页面、组件、服务、数据类与规则模块统一使用大驼峰（`PascalCase.ets`），纯规则文件推荐以 `Rules.ets` 或 `Catalog.ets` 结尾，单测文件与被测模块同名并以 `.test.ets` 结尾。
- **符号命名**：类/接口/枚举使用 `PascalCase`，函数/方法/变量使用 `camelCase`，全局常量数组与配置表使用 `UPPER_SNAKE_CASE`。
- **未使用参数**：统一使用下划线前缀（如 `_oldArea`），满足 `code-linter.json5`（`@performance/recommended`、`@typescript-eslint/recommended` 及 `@security/*` 规则）。

---

## 三、数据持久化、并发安全、删除保护与归档规范

### 3.1 SQLite 建库与幂等迁移（`RdbHelper.ets` + `RdbSchemaRules.ets`）
- 并发初始化必须经 `RdbHelper.getStore()` 单飞闸门（`SingleFlight`），并维护 `openGeneration` 关闭代际防 `close()` 与 `open()` 竞态。
- 新增表或字段时：
  1. 在 `RdbHelper.createTables` 声明新表/新列，同时在 `RdbSchemaRules` 编写纯函数迁移判定规则，在 `migrateLegacySchema` 单事务内幂等执行 `ALTER TABLE`；
  2. 已存在 `sort_order` 字段时**严禁再次回填**，避免覆盖用户自定义排序；
  3. 分类名入库必须通过 `categoryName()` 校验（长度 `<=32`，兼容历史 `legacy_*` 记录除外，严禁 `__proto__` / `constructor` / `prototype`）。

### 库存和效期一致性

- 物品数量允许为零。安全库存 0..999999，开封月数 0..120，开封日和归还日使用本地零点，去向备注最多 64 字。借出状态 0/1/2 对应在位、临时取出和借出。
- 包装日期独立保存。展示、代理提醒、卡片和统计统一按 InventoryRules 计算，按本地自然日计算剩余天数，旧记录提前天数为 0 时按 30 天处理。公共补货和借出列表必须同时过滤两级锁。
- 批量入库上限 20 件，单图上限 8 个主体。所有前景图去重释放。多选和盘点应用时单事务提交，批量删除逐件重验签名，盘点取消不写库。

### 3.2 写并发闸门与定向刷新（`OperationGate.ets` + `DataChangeSignal.ets`）
- 所有持久化写操作必须进入 `OperationGate.runMutation` 的 FIFO 串行队列；备份导出/恢复独占任务入口前必须等待全部已接受的在途写入结束，任务期间拒绝新业务写入。
- 任意写操作提交成功后，必须调用 `DataChangeSignal.mark*()` 递增对应数据域版本，再按需触发 `ExpirySyncCoordinator.syncAll(context)` 同步刷新桌面卡片与代理提醒。
- 页面返回禁止无条件全量重查：应对比 `DataChangeSignal` 版本号决定刷新域；箱盒详情页仅在 `singleItemSaveSince` 确认「仅发生一次单物品保存」时走单条物品定向刷新，否则全量重载当前盒。

### 3.3 删除保护与统一媒体引用检查（`DeletionRules.ets` + `SpotBoxRepository.ets`）
- 删除收纳处 / 收纳盒 / 物品前，必须先读取最新影响预览并生成稳定 `signature` 供 `DeleteConfirmDialog` 展示；确认执行时在 SQLite 事务内重读最新实体与签名二次比对，不匹配返回 `signature_mismatch` 并刷新弹窗，杜绝确认期间数据变化导致误删。
- 业务删除将完整实体快照写入 `deleted_records` 并移除活跃表记录（同一事务），**严禁在业务删除或替换贴纸/实景图/附件时直接 `unlinkSync` 正式文件**。
- 全部受管媒体路径（`stickers/`、`sticker_sources/`、`attachments/`、`maps/`）的释放必须统一入队 `sticker_cleanup_queue`，仅当路径在以下四处均无引用时才允许物理删除：
  1. 活跃数据表（`items.sticker_path`、`items.sticker_source_path`、`items.attachments_json`、`spaces.map_image_path`）；
  2. 最近删除快照（`deleted_records.sticker_paths_json` / `payload_json`）；
  3. 未完成备份恢复任务（`restore_jobs` 的 `new_sticker_paths` 与 `cleanup_candidates`）；
  4. 多条记录共享同一路径时任一未删引用。
- 永久删除父级（收纳处/收纳盒）前必须在事务内检查 `deleted_records` 是否存在传递依赖子级，有子级时阻止删除并提示先删子级。

### 3.4 `.sboxzip` v3 离线归档、恢复前快照与系统整机备份
- 导出统一生成 `schemaVersion: 3` 归档（含 `spaces` / `boxes` / `items` / `categories` 及全部 4 类受管媒体文件），导入必须向下兼容 `v1 / v2 / v3`。导出前缺任一受管媒体文件须中止，绝不生成残缺归档。
- 解压前必须完成 ZIP 魔数与中央目录预检（`BackupLimits`：归档 `<= 512 MB`、解压 `<= 1 GB`、条目 `<= 5000`、目录深度 `<= 8`、拒绝路径穿越与多 `manifest.json` 歧义）。
- 恢复前快照元数据 `snapshot_meta.json` 必须含完整性校验值，采用「临时文件写入 + `fsync` + 校验复核 + 原子 `renameSync` + 正式文件复核」落盘；数据库提交抛错后必须重查 `restore_jobs.progress`，在 `unknown` 态下**绝不删除新媒体、不降级任务、不覆盖既有有效快照**。`pruneSnapshots` 始终保留全局最新有效快照与未完成任务引用快照。
- 凡新增持久化媒体子目录或 Preferences 库，必须同步核对 `entry/src/main/resources/base/profile/backup_config.json` 的 `includes` 与 `excludes`（包含数据库、偏好与正式媒体目录，排除 `cache/`、快照与临时目录）。

---

## 四、鸿蒙端侧能力、资源句柄与硬件协同规范

1. **能力探测与优雅降级（强制）**
   - 调用任何依赖硬件或平台特性的能力（主体分割、离线 OCR、NFC、扫码、代理提醒、系统日历、PDF 服务、系统打印、华为碰一碰、系统分享、小艺意图、生物识别）前，必须先通过 `canIUse('SystemCapability.*')` 或 `userAuth.getAvailableStatus` 探测，并包裹 `try/catch` 返回可读中文状态，严禁在无能力设备或模拟器上崩溃或伪装成功。
2. **原生句柄零泄漏（强制）**
   - 所有 `image.ImageSource`、`image.PixelMap`、`image.ImagePacker`、`pdfService.PdfDocument`、`pdfService.PdfPage` 与 `fileIo.File`（含 `FormSyncService` 传给卡片的 `formImages` fd）必须在 `try / finally` 中成对 `release()` / `releaseDocument()` / `closeSync()`。
   - 所有事件监听（`avoidAreaChange`、`environment`、`readerMode`、`knockShare`、`userAuth.on('result')`）与定时器必须在对应 `stop()` / `aboutToDisappear()` / `onWindowStageDestroy()` / `onDestroy()` 中成对解绑与清理。
3. **贴纸、附件与实景图两阶段落盘**
   - `StickerPipelineService` 访问 CoreVision 共享引擎必须走串行任务队列，防止已取消面板的在途调用并发冲突。
   - 贴纸（`512×512 PNG`）、贴纸底图（`src_*.jpg <= 4 MB`）、物品附件（最多 4 张，`<= 1600 px / <= 4 MB`）、空间实景图（`<= 1920 px / <= 4 MB`）统一先在 `cacheDir/*_stage/` 完成压缩与文件魔数校验，提交时复制到 `filesDir/` 并校验字节数与签名；数据库写失败时立即清理新建文件并保留预览可重试。
4. **NFC 前台读卡与批量只读锁定**
   - `EntryAbility.onBackground()`、弹层关闭与页面退出必须调用 `NfcTagService.stopReader()`；`tag.off('readerMode')` 须带 `isReaderRegistered` 布尔守卫防止 `3100203` 异常。
   - `NdefTag.connect()` / `NdefFormatableTag.connect()` 为同步 `void`（不可 `await`），断开连接统一调用 `resetConnection()`。
   - NFC 批量连写必须通过 `isDuplicateSessionUid` 拦截本轮重复写入的 UID；永久只读锁定（`setReadOnly` / `formatReadOnly`）默认关闭且必须经过 `canEnableReadOnlyLock(requested, confirmed)` 二次不可逆确认。
5. **标签渲染、A4 拼版与系统打印**
   - 热敏黑白模式（`thermal_bw`）必须执行灰度阈值二值化并保留圆形标签外透明像素；二维码边距在单色热敏模式下不少于 `3`（`clampQrMargin`）。
   - A4 拼版固定画布 `1654×2339 px`（PDF 页尺寸 `595.28×841.89 pt`）、安全边距 `>= 80 px`，裁剪线必须紧贴真实标签边缘；PDF 导出与 `print.print` 不可用时平滑降级为单页 PNG 保存相册。
6. **离线到期代理提醒与系统日历**
   - `ExpiryReminderService` 采用单飞收敛队列，按 `groupId = 'spotbox_expiry_digest'` 管理自有提醒，最多滚动安排 **24 个自然日**，不补发历史日期；通过双哈希计划签名防无变更重复取消发布；错误码 `201 / 1700001 / 1700002` 须提示明确中文原因与引导，取消已过期提醒的 `1700003` 静默忽略。
   - 系统日历导出严格走 `calendarManager.editEvent()`，仅在设置有效到期日时触发，严禁绕过系统页直写或申请日历权限。

---

## 五、隐私隔离红线（方向 5 强制约束）

开启应用私密锁或将空间/收纳盒设为私密后（收纳处上锁级联保护其下全部收纳盒与物品），所有子系统必须遵守以下隔离规则：

| 触点 | 强制约束 |
| :--- | :--- |
| **开启防自锁** | 仅当 `UserAuthService.availableTypes().length > 0`（至少存在指纹/人脸/锁屏 PIN 之一）时才允许开启应用锁或私密锁；关闭应用锁同样需验证身份。 |
| **前后台切换** | `onBackground()` 立即清空全部内存态单次解锁记录并遮蔽私密页面；`onForeground()` 离开 `>= 5000 ms`（或系统时钟回退）自动重新拉起应用锁遮罩。 |
| **桌面万能卡片** | `expiry_guard_widget` 排除一切私密物品；`box_peek_widget` 绑定私密盒时只返回「私密收纳盒已锁定」占位，严禁传出贴纸 fd。 |
| **全局搜索与小艺意图** | 搜索结果排除私密物品；`IntentShareService` 仅分享固定功能入口，严禁向系统索引推送用户数据；`OpenSpotBox` 必须校验 `listUnlockedBoxes` 后才放行路由。 |
| **端侧离线语音管家** | 仅检索公开收纳处与收纳盒，私密空间/盒绝不参与匹配或暴露存在性；应用锁未解锁前禁止快捷入口自动开麦；切后台或遮蔽时强制调用 `VoiceSpeechService.stopAll()` 释放麦克风与播报引擎；语音文本不落盘。 |
| **箱盒清单分享 / 碰一碰** | 上锁收纳盒或所属空间上锁时，**即使当前会话已临时解锁，也严禁分享纯文本清单**（`buildShareSummary` 与 `KnockShareService` 双重拦截）。 |
| **完整备份 `.sboxzip` 分享** | 因 `.sboxzip` 文件未加密，凡开启应用锁或存在任意私密内容时：禁止碰一碰直享（必须拒绝并引导点击按钮），点击「分享 .sboxzip」按钮必须先经 `PrivacyLockPrefsService.verify()` 通过认证且确认未切后台/未切页。 |
| **宽屏三栏跨盒拖拽** | 源盒、目标盒或其所属收纳处任一处于上锁态时，`canMoveDraggedItem` 必须返回 `false` 拒绝拖放。 |

---

## 六、UI 视觉、主题、动效、长文本与多端适配规范

### 6.1 多主题、深浅色与对比度规范
- 内置 5 套手账主题（`warm_cream` / `matcha` / `kraft` / `mist_blue` / `sakura`）× 浅色/深色（`system` / `light` / `dark`），统一由 `ThemeCatalog` + `ThemePrefsService` 维护。
- **动态主题响应强制写法**：所有页面与组件在渲染中使用主题色时，必须订阅 `@StorageProp('themeRev') themeRev: number` 并通过 `AppColors.forRevision(this.themeRev)` 获取调色板，禁止把页面底色、卡片底色、文字色或边框色写死为浅色 Hex（导出画布的贴纸纸色与热敏黑白画布除外）。
- 新增或调整主题色值后，必须通过 `ThemeCatalog.test.ets` 的 WCAG 对比度断言（保证深浅双模式下文字与主按钮可读）。

### 6.2 HarmonyOS 6.1 ArkUI 刷新与渲染性能铁律
1. **严禁向自定义 `@Builder` 按值传递响应式基础类型或数组**：在 HarmonyOS 6.1 局部刷新引擎下按值传参会截断状态依赖追踪，导致点击无视觉反馈。需响应 `@State`/`@Link` 的 UI 块应直接内联、使用无参 `@Builder` 读 `this.xxx`，或使用 `$$` 引用参数对象。
2. **所有 `ForEach` 必须使用包含可变渲染字段的复合 Key**：禁止仅用静态 `id` 作为 `keyGenerator`；须按 `CardRefreshRules` 拼接 `updatedAt`、名称、数量、效期、NFC/锁定状态及 `themeRev` 等影响渲染的字段。
3. **异步请求防竞态**：所有异步搜索、临期加载、详情刷新须使用 `AsyncRequestGuard` 或递增请求序号，旧请求晚到时直接丢弃。
4. **整页滑动转场与首帧错峰**：
   - 页面转场统一为整页滑动（Push 240ms 入场 + `-30%` 视差；Pop 200ms 退场 + `-30%` 复位），不叠加整页透明度，禁止使用几十 vp 的小位移造成「先停住再闪切」。
   - 进入子页通过路由传递轻量预览快照实现首帧立即可见，异步明细经 `PageEntryGate` 等待 Push 转场结束（含 60ms 缓冲）后再提交 `@State`。
   - 首页高频列表卡片与底部 Dock / NFC 主按钮禁止使用高成本实时 `.shadow()`，避免 GPU 离屏合成掉帧。
5. **动效统一由 `Motion` 管控**：禁止在 `build()` 或动画计算中同步查询系统无障碍开关，一律读取 `Motion.reduced()` 缓存（启动与回前台刷新）；减弱动效时时长归零且关闭模糊与位移，低性能设备时长缩放 `0.85`、模糊降级为 `BlurStyle.Thin`。
6. **开屏品牌接力**：D1 双层轮廓和圆点独立入场，720ms 后开始向首页品牌区接力，普通设备完整时长约 1120ms。图标与标题根据 `Index.BrandMark` 的实际窗口矩形对齐，接力期间首页品牌占位保留且隐藏，退场后原位显示。减弱动效、低性能、手动跳过或找不到目标时使用静态展示或简化淡入；深链继续跳过开屏。

### 6.3 长文本统一排版与二级帮助系统
- **长文本铁律**：严禁使用固定字符/视觉单位切片（不得恢复 `TextPreviewUtil` 的切片能力），严禁在文字旁放置「全文」「详」胶囊。所有受限文本统一采用 ArkUI 原生 `Text`（`.maxLines(n)` + `.textOverflow({ overflow: TextOverflow.Ellipsis })` + `.wordBreak(WordBreak.BREAK_ALL)` + `.layoutWeight(1)`），右侧徽章与操作按钮一律 `.flexShrink(0)`；受限文本统一绑定 `LongPressGesture` 打开 `TextDetailOverlay` 查看全文并复制。桌面卡片不支持 `wordBreak`，仅使用 `maxLines(1)` + 省略。
- **二级问号帮助铁律**：主界面只保留标题、核心业务数据与操作入口，不在页面散落长段常驻说明；所有功能解释统一维护在 `common/HelpCatalog.ets`（唯一数据源，当前 16 个主题），页面通过 `HelpEntry` 唤起 `HelpOverlay`（`zIndex(60)`，高于排序浮层与长按菜单；返回键 / `Esc` 优先关闭，离页自动清理）。

### 6.4 多端响应式断点、安全区与快捷键
- **响应式三栏断点（`WideLayoutRules.columnCount`）**：`< 760 vp` 单栏（底部 Dock）；`760–959 vp` 双栏（左侧导航栏 + 主内容）；`>= 960 vp` 三栏工作台（左侧导航 + 中栏空间/盒列表 + 右栏 `WideBoxInspectorPanel` 速览与跨盒拖拽）。
- **安全区规范**：手机与平板启用全屏沉浸并通过 `safeTopVp` / `safeBottomVp` 避让状态栏与导航条；`2in1` 桌面端不强制全屏沉浸且上下安全区归零。
- **键盘快捷键**：保留全局 `Ctrl+1/2/3/4`（切 Tab）、`Ctrl+K` / `Ctrl+F`（搜索）、`Ctrl+J`（语音管家）、`Ctrl+T`（NFC 与贴纸菜单）、`Esc`（按层级优先关闭帮助/语音管家/菜单/弹层/编辑），以及页内 `Ctrl+N`（新建收纳处/添加物品）与 `Ctrl+S`（保存物品）。

---

## 七、提交与发布自检门禁

每次改动提交或发版前，按变更范围执行以下门禁检查并记录结果：

| 变更范围 | 必跑验证与交付依据 |
| :--- | :--- |
| **仅文档** | 核对路径、链接、表结构、权限清单、模块数量与命令与代码现状一致；明确区分「本地已验证」与「真机待实测」项。 |
| **代码 / 配置 / 资源** | 1. 静态红线扫描：`entry/src/main/ets` 下 `any`/`unknown` 为 `0`、`@ohos.` 导入为 `0`；<br>2. 复核 `module.json5` 仅含 7 项离线本地权限且无网络/敏感权限；<br>3. 执行 `hvigorw clean assembleHap --no-daemon` 退出码 `0`、0 Error。 |
| **数据层 / 备份 / 删除 / 纯规则** | 执行全量本地单测 `hvigorw --mode module -p module=entry@default -p product=default test --no-daemon`，确认全部用例（当前基线 **277/277**）`Failure: 0, Error: 0`；新增规则或迁移必须补齐单测。 |
| **端侧能力 / 提醒 / 标签 / NFC / 隐私** | 验证 `canIUse` 降级路径、原生句柄释放与隐私隔离规则；涉及 `PUBLISH_AGENT_REMINDER` 时须确认 AGC 审批通过且 `.p7b` Profile 包含该权限，并做真机实测。 |
| **UI / 主题 / 动效 / 多端布局** | 检查 5 套主题×浅/深色、`<760` / `760–959` / `>=960 vp` 断点、大字体与长文本不溢出、`HelpCatalog.test.ets` 通过；未在真机复测的视觉项须在交付说明中明确标注。 |
| **发布候选（Release）** | 1. 确认 `AppScope/app.json5` 的 `versionName` 与 `versionCode` 已按本次发布递增；<br>2. 确认本机发布签名与新版 `.p7b` 已就绪；<br>3. 执行 `hvigorw clean assembleApp -p product=release -p buildMode=release --no-daemon` 成功并核对产物包名、版本与 SHA-256；<br>4. 提审附带冷启动真机 NFC 演示录屏；<br>5. 再次确认文档、日志与提交物不含任何证书、口令或本机绝对路径。 |
