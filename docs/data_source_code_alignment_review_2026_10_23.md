# 数据源代码适配修复与旧逻辑复查

日期：2026-10-23。范围：Windows、Android。基线：第一阶段提交 `5822a22`，治理前恢复点 `05bfe0e`。

## 结论

已退役 Windows 独立 SQLite 写完后再补写 MySQL 的旧链，修复 Android 预约独立时间遗漏和两端任务时间写死的问题。随后按主人确认继续封闭两端旧启动／自动回退入口，移除敏感日志分支和无入口候选，修复图片空关联及可空资料覆盖。新版在线提交、专属副本、离线任务与重连回传保留。没有修改真实数据库结构、业务数据、版本登记或设备配置，没有运行应用或构建。

本轮已处理下面列出的已确认问题，但不宣称全仓库所有历史代码和 NULL 场景都已穷尽。独立 SQLite 仍使用的模型、初始化和普通数据源保留，不能按文件年代一并删除。

## 已修复及复现证据

| 问题 | 修复前证据 | 本次处理 |
| --- | --- | --- |
| Windows 独立库补写 MySQL | 材料新增使用真实临时 SQLite，留下一个会记录查询的 MySQL 连接；旧代码发出 `SELECT id FROM materials WHERE id = ? LIMIT 1`，不访问 MySQL 的断言失败 | 移除预约、财务、采购、材料、用户 Provider 的旧补写调用；删除获准的 6 个专用文件，并清理失去调用的连接包装及日志方法 |
| Android 预约时间丢失 | `appointment_date` 为零点、`appointment_time` 为 `09:30:00` 时模型读成零点，修改备注后存在写回错误时间的风险 | 组合日期与独立时间，写回独立时间；支持 MySQL Duration，空值沿用日期中的时间，非法时分秒明确拒绝 |
| 两端任务使用历史固定日期 | 真实临时副本生成的 outbox／编辑上下文时间不在本次操作时间内 | 改为当前操作时间，不改历史任务或用户填写的业务日期 |

按明确授权删除：Windows 的 `appointment_sync_service.dart`、`financial_sync_service.dart`、`purchase_sync_service.dart`、`material_sync_service.dart`、`user_sync_service.dart`、`mysql_sync_connection_helper.dart`。普通连接服务保留。旧材料补写还引用了实际不存在的 `materials.unit_price`／`materials.notes`，随整条链退役，不再修补旧实现。

隔离入口状态说明也同步更新：离线副本可录入并排队，重连周期显示实际配置，不再固定提示 5 分钟。

## 第二轮调用链复查

| 位置／能力 | 证据与判断 | 处理 |
| --- | --- | --- |
| 两端新版会话门禁 | `services/data_sync/replica_data_sources.dart` 的 `boundReplicaSession` 在配置待重启、要求主库会话但会话为空时明确拒绝；Windows Provider 初始化另有等待守卫 | 保留；未发现此路径会自动落回独立库补写 |
| 新版离线任务 | 两端真实 Provider 离线创建多模块业务、关闭重开后按原任务回传和映射 ID 的测试通过 | 保留，不能与已删除的独立库补写混为一谈 |
| Android `SyncManager`／`DatabaseSyncService` | 前者实际调用 `SyncRuntime.synchronize()`；后者为兼容门面并有旧数据源类型检查 | 保留，不恢复历史整表覆盖；不能只按名字判为旧同步实现 |
| Windows 财务／采购／病历建表入口 | Provider 优先取得 ReplicaDataSource；对应 `ensureTablesExist` 为无操作，独立库初始化仍使用旧数据源能力 | 保留；旧 MySQL 数据源中的建表 SQL 不代表新版正常路径在执行 DDL |
| Android 财务建表入口 | `FinancialDataSourceService` 优先返回 ReplicaDataSource，建表方法在绑定新版会话时返回 | 保留独立库初始化 |
| 无新版配置的 Windows 启动路径 | 旧路径可直连 MySQL、自动回退及创建应急库 | 已移除 `main.dart` 旧初始化分支和应急入口；缺配置只进配置／诊断页。独立库初始化失败直接报错，清理失去调用的应急包装及建表兜底 |
| 无新版配置的 Android 启动路径 | 旧 Bootstrap 可读旧配置并在连接失败后切独立库 | Bootstrap 只打开新版配置明确选择的独立 SQLite；主库使用新版会话。展示登录前确认初始化结果，失败展示配置页，移除旧启动周期检查和自动切库提示 |
| Windows 旧启动日志 | 旧分支输出含密码字段的连接 Map | 随分支删除；未复制或打印真实配置值 |
| Windows 图片模型 | manifest 允许 `material_images.material_id` 为 NULL，旧模型解析会抛 TypeError | 已支持 NULL 并保留原值；预览标记“未关联患者材料”，依赖父记录的新增／更新／关联删除明确拒绝，不产生队列任务。正常关联图片仍按原链保存 |
| 材料／用户可空字段 | 模型测试复现 Windows 材料编码／描述、用户资料被改为空串；两端材料单位 NULL 被改成“个”。Windows 表单遗漏规格／最低库存／创建时间 | 已修复所列模型、显示与保存链；空单位显示“未设置”，修改名称保留 NULL。独立 SQLite 材料更新不再强制把 NULL 供应商／描述写成空串。表单保留未提供字段；不泛化修改全部模型 |

## 已确认清理的无入口代码

- Windows `services/data_sync/auto_sync_interval_selector.dart` 未发现业务调用，已删除。
- Android `utils/mysql_utils.dart`、`features/settings/widgets/sync_config_section.dart`、`services/data_sync/auto_sync_interval_selector.dart`、`screens/sync_logs_screen.dart`、`utils/sync_logger.dart` 为无当前业务入口的候选或孤立调用链，已删除；其专用 `test/utils/sync_logger_test.dart` 同批删除。
- 空文件实际位于 Android 子项目根目录 `android_app/ai_assistant_controller.dart`，已删除。`android_app/lib/features/ai_assistant/ai_assistant_controller.dart` 被首页和 AI 页面实际使用，完整保留。

本批共删除 8 个文件，加上上一批批准的 6 个旧补写文件，合计 14 个文件。删除前复核业务调用、命名路由和测试；删除后搜索无失效引用，配合两端静态检查验证。未删除设备数据库、历史日志或备份。

## SQL 与模型核对范围

- 两端 12 类业务模型，各核对普通／可空行形状；只验证字段名称、可解析类型和 ID，不宣称模型往返完全无损。Windows 图片 NULL 关联由原错误复现改为正常解析断言，并补充实际 SQLite 读取与写入拒绝边界。
- 临时 SQLite SQL 预编译核对通过 338 个静态语句；115 个动态语句未展开，62 个方言／片段未支持。8 个字段告警逐条阅读后均为相邻字符串拼接片段被拆开产生的误报，完整 SQL 含所需 FROM。该检查不能代替真实 MySQL 全业务运行验证。
- 未修改 manifest、协议版本、历史迁移、主库建表定义或副本 schema，也未为了消除声明差异修改数据库。

## 上一批验证与限制

- Windows 34 项相关回归通过，另单独运行全业务真实 Provider 离线重启回传 1 项通过，共 35 项。包含独立材料表增改删不触碰残留 MySQL 连接、模块普通连接、财务／采购缓存和隔离页面入口。包含 1 项明确复现既有图片 NULL 关联不支持的测试，不表示该问题修复。
- Android 30 项通过，覆盖独立预约时间、零点、NULL 回退、非法时间、任务时间、模型字段及真实 Provider 离线聚合／图片／重启回传。
- Windows `flutter analyze --no-pub` 无问题；Android 仅既有 `financial_item.dart:49` info，没有新增问题。
- Windows 全业务 Provider 测试首次与另一组测试并行时发生 sqlite3 DLL 占用，前组结束后单独重试通过；没有删除用户文件或终止用户应用。
- Android 真机数据库、两端真实交互和全部动态 SQL 未实测；本轮没有连接真实 MySQL 写入或修改原始 SQLite。

## 最新交付验证与使用变化

- Windows 52 项相关回归及 4 项会话／真实 Provider／历史 NULL 基准专项通过，共 56 项；Android 47 项逻辑回归和 13 项配置页／材料详情检查通过，共 60 项。覆盖缺配置、所选独立库丢失、明确选择独立库、配置保存／身份复用、历史 NULL、孤立图片、材料表单、预约时间、任务时间、收费／采购末条清理及缓存。上述最新计数与前批计数有重叠，不累加为独立用例总数。
- Windows 图片 NULL 关联的原错误已修复，最新测试为正常读取，不再以“预期报错”计作通过。独立 SQLite 实存回归确认只改材料／用户名称不会改写所列 NULL 资料；材料单位也保持 NULL。
- 旧配置未自动转换或删除：没有 `sync_profile_v2.json` 的设备首次启动进入数据源配置，界面可沿用原连接资料作为输入，用户确认保存并完整重启后使用。新版配置已存在的设备沿用原会话／副本；文件丢失或打开失败时不自动创建另一个库。
- Android 在展示登录前确认数据库初始化结果；失败时可直接进入配置，避免停在不能登录又无法修改数据源的页面。首次读取所选独立库可能增加启动等待，尚未真机测量。
- 本次只修改代码和文档；没有执行真实库 DDL、数据迁移或业务写入。恢复代码不等于恢复数据库。真实设备启动、空单位视觉及无关联图片预览仍需手工验收。
