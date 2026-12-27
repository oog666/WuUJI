# 方向 1 · 录入与盘点验收记录

2026-12-23 · default 调试签名 HAP。当前目录无 Git 元数据，按本轮写入记录和文件修改时间核对。

## 审查修复后的最终验收

全量单测从 243 项增加到 252 项。以下两条命令的退出码均为 0。

```text
hvigorw --mode module -p module=entry@default -p product=default test --no-daemon
> hvigor BUILD SUCCESSFUL in 30 s 668 ms 
Tests run: 252, Failure: 0, Error: 0, Pass: 252, Ignore: 0

hvigorw clean assembleHap --no-daemon
> hvigor Finished :entry:default@SignHap... after 2 s 524 ms 
> hvigor Finished :entry:assembleHap... after 1 ms 
> hvigor BUILD SUCCESSFUL in 28 s 616 ms
```

最终签名 HAP 的 SHA-256 为 `7355215C19D58E8C36B6FDB1B00EA42B0FBAD0066868AF5A2C92140A51C4376E`。构建日志含 331 条 ArkTS 警告，ERROR 为 0。递归扫描 112 个文件，两个禁用模式均为 0 命中。原有 5 项权限未变。

- 入库复制前登记回收路径，成功时在物品事务内撤销登记。已确认回滚时按引用清理，保留暂存草稿。提交与回滚同时报错时暂停重试，退出会清除草稿，需重启核对。
- 停止或退出会取消排队任务，丢弃已发起的原生调用晚到结果。OCR 串行调用，分割前景去重释放。手动输入名称不会因其他草稿处理完成而重建输入框。
- 盒内提醒统计按本地自然日计算，旧提醒天数为 0 时按 30 天处理。早期测试库的 effective_date 缓存列不再参与读写。v3 导出增加库存字段校验。
- 公共列表按盒和空间双重过滤。切盒清空操作状态，编辑和盘点提交校验来源盒与更新时间，删除签名纳入锁状态。
- 在 `entry/src/ohosTest/ets/test/DeletionRecovery.test.ets` 增加批量复制回滚重试、私密隔离与 PAO 查询两项设备测试。设备测试目标编译签名通过，未执行。该套件会重置数据库，仅适用于隔离测试环境。

## 首次交付验证（历史记录）

各阶段按顺序通过以下两条命令，退出码均为 0。首次沙箱签名写入失败，改用获准的本机构建环境签名。

```powershell
hvigorw --mode module -p module=entry@default -p product=default test --no-daemon
hvigorw clean assembleHap --no-daemon
```

|阶段|测试通过|Failure|Error|测试退出码|构建退出码|
|---|---:|---:|---:|---:|---:|
|1A|232/232|0|0|0|0|
|1B|235/235|0|0|0|0|
|1C|243/243|0|0|0|0|

### 日志摘录

```text
1A test
> hvigor [32mBUILD SUCCESSFUL in 30 s 249 ms [39m
1A hap
> hvigor [32mBUILD SUCCESSFUL in 27 s 718 ms [39m
1B test
> hvigor [32mBUILD SUCCESSFUL in 22 s 866 ms [39m
1B hap
> hvigor [32mBUILD SUCCESSFUL in 26 s 941 ms [39m
1C test
> hvigor [32mBUILD SUCCESSFUL in 37 s 568 ms [39m
1C hap
> hvigor [32mBUILD SUCCESSFUL in 33 s 948 ms [39m
清理构建后再次生成测试报告
> hvigor [32mBUILD SUCCESSFUL in 37 s 943 ms [39m
Tests run: 243, Failure: 0, Error: 0, Pass: 243, Ignore: 0
any/unknown: 0  @ohos.: 0  recursive: 0 / 112 files
permissions: 5
ohos.permission.NFC_TAG
ohos.permission.VIBRATE
ohos.permission.PUBLISH_AGENT_REMINDER
ohos.permission.PRINT
ohos.permission.ACCESS_BIOMETRIC
```

静态检查和权限比对脚本退出码 0。首次交付的 HAP 构建日志中有 331 条 ArkTS:WARN，含设备兼容性提示，ERROR 为 0。

首次交付签名包 SHA-256 为 `9E637DE078DAFC1F0B88DC009FD54C9498C6509F18D42123DF3281A43E2A7CE5`

## 新增文件

- `docs/Direction1-Verification.md`
- `entry/src/main/ets/common/BatchIntakeRules.ets`
- `entry/src/main/ets/common/InventoryRules.ets`
- `entry/src/main/ets/common/OcrV2Rules.ets`
- `entry/src/main/ets/components/InventoryAuditSheet.ets`
- `entry/src/main/ets/pages/BatchIntakePage.ets`
- `entry/src/test/BatchIntakeRules.test.ets`
- `entry/src/test/InventoryRules.test.ets`
- `entry/src/test/OcrV2Rules.test.ets`

## 修改文件

- `entry/src/main/ets/common/CardMenuRules.ets`
- `entry/src/main/ets/common/DateUtil.ets`
- `entry/src/main/ets/common/FeatureGate.ets`
- `entry/src/main/ets/common/HelpCatalog.ets`
- `entry/src/main/ets/common/RdbSchemaRules.ets`
- `entry/src/main/ets/common/ShareSummaryRules.ets`
- `entry/src/main/ets/common/Types.ets`
- `entry/src/main/ets/components/CardContextMenuOverlay.ets`
- `entry/src/main/ets/components/DeleteConfirmDialog.ets`
- `entry/src/main/ets/components/PrivacyLockOverlay.ets`
- `entry/src/main/ets/components/StickerCardItem.ets`
- `entry/src/main/ets/components/WideBoxInspectorPanel.ets`
- `entry/src/main/ets/data/RdbHelper.ets`
- `entry/src/main/ets/data/SpotBoxRepository.ets`
- `entry/src/main/ets/pages/BoxDetailPage.ets`
- `entry/src/main/ets/pages/Index.ets`
- `entry/src/main/ets/pages/ItemEditPage.ets`
- `entry/src/main/ets/services/BackupRules.ets`
- `entry/src/main/ets/services/CalendarExportService.ets`
- `entry/src/main/ets/services/DeletionRules.ets`
- `entry/src/main/ets/services/ExpiryOcrService.ets`
- `entry/src/main/ets/services/ExpiryReminderRules.ets`
- `entry/src/main/ets/services/FormSyncService.ets`
- `entry/src/main/ets/services/StickerPipelineService.ets`
- `entry/src/main/resources/base/profile/main_pages.json`
- `entry/src/test/BackupRules.test.ets`
- `entry/src/test/DeletionRules.test.ets`
- `entry/src/test/ExpiryReminderRules.test.ets`
- `entry/src/test/InteractionRules.test.ets`
- `entry/src/test/List.test.ets`
- `docs/DEVELOPMENT_STANDARDS.md`
- `docs/HANDOFF.md`

## 待真机或设备端验证

- 连拍、20 张多选、OCR 中文和英文包装、NPU 多主体边界与无能力降级，核对取消、后台和内存占用。
- 在旧库升级、导入和删除恢复后核对排序、六个字段、媒体及生效日期。模拟存储不足、数据库异常和并发变更，确认回滚、草稿重试与引用保护。
- 私密空间和盒在重锁前后均不得出现在公共清单、搜索、小艺和桌面卡片。核对 PAO 单独生效、清除开封日期、跨月提醒和代理提醒授权。
- 检查五套主题的浅深色、手机、平板与 2in1、大字体、长摘要和多选盘点。
