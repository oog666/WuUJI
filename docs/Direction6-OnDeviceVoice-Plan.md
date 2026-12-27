# 《物迹（SpotBox）》方向 6 规划方案：端侧离线语音与一句话收纳管家

> **文档状态**：已实现并通过本地单测、构建与真机迭代验证（已按实测反馈合并至搜索页、接入智感握姿悬浮语音键、移除 TTS 语音播报并修复系统热词 UTF-8 字节上限）  
> **创建日期**：2026-12-25  
> **适用工程**：`WuUJI`（`com.wuji.spotbox`，`compatibleSdkVersion: 6.1.1(24)` / `targetSdkVersion: 26.0.0`）  
> **前置基线**：严格遵守 [项目开发规范](DEVELOPMENT_STANDARDS.md) 与 [项目交接文档](HANDOFF.md)（零联网、纯血 Stage + 严格 ArkTS、隐私隔离与并发写闸门红线）

---

## 1. 背景与可行性调研结论

### 1.1 原始诉求
探索“对小艺说一句‘把某某放到哪里’或‘某某还有多久过期’时自动调用物迹”的产品可行性与技术规划。

### 1.2 平台与 SDK 核查结论（为什么收敛到纯端侧）
结合本机 HarmonyOS SDK `6.1.1(24)` / `26.0.0` 接口声明与华为开放平台现行准入规则，明确划定以下技术边界：

| 评估对象 | 可行性结论 | 关键事实依据 | 本方向处置 |
| :--- | :--- | :--- | :--- |
| **小艺公网意图分发（Intents Kit / 端侧意图全网唤醒）** | **不纳入主线** | 意图能力申请、小艺开放平台注册与公网分发**仅面向企业开发者**；未过审的 HAP 意图仅能在开发者真机「意图框架调试」本地自测，普通用户无法触发；且“家庭收纳/效期”属于非标准自定义垂域，不带应用名易被小艺原生记忆/备忘录截胡 | **不走企业申请**；保留现有 `SpotBoxIntentExecutor` 与 `IntentShareService` 的极简熔断逻辑不动，避免无效投入 |
| **端侧大模型（`DataAugmentationKit.localChatModel`）** | **不纳入主线** | 需提交华为工单申请白名单（Trustlist），且现阶段主要面向 PC/2in1（7B Qwen），无法普适覆盖手机端 | **不引入** |
| **端侧离线语音识别 + 离线播报（`@kit.CoreSpeechKit` + `@kit.AudioKit`）** | **完全可行（主力）** | `speechRecognizer` 为原生中文离线模型（`online: 1`），`textToSpeech` 为零权限离线中文播报；仅需普通动态权限 `MICROPHONE`（非受限 ACL，无需 AGC/企业审批），**0 联网** | **核心底座** |
| **端侧离线 NLP 时间/分词（`@kit.NaturalLanguageKit`）** | **完全可行（增强）** | `textProcessing.getEntity` 与 `getWordSegment` 零权限端侧离线运行，可直接解析“三个月后”“明年 5 月”等相对时间；无能力设备平滑回退本地正则 | **辅助解析层** |
| **桌面一步直达入口（万能卡片 + 静态 `Shortcuts`）** | **完全可行（主力）** | 桌面「快捷工具」万能卡片与 `shortcuts_config.json` 桌面长按快捷方式均对个人开发者零门槛开放，配合深链跳过开屏动画可 1 秒内弹出收音浮层 | **核心入口层** |

### 1.3 方向 6 产品定位
**方向 6（端侧离线语音与一句话收纳管家）**：在不依赖企业资质、不声明网络权限的前提下，通过**“桌面一步秒开 + 离线语音识别 + 本地词典反向语义解析 + 离线语音播报 + 受控安全确认”**，让用户像对话一样完成放物、移物、找物、查效期、改库存与借还登记，实现**100% 离线、零数据外传、个人开发者可直接上架**的语音收纳闭环。

---

## 2. 权限变更合规评审说明

按照 [项目开发规范](DEVELOPMENT_STANDARDS.md) 第 1.2 条“增减任何权限必须先做合规评审并同步更新文档”的要求，本次变更明确如下：

| 项 | 变更前（v1.1.1） | 变更后（方向 6） | 合规与审核说明 |
| :--- | :--- | :--- | :--- |
| **联网权限** | 0 项（严禁 `INTERNET`） | **保持 0 项** | 语音识别、自然语言处理与语音播报全部走系统端侧离线引擎，无任何网络请求 |
| **受限 ACL 权限** | 1 项（`PUBLISH_AGENT_REMINDER`） | **不新增** | 无需再次申请 AGC 受限能力或重签特殊 Profile |
| **本地普通权限** | 4 项（`NFC_TAG`、`VIBRATE`、`PRINT`、`ACCESS_BIOMETRIC`） | **新增 1 项：`ohos.permission.MICROPHONE`**（合计 6 项本地离线权限） | 普通 `user_grant` 权限；仅在用户主动触发语音面板收音时动态申请；`usedScene` 限定前台 `EntryAbility` 且 `when: "inuse"` |
| **录音零留存声明** | 无录音 | **仅内存流式转写，绝不写音频文件** | `AudioCapturer` PCM 分片仅在内存中直喂 `speechRecognizer.writeAudio`，松手或切后台立即释放，沙盒不存任何音频或语音历史 |
| **拒权/无麦降级** | — | **完整降级为同面板文本/输入法语音输入** | 用户拒绝麦克风授权、或在无麦克风/不支持离线 ASR 的设备上，自动切换为输入框直输，离线解析与离线 TTS 播报仍完整可用 |

> **实施期文档同步义务**：进入编码阶段修改 `entry/src/main/module.json5` 时，须同步更新 `docs/DEVELOPMENT_STANDARDS.md`、`docs/HANDOFF.md`、`README.md` 中的权限清单与 `entry/src/main/resources/base/element/string.json` 的权限申请理由文案。

---

## 3. 核心交互场景与四大指令体系

用户通过**桌面万能卡片 / 桌面长按快捷方式 / 应用内按钮 / 2in1 快捷键（`Ctrl+J`）**唤起半屏「一句话收纳管家」，支持以下 4 类高频自然口语：

### 3.1 指令矩阵

| 意图类别 | 典型自然口语示例 | 解析槽位 | 执行模式与反馈 |
| :--- | :--- | :--- | :--- |
| **`LOCATE`（找物 / 查盒）** | “护照放在哪里了”<br>“充电宝在哪”<br>“找一下剪刀”<br>“书房蓝盒子里有什么” | `itemQuery` / `locationQuery` | **只读直出**：半屏展示命中结果卡（收纳处 → 收纳盒 → 编号 → 位置备注 → 借出状态），可选离线语音念出答案；点击卡片一键跳转盒详情或实景地图高亮 |
| **`QUERY_EXPIRY`（查效期）** | “布洛芬还有多久过期”<br>“牛奶什么时候到期”<br>“最近有什么快过期了”<br>“药箱里有没有过期的” | `itemQuery?`、`locationQuery?`、`scope(all\|soon\|expired)` | **只读直出**：严格按 `InventoryRules.effectiveExpiryDate`（包装效期与 PAO 开封后到期取早）与本地自然日计算剩余/逾期天数；展示结果卡并离线播报 |
| **`PLACE_OR_MOVE`（放物 / 移物）** | “把护照放到书房蓝盒子里”<br>“把剪刀挪到阳台工具箱”<br>“买两盒布洛芬放客厅药箱，明年 8 月过期”<br>“充电线放在了玄关抽屉” | `itemName`、`targetLocation`、`quantity?`、`expiryDate?`、`actionHint(place\|move)` | **受控确认后写库**：绝不盲目静默写入；弹出清晰确认卡（含四态消歧），用户单点确认后经 `OperationGate` 落库，同步触发 `ExpirySyncCoordinator` 并提供撤销入口 |
| **`UPDATE_INVENTORY`（库存与借还）** | “布洛芬吃完了”<br>“电池用掉两节”<br>“电钻借给老王了，下周五还”<br>“电钻还回来了” | `itemQuery`、`deltaOrTargetQty?`、`loanAction(lend\|return)`、`loanTo?`、`loanDueAt?` | **受控确认后写库**：复用方向 1 `adjustItemQuantity` 与 `updateItemLoan`；弹出确认卡，支持修改数值/归还日期后一键落库 |

### 3.2 写操作四态安全确认机制（防误识别、防脏数据）
因端侧离线语音识别存在同音字与口误风险，所有写操作（`PLACE_OR_MOVE` / `UPDATE_INVENTORY`）均经过四态判定后再展示确认卡：

1. **状态 A（已有公开物品 + 目标盒唯一命中）**：展示「移动物品确认卡」（原位置 → 目标位置），一键确认即调用 `SpotBoxRepository.moveItemToBox`；若原盒与目标盒相同则直接友好提示“已在目标收纳盒中”。
2. **状态 B（新物品 + 目标盒唯一命中）**：展示「快速入盒确认卡」（可编辑的物品名、目标盒、数量、解析出的效期与默认分类提醒天数），一键确认即调用 `SpotBoxRepository.insertItem`（贴纸先走默认占位贴纸，保留入口“去补充拍照贴纸”）。
3. **状态 C（仅命中收纳处或存在多个同名/相似盒或物品）**：在确认卡内横排展示候选胶囊（最多 6 个按匹配度排序），用户点选其一即可确认，**严禁算法擅自替用户拍板**。
4. **状态 D（目标位置未命中任何现有收纳盒）**：明确提示“未找到「xxx」收纳盒”，提供两个清晰选择：① 从现有常用盒点选；② 勾选“顺便在某收纳处下新建该收纳盒”后再确认，防止把误识别词自动建出一堆垃圾盒子。

### 3.3 无法识别与兜底体验
对超出收纳范围的闲聊或噪声语句，不猜测不触发写库，在面板展示识别到的原文本（支持手动微调后重新解析）与 4 枚可点击示例指令胶囊，帮助用户快速形成说话习惯。

---

## 4. 系统架构与工程模块设计

### 4.1 端侧全链路数据流

```mermaid
flowchart TD
    subgraph ENTRY["极短触发入口（0 联网 / 0 企业审批）"]
        WGT["QuickToolsWidgetCard\n(桌面卡片一键直达)"]
        SC["shortcuts_config.json\n(图标长按快捷方式)"]
        BTN["Index / BoxDetail 语音按钮\n& 2in1 快捷键 Ctrl+J"]
    end

    subgraph ROUTE["启动与路由层"]
        EA["EntryAbility\n(冷热启动 / 后台强制停麦)"]
        RD["RouteDispatcher\n(quickAction='voice' · 跳过开屏)"]
    end

    subgraph UI["视图组件层"]
        SHEET["VoiceCommandSheet\n(半屏语音指令浮层 / 确认卡 / 消歧胶囊)"]
    end

    subgraph SVC["端侧离线服务层 (@kit.*)"]
        SP["VoiceSpeechService\n(AudioCapturer + CoreSpeechKit 离线ASR/TTS)"]
        CMD["VoiceCommandService\n(NaturalLanguageKit 相对时间 + 仓储检索与受控执行)"]
        PREF["VoicePrefsService\n(spotbox_voice_prefs 播报/自动收音偏好)"]
    end

    subgraph RULES["纯规则层 (0 @kit.* · 可本地单测)"]
        VR["VoiceCommandRules\n(句式分类 / 槽位抽取 / 模糊打分 / 四态判定)"]
        PR["VoicePinyinRules\n(轻量常用字拼音与同音归一化)"]
        INV["InventoryRules\n(统一效期/PAO/库存/借出规则)"]
        PRV["PrivacyLockRules\n(双级私密锁过滤)"]
    end

    subgraph DATA["本地持久化与同步层"]
        REPO["SpotBoxRepository + OperationGate"]
        SYNC["DataChangeSignal + ExpirySyncCoordinator"]
    end

    WGT & SC --> EA --> RD --> SHEET
    BTN --> SHEET
    SHEET --> SP & CMD & PREF
    EA -- "onBackground() 强制停麦" --> SP
    CMD --> VR & PR & INV & PRV
    CMD --> REPO --> SYNC
```

### 4.2 分层模块改动清单（严格遵循分层依赖红线）

| 分层 | 文件路径（新增 / 修改） | 职责边界与依赖约束 |
| :--- | :--- | :--- |
| **纯规则层** | `entry/src/main/ets/common/VoicePinyinRules.ets`（新增） | 常用家居/收纳高频汉字轻量无声调拼音映射、模糊音归一化（`z/zh`、`c/ch`、`s/sh`、`l/n`、`in/ing` 等）与编辑距离打分；**0 `@kit.*` 依赖** |
| **纯规则层** | `entry/src/main/ets/common/VoiceCommandRules.ets`（新增） | 文本清洗、四大意图分类、槽位提取、本地相对日期正则兜底、基于库快照（空间/盒/物品）的分级匹配打分、四态确认模型构建、播报文案生成；**0 `@kit.*` 依赖** |
| **公共常量与路由** | `Constants.ets` / `RouteDispatcher.ets` / `FeatureGate.ets` / `HelpCatalog.ets`（修改） | `FeatureKeys` 新增 `VOICE_COMMAND`；`RouteDispatcher.applyQuickAction` 支持 `'voice'` 与自动收音标记；`HelpTopicIds` 新增 `VOICE_COMMAND` 说明（含例句与离线说明） |
| **端侧服务层** | `entry/src/main/ets/services/VoiceSpeechService.ets`（新增） | 封装 `MICROPHONE` 权限探测与动态申请、`AudioCapturer` PCM 采集、`@kit.CoreSpeechKit` 离线 `speechRecognizer` 与 `textToSpeech`、串行状态机、超时自停与句柄成对释放 |
| **端侧服务层** | `entry/src/main/ets/services/VoicePrefsService.ets`（新增） | 维护 `spotbox_voice_prefs`（`ttsEnabled` 默认 `true`、`autoListenFromShortcut` 默认 `true`） |
| **端侧服务层** | `entry/src/main/ets/services/VoiceCommandService.ets`（新增） | 串联 `@kit.NaturalLanguageKit` `textProcessing.getEntity(DATETIME)`、查询公开快照（严格过滤私密空间/盒）、调用 `VoiceCommandRules` 生成预览计划、经 `OperationGate` 提交确认后的写操作并触发 `ExpirySyncCoordinator.syncAll` |
| **组件与页面** | `entry/src/main/ets/components/VoiceCommandSheet.ets`（新增） | 半屏（`<760 vp`）与居中模态（`>=760 vp`）自适应语音管家面板，遵循 `@StorageProp('themeRev')`、长文本原生截断、`Motion.reduced()` 与 `Esc` 返回关闭层级 |
| **组件与页面** | `Index.ets` / `BoxDetailPage.ets` / `EntryAbility.ets`（修改） | 接入 `quickAction === 'voice'` 直达弹层、深链跳过开屏、首页与盒详情唤起按钮、2in1 `Ctrl+J` 快捷键、`EntryAbility.onBackground()` 强制停止录音与播报 |
| **桌面入口与配置** | `QuickToolsWidgetCard.ets` / `module.json5` / `shortcuts_config.json`（新增/修改） | `QuickToolsWidgetCard` 提供「语音」快达入口；`module.json5` 声明 `MICROPHONE` 权限与 `ohos.ability.shortcuts` 元数据；新增 `shortcuts_config.json` 静态快捷方式 |
| **自动化测试** | `entry/src/test/VoiceCommandRules.test.ets`（新增）<br>`entry/src/test/VoicePinyinRules.test.ets`（新增） | 覆盖四大意图解析、相对日期、同音纠错、多盒歧义、不存在盒兜底、私密锁隔离与非法输入边界（目标新增 45+ 本地单测，并同步校验 `HelpCatalog.test.ets`） |

---

## 5. 端侧关键技术规格（已对齐本机 SDK 26.0.0）

### 5.1 离线语音采集与识别（`@kit.AudioKit` + `@kit.CoreSpeechKit`）
- **能力探测**：前置检查 `canIUse('SystemCapability.AI.SpeechRecognizer')` 与 `abilityAccessCtrl` 授权状态，不可用时无缝退化为文本输入并展示可读中文提示。
- **引擎初始化**：`speechRecognizer.createEngine({ language: 'zh-CN', online: 1, extraParams: { locate: 'CN', recognizerMode: 'short' } })`。
- **音频采集规格**（严格满足 `speechRecognizer.AudioInfo` 契约）：
  - 格式：`pcm`，采样率 `16000 Hz`，单声道（`soundChannel: 1`），位深 `16-bit`（`sampleBit: 16`）；
  - 分片喂入：每次 `1280 bytes`（约 `40ms`）调用 `writeAudio(sessionId, chunk)`；
  - 时长上限：SDK 硬上限 `60,000 ms`，业务层限定单次收音 **15 秒自动收口**，尾端静音约 `1.8s` 自动 `finish(sessionId)` 防止忘关麦。
- **强制句柄与监听释放**（对齐开发规范第 4.2 条）：
  - 在 `stop()` / `aboutToDisappear()` / `EntryAbility.onBackground()` 中串行执行：`AudioCapturer.stop()` → `AudioCapturer.release()` → `asrEngine.cancel/finish()` → `asrEngine.shutdown()`，全部包裹 `try / finally`，杜绝麦克风句柄泄漏或后台占用。

### 5.2 离线语音播报（`@kit.CoreSpeechKit` `textToSpeech`）
- **零权限纯离线**：前置检查 `canIUse('SystemCapability.AI.TextToSpeech')`，创建中文离线播报引擎；
- **体验控制**：
  - 用户可在面板右上角一键开关播报（持久化至 `VoicePrefsService`）；
  - 再次点击麦克风说话、关闭面板或切后台时立即调用 `ttsEngine.stop()` 静音打断，退场执行 `ttsEngine.shutdown()`；
  - 播报文案控制在 60 字内，聚焦结论（例如：“布洛芬在客厅家庭药箱，距离过期还有 45 天” / “未找到名为护照的公开收纳物品”）。

### 5.3 离线语义解析与本地词典反查（核心准确率保障）
- **为什么端侧不用大模型也能足够准**：
  1. **句式收敛**：家庭收纳动作集中在「放/移、找/问位置、问过期、用完/借还」4 类，纯规则引擎配合词序提取覆盖率高、耗时 `< 30ms` 且行为完全可预测；
  2. **离线时间实体增强**：当 `canIUse('SystemCapability.AI.NaturalLanguage.TextProcessing')` 可用时，调用 `textProcessing.getEntity(text, { entityTypes: [EntityType.DATETIME], timestamp: Date.now() })` 解析相对日期；不可用或超时时回退 `VoiceCommandRules` 纯正则解析（支持 `N天后 / N个月后 / 明年M月 / YYYY年M月D日`）；
  3. **本地真实词典反查 + 同音容错**：解析出 `itemQuery` 或 `targetLocation` 后，不直接依赖裸字面值，而是与用户本地 SQLite 公开的 `spaces`、`boxes`（`name` / `codeLabel` / `locationNote`）、`items`（`name` / `tagsJson`）做四级打分：
     - 精确匹配（100 分）
     - 子串 / 编号命中（80 分，如说“B01”命中 `B-01`）
     - 拼音同音归一化命中（70 分，解决离线 ASR 常见同音字如“布洛芬/不落分”、“蓝盒/兰盒”）
     - 编辑距离近似命中（55 分，自动标出“猜你想找”提示）
  - **复合位置拆分**：对于“书房蓝盒子”“客厅药箱”这类“空间 + 盒子”连读短语，同时按「完整匹配盒名」与「前缀匹配空间名 + 后缀匹配盒名」双路评分，大幅降低同名盒子误判。

---

## 6. 隐私隔离、并发安全与多端规范

### 6.1 私密锁隔离红线（逐项对齐开发规范第 5 章）
| 触点 | 强制约束 |
| :--- | :--- |
| **应用私密锁开启态** | 冷启动或离开 `>= 5000 ms` 未完成认证前，从桌面卡片/快捷方式进入 `quickAction='voice'` 时**禁止自动开麦**，必须先通过 `PrivacyLockOverlay` 验证后再唤醒语音面板 |
| **私密空间 / 私密收纳盒** | 语音查询与词典反查仅使用公开数据（`listUnlockedBoxes` 与双级锁过滤）；**即使当前会话曾在页面临时解锁，语音管家默认仍不暴露、不播报私密内容**，与公共搜索、桌面卡片保持一致 |
| **防存在性侧信道** | 语音询问私密盒内物品时，统一返回“未找到公开收纳记录”，绝不提示“存在于私密盒中” |
| **隐私落盘限制** | 语音转写文本与指令记录仅存当前面板内存态，关闭即清空，不写入 SQLite、不写入日志、不进入 `.sboxzip` 归档与系统整机备份 |

### 6.2 并发安全、性能与多端适配
- **写并发与定向刷新**：全部写确认经 `OperationGate.runMutation` 执行，成功后调用 `DataChangeSignal.mark*()` 并异步触发 `ExpirySyncCoordinator.syncAll(context)`，自动刷新 3 类桌面卡片与 24 日代理提醒；不破坏最近删除与媒体引用计数规则。
- **异步防竞态**：语音查询/解析链路使用递增 `requestSeq`（复用 `AsyncRequestRules` 思路），旧请求晚到直接丢弃。
- **动态主题与 ArkUI 铁律**：`VoiceCommandSheet` 订阅 `@StorageProp('themeRev')` 并通过 `AppColors.forRevision(this.themeRev)` 渲染 5 套手账主题×浅深色；严禁向自定义 `@Builder` 按值传响应式基础类型/数组；所有候选列表 `ForEach` 使用复合 Key；长文本使用原生 `maxLines` + `Ellipsis` + `WordBreak.BREAK_ALL` + 长按 `TextDetailOverlay`。
- **多端适配**：
  - `< 760 vp`（手机单栏）：底部半屏 Sheet，避让 `safeBottomVp` 与软键盘高度；
  - `>= 760 vp`（平板双栏 / 2in1 三栏）：居中圆角弹窗（最大宽 `520 vp`），支持键盘 `Ctrl+J` 打开、`Enter` 提交文本指令、`Esc` 优先停止录音再关闭面板。
- **整机备份核对**：新增偏好库 `spotbox_voice_prefs` 位于应用默认 `preferences/` 目录下，已自动包含在 `entry/src/main/resources/base/profile/backup_config.json` 中，无需新增受管媒体目录。

---

## 7. 桌面入口设计细节

1. **`QuickToolsWidgetCard`（现有 3 类万能卡片之一）**：
   - `1*2` 尺寸：调整或支持「语音」+「扫码」（或在卡片绑定页支持用户自定义快捷位，默认提供「语音」高优入口，兼顾老用户习惯）；
   - `2*2` 尺寸：保留 4 格布局，将高频「搜索 / 扫码 / 临期 / 语音」作为默认四键（“备份”保留在首页 Tab 3 与长按快捷方式，或提供绑定切换），确保桌面 1 次点击直达开麦。
2. **桌面图标长按 `Shortcuts`（新增 `resources/base/profile/shortcuts_config.json`）**：
   - `shortcut_voice_command`：「一句话收纳」→ `EntryAbility` (`quickAction: 'voice'`, `autoListen: true`)
   - `shortcut_scan`：「扫码找盒」→ `EntryAbility` (`quickAction: 'scan'`)
   - `shortcut_expiry`：「查看临期」→ `EntryAbility` (`quickAction: 'expiry'`)

---

## 8. 分阶段实施路线与验收门禁

### 阶段 6.1：语义大脑 + 文本/确认闭环 + 离线播报 + 桌面入口（建议先落地）
- **目标**：先打通 0 麦克风依赖的完整端侧指令闭环，验证所有句式、匹配、四态确认、写库同步与隐私隔离，并把单测基线拉满。
- **核心任务**：
  1. 实现 `VoicePinyinRules.ets` 与 `VoiceCommandRules.ets`（纯规则，含相对日期正则兜底）；
  2. 实现 `VoicePrefsService.ets` 与 `VoiceCommandService.ets`（接入 `SpotBoxRepository`、`OperationGate`、`ExpirySyncCoordinator` 与可选 `NaturalLanguageKit` 时间解析）；
  3. 在 `VoiceSpeechService.ets` 先落地离线 `textToSpeech` 播报；
  4. 实现 `VoiceCommandSheet.ets`、首页/盒详情唤起按钮、2in1 快捷键 `Ctrl+J`、`RouteDispatcher` `'voice'` 分发、`QuickToolsWidgetCard` 入口、`shortcuts_config.json` 与 `HelpCatalog` 新帮助主题；
  5. 编写并跑通 `VoiceCommandRules.test.ets`、`VoicePinyinRules.test.ets` 与 `HelpCatalog.test.ets`。

### 阶段 6.2：离线麦克风实时收音与安全收口
- **目标**：补齐“点一下直接开口说”的完整离线语音输入体验。
- **核心任务**：
  1. `module.json5` 新增 `ohos.permission.MICROPHONE` 与中文理由文案；
  2. 在 `VoiceSpeechService.ets` 完成动态授权请求、`AudioCapturer`（16kHz/16bit/单声道/1280B 分片）+ `@kit.CoreSpeechKit` 离线 `speechRecognizer` 流式识别、15 秒超时与静音自停；
  3. 接入 `EntryAbility.onBackground()` 强制停止录音与播报、验证拒权/无能力设备的无缝降级；
  4. 完善收音动效（遵循 `Motion.reduced()` 减弱动效关闭波形动画）。

### 阶段 6.3：真机实测、词典调优与发版收口
- **目标**：验证真实设备端到端表现并完成文档/版本门禁同步。
- **核心任务**：
  1. 华为真机飞行模式（完全断网）实测：桌面卡片一键开麦 → 语音放物/移物/找物/查效期/改库存/借还 → 离线播报 → 卡片与提醒刷新；
  2. 补强家居常见物品同音词映射表，优化多盒连读命中率；
  3. 同步更新 `docs/DEVELOPMENT_STANDARDS.md`、`docs/HANDOFF.md`、`README.md` 与新版本发布说明；
  4. 完成发版前全量门禁扫描与真机验收。

### 交付验收门禁（明确区分本地与真机项）

| 验收维度 | 本地编译与单测可验项 | 真机必测项（不可省略） |
| :--- | :--- | :--- |
| **静态与构建** | `entry/src/main/ets` 下 `any`/`unknown` 为 `0`、`@ohos.` 导入为 `0`；`module.json5` 仅含 6 项本地离线权限且无 `INTERNET`；`hvigorw clean assembleHap --no-daemon` 0 Error | Release 签名包安装冷启动与热启动验证 |
| **语义与规则** | 本地全量单测全部通过（基线 `252` + 新增 `>=45` 项，`Failure: 0, Error: 0`），覆盖四大意图、同音容错、四态歧义与私密过滤 | 真实普通话口语、语速变化与家居词汇离线 ASR 准确率实测 |
| **离线与硬件生命周期** | `canIUse` 分支探测与 `try/finally` 释放路径代码复核 | **飞行模式完全断网**实测离线识别与离线播报；拒授 `MICROPHONE` 权限降级；录音中途按 Home/锁屏切后台确认无红点/无麦占用 |
| **隐私与多端体验** | 私密过滤单测、5 套主题 WCAG 对比度与 `HelpCatalog` 校验通过 | 应用锁开启时点卡片确认先锁屏验证再开麦；私密盒物品语音询问确认不泄露存在性；手机/平板/2in1 断点与 `Ctrl+J`/`Esc` 快捷键验证 |

---

## 9. 远期平滑扩展预留（零返工架构）

当前规划刻意将「输入通道（桌面卡片/麦克风/文本）」与「语义执行大脑（`VoiceCommandRules` + `VoiceCommandService`）」完全解耦：
- **个人开发者阶段**：依靠纯端侧离线语音管家完整闭环，不受任何平台主体限制；
- **未来若升级企业主体**：仅需编写薄适配层，用 `@InsightIntentEntry` / `@InsightIntentFunctionMethod` 或 `AgentExtensionAbility` 直接调用已稳定的 `VoiceCommandService`，即可无缝接入小艺系统级分发，实现**零业务代码重写**。
