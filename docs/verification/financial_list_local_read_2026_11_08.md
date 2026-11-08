# Windows 与 Android 收费列表本地读取优化

## 结论与验收

两端 MySQL 同步会话中的收费查询均走本机 SQLite 副本，在线也使用副本。此次缩短真实查询链路中的多余等待，保留首次必要加载状态、权限、分页、日期筛选和同步失效规则。

主人已实际试用，并于 2026-11-08 确认“现在速度快了很多”，同意收尾。

## Windows

- 移除首次加载固定等待 100 毫秒；页面在 Provider 真正可读后于首帧结束开始查询。未就绪不查询，就绪通知后加载，重复构建不重复安排首屏请求。
- 可读状态按当前同步会话的快照判断；旧数据库连接不能把尚未就绪的新副本误报为可读。
- `PatientProvider.getPatientsByIds` 改为只读所需 ID，保留本地到正式 ID 的映射及同步行版本。1,000 位患者的夹具中，只补齐当前页两位患者时读取两行，空 ID 不发查询。
- 患者模式的代表收费记录由逐个查询改为按页批量查询；继续选最近更新的主记录，同时间以 ID 确定顺序，保持页面原有排序与缺失记录处理。
- 加载请求带版本号，过期查询结果不覆盖新筛选或新页的数据。

相关代码位于 `financial_management_screen.dart`、`financial_provider.dart`、`patient_provider.dart`、财务数据源和同步会话的限定 ID 读取入口。

## Android

- 首屏、搜索和加载更多使用同一批量明细读取方法，将普通首屏最多 30 条主记录的明细合并为一次 SQL 查询。
- 复用已有明细缓存，只查询未缓存的主记录；空明细也缓存，避免反复查询，清除财务缓存后重新读取。
- 保留副本临时 ID 映射，结果按调用方请求 ID 返回；保留明细顺序、历史 NULL 和读取失败后的重试。账号或会话变化时不回填旧结果缓存。
- 全量统计继续异步加载，不阻塞首屏；不增加固定等待。

相关代码位于 `financial_management_screen.dart`、`financial_provider.dart`、`financial_item_service.dart`、财务数据源和副本适配器。两端新批量查询均按 500 个 ID 分批，保留 SQLite 参数余量。

## 验证

- Windows 相关组合 39 项通过：首次加载、按页批量查询、医生权限、欠费筛选、缓存、财务详情入口及严格在线写入。
- Android 相关组合 46 项通过：真实首屏批量接入、30 条主记录一次读取、空结果缓存、长 ID 分批、临时 ID、失败重试、患者收费详情和严格在线写入。
- 两端 `flutter analyze --no-pub` 无问题；本轮 Dart 文件 UTF-8／LF 及差异检查通过。
- 新增回归文件：Windows `financial_initial_load_test.dart`、`financial_page_batch_read_test.dart`；Android `financial_batch_read_test.dart`。

相关组合中新增 11 项回归。Windows 固定等待与未就绪查询两项先失败，修正后通过；查询次数由真实隔离 SQLite 和计数包装器验证，未使用真实患者库做性能测试。

## 扩展旧用例对照

额外执行旧离线套件发现 Windows `patient_session_milestone_test.dart` 16 项失败、Android `provider_replica_integration_test.dart` 1 项失败。为核实归属，在各项目忽略目录中复制隔离代码副本，将本轮修改的既有加载／患者读取入口恢复为此前实现；新增但未调用的批量 API 保留。

隔离副本与当前代码的失败用例名称逐项一致：Windows 均为 16 通过／16 失败，Android 均为 0 通过／1 失败。对照见 [失败清单](financial_loading_baseline_comparison_2026_11_08.json) 。部分旧测试仅手动标记离线却保持主库可用，预期自动本地排队，与现行真实连接检查和应急授权规则不符；其它旧夹具问题亦保留记录。本轮未修改这些旧用例或放宽写入保护，不把扩展套件计为全量通过。

## 边界

未运行或构建应用，未改真实数据库、schema、配置、索引、同步协议或业务保存规则。数据库读写优化已完成自动回归及主人实际速度验收；隔离基线目录仅为本次临时验证，完成对照后清理。
