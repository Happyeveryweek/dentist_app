# Android 本地副本查询阻塞修复

## 已确认的问题

患者、预约和采购在 MySQL 主库模式下读取同一个本地 SQLite 副本。新建预约等表单会通过 `ReplicaFormMixin` 建立编辑快照；原实现扫描全部同步业务表，并对每条记录重复读取及解析活跃的待同步队列，整个过程占用同一读事务。其他本地查询等待该事务结束，表现为患者添加、预约选人、采购列表持续加载。

隔离 SQLite 测试已复现排队机制；没有复现真机日志中十几秒的具体耗时，也不能将锁警告直接解释为死锁。

## 修复范围

- 新建表单返回空编辑快照，不读取已有业务数据；保存时仍按原命令流程检查关联、版本和待同步依赖。
- 编辑表单只捕获当前显示的记录。采购和收费表单另外捕获当前单据所属的明细，不扫描其他单据或患者资料。
- 快照仅查询非二进制字段；行版本按已捕获的记录 ID 分批查询，与业务记录处于同一个事务。
- 活跃待同步队列一次读取、解析，保留按 `local_seq` 查找根记录或明细最后一项操作的语义。
- 保留显示值、原版本、离线操作依赖和临时 ID 映射；原记录已不存在时报告冲突，不静默建立新基准。
- 新增患者入口等待病历号时显示加载并防止两个入口重复打开；表单返回后恢复。
- 患者列表和预约选人查询失败后提供重试；采购列表已有错误及重试入口，继续保留。

修改集中在 `aggregate_sync_session.dart`、`patient_sync_session.dart`、`replica_form_mixin.dart`、采购／收费表单的快照范围，以及患者列表和选人交互。未修改数据库结构或真实业务数据。

## 自动验证

先增加回归断言，确认旧实现对新建表单仍返回全库业务行；随后修复并验证新建不查询数据库、编辑只捕获指定记录。

最终运行 72 项相关测试，全部通过：

```text
cmd.exe /c flutter test --no-pub test/services/data_sync/aggregate_edit_snapshot_test.dart test/services/data_sync/sync_core_test.dart test/services/data_sync/audit_regressions_test.dart test/services/data_sync/provider_replica_integration_test.dart test/services/data_sync/snapshot_originals_test.dart test/features/patients/patient_loading_test.dart test/features/patients/patient_form_redesign_test.dart test/features/materials test/features/purchases
```

覆盖 2,000 条患者、快照范围和队列读取次数、显示值与不可变基准、采购／收费明细及依赖、后续本地修改、其他设备修改并被后台拉取、临时 ID 回传、原行缺失、图片字段排除、患者防重复打开、加载／搜索失败重试和空结果。

最终隔离样本中，2,000 条患者里捕获指定的 2 条，病历号单独查询约 3 毫秒，快照约 35 毫秒，并发查询等待约 20 毫秒。耗时仅为桌面 SQLite 测试观察，不作为稳定阈值或 Android 性能承诺。

`flutter analyze --no-pub` 无 error，保留工作区既有 2 项 warning、20 项 info，本次修复文件和新增测试没有诊断。差异、UTF-8 和 LF 检查通过。

## 待真机验收

未运行或构建应用，未连接真实 MySQL 或设备副本。完整重启应用后，在已经有完整副本的情况下验证：

1. MySQL 不可用时，打开新建预约并选择患者，能显示患者列表及搜索结果。
2. 连续点击患者添加入口，只出现一个表单；退出后可以再次打开。
3. 进入采购列表并刷新，能显示现有记录；编辑采购单的明细后保存，再打开核对。
4. 离线新增患者及预约，恢复 MySQL 后核对回传结果；发生并发编辑冲突时应明确提示。
5. 观察以上操作是否还伴随持续加载和 SQLite 锁等待警告。若仍出现，需要依据具体触发步骤继续定位剩余事务。
