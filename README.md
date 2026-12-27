# 物迹（SpotBox）

> 纯血鸿蒙原生（HarmonyOS NEXT / Stage 模型）纯离线家庭收纳与实物贴纸管理应用。  
> 以「三级空间收纳 + 端侧离线 AI 抠图与贴纸工坊 + 空间实景地图 + NFC 一碰/批量连写与热敏/A4 打印标签 + 离线到期代理提醒与多尺寸万能卡片 + 生物识别私密锁 + `.sboxzip` v3 归档与系统整机备份」为核心能力，**零联网、零内购、零敏感隐私权限**。

---

## 核心特性

1. **三级空间收纳与平板/2in1 三栏工作台**：支持「收纳处 → 收纳盒 → 物品贴纸」折叠卡片、长按共享元素快捷菜单、拖拽排序与跨级移动；适配手机单栏（`<760 vp`）、双栏（`760–959 vp`）与平板/2in1 三栏速览（`>=960 vp`，支持右栏跨盒拖拽移动物品及快捷键 `Ctrl+1/2/3/4/K/F/N/T/S`）。
2. **端侧离线 AI 抠图、贴纸工坊与凭证附件**：通过 `CameraPicker` / `PhotoViewPicker` 获取照片，调用 `@kit.CoreVisionKit` 离线主体分割，支持 7 款离线手账贴纸模板（经典白边/奶油暖边/邮票锯齿/牛皮纸撕边/虚线剪贴/拍立得/和纸胶带）、保留压缩底图二次裁剪重切，以及每件物品最多 4 张原图/说明书/发票/保修卡附件。
3. **空间实景地图、主题外观与分类标签体系**：支持为收纳处上传房间/柜体实景照并给收纳盒打点定位（支持缩放平移与详情一键「看位置」）；内置 5 套手账主题（奶油暖橙/抹茶手账/复古牛皮纸/雾蓝书房/樱花和纸）× 浅/深色自适应、20 个空间图标 + 19 个箱盒图标、自定义分类与物品 `#标签` 检索。
4. **NFC 批量连写 & 多尺寸热敏/A4 拼版标签打印**：
   - 支持收纳盒级（`spotbox://open?boxId=<uuid>`）与收纳处级（`spotbox://open?spaceId=<uuid>`）NDEF 读写、自动格式化、NFC 批量连写（同轮去重 UID）与二次确认永久只读锁定；
   - 支持 5 种标签尺寸（经典竖版与 40×30 / 50×30 / 40×60 / 圆形 Φ30mm 热敏）× 4 款箱贴模板 × 热敏纯黑白模式；支持 A4 多宫格拼版（`2×4` / `3×5` / `4×6`）、PNG 存相册（`SaveButton`）、离线 PDF 导出（`@kit.PDFKit`）及系统打印（`print.print`）。
5. **到期主动触达、日历协同与 3 类桌面万能卡片**：支持离线 OCR 识包装有效期、按分类默认提前提醒天数、离线代理提醒（按日聚合、滚动安排 24 个提醒日）及免日历权限添加到系统日历；提供「临期提醒（2×2/2×4/4×4）」「收纳盒一览（2×4/4×4）」「快捷工具（1×2/2×2）」3 类桌面万能卡片。
6. **隐私安全、鸿蒙生态联动与全量离线迁移**：支持生物识别/锁屏应用私密锁与空间/箱盒私密锁（卡片、搜索、意图与分享全面隔离）；支持华为碰一碰与系统分享清单/备份、小艺全局意图固定入口、系统整机备份/手机克隆（`SpotBoxBackupExtensionAbility`）以及 `.sboxzip` v3（兼容 v1/v2）原子恢复与恢复前快照。

---

## 工程基本信息

| 项目 | 配置值 |
| :--- | :--- |
| 应用名称 | 物迹（SpotBox） |
| Bundle Name | `com.wuji.spotbox` |
| 当前工程版本 | `1.1.1`（`versionCode: 1001001`） |
| 应用模型 | HarmonyOS NEXT Stage 模型（`UIAbility` + `FormExtensionAbility` + `BackupExtensionAbility` + `InsightIntentExecutor`） |
| 支持设备 | `phone`、`tablet`、`2in1` |
| SDK 版本 | `targetSdkVersion: 26.0.0` / `compatibleSdkVersion: 6.1.1(24)` |
| 权限声明 | 仅 7 项离线本地权限：`NFC_TAG`、`VIBRATE`、`PUBLISH_AGENT_REMINDER`（受限 ACL，需 AGC 代理提醒审批并重签 Profile）、`PRINT`、`ACCESS_BIOMETRIC`、`MICROPHONE`（端侧离线语音采集，音频不落盘）、`DETECT_GESTURE`（`system_grant`，智感握姿贴边）；**严禁声明 `INTERNET`、`CAMERA`、相册读写及日历权限** |

---

## 快速构建与测试

### 1. 使用 DevEco Studio
1. 打开工程根目录 `WuUJI`。
2. 如为新开发机，请先在 **File -> Project Structure -> Signing Configs** 重新配置 `default`（调试）与 `release`（发布）签名，切勿复用原机绝对路径证书。
3. 选择真机或模拟器，点击 **Run** 即可安装运行。

### 2. 使用命令行（Windows PowerShell）

```powershell
# 设置 DevEco Studio 自带 SDK、JBR 与 Node/Hvigor 工具链路径（按实际安装位置调整）
$env:DEVECO_SDK_HOME = "C:\Users\<YourUser>\AppData\Local\Programs\DevEco Studio\sdk"
$env:JAVA_HOME = "C:\Users\<YourUser>\AppData\Local\Programs\DevEco Studio\jbr"
$env:PATH = "$env:JAVA_HOME\bin;C:\Users\<YourUser>\AppData\Local\Programs\DevEco Studio\tools\node;C:\Users\<YourUser>\AppData\Local\Programs\DevEco Studio\tools\hvigor\bin;" + $env:PATH

# 运行本地单元测试（32 套测试 / 277 项用例）
hvigorw --mode module -p module=entry@default -p product=default test --no-daemon

# 清理并构建调试签名 HAP（default）
hvigorw clean assembleHap --no-daemon

# 构建发布签名 APP（release，需先配好本地发布证书与含代理提醒权限的新版 .p7b）
hvigorw clean assembleApp -p product=release -p buildMode=release --no-daemon
```

构建产物默认输出至：
- HAP：`entry/build/default/outputs/default/entry-default-signed.hap`
- APP：`build/outputs/release/`

---

## 目录概览

```text
WuUJI/
├── AppScope/                          # 应用级配置（app.json5、应用名与分层图标资源）
├── docs/
│   ├── HANDOFF.md                     # 完整项目交接文档（架构、8表Schema、协议、AGC配置、运维）
│   ├── DEVELOPMENT_STANDARDS.md       # 项目开发规范（工程红线、分层边界、隐私与动效规范、交付门禁）
│   └── ...                            # 版本发布说明与各阶段改造报告
├── entry/
│   └── src/
│       ├── main/
│       │   ├── module.json5           # 模块声明、NFC/Scheme/意图配置、双扩展与 5 项离线权限
│       │   ├── resources/             # 页面路由、3类卡片配置、整机备份配置、小艺意图配置、资源文案
│       │   └── ets/
│       │       ├── entryability/      # EntryAbility（启动路由、主题、私密锁、安全区、NFC 后台释放）
│       │       ├── formability/       # SpotBoxFormAbility（3 类桌面万能卡片生命周期）
│       │       ├── backupextension/   # SpotBoxBackupExtensionAbility（系统整机备份/手机克隆）
│       │       ├── insightintents/    # SpotBoxIntentExecutor（小艺与全局搜索意图执行）
│       │       ├── widget/            # 临期提醒 / 收纳盒一览 / 快捷工具 3 个万能卡片 UI
│       │       ├── common/            # 常量、类型、特性门控、主题/图标/帮助目录与全部纯业务规则（40个）
│       │       ├── data/              # RdbHelper（8表迁移）、OperationGate（FIFO闸门）、SpotBoxRepository
│       │       ├── services/          # 抠图贴纸、附件/地图、NFC/标签/打印/PDF、提醒/日历、端侧语音与握姿、备份、隐私、分享（29个）
│       │       ├── components/        # 折叠卡片、长按菜单、搜索语音面板、排序/帮助/隐私/贴纸工坊/主题/提醒等组件（33个）
│       │       └── pages/             # 首页、箱盒详情、批量入库、物品编辑、标签工坊、A4拼版、NFC连写、空间地图（8个）
│       ├── test/                      # 本地纯逻辑单元测试（32 套 / 277 项用例）
│       └── ohosTest/                  # 设备端集成与故障注入测试（3 套）
├── build-profile.json5                # SDK 版本、product 与签名配置
├── code-linter.json5                  # ArkTS 静态代码检查配置
├── oh-package.json5                   # 工程依赖元信息
└── README.md                          # 本说明文档
```

---

## 核心工程文档

接手研发、AI 协同编码、联调测试与上架发版前，请先完整阅读以下两份权威文档：

- **[项目交接文档（docs/HANDOFF.md）](docs/HANDOFF.md)**：涵盖系统全景架构、120 个模块职责、8 张 SQLite 表与 6 个 Preferences 存储、`.sboxzip` v3 / 代理提醒 / 标签打印 / 隐私锁 / 多卡片 / 端侧离线语音与握姿协议、AGC 权限与换机发版指南。
- **[项目开发规范（docs/DEVELOPMENT_STANDARDS.md）](docs/DEVELOPMENT_STANDARDS.md)**：涵盖不可妥协的合规与 ArkTS 红线、分层依赖边界、数据库与备份并发安全约束、端侧能力降级规范、多主题/动效/长文本/三栏适配标准、隐私隔离规则与提交自检门禁。
