# MySQL、SQLite 结构与数据源旧代码核对总结

日期：2026-10-22。范围：当前工作区的 Windows、Android 源码、正式 MySQL 和可访问的 SQLite 文件。本轮仅审核和编写文档，没有修改业务代码、数据库结构、业务数据或同步版本。

2026-10-23 已只读复核并修正权限空白值和 Windows 检测入口的说明。本文记录治理前（恢复点 `05bfe0e`）的审核事实；随后第一阶段代码已实施，当前进度和验证以 [治理实施方案](data_source_schema_governance_plan_2026_10_23.md) 第 8 节为准，正式库结构未修改。

## 结论

1. **正式 MySQL 与代码结构定义确实存在差异，但没有缺少同步业务表、必需字段或主键。** 14 张同步业务表有 17 个字段存在类型、可空性或默认值差异，另有 8 个附加字段。不能把这些差异全部解释成无法连接或无法读写。
2. **需要治理的是 `users` 的结构约束。** 正式库多列为 `LONGTEXT`，缺少用户名、邮箱两个唯一索引。目前没有用户名或邮箱重复组，但主库没有对应唯一约束，不能保证以后不会产生重复。权限字段的 1 条非 NULL、非 JSON 值经复核是管理员账号的空白权限值；当前管理员授权不依赖此值，不能据此认定权限功能异常，未来改为 JSON 列前仍需规范化。
3. **两份可访问的 Windows MySQL 副本结构正常。** 业务表字段、主键、可空性、所需索引和外键与同步标准相符，10 张本地协议表的字段结构与当前 Windows 工厂定义一致；完整性和外键检查通过。
4. **历史独立 SQLite 不能按新副本标准直接判错。** 用户提供的备份完整性检查通过，但与当前独立库建表定义仍有差异；Android 的独立 SQLite 检查仍直接使用同步 manifest，存在检查标准与独立库建表定义不统一的问题。
5. **有少量确认无生产入口的旧组件，也有大量仍被调用的旧分支。** 不能整套删除旧 Provider、数据源、结构定义或同步服务。应先收口入口，再按调用关系清理。

## 核对范围与方法

| 对象 | 本轮实际核对 |
| --- | --- |
| 正式 MySQL `dental_clinic` | 使用现有备份脚本的连接配置，只读事务查询 `information_schema`；读取字段、主键、索引、外键，并执行匿名计数检查。实际可见 20 张表 |
| 同步标准 | `docs/migrations/mysql_primary_sync_v1/schema_manifest.json` 与两端 `schema_manifest_data.dart` 内嵌 JSON，三者解析后完全一致，登记 14 张业务表 |
| 独立库定义 | 两端 `models/schemas/mysql_schema.dart`、`sqlite_schema.dart` 和 `table_schema.dart`，核对建表字段及平台分叉 |
| 历史 SQLite | `backups/sqlite_backup_2026-10-22 17-49-35.db`，只读打开，检查列结构、完整性和现存外键约束 |
| Windows 副本 | 调试输出目录下正式库、测试库各一份 `cache_v1.sqlite`，只读打开；对照 manifest 和 `ReplicaDatabaseFactory` |
| Android 设备 SQLite | ADB 无已连接设备，未取得实际设备数据库；仅核对源码定义，不能代替真机验证 |
| 旧代码 | 从两端 `lib/main.dart` 追踪本地 import／export／part 可达性，对候选再搜索 `lib`、`test` 的路径与公开符号引用 |

Windows 当前可访问的调试数据目录未发现独立 `.db` 文件，因此独立 SQLite 的实物结论限于上述备份。不同只读检查在不同时间运行；补充检查时正式库协议版本为 1、结构版本为 1、全局 revision 为 8，不应使用前几轮的 revision 6 代表当前状态。

## 正式 MySQL 与同步 manifest 的具体差异

以下“代码”指同步 manifest，不是旧独立库建表类。

| 表／字段 | 代码要求 | 正式 MySQL | 判断 |
| --- | --- | --- | --- |
| `users.username` | `varchar(20)` | `longtext` | 可读取，但长度与唯一约束未落实 |
| `users.email` | `varchar(120)` | `longtext` | 同上 |
| `users.doctor`、`password` | `text` | `longtext` | 当前读取转换兼容，容量不同 |
| `users.role` | `varchar(20)` | `longtext` | 当前可读取，但数据库没有相同长度约束 |
| `users.created_at` | `datetime`，默认当前时间 | `longtext`，无默认值 | 当前非 NULL 日期可解析；数据库本身不保证日期格式 |
| `users.updated_at` | `datetime NOT NULL`，默认当前时间 | `longtext NULL`，无默认值 | 目前未查到会违反副本要求的 NULL，但未来可写入不合法值 |
| `users.avatar` | `varchar(50)`，默认 `avatar_1` | `longtext`，无默认值 | 明确写值时不依赖默认值；省略字段时行为不同 |
| `users.module_permissions` | `json` | `longtext` | 正式库未提供 JSON 语法约束；当前有 1 条非 NULL 非法 JSON 值 |
| `patients.created_at`、`updated_at` | 默认当前时间 | 无默认值 | 应用明确写入日期时不受此差异影响 |
| `appointments.created_at`、`updated_at` | 默认当前时间 | 无默认值 | 同上 |
| `purchase_items.created_at`、`updated_at` | `varchar(255)` | `datetime` | 实际数据库对写入日期更严格；两端模型当前使用统一日期格式输出 |
| `financial_items.quantity` | 无默认值 | 默认 `1` | 显式写值时不受影响，省略字段时行为不同 |
| `material_images.created_at` | 默认当前时间 | 无默认值 | 应用明确写入时不受影响 |

附加列共 8 个：

- `appointments`：`reminder_sent`、`created_by`、`updated_by`。
- `material_images`：`image_url`、`thumbnail_url`、`thumbnail_path`、`is_primary`、`display_order`。

这些列没有纳入当前同步协议。补充查询中 `reminder_sent` 有 3 行非 NULL，`is_primary`、`display_order` 各有 39 行非 NULL；这只是存在值的计数，不代表其业务仍在使用。其余上述附加列非 NULL 数为 0。不能据此直接删列。

索引、外键和数据约束核对：

- 14 张业务表均没有缺表、缺 manifest 字段或主键差异。
- 缺少 `users.username`、`users.email` 的唯一索引语义；其他 manifest 所需索引均存在。当前两字段重复组均为 0。
- manifest 要求的外键关联均存在；按 manifest 已登记的 6 组关联检查，孤儿行数均为 0。这不等于已经审核所有业务上可能存在的关联。
- 当前数据中，违反副本必填要求的 NULL 数为 0，超过 manifest `varchar` 长度的数据数为 0；没有发现“额外 NOT NULL 且无默认值”列阻断常规新增的情况。
- 14 张表的业务行缺少版本登记数量均为 0。本项没有进一步承诺不存在版本索引有、业务行没有的情况，两者是不同核对方向。
- 4 张主库协议表的必需列、类型和非空要求核对未发现差异；本轮没有重新执行完整协议行为验收。

### 为什么有差异还能正常读取

两端 `services/data_sync/mysql_primary_store.dart` 按 manifest 明确选择字段，没有直接把 `SELECT *` 的所有列交给副本编码器。文本／JSON 转为字符，日期和金额按相应逻辑类型转换，图片保留二进制；新增、更新也限制在登记字段内。因此附加列不会直接导致副本列数不匹配，普通更新也不会因为未传附加列就把它清空。

`replica_row_codec.dart` 仍校验 NULL、整数、金额、日期等内容。因此“字段名都存在”不等于“任何内容都能同步”。目前类型差异没有证实造成正常业务读写失败，但 `users` 较弱的主库约束会允许以后写入不符合副本要求的内容。

特别注意：编码器把逻辑 JSON 当文本保存，没有执行 JSON 语法校验。2026-10-23 复核确认唯一的非 NULL 非 JSON 值为空白，且属于管理员账号；两端用户模型和 `sync_authorization.dart` 均优先按管理员角色授权。因此目前没有据此发现管理员权限故障，但空白不是合法 JSON，不能直接把此列改成 JSON 后假定迁移成功。其他账号仍需分别检查权限对象及键值语义。

## SQLite 核对

### 两份 Windows MySQL 副本

正式库和测试库副本均满足：

- 14 张业务表没有缺列、额外列、类型、非主键可空性或主键差异。
- manifest 所需业务索引、外键均存在。
- 10 张 `app_local_*` 表的列定义，与当前 Windows 工厂生成的定义逐项一致。
- `PRAGMA quick_check` 为 `ok`，`PRAGMA foreign_key_check` 返回 0 条。

两端 `ReplicaDatabaseFactory` 中 10 张本地协议表的建表列结构相同。Android 实际设备文件未验证；本轮没有以 Windows 文件代替 Android 实物结果。

副本不包含 MySQL 默认值是当前设计：业务内容明确写入。`material_images.image_data` 的副本可空性也有独立设置，允许原图按需下载，不能为了“结构一样”强制改成与主库完全相同。

### 历史独立 SQLite 备份

该备份包含 13 张业务／辅助表，`quick_check` 为 `ok`，已声明外键的检查返回 0 条。没有新同步业务表 `clinical_text_templates`、`ai_provider_settings`；这是历史独立库状态，不应直接解释成 MySQL 副本下载丢表。

与两端当前独立 SQLite 建表类相比，主要差异如下：

| 范围 | 差异与影响 |
| --- | --- |
| 患者 | `first_visit_date` 实物为 `DATETIME`，建表类为 `TEXT`；`doctor` 实物有历史默认值，代码无默认值。不要把历史默认值原文写入日志或总结 |
| 预约 | 实物 `appointment_date` 为 `DATETIME`，代码为 `TEXT`；`treatment_type` 实物 `VARCHAR(100)`，代码为 `TEXT`。实物 `appointment_time` 必填且无默认值，Windows 定义必填并默认零点，Android 定义可空且无默认值 |
| 用户 | 实物 `updated_at` 可空，两端独立建表类均要求非空 |
| 病历 | `created_by_doctor` 实物为 `TEXT`，两端独立建表类为 `VARCHAR(100)` |
| 病历模板 | 实物与 Windows 的名称长度和非空要求相符；Android 名称／父名称定义更长，`is_active`、`sort_order` 允许 NULL |
| Windows 结构日志 | 实物 `errors`、`details` 必填且无默认值，代码允许 NULL 并默认 NULL |
| 部分自增主键 | 实物显式 `NOT NULL`，建表类未显式声明，`PRAGMA` 的 `notnull` 数值不同；应结合整数主键语义判断，不能只比这个标志 |

SQLite 的 `VARCHAR(n)` 通常不自动限制长度，`TEXT`／`VARCHAR` 或 `FLOAT`／`REAL` 声明不同也不能按 MySQL 的约束含义判断。日期仍需结合应用的实际值和转换核对。本轮没有对所有历史表单执行写入回归。

### 检测逻辑仍有不统一

- Android `sync_configuration.dart` 的独立库验证调用 `SyncStructureInspector.inspectSqlite(db)`，后者以 manifest 检查类型、默认值和约束；独立库却由旧 `sqlite_schema.dart` 定义。按自己的独立库标准建出的表，也可能被另一个标准报告差异。
- Windows 当前 `DatabaseStructureCheckService` 已按显式目标分流：独立库调用 `inspectStandalone()`，副本调用 `inspectSqlite(... replica: true)`。`database_structure_detection_service.dart` 的遗留方法仍使用 manifest 检查，且由 `SettingsProvider` 包装方法引用，但尚未找到该包装方法的生产调用方；另有只读测试引用。不能据此认定当前 Windows 设置主入口仍然错误分流。
- Windows `SyncConfigurationService.inspectStandaloneTarget()` 也含旧检查逻辑，但全工程搜索尚未发现调用；当前 Windows 保存独立库不经过该方法。它属于方法级清理候选，不能当成已经复现的保存阻断。
- Windows 当前主库维护检测仍调用严格 `inspectMysql()`，会报告类型、默认值、附加列等差异。这是实际调用中的诊断能力，不是死代码。其结果需要区分兼容性风险与定义差异。
- 连接配置保存已在前一轮与这些结构诊断解耦。本轮不再修改保存逻辑，也不因诊断发现默认值差异就重新阻止保存。

## 两端建表定义的分叉

两端同步 manifest 相同，不代表两端旧建表类相同。

| 定义 | Windows | Android |
| --- | --- | --- |
| MySQL 图片 `created_at` | `datetime`，默认当前时间 | `varchar(255)`，无相同默认值 |
| MySQL 模板 `name`／`parent_name` | `varchar(100)` | `varchar(200)` |
| SQLite 模板 `name`／`parent_name` | `VARCHAR(100)` | `VARCHAR(200)` |
| 模板 `is_active`／`sort_order` | 必填并有默认值 | 允许 NULL 并有默认值 |
| SQLite 预约 `appointment_time` | 必填，默认零点 | 可空，无默认值 |
| MySQL 用户 `created_at` | 有当前时间默认值 | 无相同默认值 |

此外有部分显式 `DEFAULT NULL`、大小写、排序规则声明差异，不应与缺字段混为一谈。Windows 还定义结构日志表，Android 没有相同类；这属于平台能力范围差异，不能机械统一。

两端旧 MySQL 建表类也都将采购明细日期定义为 `varchar(255)`，而正式库已经是 `datetime`。因此只修改一个检测器不会消除所有定义分叉；后续应明确哪套定义负责独立库、哪套负责主库协议，并统一共同业务语义。

## 旧代码、无入口组件与保留边界

### 可列为清理候选

| 平台／文件（相对 `lib/`） | 证据和边界 |
| --- | --- |
| Windows `services/data_sync/auto_sync_interval_selector.dart` | 从普通 `main.dart` 不可达，搜索两端各自生产代码和 Windows 测试未找到 Windows 类的调用；可作为未使用组件候选 |
| Android `utils/mysql_utils.dart` | 从 `main.dart` 不可达，`MySqlUtils` 及文件路径搜索仅发现定义，属于确认无调用的连接工具候选 |
| Android `features/settings/widgets/sync_config_section.dart` | 普通入口不可达，`SyncConfigSection` 仅有自身声明，构成脱离现有页面的旧设置组件 |
| Android `services/data_sync/auto_sync_interval_selector.dart` | 仅由上述无入口设置组件调用，可随调用方一起评估 |
| Android `screens/sync_logs_screen.dart` | 仅由上述无入口设置组件打开；不是当前普通设置页的有效入口 |
| Android `utils/sync_logger.dart` | 生产引用仅来自上述无入口日志页；另有 `test/utils/sync_logger_test.dart`，不能说全工程无引用 |
| `android_app/ai_assistant_controller.dart` | 位于 `lib/` 外的 0 字节空文件；不是当前 AI 控制器实现。仅列候选，不删除 |

可达性检查追踪静态 Dart 本地依赖，不证明每个可达类或方法都会执行；“文件被引用”也不等于文件内所有方法都有用。上述清单不是全仓库逐方法死代码扫描结果。

### 仍被调用，不应直接删除

- Windows `main_sync_test.dart`、`isolated_sync_test_environment.dart`：属于隔离测试入口；不能按普通 `main.dart` 不可达就删除。
- Android `utils/sync_manager.dart`：仍由 `DatabaseSyncService` 调用，当前包装的是新版 `SyncRuntime.synchronize()`；旧名称不代表旧同步实现仍在运行。
- Android `screens/settings_screen.dart`：`main.dart` 明确注册 `/settings`。其中旧配置辅助服务、SQLite 对话框仍有调用，不能按文件名判断整页无用。
- 两端患者 Provider：存在会话时使用 `ReplicaPatientDataSource`，无会话时仍保留旧数据源分支。旧 MySQL／SQLite 数据源并非整套无引用。
- Windows `mysql_connection_manager.dart`：`base_mysql_data_source.dart` 仍导入；`MySqlSyncConnectionHelper` 仍由模块连接服务和用户初始化相关代码引用。
- 两端旧 schema 工厂：仍承担独立库建表／检测等用途。应先统一定义和入口，再清理具体重复部分。
- `replica_nullable_migration.dart`：副本打开时实际调用，处理图片等字段可空性升级，是有效迁移逻辑。
- Windows `main.dart` 的 `moduleDataSources` 初始化与兼容分支仍存在；Android `DatabaseProvider.forceDataSync()` 也保留旧包装回退。静态路径存在不能直接证明当前 MySQL 会话会越过协议写库，需按运行模式继续验证。

此前的 [旧代码审核](mysql_primary_legacy_cleanup_audit_2026_10_20.md) 记录过多批已清理内容。本轮没有将历史已删除文件重新列为当前待删项，也没有扩大删除授权。

## 建议处理顺序

1. **先统一检测对象。** 连接保存、独立 SQLite 检测、MySQL 副本检测、主库协议检测各用对应标准；诊断结果明确缺表／缺列、类型不兼容、约束风险和一般定义差异。
2. **单独设计 `users` 修复。** 先确认非法权限值的业务含义，再决定规范化；用户名／邮箱唯一约束与字段类型一起评估。不能直接把 `LONGTEXT` 机械改成 manifest 类型，也不能把代码标准全改成 `LONGTEXT` 来消除告警。任何生产结构或数据修改都需另行确认。
3. **统一共同字段语义。** 明确采购日期、模板长度／可空性、预约时间的标准，分别维护 MySQL 与 SQLite 的类型表达；保留图片副本可空等有业务理由的差异。
4. **按调用链清理候选。** 先处理已确认无入口的小组件；仍活跃的模块化数据源和旧连接分支，需先明确独立 SQLite 与旧配置升级范围，再收口。

2026-10-23 细化后的推荐批次、字段治理方向、测试、迁移兼容性与回退要求见 [实施方案](data_source_schema_governance_plan_2026_10_23.md) 。优先实施检测／保存逻辑修复；生产迁移及文件删除按明确清单另行确认。

本轮没有删除候选代码，没有补索引、修权限值或迁移任何表，也没有运行应用、构建或重新执行 Flutter 全量测试。文档记录的是实际只读核对和静态调用分析，不代表所有业务场景回归通过。
