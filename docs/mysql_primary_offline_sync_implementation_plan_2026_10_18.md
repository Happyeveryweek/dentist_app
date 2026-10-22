# MySQL 主数据源与离线回传实施方案

版本：1.2。编写与修订日期：2026-10-18。代码核查基线：`82b0ebf`。

交付对象：Grok 4.7。文档状态：已按小数据量自用场景补齐实施协议、具体代码适配和故障验收，尚未实施、未连接实际数据库验证。1.2 是唯一实施版本；旧版有歧义的规则已在正文替换，不允许混用旧版回执、取消、复制或恢复逻辑。

## 0．执行合同与授权边界

本文是本次改造的实施合同。文中“必须”“禁止”和验收编号均为约束，不允许自行替换架构、缩减测试或扩大范围。代码结构可以按现有命名风格做局部适配，但不能改变本文的数据协议和行为。

用户本轮只授权编写方案。将来接到实施指令后，可以开发代码、测试和迁移脚本；真实数据库迁移、既有数据导入、更换实际数据源、安装或发布新版本仍须先提交具体执行清单并取得主人确认。禁止把“实施方案已确认”解释为允许自动修改 NAS 或本机既有业务数据。

遇到本文前提不满足、真实表结构与代码不一致、无法证明数据安全或存在两种解释时：停止对应步骤，记录证据和一个需要主人决定的问题；继续不依赖该步骤的代码或测试。不得静默采用默认值、清空数据库、重新编号、猜测关联或跳过记录。

交付时必须提供逐项验收结果、剩余阻塞和实际改动路径。未执行、仅模拟、待人工操作的项目不能标记为通过。

## 1．已经确定的产品决策

1. 以 NAS MySQL 为唯一联网业务主库。Windows 取消模块化数据源，所有业务模块全局一致；Android 保持全局选择。
2. 数据源设置只有 `mysql`、`sqlite` 两种。新配置默认 `mysql`；没有有效连接配置时进入待配置状态，不猜测服务器、账户或库名，不自动创建业务账户。
3. `mysql` 模式下，每台设备有自己的 SQLite 离线副本；连接失败时全局临时降级。降级不改变持久化的数据源选择。
4. 降级持续提示尽量不要录入，但允许已有权限范围内的业务应急录入；本地保存和待上传任务必须同时持久化。
5. 恢复后自动回传，再拉取远端变化。联网保存成功、同步完成后，各设备业务数据及正式主键、外键与 MySQL 一致。
6. 一致是“同步完成后的业务值一致”，不承诺断网期间实时一致，也不要求 SQLite 与 MySQL 的物理类型、文件字节及设备专属表一致。
7. 保留现有整数自增正式 ID；离线新增采用负数临时 ID，回传后替换为 MySQL 正式 ID，完整更新关联。
8. 自用场景不做字段自动合并、最后写入覆盖或复杂冲突算法。检测到版本冲突后保留双方，停止该同步批次并提示处理。
9. 手工选择 `sqlite` 是独立本地模式，不连接或回传 MySQL；禁止在此模式沿用现有后台补写 MySQL 行为。
10. 默认离线重连间隔为 5 分钟，仅允许 5 分钟、10 分钟、30 分钟、1 小时、6 小时，另有“立即重连”。
11. 保留局域网直连 MySQL，不引入 HTTP API、后台服务、MySQL 触发器、云服务或新同步框架；不调整 Android 原生权限、Gradle、CI/CD 或部署配置。
12. 图片继续存储在现有 `material_images` 的 BLOB 字段，Android 补齐导入；病历本身继续使用现有表，治疗方案和医嘱 JSON 模板另行无损入库。
13. 用户已确认数据量、图片数量和文件体积都很小。固定采用串行上传、普通增量拉取、内存收集小批变化、冲突时整批处理；不实现分片上传、磁盘中转框架、并行同步、字段自动合并或大规模同步优化。小数据量不取消幂等、原子事务及旧数据保护。

## 2．已核查的代码事实与必须关闭的旧路径

以下是代码静态事实，不代表已复现生产故障：

| 位置 | 现有情况 | 本次要求 |
| --- | --- | --- |
| Windows `lib/models/data_source.dart`、`providers/settings_provider.dart`、`features/settings/services/data_source_management_service.dart` | 同时有全局和模块化配置，默认值中有 SQLite | 保留两种数据源，移除业务模块自行决策；旧配置只用于升级预检 |
| Windows `main.dart`、各 Provider 和 `*_data_source_initializer.dart` | 启动、模块初始化、回退分散 | 单一协调器决定实际来源，整组 Provider 一次切换 |
| 两端 `features/users/services/user_authentication_service.dart` | 历史密码验证成功后可能立即写回升级哈希 | 离线仅验证；在线建立会话后按第 9.6 节执行独立、可失败的认证维护，不让升级失败阻断登录 |
| Windows `features/patients/services/patient_core_service.dart`、各模块 `*_sync_service.dart` | SQLite 后补写 MySQL，部分异步任务不持久化；存在跨库删除 | 新协议完全接管写入，禁止双通道重复执行 |
| Windows `patient_material_sync_service.dart::deleteMaterialsMissingLocally`、`medical_record_sync_service.dart::deleteMedicalRecordsMissingLocally` | 按本地缺失删除远端 | 必须关闭调用路径，不允许用于多设备同步或首次迁移 |
| Windows `data_sources/base_mysql_data_source.dart` | 单条 SQL 连接异常后会重试 | 只读可以有界重试；业务写入只能重试相同操作编号的完整事务 |
| Android `utils/sync_manager.dart` | MySQL 全表拉取前删除 SQLite 目标表 | MySQL 模式下退出运行路径，替换为有版本的增量同步；不得清空旧库 |
| Android `services/database_bootstrap_service.dart`、`mysql_reconnect_service.dart`、`database_health_service.dart` | 有启动回退、30 秒健康检查、短时重试 | 接入统一状态机，降级后按新的可配置周期重连，禁止遗留定时器继续密集重试 |
| Android `providers/patient_image_provider.dart` | 主要负责读取图片和材料 | 增加受统一写入入口控制的导入，不另建裸 SQL 写入路径 |
| Android `features/users/services/user_crud_service.dart`、`user_mysql_role_repair_service.dart`、`user_sqlite_role_repair_service.dart`、`utils/schema_validator.dart` | 用户写入、角色修复和结构更新另有路径 | 用户写入统一接管；MySQL 模式登录/读取不自动修角色，旧缓存自动 schema 修复退出路径；异常只报告 |
| 两端 `models/schemas/*_schema.dart` | 已有 `patient_medical_records`、`medical_record_templates` | 不重复创建患者病历表；统一检查两端表定义和列映射 |
| Windows `services/medical_template_service.dart`、模板管理/选择界面、`main.dart` | 治疗方案、医嘱仍使用 `treatment_templates.json`、`notes_templates.json`，启动可能初始化 JSON | 切换至专用表；旧文件只读保留，禁止启动覆盖或重复初始化 |
| Windows `data_source_config_service.dart` | 多字段分别保存后应用 | 改为整份配置的验证、准备、原子提交和发布 |
| Windows `database_structure_check_service.dart`、`database_structure_detection_service.dart` | 检测会换业务连接、建表、补列、更新部分数据 | 拆为独立只读检查与显式迁移，检测不得修改 Provider 或数据 |
| Windows 病历验证、图片编辑器等 | 部分使用 `id > 0`、`patientId <= 0` 判断有效或已保存 | 统一区分临时 ID、正式 ID、未保存对象，补回归测试 |
| 两端 `models/schemas/mysql_schema.dart` 与 `sqlite_schema.dart` | 列名基本对应，但至少 6 个业务列的 NULL 约束不同 | 新缓存按第 5.4 节兼容主库合法 NULL；不直接复用旧 SQLite 建表 SQL，也不修改旧库 |
| Android `utils/mysql_row_processor.dart`、两端部分模型 fromMap/toMap | 有 URI/乱码修复、NULL 转空串、无效日期补 now 等行为 | 新同步和对账使用严格原始行编码器，不经这些显示/业务模型的往返转换 |
| Android `models/database_models.dart::DatabaseHelper` | openDatabase 绑定建表/自动升级/打开修复，建库创建默认用户 | 新缓存使用独立无种子打开入口；预检只读打开旧库，禁止触发旧回调 |
| Windows `providers/purchase_provider.dart::_migratePurchaseRecordsTable`、`utils/purchase_migration.dart`；两端财务 ensureTablesExist/ensureFinancialRecordsTableExists | 正常初始化或业务调用可能执行 DDL | 第 17.4 节逐项关闭 MySQL 模式隐式 DDL，只读检查缺失后报告迁移需求 |
| 两端 `data_sources/*medical_record_data_source.dart` | Windows 按 parent_name 连删，未限定类别；Android 只删当前 ID；改名未统一联动 | 统一第 5.6 节同类别父子操作，按明确 ID 集合处理并登记全部版本/墓碑 |
| Windows `features/financial/services/financial_detail_service.dart`、`providers/financial_provider.dart`、收费表单/编辑弹窗 | 部分添加流程先建空主记录；删最后明细有普通/清空主记录两种入口；患者汇总方法仅刷新缓存 | 第 5.5 节固定字段意义与入口事务，不新增 total_cost 或采购库存写入 |
| Windows `services/database_backup_service.dart` 与 DatabaseProvider 的多个 restore 包装入口 | JSON 恢复可遍历清表；SQL/SQLite 恢复还有独立通路 | 第 17.5 节按内容识别格式并在服务边界统一检查，旧业务备份禁止直写新主库/缓存 |

实施者必须精确搜索所有旁路：`.query(`、`.insert(`、`.update(`、`.delete(`、`executeQuery`、`START TRANSACTION`、`Future.microtask`、`moduleDataSources`、`getEffectiveDataSourceType`、`id > 0`、`id <= 0`。输出写入清单，逐条标记“业务写/只读/设备日志/独立 SQLite”，不能只覆盖患者模块。

## 3．数据保护原则与预检产物

### 3.1 不变条件

- 既有 MySQL 业务记录的 ID、字段值、关联、时间戳、图片字节不得被本次结构初始化改写。
- 既有 SQLite 文件、其有效 WAL 内容、配置文件和两个模板 JSON 均先做一致性备份，再只读核对。不得在原文件上运行自动 schema 修复或初始化默认数据。
- 新 MySQL 离线缓存创建为应用数据目录下 `mysql_cache/<database_uuid>/cache_v1.sqlite`，路径从现有 `AppPaths` 统一生成。它不是用户原有 SQLite 文件。
- 独立 SQLite 模式继续指向用户明确选择的文件。禁止把该路径当作 MySQL 缓存路径；禁止把某设备的缓存文件复制给另一设备后继续使用同一个 `device_id`。
- 不删除旧文件、不执行 `DROP/TRUNCATE`、不覆盖恢复、不改既有自增起点、不批量修正空值、不重算旧金额、不重压缩旧图片。
- 新缓存副本的记录会按协议更新；“不影响现有数据”指保护原始库及业务语义，不是禁止正常业务在确认后新增、修改、删除。

### 3.2 P0 必须输出的报告

在开发和实际切换前分别检查一次，产物保存在用户指定的私有工作目录，不提交患者数据、密码、连接串和完整数据库路径：

1. 代码基线、工作区已有改动、两端依赖版本和适用规则。
2. 实际 MySQL 产品/版本、事务引擎、字符集、时区、连接权限、事务/隔离级别能力、包大小限制；只读取得，不能修改服务器设置。
3. MySQL、所有仍在使用的旧 SQLite 的业务表、列、类型、索引、外键、记录数、ID 范围、孤儿关联和异常值。
4. 两种数据库的逐行差异清单，按“同 ID 同内容”“仅 SQLite 有”“仅 MySQL 有”“同 ID 不同内容”分类。图片以 SHA-256 比较，不能只比行数或文件名。
5. 模板 JSON 的记录数、原始文件哈希、字段合法性、重复键和内容冲突。
6. 当前模块数据源配置、实际 SQLite 目标、MySQL 目标、仍运行的旧客户端清单。
7. 全部业务写入口与聚合边界清单，重点核对采购/收费明细与汇总、患者及关联删除、图片、用户权限、默认数据初始化和自动清理。
8. 一致性备份清单和在隔离目录/测试库中的恢复演练结果。MySQL 备份须包含结构、所有业务数据和 BLOB；SQLite 有 WAL 时必须使用 SQLite 一致性备份接口/工具，或全部连接关闭并确认已完成 checkpoint 后复制，禁止只拷主文件。

代码不能证明目前 MySQL 包含所有最新数据。旧数据存在差异时，必须先由主人确认每项导入/保留方案；禁止根据“以后以 MySQL 为主”推导出“旧 SQLite 都可丢弃”。同 ID 不同内容不能靠名称、手机号、病历号或时间猜测身份。未解决差异时，禁止正式切换和首次缓存发布。

### 3.3 上线前的数据对账

旧数据调和是单独的受批次号约束的导入任务，不混入日常同步。生成逐行导入清单、主外键映射和预期变化后再请求确认。真实导入前所有旧客户端停止写入；旧 ID 如已冲突，由批准的映射分配新 ID 并更新全部关联，绝不覆盖同 ID 的 MySQL 记录。此类历史映射只允许发生在已批准的差异导入批次，正常联网同步不得重新编号既有 MySQL 记录。

没有差异时明确记录“差异为零”；有差异但尚未确认时记录为阻塞，不能伪造验收通过。未指定具体真实库前，迁移工具只能 dry-run，不能默认连接 `localhost` 或生产库。

## 4．架构与职责：固定采用客户端协调器

两端各自增加 `lib/services/data_sync/`，采用相同协议和测试向量，不新建共享 Dart 包，不跨平台复制整个 Provider。职责固定为：

| 文件/类型 | 职责 |
| --- | --- |
| `sync_protocol.dart` | 协议版本、状态、结果、不可变操作、规范化序列化和 ID 引用类型 |
| `sync_table_registry.dart` | 业务表/列白名单、父子关联、排序、字段类型、是否 BLOB；禁止接受用户拼接表名 |
| `replica_row_codec.dart` | 两端同规则解析驱动原始行、无损映射 SQLite 值、计算规范化哈希；不修复或补齐业务数据 |
| `replica_database_factory.dart` | 新缓存专用打开/建表入口；显式路径、外键和缓存 schema，不调用旧 DatabaseHelper 或默认用户初始化 |
| `data_source_coordinator.dart` | 唯一运行时数据源、状态机、generation、切换屏障、生命周期与重连计时器 |
| `business_write_coordinator.dart` | 唯一业务写入口、权限校验、聚合命令、持久化意图、在线提交/离线保存 |
| `mysql_command_executor.dart` | 同一独占连接上的完整 MySQL 事务、幂等回执、版本检查、受影响行跟踪 |
| `local_outbox_store.dart` | SQLite 队列、二进制任务内容、编辑基准、依赖、临时 ID、回执落地、整批处理会话及断电恢复 |
| `mysql_replica_service.dart` | 首次快照、增量读取、逐行落地、游标与一致性校验 |
| `sync_recovery_service.dart` | 按序回传、映射解析、冲突处理入口、重启接续 |
| `schema_inspection_service.dart` | 独立连接，只读检查和结构差异报告 |
| `schema_migration_service.dart` | 执行明确版本与校验和的迁移；常规启动不执行真实库 DDL |

界面继续通过现有 Provider 使用业务方法。Provider 保留查询、缓存、加载状态和原有权限语义，把写操作委托给统一入口；不得在 UI 同时写两库。

同一设备上的业务写、回传、快照落地和全局切换通过一个异步串行执行器调度；不得用数据库行锁替代本机同步互斥。MySQL 写事务用独占连接；快照用独立只读连接；健康检查不能插入写事务或关闭事务正在使用的 socket。

协调器的独立 SQLite 分支只调用目标独立库的事务，不生成 MySQL outbox、不使用负数 ID、不连接远端；保留其原有本地账户和权限语义。MySQL 缓存分支才使用本文全部同步协议，不能把新缓存专属表强加给尚未批准迁移的独立旧库。

## 5．业务表范围、依赖与聚合

### 5.1 复制范围与固定顺序

按以下父先子后顺序新增/更新；删除按相反顺序，并考虑第 5.2 节显式逻辑关联：

| 顺序 | 业务表 | 依赖 |
| --- | --- | --- |
| 1 | `users` | 无；账户和权限修改在 MySQL 模式下必须在线 |
| 2 | `patients` | 无 |
| 3 | `materials` | 无 |
| 4 | `purchase_records` | 无 |
| 5 | `financial_records` | `patient_id -> patients.id` |
| 6 | `patient_materials` | `patient_id -> patients.id` |
| 7 | `appointments` | `patient_id -> patients.id` |
| 8 | `patient_medical_records` | `patient_id -> patients.id` |
| 9 | `medical_record_templates` | 模板父子目前按 `parent_name/name`，不是整数外键 |
| 10 | `clinical_text_templates`，本次新增 | 无；治疗方案/医嘱文本模板 |
| 11 | `purchase_items` | `purchase_record_id -> purchase_records.id`；`material_id -> materials.id`，允许值按既有语义 |
| 12 | `financial_items` | `financial_record_id -> financial_records.id` |
| 13 | `material_images` | **`material_id -> patient_materials.id`，不是 `materials.id`** |

`database_structure_logs`、同步日志、备份日志、设备状态和本地任务不属于跨设备业务镜像。不得把其他系统表随意加入全量同步。

表业务列以两端 schema 和实际 MySQL 预检核对后的明确清单为依据；新缓存约束按第 5.4 节实现，禁止简单取两端更严格约束。本方案不授权删除未知列或修正原库默认约束。未知业务列、缺失非空字段或无法无损映射时阻断激活，先报告。所有列用名称解析，禁止按 MySQL 返回位置取值。

### 5.2 ID 与关联的注册要求

除了上表，还必须检查实际库的外键和代码中的逻辑关联，包括 `created_by`、`updated_by` 等运行时额外字段、JSON 内嵌 ID、文件/缓存引用。发现未列出的实际关联时先补充预检证据和明确映射，再继续；不能忽略它。

注册的父 ID 发生临时转正式时，必须改主键及所有对应外键。`medical_record_number`、`record_number` 是业务编号，不是主键，禁止作为 ID 映射目标或擅自重新生成。手机号、姓名和医生姓名同样不是身份映射依据。

### 5.3 一次业务保存的事务边界

- 新增/编辑患者并安排预约：同一聚合命令；保存中任一环失败，不能只留下半份结果。
- 收费保存：主记录、此次明细增改删、总数量更新按第 5.5 节同一事务。患者 total_cost 不因收费保存被改写。
- 采购保存：主记录、此次明细增改删和总数量/金额汇总同一事务；当前核查的采购链路未发现自动库存写入，本次不新增库存联动。
- 患者删除：图片、患者材料、收费明细、收费记录、预约、病历和患者同一事务，保持现有全部关联删除语义。不得波及材料字典和采购历史。
- 材料组删除：其图片与材料组同一事务；收费/采购主记录删除包含对应明细。
- 默认业务数据初始化、拼音批量更新、无效记录清理等会写业务表的操作也必须走命令入口；首次读取或降级不能自动触发清理。
- 多图导入：材料说明保存为一笔命令，每张图片另为一笔原子命令，依赖材料组已存在；允许单张失败后继续，其结果不能被总成功提示掩盖。
- 普通病历、预约、材料、模板增改删按一次提交一笔命令。现有权限和校验保留；不得为了回传绕过。

具体聚合从 P0 清单映射至命令，所有公开表单保存入口必须改为调用聚合方法，禁止继续由 UI 顺序调用多个自动提交的 CRUD 模拟事务。

命令名固定采用 `patient.save/delete`、`appointment.save/delete`、`financial.save/delete/delete_item_and_cleanup`、`purchase.save/delete/delete_item_and_cleanup`、`material.save/delete`、`patient_material.save/delete`、`material_image.save/delete`、`medical_record.save/delete`、`record_template.save/delete`、`clinical_text_template.save/delete`、`user.save/delete/change_password/auth_upgrade`、`initial_data.import`、`patients.refresh_pinyin`、`invalid_records.cleanup`。`save` 明确区分 create/update 分支，不能因找不到 update 目标变成 create；收费及采购明细删除分别使用对应 `delete_item_and_cleanup`，删除末条时原子清理空主记录，不引入新的用户配置；`user.auth_upgrade` 仅用于第 9.6 节。不存在的现有功能不新增入口；P0 发现名单之外的实际写业务时先报告、补充明确命令后继续，禁止提供任意 SQL/任意表批量写入命令。

### 5.4 新缓存 schema 与合法 NULL

MySQL 副本不是原独立 SQLite 的 schema 克隆。两端新缓存业务列以实际主库的列名、可空性和含义为准，物理类型采用现有 SQLite 可表达的映射；原库、新缓存、协议表三个范围分开定义。开发阶段输出并提交 `docs/migrations/mysql_primary_sync_v1/schema_manifest.json`，只含列名/类型/NULL/默认值/精度/关系，不含数据或地址；它与两端 registry 和新缓存创建 SQL 用测试核对，实际库不符时报告，不能运行时任意 ALTER。

代码已确认以下列 MySQL 允许 NULL，原 SQLite 定义却 NOT NULL；新缓存这 6 列必须允许 NULL，不能仅在复制时填默认值：

| 表 | 列 |
| --- | --- |
| `financial_items` | `quantity` |
| `material_images` | `material_id`、`file_size`、`has_thumbnail` |
| `purchase_items` | `purchase_record_id`、`quantity` |

其他列也按 manifest 逐列核对，不能把此表当作“只有 6 列需要检查”。复制所有字段都显式绑定值，服务器 NULL 就写 SQLite NULL；缓存 DEFAULT 只可服务明确的新业务创建，不能把漏列当 NULL 或让默认值填补镜像。完整行必须含 manifest 的每一列，缺列/多出未知列是错误。

可空关联为 NULL 时是既有“未关联记录”，不是无效的非空外键：仍完整复制并进入对账，不猜测所属患者/采购、不删除。非 NULL 却找不到父行才作为关联异常报告；新业务创建仍要求其原有必需父实体。NULL 数量不等于 0 或 1，不能凭空生成汇总。

新缓存允许复制合法 NULL，不代表原有 Dart 非空模型能直接表达它。读取适配器须在调用原 fromMap 前检查：模型可表达则原样读取，不能表达则保留原始行并返回带原 ID/可显示基本字段的“字段未填写”只读结果，禁止把整页变空或伪造默认值。涉及该缺失必填值的编辑/计算须由用户明确补齐，或先报告待确认；不因显示而写库，不趁本次任务全局重构所有模型。完整镜像同步不得因这类合法 NULL 被阻断。

### 5.5 收费与采购的固定业务语义

收费字段必须按现有有效表单和统计链路解释，不能依据字段名或某个未调用的模型辅助函数猜测：

- `item_price` 是用于应收计算的项目单价，`quantity` 是数量，`total_price` 是用户填写的实收，`processing_fee` 是单独填写的加工费。不得把实收重算为单价乘数量，也不得自动把加工费加进应收或乘数量。
- 主列表/完整明细汇总的应收为 `SUM(item_price * quantity)`，实收为 `SUM(total_price)`，欠费为前两者之差，加工费为 `SUM(processing_fee)`；主记录 total_quantity 为 `SUM(quantity)`。历史数据为 NULL 或非法值时按第 5.4 节保留/报告，不借新汇总规则补历史值。旧页面某些统计口径若与此不同，列为既有差异，不趁同步改造静默改页面计算。
- 新增收费没有主记录时，打开“添加”只准备草稿，不调用 getOrCreateFinancialRecord 提前写库；确认保存时一笔 financial.save 原子创建主记录和明细，全部正式 ID 同回执返回。取消/验证失败/重复点击不能留下空主记录；离线同样原子分配主子临时 ID。
- 在已有主记录增改删明细时，同事务更新主记录数量和更新时间，并登记所有实际变更行版本。现有 UI 的“明细先写、再查询并更新主记录”拆分调用必须退出写入路径。
- 按主人确认的新规则，Windows 与 Android 的收费明细删除统一使用 financial.delete_item_and_cleanup，采购明细删除使用 purchase.delete_item_and_cleanup：仍有明细时保留主记录并更新汇总，删除末条时同事务删除对应空主记录并登记主子墓碑。两类命令都校验根记录、目标明细归属和成员基准，防止并发下删掉其他设备新增的明细；独立 SQLite 和直接 MySQL 数据源也在同一事务内执行，失败回滚。零金额不等于无明细，不据此删除主记录；不批量清理历史空单。
- Windows updatePatientFinancialSummary 目前仅刷新缓存。保持此语义，不更新 patients.total_cost、不新增患者行版本；真正编辑患者总费用仍通过原患者命令。收费事务结束后清理列表/详情/统计缓存即可。
- 采购主记录 total_quantity 为明细数量之和，total_amount 为明细 total_price 之和，复用现有合法的新业务计算；增改删和重试均原子执行。编辑已有采购单并移除全部明细时，保存需明确确认删除整单；新增采购单不能保存零条明细。替换全部明细时必须避免中间空集合误删主单。当前采购路径未发现更新 materials.stock_quantity 的联动，禁止自行增加。库存仅在现有材料编辑入口明确修改时写入。

更新只作用于本次明确操作的聚合。不得为了让旧主记录汇总“看起来一致”批量修改其他历史单据；P0 的历史汇总差异单独报告。

### 5.6 病历分类模板的父子变更

本节针对 `medical_record_templates`，不针对新建的文本模板表。父子关系仍沿用 category + parent_name/name，不增加 parent_id 列或迁移历史病历。

1. 分类层级维护 record_template.save/delete 属于 MySQL 模式的在线配置操作，不进入离线应急写入；患者病历保存和 clinical_text_templates 的既定离线能力保留。这样无需在离线端复制 MySQL 的名称 collation 匹配算法。
2. 以明确目标 ID 读取类别、名称及是否父类型；使用主库现有类别/名称比较语义，在**同一类别**采集关联子项的明确 ID 集合与版本，放入编辑上下文和 expected_members。禁止直接执行无 category 条件的 `DELETE ... WHERE parent_name = ?`，也不跨类别按同名推断关联。
3. 删除父类型时，确认弹窗列出将删除的同类别子项；一笔事务按已确认 ID 集合删除子项再删除父项，全部登记墓碑。删除子类型只删除当前 ID，不能因为其他行 parent_name 与其名称相同就递归删除。提交时成员/版本变化则阻塞，不能临时多删未确认的新子项。
4. 父类型仅改名时，确认影响范围，一笔事务更新父名称与原子项的 parent_name，保留 ID、category、created_at 及其他业务内容，并登记每行版本；子项更新时间按正常修改更新。已经保存的患者 JSON、病历正文和历史文本不回写、不替换其中旧名称。
5. 同类别存在歧义父名称、重复父项，或更名将撞到另一父名称时，阻止该层级操作并报告涉及 ID，不按位置、时间或名称猜测。不同类别同名不冲突。既有歧义数据只报告，不自动去重或新增唯一约束；其他无关业务可继续。
6. 带子项的父类型禁止在普通编辑里同时改 category 或改为子类型；界面明确提示，保留输入。此版不新增整树移动功能。现有子类型调整归属只允许选择同类别唯一父项，明确校验归属。
7. 父/子分类读取与层级操作使用原始行，不使用模型往返结果回写原库。为匹配现有界面，仅在判断父类型时把 parent_name 的 NULL、空串、忽略大小写的字面 null 或精确 `(Null)` 识别为“无父项”；原始字段保持原值。P0 分类报告这些表示及实际父名称，只有不能唯一确定父子归属时才阻断相关层级写入，不能把所有正常 NULL 父项视为坏数据或自动规范化旧值。

## 6．MySQL 侧新增结构：不改既有业务表字段

采用“旁表版本索引＋全局提交序号＋幂等回执”。不向已有 12 张业务表加版本列，不改其主键类型，不重建业务表。新增 4 张协议/迁移表和 1 张文本模板表。以下是固定逻辑 DDL，真实执行必须先通过兼容性预检并取得确认；所有表使用 InnoDB，不依赖 MySQL 8 的 JSON、CHECK 或 UPSERT 特性。

```sql
CREATE TABLE app_sync_meta (
  singleton_id TINYINT NOT NULL PRIMARY KEY,
  database_uuid CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  protocol_version INT NOT NULL,
  schema_version INT NOT NULL,
  current_revision BIGINT NOT NULL,
  activated_at DATETIME NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_sync_row_state (
  table_name VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  record_id BIGINT NOT NULL,
  revision BIGINT NOT NULL,
  is_deleted TINYINT NOT NULL,
  PRIMARY KEY (table_name, record_id),
  KEY idx_app_sync_revision (revision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_sync_receipts (
  operation_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  device_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  actor_user_id INT NOT NULL,
  protocol_version INT NOT NULL,
  payload_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  outcome VARCHAR(16) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  decision_revision BIGINT NOT NULL,
  result_json LONGTEXT NOT NULL,
  decided_at DATETIME NOT NULL,
  KEY idx_app_sync_device (device_id, decision_revision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_schema_migrations (
  migration_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  script_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  applied_at DATETIME NOT NULL,
  report_json LONGTEXT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE clinical_text_templates (
  id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  template_type VARCHAR(16) NOT NULL,
  title VARCHAR(255) NOT NULL,
  content LONGTEXT NOT NULL,
  sort_order INT NOT NULL DEFAULT 0,
  legacy_source_key CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  UNIQUE KEY uk_clinical_legacy_source (legacy_source_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
```

补充约束：

- `database_uuid`、`device_id`、`operation_id` 均用 `Random.secure()` 生成 16 字节并编码为 32 位小写十六进制。现有 `crypto` 计算 SHA-256，不加 UUID 依赖。不使用时间戳作为唯一编号。
- `app_sync_meta` 只能有 `singleton_id=1`，代码验证恰好一行。`database_uuid` 不随主机名、账户、端口改变；数据库复制/恢复后不得把两个可独立写的库当成同一个实例，见第 17.3 节。
- 版本从 1 开始。新协议激活时，为实际存在的全部业务行登记 `revision=1,is_deleted=0`，`current_revision=1`，原业务行完全不 UPDATE。之后每笔成功业务事务分配一次全局递增版本。
- `app_sync_row_state` 保留删除墓碑，不自动清理。`app_sync_receipts` 不自动清理，否则很久以后重试可能重复写入。后续容量治理不属于本次范围。
- current_revision 和 SQLite 游标均按有符号 64 位非负整数校验，拒绝字符串解析失败、负值及溢出；传输 JSON 不经过 JavaScript number 中转。协议/schema 版本非预期时阻断，不能以默认版本继续。
- 回执 outcome 只允许 `committed`、`cancelled`，一旦落盘不可更改。正常写成功登记 committed、decision_revision=本笔提交版本；第 8.3 节的取消登记 cancelled、decision_revision=取消决定时的 current_revision，取消不递增业务版本、不改业务行。两种回执均永久保留；不能用“查询不到”作为取消结果。
- 回执 `result_json` 顶层固定为 `outcome`、`id_map`、`changed_rows`、`return_values`；committed 保存正式 ID 映射和变更表/ID/版本/删除状态；cancelled 的三项集合为空。不保存图片原文、SQL、连接信息或明文密码。
- `clinical_text_templates.template_type` 仅允许 `treatment`、`notes`，由代码校验；用户新建记录的 `legacy_source_key` 为 NULL。
- DDL 必须逐项检查已存在对象与预期定义，不能用 `IF NOT EXISTS` 掩盖半迁移或同名异构表。
- MySQL DDL 可能隐式提交，禁止声称整个结构迁移可事务回滚。中断后按迁移清单核对、续做；既有业务表不做逆向 DDL 回滚。

## 7．新 SQLite 缓存的设备专属表

复制的 13 张业务表保持正式字段和 ID；SQLite 特有类型按既有映射。额外建以下本地表，由新缓存版本迁移管理，不能混入 MySQL 业务一致性比较：

| 表 | 必需字段与约束 |
| --- | --- |
| `app_local_sync_state` | 单行：`database_uuid TEXT PK`、`device_id TEXT NOT NULL`、`protocol_version INTEGER NOT NULL`、`schema_version INTEGER NOT NULL`、`last_pulled_revision INTEGER NOT NULL DEFAULT 0`、`snapshot_complete INTEGER NOT NULL DEFAULT 0`、`last_success_at TEXT NULL`、`generation INTEGER NOT NULL DEFAULT 0` |
| `app_local_outbox` | `local_seq INTEGER PRIMARY KEY AUTOINCREMENT`、`operation_id TEXT UNIQUE NOT NULL`、`database_uuid TEXT NOT NULL`、`device_id TEXT NOT NULL`、`actor_user_id INTEGER NOT NULL`、`protocol_version INTEGER NOT NULL`、`command_type TEXT NOT NULL`、`payload_json TEXT NOT NULL`、`payload_hash TEXT NOT NULL`、`edit_context_id TEXT NOT NULL`、`status TEXT NOT NULL`、`local_applied INTEGER NOT NULL DEFAULT 0`、`attempt_count INTEGER NOT NULL DEFAULT 0`、`receipt_json TEXT NULL`、`error_code TEXT NULL`、`created_at TEXT NOT NULL`、`updated_at TEXT NOT NULL` |
| `app_local_dependencies` | `operation_id TEXT NOT NULL`、`depends_on_operation_id TEXT NOT NULL`，联合主键；依赖必须指向更小的 `local_seq` |
| `app_local_id_map` | `table_name TEXT NOT NULL`、`temporary_id INTEGER NOT NULL`、`server_id INTEGER NOT NULL`、`create_operation_id TEXT NOT NULL`，前两列联合主键，`(table_name,server_id)` 唯一 |
| `app_local_id_allocators` | `table_name TEXT PRIMARY KEY`、`next_temporary_id INTEGER NOT NULL`，初值 -1，事务内分配后减 1 |
| `app_local_row_state` | `table_name TEXT NOT NULL`、`record_id INTEGER NOT NULL`、`revision INTEGER NOT NULL`、`is_deleted INTEGER NOT NULL`，前两列联合主键；仅记录服务器确认的基准版本 |
| `app_local_blobs` | `blob_sha256 TEXT PRIMARY KEY`、`byte_length INTEGER NOT NULL`、`bytes BLOB NOT NULL`；任务内容寻址，回传前重新核对长度和哈希 |
| `app_local_conflicts` | `operation_id TEXT PRIMARY KEY`、`error_code TEXT NOT NULL`、`base_json TEXT NOT NULL`、`local_json TEXT NOT NULL`、`remote_json TEXT NOT NULL`、`detected_at TEXT NOT NULL`、`resolution TEXT NULL`；BLOB 只存其哈希引用 |
| `app_local_edit_contexts` | `context_id TEXT PRIMARY KEY`、`database_uuid TEXT NOT NULL`、`actor_user_id INTEGER NOT NULL`、`generation INTEGER NOT NULL`、`root_ref TEXT NOT NULL`、`base_rows_json TEXT NOT NULL`、`base_versions_json TEXT NOT NULL`、`base_members_json TEXT NOT NULL`、`draft_json TEXT NOT NULL`、`created_at TEXT NOT NULL`；保存第 9.5 节的完整编辑基准、关联及输入，BLOB 仅存本地哈希引用 |
| `app_local_repairs` | `repair_id TEXT PRIMARY KEY`、`database_uuid TEXT NOT NULL`、`actor_user_id INTEGER NOT NULL`、`phase TEXT NOT NULL`、`action TEXT NOT NULL`、`frozen_operations_json TEXT NOT NULL`、`drafts_json TEXT NOT NULL`、`replacement_map_json TEXT NOT NULL`、`snapshot_revision INTEGER NULL`、`created_at TEXT NOT NULL`、`updated_at TEXT NOT NULL`；同一缓存最多一个未完成会话，phase 仅为 fencing/refreshing/rebuilding/completed，action 仅为 discard/reedit |

`payload_json` 包含完整输入、规范化后的变更字段、基准版本及明确的行引用；旧值和完整基准由 edit_context_id 指向 edit_contexts，生成命令后该上下文的基准和 draft 均不可修改；下一次编辑生成新 context_id，不能在旧上下文上续写。图片等二进制写入 `app_local_blobs`，JSON 只存引用。所有表、状态字符串、字段映射集中定义；不靠文件日志充当待上传队列。编辑上下文、整批处理草稿和 blob 均随缓存一致性备份保留，本次不自动清理。

base_versions_json 按行引用保存 `{server_revision,local_head_operation_id}`：前者是已有服务器基准版本（新本地行可为 0），后者是采集时本机最近影响该行/聚合的未确认操作号（没有则 NULL）。该结构用于判断表单打开之后是否又有本机修改，不能仅因存在此前已纳入基准的待上传操作，就拒绝合法的连续离线编辑。

对 outbox 增加 `(status,local_seq)` 索引，对 dependencies 的 depends_on_operation_id 增加索引；枚举和必需字段由解析器严格校验。每个设备缓存只对应一个 database_uuid；device_id 从设备自身应用身份初始化，复制来的缓存身份不符时只允许读取诊断，不能上传。

队列状态仅允许 `prepared`、`sending`、`pending`、`acknowledged`、`blocked`、`rejected`、`cancelled`。`sending` 在进程重启后视为结果未知，按原编号查询/重试；`acknowledged` 和 `cancelled` 不再上传；`blocked/rejected` 不自动重试。本次不自动删除已完成队列、回执映射、冲突和 blob。

`app_local_outbox`、关联 blob、离线业务更新、临时 ID 分配必须在同一 SQLite 事务中提交。磁盘满/事务失败时返回保存失败并保留表单，不显示“已离线保存”。

状态转换固定为：prepared → sending → acknowledged（仅收到 committed 回执），发送前/途中断网则 prepared/sending → pending；已知业务失败 → rejected，版本/权限/依赖冲突 → blocked；取得 cancelled 终态回执才可 → cancelled。sending 重启后保持结果未知，不因超时改 cancelled。活动任务指 prepared/sending/pending/blocked，以及已经应用本地但尚未终结的 rejected；普通未应用本地的 rejected 只是失败历史，不阻止日常同步。存在未完成 repair 时，全部自动发送、普通拉取和切库暂停，优先恢复该会话。

## 8．操作协议、幂等与 MySQL 写事务

### 8.1 不可变命令

命令包固定包含 `protocol_version`、`database_uuid`、`device_id`、`operation_id`、`actor_user_id`、`command_type`、`payload`。payload 只含白名单业务字段、明确行引用、基准版本和依赖，不含 SQL。所有必需字段在外部边界校验。

payload 顶层固定为 `schema_version`、`root_ref`、`mutation_kind`（create/update/delete）、`fields`（本次明确变更字段）、`children`（按表和行引用组织的显式变更）、`expected_rows`（行引用与基准版本）、`expected_members`（删除时的关联成员集合）、`blob_refs` 和 `dependencies`。不适用集合使用空集合；基准完整行持久化在 edit_contexts，不作为覆盖整行的输入。服务端按 command_type 的专用校验器解释，禁止把 fields 无检查地拼接为 SQL。

账户密码命令在现有密码服务完成合法哈希后才入队；明文用户密码、MySQL 密码和密钥不得写入 outbox/conflicts/回执或诊断。登录校验需要的明文只在现有授权认证流程的内存中使用，保留项目既有“记住密码”的安全存储行为，不扩大复制范围。

在线表单打开/刷新时，业务行与其基准版本必须从同一只读一致性快照取得；提交时使用用户实际编辑起点的版本，不能重新查询最新版本后当作旧基准。离线使用 local_row_state 及本设备上一操作依赖。只更新 fields 指定的业务列，模型 toMap 中未在界面编辑的默认空值不能覆盖原数据库其他列。对于 DECIMAL 的业务计算，使用列 scale 对应的定点整数/BigInt，不通过 double 反复累计；这是新事务实现的精度约束，不授权重算历史值。

行引用固定为 `server:<table>:<positive_id>` 或 `local:<device_id>:<table>:<negative_id>`；表名必须在注册表中。引用字段与普通文本分开，不得对任意 JSON 数字进行全局替换。

同一条本地记录连续离线修改时，后续操作依赖上一条操作；期望版本可以是确定的服务器版本，或 `previous_operation:<operation_id>:<row_ref>`。后者从前一条服务器回执取得正式 ID 和提交版本，不用当前服务器最新版本冒充基准，否则会掩盖冲突。仅允许本设备、同一数据库、相同已提交依赖的回执引用。

命令第一次入队后 payload、operation_id、依赖引用和 payload_hash 永不修改。ID 映射只作用于实际业务行、解析索引及执行时的引用解析，不能重写已排队命令。用户修改被阻塞内容时创建新操作编号；原操作保留。否则响应丢失后可能以同一个编号发送不同内容。

规范化哈希规则：对象键按字典序递归排序；数组保持顺序；UTF-8；保留 NULL/空串/缺失区别；整数用十进制；金额按列精度表示十进制字符串，禁止 double 直接序列化参与跨端比较；时间按第 12 节；二进制用 `{sha256,length}` 引用。哈希覆盖命令身份和不可变 payload，不包括状态、重试次数、传输时解析出的正式 ID 或设备错误信息。两端必须使用同一组固定 JSON/哈希测试向量。

### 8.2 每笔 MySQL 事务固定步骤

1. 从串行写入口取得独占连接，设置明确事务边界；不复用健康检查/快照连接。
2. 独占连接执行 `SET TRANSACTION ISOLATION LEVEL READ COMMITTED`，再开启事务，`SELECT ... FROM app_sync_meta WHERE singleton_id=1 FOR UPDATE`；核对数据库身份、协议和 schema。所有新版客户端都先拿这一行锁，再访问业务写锁，后续版本与权限读取必须看到获得全局锁之后的已提交状态。
3. 按 operation_id 查回执。已存在且设备、用户、payload_hash 相同：不再执行 DML，原样返回 committed 或 cancelled 终态回执；任一不符：拒绝为协议错误。返回 cancelled 时不能解释为保存成功，也不能重新使用该编号执行写入。
4. 解析依赖，校验服务器当前用户仍存在、仍有该模块和数据权限；不能信任旧本地角色。
5. 校验所有预期变更行及聚合依赖行的版本、存在性和业务约束。主记录版本改变视为整个聚合改变；有差异则回滚，不写成功回执。
6. 在线新增/离线回传的新增均由 MySQL 自增生成正式 ID，绝不发送负数或本地猜测的正数作为 INSERT 主键。更新只更新指定正式 ID；UPDATE 找不到目标不能转 INSERT。
7. 在同一事务中执行完整业务聚合，收集**所有实际新增、修改和删除**的行，包括汇总、用户明确的材料库存编辑、级联子记录与新增正式 ID。采购不新增库存联动。不能只登记主表。
8. `R=current_revision+1`；每个受影响行在 `app_sync_row_state` 登记 `revision=R` 及删除状态，主聚合记录也登记 R，即便它只是因明细变动而发生语义变化。删除墓碑不能来自“本地未找到”。
9. 更新 meta 的 current_revision，写入同一操作 outcome=committed、decision_revision=R 的幂等回执，提交事务。
10. 返回回执后处理 SQLite 落地；客户端断电或响应丢失都通过同一 operation_id 接续。事务在提交前失败全部回滚；不能逐条 SQL 自动重试。

全局行锁是本次少量自用写入的明确取舍：序列化提交，保证版本号按提交顺序可见，避免自增日志号先分配后提交导致漏拉取。死锁/锁超时最多重试原完整命令一次；失败保留任务，进入有原因的待处理状态，不改编号、不绕过版本校验。

所有业务写入口必须使用此事务协议；旧客户端和人工 SQL 不会自动产生版本索引，因此正式激活后禁止继续使用旧版本写库。数据库工具直接改业务数据必须进入维护流程，完成全量对账和明确的版本索引修复后才能恢复同步，不能声称协议能发现所有外部裸写。

2026-10-22 确认的缺失行隔离规则：主库 `is_deleted=0` 的版本索引仍在、对应业务行已缺失时，仅隔离该行，增量与全量都继续拉取其他有效记录，不触发全局红色受阻提示。沿用本机 `app_local_row_state`，`is_deleted=2` 专用于持久记录该异常（保留表、ID 和原版本），与本次拉取游标同事务提交；该值绝不上传到主库。增量期间保留该行已有本机内容供核对；全量按主库实际业务行重建，仍持久保留异常清单。该记录的后续编辑需先处理异常；正常行仍可写入、回传和查看。若主库业务行恢复，后续同步复查并清除本机异常。

两端打开设置“同步与本地副本”或点击“刷新状态”时，只读核对主库全部版本索引和各业务表 ID，使未推进版本号的手动删行也能被发现；不改变周期增量范围，不自动修复主库。异常说明必须区分“版本索引存在、登记未删除”与“对应业务行不存在”，列出真实表名／ID／版本；普通冲突说明本机待上传修改与主库版本或关联成员的差异，不把缺少业务行直接称为已确认删除。

按主人后续明确要求，管理员确认后使用在线维护命令 `sync.delete_missing_indexes`，在既有锁 meta、版本复核和提交回执事务内物理删除这些无业务行的版本索引，不留删除标记；只删除确认范围内仍为未删除且业务行确实不存在的索引。业务行恢复或版本变化时整批拒绝。主库全局版本递增并保留操作回执，但已删除索引不再通过增量传播；确认框说明各设备应重新下载完整副本，按主库业务数据、版本索引及同步游标一起重建本机。无需变更 schema，不直接操作真实主库。

重新下载不得因这类缺失异常禁用，继续校验登录、连接／主库身份、配置重启、待上传任务、冲突和未完成恢复。身份不符、真实表结构不兼容等仍按原有规则阻断。设置里的“无冲突”不再等同“一切正常”，其他同步受阻原因也应展示。

### 8.3 未知结果确认与取消：与写入共用同一行锁

只读查回执可以显示状态，但“未查到”不能让客户端丢弃任务。只有用户确认放弃、整批处理或在线专用操作的明确终结流程才可调用 `fenceOperation(original_command)`；普通离线任务恢复仍重试原写命令，不能把它自动取消。

`fenceOperation` 是客户端内部事务方法，不新增 HTTP 服务，不接受任意 SQL。固定流程：使用独占连接 → READ COMMITTED 事务 → 锁 meta 同一行并核对 database_uuid → 验证当前认证身份可以处理该原操作（原用户本人；失效账户由管理员明确确认处理）→ 按原 operation_id、device_id、actor_user_id、payload_hash 查回执。已有回执原样返回；没有则插入 outcome=cancelled 的终态回执并提交，不改任何业务行、不递增 current_revision。原身份字段和哈希保持不变，管理员处理身份只记设备审计日志，不伪装原操作者。

因此原写事务若先持锁提交，取消只能得到 committed，客户端必须保留已提交结果；取消若先提交，迟到的原写事务在取得锁后只能读到 cancelled，禁止再执行 DML。锁等待/断网/取消回执本地保存失败都保持未完成，重试相同 fenceOperation；不能以客户端 timeout 当作终态。

## 9．在线保存、离线保存和恢复顺序

### 9.1 在线保存

1. 按第 9.5 节取得并持久化完整编辑基准，再按既有规则校验表单和权限，生成命令；编辑上下文、操作意图及 blob 的 SQLite 事务成功后，才能发送 MySQL。此时不先修改本地业务镜像。
2. 用第 8 节事务提交 MySQL。已提交并完成本地回执/镜像落地才显示普通“保存成功”。
3. MySQL 成功而本地镜像失败时，提示“已保存到 MySQL，本地副本待更新”，锁住同一表单的重复提交，保留 operation_id；不能显示普通保存失败诱导用户再记一次收费。
4. 可离线业务命令若连接丢失、超时或提交结果未知，保留原意图，以第 9.5 节的完整基准补齐必要本地行，再按第 9.2 节将业务操作原子应用一次，显示“已保存到本地，待确认上传”；不得生成第二个 operation_id。任一部分本地保存失败则保留原意图并明确提示，不能声称已离线保存。
5. 已知业务校验失败、重复病历号、权限拒绝、schema 错误不降级重写。记录 rejected/blocked，保留表单及原因；不能把所有异常当网络故障。任何已经 local_applied=1 的任务被服务器拒绝，无论错误名是 rejected 还是 blocked，都必须进入 sync_blocked 并按第 13 节恢复；不能当作不影响副本的普通失败历史。
6. `user.*`、`record_template.*`、默认数据初始化、批量拼音更新和无效记录清理固定为 online_only，不转为本地业务修改。其提交结果未知时显示“结果待确认”；恢复后使用第 8.3 节确认并终结：已 committed 则镜像，没有提交则 cancelled，用户需要时重新操作。禁止把账号/密码/分类配置/批量维护变成后台离线写入。

### 9.2 离线保存

1. 必须已有 snapshot_complete=1 的该数据库缓存；无可用缓存时不能以空数据库自动新建患者继续录入，也不能创建默认账户兜底。
2. 使用本地已认证身份和现有业务权限；仅限业务应急录入，MySQL 模式下账号、密码、角色和权限管理要求在线。独立 SQLite 原有账户管理不受此条改变。
3. 在同一事务中校验/补齐编辑基准，新行分配负数临时 ID，保存业务值、blob、不可变上下文、命令、依赖与 local_applied=1；更新已有行保留其服务器基准版本，删除前保留完整基准和内容以便冲突处理。对已上传一部分任务的非正常状态，先按第 9.3 节完成恢复或进入第 13 节处理，不能继续在半同步状态追加新操作。
4. 本地事务成功后明确显示“本地保存成功，等待上传”，增加待上传数量；不显示已同步。
5. 离线可连续新增患者、病历、预约、收费及图片；后续命令引用负数父 ID，依赖指向父创建操作和相关上一条修改。

### 9.3 恢复与进程重启

1. 恢复协调器互斥锁，按第 9.6 节先建立认证会话，再确认数据库身份、schema 和完整缓存。有未完成 repair 时优先恢复它；否则先处理旧 sending 的未知结果，online_only 按第 9.1 节终结，可离线业务按 local_seq 和依赖顺序回传 prepared/pending。当前会话与任务原用户不一致时不擅自代传，提示原用户登录或管理员确认处理。
2. 每笔业务操作使用原编号；服务器已有 committed 回执直接使用，未提交的执行完整事务。回执在 SQLite 事务中保存，完成 ID 映射和关联修正，将本操作标记 acknowledged。遇 cancelled 且 local_applied=0 可终结为 cancelled，不显示成功；若 local_applied=1，则只在已持久化的 repair 会话内标记 cancelled。意外在会话外收到此结果时，同一事务保存回执并保持 blocked，停止普通同步，由第 13 节创建整批处理会话；不能先标 cancelled、再另行建 repair，让中间崩溃误以为已经无需恢复。
3. 一个操作尚未完成本地回执事务时不发送其后继。崩溃后再次获取相同回执，确保映射与完成标记不会只写一半。
4. 所有可回传任务完成且没有 blocked 后，执行一次增量拉取，将本地已确认副本收敛至服务器快照。
5. 只有队列无活动/阻塞任务、增量拉取完成、各 Provider 已绑定 MySQL 时，状态才是正常联网。同步中与冲突中都不能显示“全部同步成功”。
6. 回传/拉取期间暂停新业务提交，保留输入中的表单；UI 可以查看当前本地数据，显示同步阶段。结束后提交表单前解析其中旧临时 ID。
7. 遇到冲突、权限变更、业务编号冲突：停止后续上传和普通拉取，保留本地视图及全部任务，进入 sync_blocked，只有第 13 节整批处理流程可以恢复。此取舍避免先拉取把待上传内容覆盖；自用场景不做复杂的双视图合并。

### 9.4 回执落地与副本收敛的明确分工

committed 回执不包含完整业务行。收到后先用本地事务保存 receipt_json、写 ID 映射/关联、标记 acknowledged；local_applied=0 的在线意图此时可以没有本地业务行，不能凭空生成缺字段的镜像。changed_rows 每项包含 `{table_name,record_id,revision,is_deleted}`，id_map 每项包含 `{local_ref,server_id}`；本地保留该集合供恢复核对。cancelled 回执只终结原操作，不能用于创建映射或确认业务成功。

回执事务**不把新的服务器版本写入 local_row_state**，也不更新 last_pulled_revision。local_row_state 仅由“完整业务行与版本同时落地”的快照事务写入：首次快照、增量镜像、第 9.5 节已验证编辑基准的局部快照、第 13 节整批恢复全量快照；没有完整行的回执绝不是快照。后继离线命令的期望版本从已保存回执解析，而不是从尚未更新的 local_row_state 猜测。这样已映射的离线本地行即使还不是服务器最终时间，也仍有明确的“同步中”状态。

队列全部确认后，由第 11 节在固定快照完整收敛，再显示普通保存成功并发布 MySQL；如镜像失败，回执已持久化则不重发业务 DML，只重试副本拉取。进程恰好在远端提交后、本地回执提交前结束，则 outbox 仍未确认，重启按原 operation_id 取回执。进程在回执提交后、拉取前结束，则重启先完成增量收敛，不能因为“队列已空”就宣称本地最新。

一个服务器提交的回执应答与本地 acknowledged 事务不存在跨库原子性；本方案通过持久化原意图、服务器幂等回执、独立拉取游标补足，禁止用“同时写两库”代替这套恢复顺序。

### 9.5 编辑基准：保证在线看到、断网后编辑的记录能够保存

不能假定 MySQL 中刚读到的记录已经在 60 秒拉取周期内进入缓存。所有可编辑/删除表单在允许提交前，必须调用专用 `loadEditContext`：

1. 在线时在同一 MySQL 一致性快照读取完整业务聚合、父实体依赖、对应 row_state 和删除所需成员集合。编辑患者包含其关联记录；收费/采购包含主表和明细；图片/材料组包含患者、材料组及操作涉及的图片。新建时也读取所选父记录；空白独立实体的基准集合可为空。图片字节存 blob，JSON 只留哈希引用。
2. 将这份实际展示给用户的基准写入 app_local_edit_contexts，并将输入保存到 draft_json。只读浏览不强制存上下文；一旦进入编辑/删除或关联新建，保存按钮在上下文持久化前不可提交。此过程不推进全局游标，也不提前修改业务镜像。
3. 离线打开表单时从当前缓存采集相同结构，包含本机前序待上传操作依赖。上下文绑定 database_uuid、用户和 generation；数据源真正变更后旧表单不得直接提交，但输入保留。MySQL 到同库降级时经协调器验证可延续原上下文，不能因 generation 改变机械丢弃。
4. 若在线提交失联，或表单期间断网，在本地写事务内先核对上下文与本机状态。没有相关待上传覆盖时，用完整基准按父先子后补齐缺失/落后行，并同时写其真实基准版本，作为一次局部快照；再应用用户本次变更、写队列及 local_applied=1，一起提交。全局 last_pulled_revision 仍不前移。
5. 比较每行当前服务器基准和 local_head_operation_id 与上下文：采集后出现新的本机覆盖、或本机已知版本比表单基准更新时，禁止用旧上下文覆盖。保留输入，提示“本机数据已变化，请重新载入后确认”；用户在本地最新值上确认后创建新上下文和依赖。上下文已包含的同一前序离线操作不算新增冲突，可据此继续编辑；已有覆盖行只应用此次补丁，不重新灌入旧基准。不能静默给旧表单套最新版本。
6. 仅回传本次明确修改的 fields；上下文的其他列只用于离线补齐与冲突证据。上下文、blob、意图可恢复，才允许提示本地保存成功；缺基准、关联或 blob 时保存失败，不插入空父记录兜底。
7. 局部快照可以让某行版本高于 last_pulled_revision；后者代表全库完整拉取进度，不代表所有行版本的最大值。普通拉取仍从原游标开始。各落地器都禁止以低版本覆盖已知高版本，出现不可能的版本倒退先阻断并查身份/恢复历史，不能忽略该差异后推进游标。

### 9.6 启动、登录和历史密码升级

固定启动顺序：加载有效配置/设备身份 → 检查目标库身份与 schema 或绑定已有完整缓存 → 绑定认证数据源并显示可用登录 → 验证凭据、建立当前用户和权限会话 → 恢复未完成 repair/队列 → 拉取并统一发布业务 Provider。数据库/缓存初始化不得依赖“已登录用户”；队列回传必须在认证后，不能为了先回传而卡住登录。

首次联网初始化的完整缓存就绪前不提供离线登录。有旧完整缓存而 MySQL 不可用时，在该缓存验证原有账户；无缓存则显示无法离线登录，不创建默认用户。用户切换不能自动发送上一用户任务；按第 9.3 节提示处理。

历史密码升级规则固定如下：

- 离线登录仅执行 verifyPassword，不调用 updateUserPassword、不写 users、不创建升级任务。验证合法就建立会话；needsUpgrade 仅作本次会话的提示，下次在线输入密码登录再处理。恢复网络不从磁盘找明文密码或自动读取记住密码来执行升级。
- 在线验证成功后先建立会话，用本次输入生成候选哈希并尽早释放明文；只有原队列/repair 已处理完、缓存已收敛且在线就绪时，才以 `user.auth_upgrade` 的 online_only 命令尝试升级。条件不满足则本次跳过，候选哈希不作为待办长期保留。命令仅允许升级当前用户本人，使用实际认证时读取的用户基准版本并校验哈希格式，更新 users 并登记版本/回执，不修改角色、权限或其他资料。
- 升级失败不影响已成功的认证。版本冲突延至下次在线登录；结果未知按第 9.1 节终结原操作，已 committed 则同步，未 committed 则取消。本机不得先升级缓存哈希，也不得在登录校验内裸写两库。
- 独立 SQLite 模式继续遵守原有认证/升级行为，不接 MySQL 协议；本节不改历史密码验证算法，也不批量升级原库用户。

## 10．临时 ID 转正式 ID：必须完整落地

1. 仅新 MySQL 缓存允许负数 ID；正式 MySQL ID 保持正整数，0/NULL 表示未保存。已有原库发现负数时作为预检异常，不直接接管。
2. 每表负数分配器持久化且单调递减；不能用 `MAX(id)+1` 或每次重启从 -1 开始。
3. 收到 committed 回执后，在一个 SQLite 事务里写映射，更新父主键、注册的全部子外键、local_row_state 的对应主键与操作完成标记，不更新该行版本。队列不可变 payload 不改，由 resolver 根据映射解释。在线意图尚未本地应用，或临时行已被明确的后继离线删除时，允许当前没有临时业务行可改：仍保存映射供后继解析，不能凭空复活记录；必须能从该原意图和后继命令证明缺失原因，否则阻断。
4. 新缓存连接启用 `PRAGMA foreign_keys=ON`；映射事务采用经真实 SQLite 验证的 `PRAGMA defer_foreign_keys=ON`，先检查目标正数 ID 是否已存在，更新全部关联后执行 `foreign_key_check` 并提交。禁止临时关闭外键或使用 REPLACE 隐式删行。目标 ID 已有缓存行时必须核对同一服务器实体并合并为一行；内容身份不符立即阻塞。
5. 如目标设备 SQLite 不支持延迟检查，则停止该步骤并报告，不自行改为关闭外键。此能力必须在 P1 集成测试中先确认。
6. 所有读取、提交、详情路由和表单引用都经过 `resolveId(table,id)`，可把旧负数解析为已映射正数；映射完成后清理受影响 Provider 的详情/列表/统计缓存。异步旧结果按 generation 丢弃。
7. 修正仅凭 `>0` 判断“已保存”的代码；负数有效性必须附加当前缓存和分配记录校验，不能无条件接受任意负数。重点包括 Windows 病历 `patientId<=0` 校验、图片编辑器、财务/采购关联选择和 Android 详情导航。
8. 验收终态必须是：业务表无负数 ID 或负数外键，正式 ID 与 MySQL 相同，队列无未处理记录；保留映射表不影响该结论。

## 11．首次快照与增量拉取

### 11.1 首次初始化

新缓存首次初始化必须使用只读 MySQL 连接，`REPEATABLE READ` 的一致性快照事务。先在同一快照读取 meta 的数据库身份和版本 H，再读取全部 13 张业务表及其 row_state。不能分别查询不同时间的各表再拼成本地快照。

以主键分页，普通行每页 200，图片 BLOB 每次 1 行。数据写入尚未发布的新缓存；不从旧缓存删除/导入，不在下载一半时允许离线登录。全部字段、行数、关联、图片哈希与快照对应后，单个本地提交设置 `snapshot_complete=1,last_pulled_revision=H`，再发布。失败保留未完成标记，下次仍作为未完成缓存处理，不能悄悄跳表。

### 11.2 增量算法

前提：无活动任务、无未完成 repair，且不存在已经取消但仍需恢复的本地覆盖。本机串行锁覆盖读取到本地提交期间，不能与用户写入并发。第 13 节的整批恢复走单独的全量快照方法，不得绕过此条件调用普通增量方法。

1. 开启独立 MySQL 一致性快照事务，先读 meta 的 H；本地游标为 L。
2. 从同一快照读取 `app_sync_row_state WHERE revision > L AND revision <= H`。这是各实体的最新状态，不要求保存每一版历史。
3. 对未删除实体从同一快照读取**当前完整行**，包括时间戳、BLOB 和所有已登记字段；删除实体记录精确表/ID。行状态为存在但实际行缺失，或实际行没有版本状态，视为完整性错误，停止，不跳过。
4. 可以分页读取，但必须在这个 MySQL 快照内收集完 L 到 H 的全部变化后，才作为一批本地原子落地；禁止每页推进游标，也不能把 H 时刻的子行写入而遗漏其稍后页的父行。
5. 本地事务中按依赖反序删除墓碑对应的确切实体，再按正序 update/insert 完整行，更新 local_row_state；用延迟外键检查覆盖同一批父子变更。只删除明确墓碑，不能根据某次列表没返回就删除。
6. 最后一次性写 `last_pulled_revision=H` 和最后同步时间；任何一步失败全部回滚，本地游标仍是 L，可原样重试。
7. 拉取完成后按受影响表清理 Provider 缓存并通知；不得继续命中跨数据源旧缓存。

在线本机回执落地只保存终态、映射和操作状态，**不更新业务镜像内容、不登记新行版本、不推进全局游标**；临时 ID 的主外键映射按第 10 节执行。完整业务行及其版本由随后快照事务同时写入。禁止把游标直接跳到本机回执版本，否则会漏掉其他设备更早提交的变化。SQLite 落地失败用原回执和原游标恢复。

### 11.3 小数据量处理方式

普通行每页 200、图片逐张读取，单设备串行，不开并行下载或大文件分片。首次快照直接写尚未发布的新缓存；增量和第 13 节恢复快照在同一远端一致性快照中收集小批数据，最后一次 SQLite 事务落地，不增加磁盘暂存框架。

设置内部常量 `maxCollectedReplicaBytes=64*1024*1024` 作为一次收集的原始业务字段/BLOB 数据预算，不是堆内存上限保证，也不新增用户配置。编辑上下文、增量及 repair 全量快照使用同一预算；首次快照逐页直接写未发布新缓存，不需要把全库常驻内存。读取 BLOB 前在同一快照先查字节长度，累计超过预算则在读入下一张之前停止，保留旧副本、任务、游标和草稿，提示本次数据超过当前自用版本处理范围；禁止截断或将部分数据当完整快照发布。P0 记录实际数据体积，P7 用自用代表性数据验证两端能在预算内完成。此保护仅防意外超量，不增加大型同步能力。

网络中断、应用退出、事务错误或用户中止收集时放弃本次尚未落地的批次，下次从原游标重读；第 13 节已有终态回执仍保留。进度按读取表/图片数量显示，不虚构字节级续传进度。

### 11.4 频率与生命周期

- 在线前台后台拉取默认每 60 秒一次，作为统一内部常量，本次不增加设置选项；已有定时同步按天配置不得控制新离线镜像。
- 应用进入前台、用户主动刷新、联网保存完成、恢复连接后均触发一次同步，重复请求合并，禁止并发定时器。
- 普通读取出现网络错误可以降级，不能把权限不足、字段解析失败、查询语法错误伪装为离线。
- Android 只保证应用进程存活且获执行机会时的调度；恢复前台立即检查。不增加后台常驻服务，不承诺被系统结束后仍定时回传。
- 离线不运行 60 秒拉取，只运行第 14 节的重连周期；旧 30 秒健康/指数重试不能继续绕过它。

## 12．数据一致性与校验规范

一致性比较覆盖业务列全集、主键、外键、NULL、文本、时间、金额和二进制。列顺序、索引名称、SQLite 文件字节、设备日志和本地协议表不要求一致。

- 不改变现有业务时区和日期语义。既有 MySQL DATETIME 作为原日历时间按 `yyyy-MM-dd HH:mm:ss` 无时区转换地存入 SQLite；DATE 为 `yyyy-MM-dd`；TIME 按实际列精度。发现原库包含更高小数秒精度时按实际精度无损保留，不截断。
- 联网保存由服务器返回的最终值作为副本值，包括 DEFAULT/ON UPDATE 生成时间，不能在本地再调用 now() 伪造时间。离线输入时间保留为业务时间，回传后的创建/更新时间按该命令明确的现有规则生成并镜像。
- DECIMAL 根据实际列 scale 规范化为精确十进制字符串比较；已有 FLOAT/DOUBLE 按实际 SQL 值和同一转换规则比较，禁止以格式化显示值替代原值，不能新增模糊容差掩盖金额差异。
- 文本不 trim、不改大小写、不把 NULL 改为空串；二进制使用原始字节 SHA-256 和长度，不比较 Base64 文本格式。
- JSON 型业务文本保留服务器原文；只有协议自身的 payload 使用规范化序列化。不得因编码键顺序不同重写旧病历内容。
- 汇总执行第 5.5 节的明确业务规则，回传任务重试不能重复累加金额或数量，采购不新增库存写入。已存在的历史汇总差异在预检报告，不趁迁移重算。
- 对账工具在固定 MySQL 快照 H 下比较本地游标为 H 的缓存；有本地待上传任务时报告“无法比较已收敛副本”，不能用排除差异的方式宣称一致。
- 全量对账输出每表行数、ID 集合、规范化行哈希、BLOB 哈希及差异数，业务敏感内容留在私有产物，不入日志/Git。

### 12.1 原始行编码器：复制与显示分离

两端 `replica_row_codec.dart` 是首次/增量快照、编辑基准、repair、对账和导入校验的唯一行编码入口。输入为驱动的原始字段名/值及 schema manifest，输出为可验证的规范行和 SQLite 绑定值；不得先经 Patient/FinancialItem/PurchaseItem/MedicalRecordTemplate 的 fromMap→toMap，不复用 Android MysqlRowProcessor 的文本修复，也不把 Windows 的 allowMalformed 解码直接当无损复制。

固定转换规则：

| 原始值/列类型 | 复制与对账规则 |
| --- | --- |
| SQL NULL | 原样保存 NULL；与字段缺失、空串和零长度 BLOB 分别比较 |
| 字符串列返回 String | 保留完整字符、空格、大小写和字面 `%20`/`%25`；不 URI 解码、trim、Unicode 规范化或修乱码 |
| 字符串列返回 Blob/字节 | 按确认的连接字符集严格解码，当前 utf8mb4 对应 UTF-8；不允许替换非法字节。无法无损解释则停止该批、报告表/ID/列，不把内容写入日志 |
| image_data/thumbnail_data 等二进制列 | Blob.toBytes 或 Uint8List 原字节，保持空与 NULL 区别；不转字符、不做图片解码/重压缩，核对长度/SHA-256 |
| 整数/BigInt | 精确校验目标范围后转换，拒绝截断和溢出；正式/临时 ID 规则另按第 10 节 |
| DECIMAL | 读取并保留列 scale 的十进制值，协议/哈希用规范字符串；新缓存沿用 REAL 映射，但写入前必须验证“规范十进制值 → 绑定数值 → 按原 scale 回转”相等。当前 DECIMAL(10,2) 必须通过边界测试；实际精度更高而不可逆时阻断报告，不自动改成 TEXT 或截断。不能先经业务模型 double 计算再反推原值 |
| DATE/DATETIME/TIME | 按第 12 节逐类型/实际精度转换；Duration 仅在 TIME 列解释；原值非法时不填 now/空串 |
| TIMESTAMP/FLOAT/DOUBLE/布尔语义整数 | 根据 manifest 与实际驱动返回类型做已测试的映射；保持原业务时区和数值，不把任意整数当 bool。驱动语义不明先在隔离库验证 |

每行必须含全部白名单业务列；未知列、缺列、类型不符都保留原副本和游标并报错，不跳过一行后宣布整批成功。合法 NULL 已由第 5.4 节兼容，不能用它触发“类型不符”。诊断只记录脱敏目标、表/ID/列、预期与实际类型，禁止记录病历内容、密码或二进制。

编码器镜像原值；业务表单可按现有规则显示、校验输入，但不得把显示结果当镜像源。新命令的 fields 只含用户明确改动项，不能让显示层空值、默认日期或乱码修复回写未编辑字段。

## 13．冲突、依赖与删除处理

### 13.1 冲突与处理范围

修改/删除版本不同、远端已删除、病历号等业务约束冲突、权限失效或父实体缺失时，从不可变 edit_contexts 取得原基准，连同命令和远端值存 conflicts，任务标 blocked，停止后续发送和普通拉取。不会因为用户少而跳过检测，也不自动覆盖。

本次固定采用“当前待处理批次一起终结，再恢复副本”，不做单行取消后仍保留其他本地覆盖的部分合并。处理范围是开始时冻结的全部活动任务，加本次用户选定的 rejected 任务；包含没有直接依赖关系的其他待上传记录。历史 acknowledged/cancelled 和其他普通失败历史不纳入取消范围。

界面保留四个入口：“查看差异”“重新检测”“编辑后重新提交”“放弃本地变更”。后两项必须先逐项展示整个批次、患者/业务类型/数量、已提交和结果未知的区别；明确说明独立待上传记录也会保留草稿并纳入处理。用户未确认整批范围时保持 blocked，不取消、不全量覆盖缓存。重新检测只读当前远端并更新差异，不偷偷替换基准或再次写入。

### 13.2 持久化的整批处理流程

固定流程如下，普通写入、计时器和其他 repair 不能插入：

1. 持有设备串行锁，禁止新提交，固定队列边界和操作列表；复制完整输入、上下文、依赖、原临时引用和 blob 引用到 app_local_repairs 的 drafts_json，action=discard 或 reedit，phase=fencing。确认记录、草稿及范围成功落盘后才开始远端动作。草稿不存在或保存失败时不得先取消远端任务。
2. 按冻结列表的 local_seq 调用第 8.3 节 fenceOperation。每笔终态单独本地事务保存：committed 则 acknowledged 并完成 ID 映射，cancelled 则 cancelled。不得撤销已经 committed 的业务。中断时 repair 和全部输入仍在，重启从未取得终态的操作继续；用户此时不能靠退出界面丢弃 repair。
3. 列表中每笔均有持久终态、且没有范围外活动任务后，phase=refreshing；若发现范围外活动任务说明屏障失效，停止报告，不覆盖它。所有 cancelled 本地覆盖暂时保留，仅允许查看，并明确还未完成副本恢复。
4. 从同一 MySQL 一致性快照读取完整 13 张业务表及 row_state，取得 H。这里是小数据量的专用全量恢复，必定包含版本 <= L 的未变化原行，不以普通增量代替。读取失败或预算超限保留 refreshing，不能发布半份结果。
5. 单个 SQLite 事务内按正式 ID 对比并恢复**新 MySQL 缓存**到该完整快照：删除缓存中快照没有的行（包括已取消的临时行）、父先子后写完整行和 row_state，延迟外键检查并写游标 H；协议表、outbox、映射、blob、contexts、repair 草稿全部保留。此步骤只修改新缓存，绝不据此删除 MySQL 或原独立 SQLite 记录。discard 时 phase=completed、冲突 resolution=discarded，结束；reedit 时 phase=rebuilding，等待第 6 步，禁止自动发送旧编号。
6. reedit 将每笔尚未提交的用户输入与 H 时刻服务器值并列显示，允许用户明确选择保留/修改/放弃；独立待上传输入默认保留为草稿，也必须在总确认范围中。已 committed 的操作不再创建新操作，其引用从旧回执映射为正式 ID。仅在用户确认新基准与完整待提交清单后，给剩余输入分配新 operation_id/新负数 ID，按原依赖顺序重建，并把旧本地引用和依赖改成新引用/新编号；只重用 blob 内容，不重用已取消的操作号。
7. 重建在一个 SQLite 事务中写新上下文、用户确认的本地覆盖、队列、依赖、replacement_map_json；旧 conflicts 标 superseded，repair 标 completed，再进入正常回传。任何输入不合法、缺 blob 或事务失败都停在 rebuilding，保留全部草稿；不得少重建一张图片或收费后宣称完成。

phase 由本地事实决定：fencing 可重复取得相同终态；refreshing 可重读完整快照；rebuilding 必须恢复草稿并等待用户确认；completed 不重复重建。全部恢复步骤均先检查 database_uuid 与当前会话权限。用户原本只想取消单笔时仍需确认上述整批范围；本次不另做复杂的局部恢复算法。

### 13.3 删除与输入保护

- 回传前校验将删除的整个聚合：主记录、所有受影响子记录的版本和成员 ID 集合必须与用户确认的基准相同。其他设备新增收费/图片也会冲突，不能仅查患者主表版本。
- 每条实际删除子行都登记墓碑，不能依赖未跟踪的 CASCADE；旧“本地不存在就删除远端”方法全部退出运行路径。
- 从未上传的负数记录后来被删除，普通回传仍按创建、修改、显式删除顺序执行；整批放弃时未提交部分统一终结为 cancelled。两者不能混用来省略幂等回执。
- 整批处理会暂时停止新录入，是为了小数据量下实现清晰可恢复；已成功提交记录保留，未提交输入和图片保留在草稿/队列中，不能当作自动撤销已上传业务的功能。

## 14．运行状态、设置与用户提示

### 14.1 唯一状态机

| 状态 | 实际业务读取 | 写入与界面 |
| --- | --- | --- |
| `needs_configuration` | 无 | 配置不全或协议未激活，仅允许配置/检查，不使用空库冒充缓存 |
| `initializing` | 尚未发布 | 登录及业务提交等待，保留应用首帧与初始化提示 |
| `mysql_online` | MySQL | 在线提交；最后同步时间可见 |
| `sqlite_fallback` | 该库完整 SQLite 缓存 | 持续离线提示，允许应急业务录入，显示待上传数及下次重连 |
| `reconnecting` | SQLite | 单次有界探测；不反复重绑 Provider |
| `syncing` | SQLite | 显示回传/下载阶段，暂停新的业务提交，保留表单 |
| `sync_blocked` | SQLite | 查看本地数据和处理冲突；暂停新的业务提交，显示 repair 阶段/冻结范围/保留草稿，按第 13 节恢复 |
| `sqlite_standalone` | 用户选择的 SQLite | 明确独立模式，绝不自动上传 |
| `replica_unavailable` | 在线时仍可读 MySQL；离线时无可用数据 | 本地损坏/磁盘满明确提示，禁止声称可安全离线保存；不覆盖或新建同名空库 |

MySQL 模式下真实业务源为 MySQL 或降级缓存，全体业务 Provider 必须同一 generation；不允许患者为 SQLite、收费为 MySQL。切换时先暂停提交、等待在途事务确认状态、准备目标连接和 Provider，再统一发布；任一 Provider 初始化失败不能发布半切换。旧异步响应丢弃，但用户表单内容不得清空。

### 14.2 数据源设置

- 删除 Windows 模块化选择界面及其业务决策；旧配置备份后只作升级信息，不删除原文件。已有纯 SQLite/模块化用户先显示迁移预检结果，不能启动时悄悄改变现有数据来源。
- MySQL 连接配置、独立 SQLite 路径、只读显示的 MySQL 缓存位置、重连间隔分开表达。缓存不是“备份数据源”；现有真正备份设置保留。
- 修改连接目标/凭据的配置提交固定流程：表单完整校验 → 临时独立连接测试 → 只读 schema/数据库身份检查 → 准备目标缓存/Provider → 整份配置原子持久化 → 一次发布运行时状态。失败关闭新资源并保持原已保存配置、旧运行时和未提交表单。仅修改重连间隔时不测试连接、不切数据源，离线也可原子保存并重建计时器。
- 整份配置至少包含 `profile_version=2`、`selected_source`、`mysql` 连接参数、`standalone_sqlite_path`、`mysql_database_uuid` 和 `mysql_reconnect_interval_seconds`。Windows 使用统一配置中单一 `data_source_profile_v2` 对象作为新唯一事实源，旧分字段键只读迁移；Android 将同结构纳入现有加密配置快照。文件先写临时文件并 flush，再原子发布；Windows hybrid/preferences 路径也以一个完整 JSON 值为单位写入，不允许一份新配置跨多键半提交。启动只认完整有效的新对象，崩溃不得回退读取一半旧参数混用。
- 不能再按 host/port/database/user/password 各自落盘。复用平台现有安全存储入口：Windows 在统一配置内保存完整快照，Android 保留现有加密配置；不得另外保存明文密码或在日志打印配置。
- “测试连接”只测试并显示结果，不保存、不切换、不初始化表、不修改材料 Provider。
- 取消恢复编辑前配置；端口必须是 1～65535 的整数，无效输入报错，不能默认为 3306 掩盖。
- 数据库身份以服务端 database_uuid 为准，不能仅根据 host/database 字符串复用缓存。
- 有活动任务或未完成 repair 时禁止切换数据源或更换目标库，先完成/处理；不能把任务跟随新配置发往另一库。原目标凭据失效时，允许测试更新凭据以恢复**同一个 database_uuid** 的原主库；不因此改变任务身份/编号或先发送。无网络时允许继续使用原降级缓存，不要求用户清空队列。
- 选择独立 SQLite 不导出/复制 MySQL 缓存，不触发旧同步；从独立 SQLite 切回 MySQL 不自动上传本地历史数据，按第 3 节差异导入。

### 14.3 重连配置与提示

存储单位固定秒，合法集合 `{300,600,1800,3600,21600}`，默认 300。字段命名两端统一 `mysql_reconnect_interval_seconds`，展示为 5 分钟、10 分钟、30 分钟、1 小时、6 小时。未知持久值先显示配置异常并使用安全默认 300，仅允许用户保存后修正，不能悄悄改原文件。

健康检查与重连分开：在线可沿用 30 秒轻量健康检查；一次连接探测超时 5 秒（读写业务事务不套 5 秒强制中断）。降级后下一次重连为上次尝试结束后加所选间隔；手动立即重连同样受串行锁保护，并从结束时间重新计时；更改间隔立即重建唯一计时器。

应用恢复前台时允许额外一次立即探测；网络接口变为可用只更新提示，不连续绕过间隔。所有触发在已有探测进行中时合并。健康定时器在离线/退出/切换/销毁时停止；后台暂停时记录下一次时刻，恢复后最多补一次。

默认提示固定包含：实际来源、最后同步时间、待上传操作数、阻塞数、立即重连。待上传数量按业务命令计数，不按 SQL 行数；图片阶段另显示张数。退出有任务时仅提示已保存在本机、下次打开续传，不强迫用户等待网络恢复。

## 15．Android 患者图片导入

复用已安装的 `file_picker`、`image`、现有主题和图片查看能力，不新增依赖，不申请相机或全盘存储权限。支持系统文件选择器多选，不做拍照功能。

固定行为：

1. 患者详情图片/材料区域增加“导入图片”，受患者模块写权限控制；先选择或新建患者材料说明组。
2. 支持 JPG/JPEG/PNG/GIF/BMP/WebP；必须解码校验，扩展名不可信。GIF 仅导入第一帧并告知静态导入；取消选择不产生材料组或任务。
3. 读取选择器提供的流/字节，不假定 Android 有可直接访问的文件路径；存储 original_name 仅用安全文件名，不保存手机绝对路径。
4. 与 Windows 现有材料图片规格一致：长边上限 1024、JPEG 质量 85；缩略图长边 200、质量 80；保留宽高比例、小图不放大、纠正 EXIF 方向，后台 isolate 编解码。
5. 新导入统一输出 JPEG，`image_type='jpg'`，长度字段取实际编码字节；Windows 当前从扩展名推断 PNG 但编码 JPEG 的路径同步修正，仅影响新图片，禁止重写历史 image_type 或 BLOB。
6. 单张输入上限 20 MiB、解码像素上限 2400 万，集中为图片常量；先检查大小和可读取的尺寸信息再分配大图。超过限制/损坏/格式不支持明确提示，继续其他图片，不截断假成功。
7. 一次只处理/上传一张；每张对应完整 image_data、thumbnail_data、has_thumbnail、名称及长度，作为一笔命令持久化。在线提交后镜像同一字节；离线保存后重启仍可查看与上传。
8. 服务端 max_allowed_packet 不满足某张实际命令大小时提示具体图片无法上传，保留本地任务；禁止自动改服务器设置、删除图片或悄悄再次有损压缩。该环境前提在 P0 检查。
9. 显示“n/总数、文件名、压缩中/生成缩略图/本地保存/上传中”；处理期间防止重复点击，已保存部分不能因后续单张失败回滚成“全部失败”。最终分别显示成功、待上传、失败张数。
10. 素材为临时负数患者/材料组时，用依赖引用；父创建失败则子任务阻塞，不能改关联到其他患者。单张删除也走显式命令和墓碑。

## 16．治疗方案、医嘱模板无损入库

`medical_record_templates` 现有模型是 category/name/parent_name/description 的病历分类模板，与 title/content/type 的 JSON 文本模板结构不同。本次固定使用新表 `clinical_text_templates`，不混塞已有表，不重复创建患者病历表。

迁移顺序：

1. Windows 只读解析两个原始 JSON，先检查原 ID/type/title/content/sortOrder/createdAt/updatedAt；缺字段、重复 ID、超长标题或无效时间都报告，禁止调用旧 fromMap 默认 now() 补齐后导入。
2. 固定来源键：`SHA256(UTF8('legacy_json_v1|' + template_type + '|' + original_string_id))`，文件重命名/重试不改变来源键。文本模板按原创建/更新时间映射，原文不 trim。
3. 生成 dry-run 导入清单。来源键不存在时新增；来源键已存在且全部迁移字段相同则跳过；同来源不同内容停止并提示，不执行 UPDATE 覆盖。不同来源同名允许保留，不按标题去重。
4. 真实导入经确认后，在协议 baseline 激活完成、用户业务写入尚未开放期间，通过 `initial_data.import` 的专用文本模板分支执行；每个确定的导入批次有固定 operation_id/哈希，重试不会重复插入。模板获取正常的后续 revision 和回执，不在 meta 尚不存在时伪造正常命令收据。
5. 完成内容/数量/哈希核对后，Windows 模板管理、表单选择及初始化入口全部切到表；Android 病历表单接入相同文本模板选择能力，沿用现有编辑权限。不在 Android 增加单独的旧 JSON 导入器或完整模板管理页面。
6. 旧 JSON 和备份永久保留至主人另行决定，应用不再写它们。空模板库不自动塞默认数据；初始化默认模板保留显式入口并走幂等命令，不能覆盖用户模板。
7. SQLite 独立模式若需要使用原模板，使用同一导入逻辑导入该独立库的 clinical_text_templates，但真实改原库仍须先备份、预览、确认，不与 MySQL 导入自动绑定。

## 17．只读结构检查、迁移与恢复约束

### 17.1 结构检测

两端均提供相同语义的只读检查结果；Windows 重用现有页面壳，Android 在数据源设置中提供检查入口。检查目标固定为所选 MySQL、该库缓存或所选独立 SQLite，显示目标类型和脱敏身份，不能默认为另一个库。

- 只查询元数据、版本、索引、约束和关联异常；不建表、不补列、不 UPDATE 数据、不创建默认用户、不重绑任何业务 Provider。
- MySQL/缓存/独立库各有“必需表”清单；设备专属表不要求在 MySQL 存在，日志表不算业务镜像表。
- 结果区分：完全匹配、需版本迁移、缺少必需结构、不兼容/失败；success 必须结合错误列表，不能捕获内部错误后仍显示成功。
- 两端索引可以名字不同但语义相同；按列、顺序、唯一性比较，避免因名字不同重复创建。校验外键、默认值、NULL、类型精度和字符集，未知额外字段只报告不删。
- 检测日志可写设备日志；日志失败单独提示，不能因此触发业务库修复。

### 17.2 迁移包

实施阶段新增 `docs/migrations/mysql_primary_sync_v1/`，至少包含 `preflight.sql`、`migration.sql`、`verify.sql`、`README.md` 和脚本校验和。SQL 不含实际地址、账户、密码和个人路径；迁移执行必须显式指定目标与 dry-run/execute，不提供默认生产目标。

在隔离库验证 MySQL/mysql1/sqflite 的事务、快照、Blob 和 DDL 语义前，先核对项目锁定依赖源码或对应官方文档，记录实际版本与关键依据；运行结果为最终证据。不能仅凭通用 MySQL 经验跳过目标环境验证，也不因未知版本自动升级 SDK/数据库。

首次协议迁移固定步骤：停止旧客户端写入 → 一致性备份并验证可恢复 → 差异调和获确认且执行完毕 → 新增表结构逐项核对 → 对既有业务行 baseline row_state 登记 → 最后写 meta 的激活信息/迁移收据 → 在用户写入尚未开放时通过协议导入已确认文本模板 → 执行 verify 并确认原业务快照未改变 → 初始化新缓存 → 小范围人工验收 → 开放新版用户业务写入。任一步失败不开放日常写入。

本版协议和 schema 的目标版本均为 1，迁移编号固定 `mysql_primary_sync_v1`；文档 1.0 从未实施，本次不是对真实旧协议表执行字段升级。baseline 登记、meta 与 app_schema_migrations 收据在一个 DML 事务中完成；之前 DDL 逐表核对不作可回滚承诺。verify 必须核对所有实际业务行恰好有一个非删除状态、墓碑与实际行不矛盾、row_state.revision <= current_revision、回执 outcome 合法且 decision_revision <= current_revision、取消回执无业务变更项、业务外键合法及原有 12 表哈希未被结构初始化改变。导入模板的正常变化与原库变化分开报告。

独立 SQLite 缺少新模板表时不在启动中自动 ALTER 原库。新 MySQL 缓存可在新文件中直接创建目标结构；未来缓存 schema 升级必须保留 outbox/blob/映射，不允许靠“删缓存重建”解决有待上传任务的问题。

### 17.3 备份恢复与失败回退

- 本次修改现有备份/恢复入口的目标提示和保护检查：MySQL 模式备份主库应包括协议表及 BLOB；缓存备份必须是包含本地队列/blob/映射/编辑上下文/repair 草稿的一致性 SQLite 副本；独立库按原语义备份。
- 恢复、切库或重建前如有任务，阻止直接执行，先导出/处理；不能让原有恢复入口覆盖缓存并丢失离线记录。
- 未正式业务写入前若切换失败，可停止新版，保留新缓存和新增空/已登记协议表，使用备份的旧配置和未修改旧库恢复旧使用方式；不自动执行反向迁移或删表。
- 已有新版写入后，不允许直接回滚旧应用继续写。先停写、导出新版全部变更和未回传任务、核对恢复点，再提交主人确认的前向修复或恢复方案；不得覆盖主库回到旧备份而丢新记录。
- 每次从备份恢复 MySQL、替换为另一份数据库副本或从分叉副本建立主库，都必须在维护停写期间、开放客户端连接前，经确认生成全新的 database_uuid 并记入本次恢复报告；即使仍是同一台 NAS、同一库名，或恢复后版本已经增长到 H >= L，也不能沿用旧身份。本次不新增恢复代次字段，用身份轮换解决历史分叉。
- 恢复工具固定顺序：停写/停止应用连接 → 备份当前状态及各设备任务 → 在隔离目标恢复并验证 → 经确认切换恢复库 → 轮换 meta.database_uuid（其余业务 ID 和值不改）→ 记录旧/新身份、恢复点及哈希报告 → 新缓存初始化及旧队列差异核对 → 明确开放。新增恢复步骤与写真实库一样须先确认，不可自动执行。
- 新身份下旧缓存和旧任务只读保留，不修改旧任务的 database_uuid 或 payload_hash，也不自动迁移发送。确需保留的离线输入按批准的差异清单生成新库的新操作，使用新编号/新基准并完整核对 ID 关联；已被恢复历史丢失的旧回执不得当作“从未写入”直接重放。
- H < L 仍作为额外异常检查，但不是恢复身份校验的替代。主机/端口/凭据改变且确为同一连续运行主库时可保留原 UUID；相同 UUID 分叉、协议表丢失或身份不明则阻断。绕过维护流程的外部裸恢复无法仅靠版本号可靠检测，明确不在自动保证范围，不得声称协议可以自动识别。

### 17.4 新缓存专用打开与隐式 DDL 退出清单

新缓存必须由 replica_database_factory 显式接收 coordinator 生成的缓存路径、manifest 和缓存 schema 版本。首次 onCreate 只建已声明的业务/本地协议表及索引，设置外键；不创建用户/默认材料/模板，不读独立库路径，不写任何业务种子。onOpen 只读校验，未来 onUpgrade 只能运行已定义、可恢复且保留本地任务的缓存迁移；不触碰原库。预检打开旧 SQLite 必须使用只读、无建表/升级回调的独立连接。

以下调用在 MySQL 模式下逐项退出隐式建表/修复路径，不能仅修改设置检测按钮：

| 位置 | 必须处理的入口 |
| --- | --- |
| Android `models/database_models.dart::DatabaseHelper` | `_initDatabase` 的 onCreate/onOpen/onUpgrade、`_createDb`、`_createDefaultUser`；新缓存不经过这些回调 |
| Windows `services/sqlite_database_service.dart` | `initSQLiteDatabase`、`_ensureBasicTables` 等原库初始化；不得拿来隐式打开/修补 MySQL 新缓存 |
| Windows `providers/purchase_provider.dart`、`utils/purchase_migration.dart` | `initializeFromDatabase` 中的 `_migratePurchaseRecordsTable`、addDoctorFieldToSQLite/MySQL；目标不足时只读报告，不在初始化自动 ALTER |
| 两端 `data_sources/*_data_source.dart` | ensureTablesExist、ensureTablesCreated、病历 ensureTables/建表等实际方法；新 MySQL 读写命令不能触发其 DDL，实现阶段按 P0 清单逐一核销 |
| Android `features/financial/services/financial_data_source_service.dart` 和 record/item 服务 | ensureFinancialRecordsTableExists 等在正常读写前调用的 CREATE TABLE；替换为只读就绪校验 |
| Android schema_validator、用户角色修复，Windows database_schema_service、结构检测服务 | 常规启动、登录、读取和重连不自动修业务值/结构；合法迁移只从显式迁移入口执行 |
| 两端 schema factory、Windows TableDefinitionsAdapter、Android SyncTableConfig | 明确业务表/协议表/独立库表清单；缺少 schema 定义必须失败，禁止“跳过未定义表”后判定结构完全匹配 |

原独立 SQLite 使用方式保留；本次不借关闭 MySQL 旁路顺便重构全部独立库初始化。涉及在原独立库新增文本模板表的操作仍须单独备份/预览/确认。新缓存应能从空文件创建出 **0 个业务记录、0 个用户** 的结构，再由已验证主库快照填入，避免本地种子与正式 ID 冲突。

### 17.5 备份格式识别与所有恢复入口统一检查

恢复不能仅由扩展名或当前数据源字符串决定。先只读识别内容、manifest、文件哈希、结构、数据库/设备身份和任务状态；扩展名不符或元数据不全即报告，不尝试降级成另一格式导入。

| 备份内容 | 允许路径 | 禁止路径 |
| --- | --- | --- |
| 完整新版 MySQL SQL 备份 | 校验完整业务/协议表、schema、哈希后，走第 17.3 节维护停写、隔离验证、确认切换和身份轮换 | 不向运行主库逐条覆盖，不用“当前队列为空”作为放行条件 |
| 完整新版 MySQL 缓存 SQLite 快照 | 仅在同数据库/同设备、当前缓存所有任务与 repair 均已处理、并核对备份内队列后，走关闭连接及一致性替换的已确认恢复计划；恢复后先查终态、恢复任务和对账，再开放录入 | 不作为独立库/主库直接导入，不向另一设备复制身份，不丢弃备份中仍需处理的任务 |
| 旧业务 JSON、缺协议表的 SQL、旧 SQLite 业务文件 | 只在隔离目标恢复/读取，通过第 3.3 节逐行差异、ID/关联映射及确认后按正常协议导入 | 不调用旧遍历清表/TRUNCATE 方法直写新主库或缓存；不能给旧数据伪造回执或游标 |
| 原独立 SQLite 的完整快照 | 在选定独立模式下、明确目标路径、先备份并关闭全部旧连接后执行现有受控恢复，必要 schema 变化另行确认 | 不自动覆盖 mysql_cache 路径，不因文件后缀相同改写离线副本 |
| 格式未知、manifest/哈希不符、同名异构或疑似损坏 | 只读报告并保留原文件 | 不清空目标、不尝试“能插多少算多少” |

服务边界统一使用 coordinator 的 restore guard：检查实际目标类型/路径/UUID、当前会话权限、全部活动任务和 repair、备份类型/身份、明确确认的恢复计划。没有完整合法的恢复计划，所有真实写恢复入口拒绝执行；不能只在 UI 拦截，不能由调用方传一个裸布尔值绕过。

必须覆盖 Windows DatabaseProvider 的 restoreFromBackup/restoreDatabase/restoreFromMySQLDump，DatabaseBackupService 的 restoreFromBackup/restoreDatabase/restoreFromMySQLDump/restoreSQLiteDatabase，以及 BackupRestoreService 调用链。DatabaseProvider.restoreDatabase 对 SQLite 的分支会直接委托服务层文件恢复，必须同样检查；不为补清单新增原本不存在的 Provider 恢复包装方法。旧 JSON 恢复中的遍历清表分支不得面向新主库/缓存开放；旧 SQL 执行器不得绕过维护流程。隔离测试注入 spy，直接调用每个底层入口验证 guard，不以页面按钮测过替代。

MySQL 新备份 manifest 至少记录格式标识 `mysql_primary_sync_v1`、schema/protocol、源 database_uuid、业务/协议表清单与备份哈希；缓存 manifest 记录 `mysql_replica_v1`、上述身份和 device_id、游标、snapshot_complete、本地任务/repair 摘要与文件哈希，SQLite 内部元数据必须与其相符。没有这些元数据的旧备份不自动认定为新版完整备份。

缓存恢复后的 sending/pending 可能已经在服务器提交，必须仍按原 operation_id 查终态，不能重编号重放；已 cancelled 的回执同样有效。任何恢复失败都保留恢复前副本和队列，不显示成功、不开放录入。无需新增 Android 备份/恢复界面，本项目 Android 已移除这些功能；本节 Android 只涉及私有备份/隔离验证和不得误用文件路径。

## 18．分阶段实施任务与文件范围

各阶段先写能失败的测试/故障注入，再改实现。除本文列出的业务链路、测试、必要 schema 和文档外不重构；不加依赖、不改 Android 原生、Windows 安装/打包或 CI。删除旧文件仍须单独确认，可以先保留但让旧危险方法退出全部运行路径。

| 阶段 | 必做产物与改动 | 阶段通过条件 |
| --- | --- | --- |
| P0 盘点与保护 | 第 3 节报告、写入口/聚合清单、字段/关联清单、备份演练计划 | 未知项明确阻塞；不动业务数据 |
| P1 协议与测试底座 | 两端协议、registry/schema manifest、原始行编码器、哈希向量、状态；committed/cancelled、编辑基准、repair 契约；测试库/缓存 fixture、故障注入和迁移 dry-run/verify 脚本 | NULL/文本/BLOB/金额原值保真，同向量同结果；临时 ID 延迟外键映射在实际 SQLite 通过；MySQL 事务能力确认 |
| P2 存储与事务核心 | 新缓存专用工厂、可空 schema、outbox/blob/contexts/repairs/依赖/映射；MySQL 元数据锁/版本/终态回执与 fenceOperation；各快照路径；第 5.5/5.6 节具体聚合事务 | 无默认业务种子；幂等、取消竞态、断电、未知提交、部分成功后冲突、收费和分类父子事务通过；不接真实旧库 |
| P3 Windows 全局接入 | main、database/settings Provider、认证入口及所有业务 Provider、初始化器与写服务、编辑上下文、设置页、旧 sync 服务旁路关闭 | 所有业务源同 generation；离线登录不升级密码；无旧补写/按本地缺失删除；各模块在线/离线增改删通过 |
| P4 Android 全局接入 | bootstrap、database/settings Provider、认证入口及所有业务 Provider/数据源、编辑上下文、OperationWrapper、旧 SyncManager/健康重连替换 | 与 Windows 同协议互通；离线登录、重启/前后台/断网回传通过；旧整表覆盖不可达 |
| P5 图片与模板 | Android 图片导入与权限/进度；Windows 新图编码类型修正；两端文本模板表/选择；JSON 迁移工具 | 多图部分失败、离线父子关联、旧 JSON 幂等无损迁移通过 |
| P6 设置/检查/保护收尾 | 原子配置、离线重连间隔、只读检测、隐式 DDL 清单核销、备份格式识别及服务层 restore guard、身份轮换、整批冲突处理界面 | 检测零业务写；全部底层恢复入口检查通过，旧业务备份只走隔离差异导入；repair 草稿恢复及身份检查通过 |
| P7 隔离集成与交付 | 全量分析/测试、Windows+Android 真实 MySQL fixture 集成、差异与故障矩阵；更新文档 | 第 19 节全部有证据，未执行项目清楚列出 |
| P8 确认后的实际切换 | 私有备份、实际差异调和、正式迁移、缓存初始化、小范围验收 | 每个真实改库步骤获确认；原数据核对、两端收敛对账为零差异 |

P3/P4 改动清单必须覆盖 patients、appointments、financial、purchases、materials、patient_materials/images、medical_records、templates、users 和全部初始化/修复入口。Windows 各模块旧 sync_service 可以作为适配器委托新入口，但不得保留双重写入；Android 内联 MySQL/SQLite 实现不得绕开协议。

每阶段结束更新根 ROADMAP，记录自动验证和待人工项目，不把 P8 未执行状态写为完成。不要在核心尚未验证时先发布“已取消模块化”的半成品给用户日常录入。

## 19．强制验收矩阵

### 19.1 数据保护与基础协议

| 编号 | 场景/操作 | 必须观察的结果 |
| --- | --- | --- |
| A01 | 新迁移在真实旧数据的隔离副本执行 | 旧业务行逐列/ID/时间/BLOB 哈希不变；仅批准的新表/模板导入变化 |
| A02 | 重跑迁移；DDL 任意一步中断后再跑 | 不重复导入、不覆盖旧业务、能识别半迁移和校验和变化 |
| A03 | 同 ID 异内容、仅旧 SQLite 有记录 | 预检列出并阻止正式切换；不自动覆盖或删记录 |
| A04 | 旧 SQLite WAL 未 checkpoint | 一致性备份包含 WAL 数据；不只复制主文件、不丢最后提交 |
| A05 | 首次快照下载图片中断/磁盘满 | snapshot_complete=0；无空库登录/录入；旧库未改变 |
| A06 | 同命令提交 3 次 | 业务只变一次、回执同一个，金额/数量不重复累加；采购不改库存 |
| A07 | 同 operation_id 不同内容/设备/用户 | 协议拒绝，无第二次业务写 |
| A08 | MySQL 在提交后、响应前断开 | 原任务查回执恢复；无重复患者/收费；SQLite 最终同 ID |
| A09 | MySQL 在提交前断开 | 无半事务，重试原编号完整写一次 |
| A10 | MySQL 事务第 n 条 SQL 注入失败 | 主/子/汇总/版本/回执一起回滚 |
| A11 | 两端交替提交、一个事务延迟提交 | 版本按全局锁提交顺序可见；游标不跳过事务 |
| A12 | 哈希输入含 NULL、中文、金额、日期、blob | 两端固定向量完全一致；不泄露敏感 payload |
| A13 | 相同操作重复取消、取消回执落地后迟到原请求 | 只有一个 cancelled 终态；无业务写、不推进 current_revision；原请求不能再执行 |
| A14 | 合成主库包含第 5.4 节 6 列合法 NULL 及未关联图片/采购明细 | 两端新缓存逐值保留，与空串/0/1 区别明确；查询按行标明未填写，不吞整页或伪造金额/数量；不删记录、不猜父实体，原库 schema/数据不改 |
| A15 | 原始行含中文、字面 A%20B/%25、空格、NULL/空/任意字节 BLOB、无效日期/编码 | 合法值双端往返相同；不 URI/乱码修复、不补 now；非法类型停止且不前移游标，不记录敏感内容 |
| A16 | DECIMAL(10,2) 零、正负、最大范围、两位小数及模拟更高不可逆精度 | 协议十进制/SQLite 回转/哈希一致；高精度不可逆明确阻断，不静默改类型或舍入成功 |

### 19.2 业务、ID 与冲突

| 编号 | 场景/操作 | 必须观察的结果 |
| --- | --- | --- |
| B01 | Windows/Android 各模块在线新增、编辑、删除 | MySQL 为写入主库，正式 ID/字段/关联与本地副本一致 |
| B02 | 电脑离线新增患者、病历、预约、收费、材料组、两张图后重启 | 本地均可查看，任务与字节不丢；恢复后父先子后，全部正式 ID 一致 |
| B03 | 手机先在 MySQL 占用电脑离线可能猜出的下一正数 ID | 负数映射正常，不覆盖手机记录，所有关联正确 |
| B04 | 临时 ID 映射写到一半杀进程 | SQLite 事务回滚或完整提交；重启同回执恢复，不出现孤儿或双记录 |
| B05 | 离线同一记录连续修改 3 次 | 依赖版本解析正确，按序上传，最终等于最后一次明确修改 |
| B06 | 离线新增后编辑、再删除 | 不残留远端业务行；任务可幂等恢复，墓碑正确 |
| B07 | 电脑离线编辑，手机修改同一行 | 阻塞保留双方，不覆盖；无忙循环；人工确认后新编号重提 |
| B08 | 离线患者删除，手机新增该患者一笔收费/图片 | 聚合版本/成员检查阻塞，不误删新收费/图片 |
| B09 | 离线病历号与手机在线录入重复 | 阻塞提示业务编号冲突，不擅改编号、不覆盖患者 |
| B10 | 患者、材料组、收费、采购主记录删除 | 只删除明确关联行，全部墓碑传播；材料字典/采购历史保留 |
| B11 | 主记录及其明细第 n 步失败 | 主子及汇总原子一致，无半张收费/采购单 |
| B12 | 回传前用户已删除、角色降权或模块权限被收回 | 服务器拒绝，任务保留，无越权写；不会新建默认管理员，也不为测试新增禁用账户功能 |
| B13 | 仍打开含负数 ID 的详情/表单，后台映射完成 | 查询/提交解析正式 ID，表单不丢、不误绑定、不因 >0 校验失败 |
| B14 | 未上传任务尚在，用户要求放弃/切库/恢复 | 逐项确认整批范围，原锁下终态确认；禁止丢任务或发错库 |
| B15 | 放弃离线修改，但服务器原行在离线期间从未变化 | repair 全量快照仍恢复原行，即使远端版本 <= 本地游标；草稿与取消审计保留 |
| B16 | MySQL 已确认、本地回执已落地，但镜像前杀进程 | 不重复 DML；重启完成镜像和游标，不能因队列为空误报副本最新 |
| B17 | 手机新增患者，电脑在线打开编辑，本地尚无该行时断网保存 | 持久上下文补齐完整患者及依赖，修改与队列原子保存；回传仍对应手机原 ID |
| B18 | 两个表单基准相同，其中一个先在本机离线保存 | 旧表单不能覆盖前笔本地变更；保留输入，用户在本地新值上确认后生成新上下文 |
| B19 | A 已提交、B 冲突、C 为无直接依赖的待上传修改 | repair 冻结完整范围；未确认时无拉取覆盖；提交过的 A 保留，B/C 的全部输入与图片保留可重建 |
| B20 | repair 在草稿落盘、每笔 fence、完整快照及重建提交前后杀进程 | 每个阶段可恢复；终态不会反转、草稿不丢、新队列不重复生成，游标与镜像一致 |
| B21 | 原事务先持全局锁，取消同时到达，原事务成功提交 | fence 返回 committed；不假装取消，不删除远端；映射和完整镜像恢复 |
| B22 | 取消先持锁提交，原写请求随后到达 | 原写读到 cancelled，只返回终态；无患者/收费新增，无业务版本增长 |
| B23 | 普通查询未查到回执时，原事务仍在锁内执行 | 客户端不自行取消或丢任务；fence 等锁后取得真实终态，超时仍保留待处理 |
| B24 | reedit 批次含已提交父创建、未提交子任务和损坏 blob | 不重复创建父；子引用正确重建；损坏部分阻止完成并保留全部输入，修复后只生成一次新队列 |
| B25 | 账号/密码/批量维护在线操作在提交响应前失联 | 本地 users/业务表不先变；恢复后终结原意图，未提交则 cancelled，不自动补执行 online_only |
| B26 | 新收费单价 100、数量 2、实收 80、加工费 15，患者总费用原为 777 | 应收 200、实收 80、欠费 120、加工费 15、主数量 2；总费用 777 不变，重试不重复；离线回传与在线相同 |
| B27 | 无收费主记录时打开添加、取消或表单校验失败 | 业务表/队列无新记录，不提前 getOrCreate；允许留编辑上下文，不遗留空收费单 |
| B28 | 新建收费主记录后、明细写入或数量更新前注入失败 | 整个聚合回滚，不留半张单或成功提示；在线未知结果仍保留原意图，离线本地失败不留半条队列 |
| B29 | 普通删除与 cleanup 入口分别删除最后明细 | 普通入口保留零数量主记录；cleanup 同事务删除主子并传播墓碑；并发新增明细触发版本/成员冲突 |
| B30 | 不同类别父模板同名，执行一类的父删除/更名及普通子删除 | 仅已确认同类 ID 受影响；更名保持父子 ID 与关联，其他类别/历史病历不变，全部版本/墓碑可镜像 |
| B31 | 分类父项歧义、更名撞名、确认后新增子项、离线修改分类配置 | 明确阻断，不猜父项/跨类删除/隐式转移类别，不自动整理旧值；普通离线病历与文本模板能力不受影响 |

### 19.3 增量、状态与设置

| 编号 | 场景/操作 | 必须观察的结果 |
| --- | --- | --- |
| C01 | 手机新增，电脑完成拉取再断网 | 电脑 SQLite 可见手机新数据，包含图片；最后同步时间准确 |
| C02 | 一页以上父子变化、更新后删除、删除后同表新记录 | 同一 H 快照整批应用，主外键一致，墓碑正确 |
| C03 | 下载成功但本地提交失败/提交前杀进程 | 游标不前移，重试不会漏数据 |
| C04 | 本机提交版本 R，别的设备较早版本尚未拉取 | 不直接把游标设 R；较早变化仍被拉取 |
| C05 | 有离线任务时旧立即同步/定时同步被触发 | 不清表、不覆盖待上传内容，只进入新同步协调器 |
| C06 | 5 个重连间隔使用 fake clock 分别推进 | 首次默认 300 秒；各选项准确，只有一个定时器，无 30 秒离线重试 |
| C07 | 手动重连、恢复前台、定时器同时触发 | 合并一次探测/同步，无连接互相关闭、无并发上传 |
| C08 | MySQL 断网与字段/权限/SQL 错误分别注入 | 仅连接类故障降级；其他错误明确阻断，不伪装离线成功 |
| C09 | 某 Provider 绑定目标连接失败，旧异步查询稍后返回 | 不发布半切换，旧响应不覆盖新状态，输入表单保留 |
| C10 | 配置端口错误、连接失败、保存失败、取消编辑 | 原持久配置/连接不变，整份原子保存；无一半新参数 |
| C11 | 主动选独立 SQLite 并增改删 | MySQL 端零业务写、零后台补传，不使用 MySQL 缓存路径 |
| C12 | 只读结构检测与测试连接运行前后对比 | 业务数据/结构/当前 Provider 绑定不变，不创建表或用户 |
| C13 | MySQL 切到不同 UUID、恢复后 H<L、协议缺失 | 阻止自动复用/重置游标/上传旧队列 |
| C14 | 两端所有模块跨源缓存与统计刷新 | 无旧 MySQL/旧 SQLite 缓存串用，正式映射后无旧详情引用 |
| C15 | Android 被挂起/进程结束，再恢复 | 不承诺后台定时；前台补检，已保存任务继续 |
| C16 | 登录/读取触发旧角色修复、schema 自动修复或无效记录清理入口 | MySQL 模式中不直接改业务/结构；检查只报告，已批准修复走明确命令 |
| C17 | 完整缓存中的旧格式密码，在断网下登录 | 验证成功可登录；users 零写、无密码升级任务、无明文持久化 |
| C18 | 在线登录成功，哈希升级冲突/断网/未就绪 | 登录仍成功；升级只在在线就绪后走命令，未知结果终结，缓存不先改哈希 |
| C19 | 重启时已有待上传任务或未完成 repair，尚未登录 | 先完成数据源/认证绑定允许登录，登录后恢复；不同用户不自动代传，无启动循环等待 |
| C20 | MySQL 恢复旧备份后版本已增长到 H >= L | 恢复流程已轮换 UUID，旧缓存/任务被阻断；不能仅因版本未倒退继续上传 |
| C21 | MySQL 离线时修改重连间隔；原库凭据失效且有队列 | 间隔可离线保存且仅一个计时器；同 UUID 凭据可修复，换库被阻止，任务身份不改 |
| C22 | 仅落 committed 回执，随后局部基准与完整增量依次应用 | 回执不更新行版本/游标；完整行与其版本同事务，局部基准不推进全局游标，不低版本覆盖 |
| C23 | 两端新缓存从空文件创建，再打开及执行只读预检 | 创建后业务行/用户均为 0；不调用旧默认用户和修复回调；旧文件只读且不 ALTER，不因缺患者表创建空原库 |
| C24 | 初始化采购/财务、重连、读写前就绪检查、结构表注册缺失 | 清单所有旧自动补表/补列路径不执行 DDL；缺失只报告迁移需求，不能跳过表后称检查成功 |

### 19.4 图片、模板与最终对账

| 编号 | 场景/操作 | 必须观察的结果 |
| --- | --- | --- |
| D01 | Android 多选 JPEG/PNG/透明图/旋转照片/GIF | 正确预览方向、比例、输出 JPEG 类型与长度；GIF 明示首帧 |
| D02 | 选择取消、空文件、伪扩展名、损坏/超限/无权限图片 | 无空材料组；逐张错误清楚，其他图继续，无 UI 崩溃 |
| D03 | 原图压缩/缩略图/本地保存/上传各阶段注入失败 | 明确部分结果；离线 blob 可恢复，无错误的全部成功 |
| D04 | MySQL 包大小不足、图片上传成功后响应丢失 | 保留任务并提示；重复发送同编号不重复插入 |
| D05 | JSON 模板首次导入、重复导入、同来源不同内容 | 无损一次导入；重复跳过；冲突停止；源文件哈希不变 |
| D06 | 模板读写/选择/离线新建及回传 | 两端访问同一表，正式 ID 一致，不再写 JSON |
| D07 | 备份/恢复入口遇到待上传任务和含 BLOB 新库 | 不覆盖丢任务；备份可恢复协议表/队列/blob/映射 |
| D08 | 所有任务完成后对两端副本与固定 MySQL 快照对账 | 13 张业务表 ID 集合、字段、NULL、金额、时间、BLOB 零差异；无负数主外键、无孤儿 |
| D09 | 旧库和 JSON 最终复核 | 除单独批准的真实业务/历史导入外，原始副本与备份证据完整，无删除/清空 |
| D10 | 自用代表性小数据集及意外超过收集预算两种输入 | 常规数据串行正常完成；超限在读下一 BLOB 前停止，旧副本/游标/队列/草稿完整，无分片框架或部分成功发布 |
| D11 | 新完整备份、旧 JSON/SQL/SQLite、伪后缀、错误 manifest/哈希分别直调所有恢复入口 | 按第 17.5 节识别路由；无合法恢复计划零目标写；旧业务备份仅隔离导入，不清新库/协议表，底层也不能绕过 |
| D12 | 恢复同设备缓存快照，内有服务器已 committed/cancelled 的旧 sending；另测跨设备快照 | 同身份先恢复终态，无重编号/重复收费，完整保留 contexts/repair/blob；跨设备身份或元数据不符则阻断且原缓存不变 |

### 19.5 验证环境与命令

单元测试覆盖哈希/解析、依赖、状态机、fake clock、权限、ID 解析和错误分类；SQLite 用真实临时数据库测试事务/外键/断电接续；MySQL 必须另用隔离测试库验证行锁、回执原子性、快照和 BLOB，不能仅用 mock 宣称同步正确。

Windows 与 Android 各补充 `test/services/data_sync/`，测试夹具不得含真实患者、账号或密码。MySQL 集成测试显式指定隔离库身份并验证 `database_uuid` 和测试标记；未显式指定目标时跳过且报告未验证，不默认连 NAS。

在对应子项目执行，遵守 AGENTS 中 Windows/WSL 与工具审批约束：

```text
cmd.exe /c dart format <本次修改的 Dart 文件列表>
cmd.exe /c flutter analyze --no-pub
cmd.exe /c flutter test --no-pub test/services/data_sync
cmd.exe /c flutter test --no-pub
```

如实际 Flutter 依赖尚未解析，先按项目规则执行项目局部依赖解析，说明原因；不得升级全局工具链。MySQL 集成脚本、双设备人工验收另列真实命令、目标脱敏身份、结果和证据位置，不能虚构固定不存在的测试命令。

只在主人明确要求时运行应用或构建 APK/Windows；仅收到实施指令不自动发布。需真实双设备验证而尚未授权运行时，完成其余工作并将对应人工项目标为待执行。

## 20．最终交付与禁止自由发挥清单

交付必须包含：

1. 改动摘要与完整文件清单，每项对应本方案阶段；无关已有工作区改动不得混入。
2. 迁移包、dry-run 差异报告格式、备份恢复说明、旧客户端停写要求和真实切换执行单。
3. 第 19 节全部 83 项验收逐项结果（A01～A16、B01～B31、C01～C24、D01～D12），标清自动/集成/人工、实际证据、失败或未执行原因。
4. 两端 analyze/全量测试结果；执行过的 MySQL/SQLite 故障注入记录；最终收敛对账报告。
5. 数据源、离线提示、队列/冲突处理、图片导入和模板迁移使用说明；明确 Android 后台能力边界。
6. 根 ROADMAP 更新，实际已完成和待执行分开；本次改动文本 LF 检查。不得把“代码已写完”当作“实际数据已迁移成功”。

未经主人另行确认，禁止：

- 引入 API 服务、共享大包、自动字段合并、全业务 UUID 主键、MySQL 触发器或额外云存储。
- 把所有数据库异常都当作连接故障，或通过默认值、`ignore`、空列表掩盖问题。
- 把历史 SQLite 自增正数 ID 直接 upsert 到 MySQL，或根据本地缺失清理远端。
- 清空/删除旧 SQLite、模板 JSON、缓存中的待上传任务、服务器回执或删除墓碑。
- 修改原业务时间、金额、密码哈希、默认医生、权限规则或旧图片编码，借迁移顺手修旧数据。
- 自动执行真实 schema 变更、数据调和、恢复覆盖、公开发布、部署、高风险 Git 或删除旧文件。
- 只用 mock 或行数相同宣称数据一致；只验证正常联网而跳过提交未知、断电、ID 和删除传播。

全部约束存在的目的：在保留现有数据的前提下，把两端收敛到统一 MySQL 主库与可恢复离线副本；遇到真实环境差异，用阻塞报告和具体确认解决，不能用实施者的猜测解决。

## 21．给 Grok 4.7 的执行指令

接到主人明确实施指令后，先完整阅读本方案与根/两端 AGENTS、ROADMAP，再从 P0 开始。先提交代码盘点和真实环境缺口，不跳过数据保护去改设置 UI。已明确的架构和参数不重新自由选型；出现缺口按第 0 节报告，不自行推断。

按 P1～P7 顺序完成可在隔离环境实施的代码、迁移工具和测试，每阶段保留具体证据。真实数据无法访问时，完整实现预检工具和合成夹具验证，标出 P0 的真实数据部分、P8 和相应验收项尚未完成；不能因拿不到真库而擅自拿现有本地数据库做测试。

P8 前提供一份可审阅的真实执行单：目标脱敏身份、备份及恢复演练证据、旧数据差异与逐项处理、具体迁移语句/批次、预计新增/修改记录、验证方法、关键风险。主人确认前不执行真实变更。未经确认不得删旧文件、覆盖恢复或发布。最终报告按第 20 节交付，不用“功能已基本完成”替代未通过的验收项。
