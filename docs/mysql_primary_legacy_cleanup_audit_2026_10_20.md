# MySQL 主库改造后的旧代码清理审核

日期：2026-10-20。范围：Windows 当前工作区；Android 仅核对旧同步入口，不修改。依据：2026-10-18 实施方案、交付说明、当前入口与调用关系。工作区已有其他开发改动，本报告反映当前文件，不代表全部已提交或人工验收通过。

## 结论

已按主人授权再次核实并删除 12 个脱离运行入口的旧设置文件，以及 3 个无调用的废弃方法。患者详情旧“SQLite 同步到 MySQL”按钮及其专用状态比对、手动补写调用链也已清理。不能直接删除整套旧 Provider、数据源、同步服务、SQLite 初始化或 JSON 模板实现：当前仍保留无 v2 配置的启动路径，独立 SQLite 也仍依赖其中一部分。

删除前重新检查了当前 Windows Dart 代码和测试的文件引用、公开符号使用及入口关系：下表 12 个文件没有批次外调用；3 个方法仅有定义。未删除原 SQLite、模板 JSON、配置或备份，未连接真实数据库。

## 1．已清理：脱离入口的旧设置代码

对 `windows_app/lib` 的 import／export／part 依赖做入口可达性核对，入口为 `main.dart`、`main_sync_test.dart`；另核对 `windows_app/lib` 与 `windows_app/test` 的文件引用和类名使用。以下文件没有运行入口调用，部分仅在这一批旧组件内部相互引用。

目录均相对于 `windows_app/lib/features/settings/`：

| 文件 | 原用途与替代入口 |
| --- | --- |
| `services/data_source_config_service.dart` | 逐字段保存旧全局／模块配置；当前配置页使用 `SyncConfigurationService` |
| `services/data_source_connection_service.dart` | 旧设置页连接测试包装；当前全局配置页自行调用新版验证服务 |
| `services/data_source_provider_sync_service.dart` | 向各 Provider 分发模块配置；当前数据源页面不再使用该包装服务 |
| `helpers/data_source_state_helper.dart` | 旧页面编辑备份／取消还原状态 |
| `helpers/database_type_converter_helper.dart` | 旧结构转换、密码和 JSON 辅助；类名仅在本文件出现 |
| `widgets/data_source_configuration_section.dart` | 旧 SQLite／MySQL 配置表单 |
| `widgets/data_source_type_switch_section.dart` | 旧模式／来源切换区域 |
| `widgets/data_source_page_header.dart` | 旧配置页头部 |
| `widgets/data_source_form_widgets.dart` | 只被已脱离入口的旧配置及备份组件使用，可随调用方一起清理 |
| `widgets/backup_data_source_section.dart` | 旧二值备份来源配置；当前使用新版三对象备份面板 |
| `widgets/backup_action_buttons.dart` | 旧备份操作区域；当前设置页使用 `BackupSettingsPanel` 等组件 |
| `widgets/structure_check_result_dialog.dart` | 旧检测结果弹窗；当前设置页使用 `StructureResultPage` |

证据入口：`screens/data_source_screen.dart` 已直接构造 `SyncConfigurationPage`；`screens/settings_screen.dart` 使用新版备份、检测组件。不能把“该包装服务无调用”扩大解释为其底层 `SettingsProvider`／数据库方法也全部无用。

另发现 `about_section.dart`、`settings_header_card.dart`、`setting_item.dart` 已脱离应用入口，但属于当前设置 UI 改版的关联候选；`about_section.dart` 还被界面测试导入。本次不并入主库同步清理批次，也不建议只为消除文件而删测试。

## 2．已清理：无调用的废弃方法

以下名称在 Windows `lib`／`test` 中仅有定义，没有调用：

| 方法 | 处理建议 |
| --- | --- |
| `PatientMaterialSyncService.deleteMaterialsMissingLocally`，`patient_material_sync_service.dart:517` | 已删除只抛出 `delete_missing_locally_retired` 的方法，保留同文件仍被调用的材料／图片能力 |
| `MedicalRecordSyncService.deleteMedicalRecordsMissingLocally`，`medical_record_sync_service.dart:337` | 同上；病历同步服务保留 |
| `PurchaseMigration.addDoctorFieldToMySQL`，`utils/purchase_migration.dart:30` | 已删除无调用的旧隐式 DDL 及 MySQL 导入；`addDoctorFieldToSQLite` 仍被采购初始化调用，保留 |

表中行号为删除前位置。3 个方法均已删除；采购 SQLite 补列方法保留。

## 2.1．已清理：患者详情旧同步入口

- `PatientDetailScaffold` 移除同步按钮、状态枚举、回调和状态样式；患者详情不再在加载或编辑后执行旧跨库逐患者比对。
- 删除 `PatientProvider`、`MedicalRecordProvider` 及患者／材料／病历服务中仅供该入口使用的手动补写与比对方法；保留普通增改删仍调用的底层方法、新版统一同步队列、负 ID 映射与冲突处理。
- 删除由此失去生产调用的 `PatientMaterialSyncSnapshot`、`MedicalRecordSyncSnapshot`，以及仅验证这两个旧比对器的 2 个专用测试文件。新增详情页回归，验证旧操作已移除、编辑／返回／五页签仍正常；不是通过删除新版同步测试规避失败。
- 详情回归修改前按预期失败，修改后通过；连同首页电话、新版设置布局共 12 项通过。清理后全项目静态检查仍只有原 3 条告警，没有失效引用或新增问题。

## 3．第二批：需要先收口入口的旧体系

| 范围 | 当前证据 | 清理边界 |
| --- | --- | --- |
| 模块数据源配置 | `main.dart` 在无新版会话／独立库配置时仍进入旧初始化；`SettingsProvider` 仍读写 `moduleDataSources`，各模块 initializer 仍解析它 | 先确定无 v2 配置的升级行为，保留必要的旧配置只读预检，再移除模块决策、参数传递和回退分支；不能直接删设置键或整个管理服务 |
| 旧 SQLite→MySQL 补写 | `PatientCoreService`、预约／材料／财务／采购／用户／病历相关 `*_sync_service.dart` 仍有调用和 `Future.microtask` SQL 补写 | 新会话已有提前返回／`needsSync` 防护，但旧分支并非死代码；需要连同调用方、连接获取、日志和旧测试一起收口 |
| 旧同步连接帮助器 | `ModuleMysqlConnectionService` 仍引用 `MySqlSyncConnectionHelper`；后者允许回退到缓存连接 | 应跟随旧补写链清理，不能只删帮助器。独立 SQLite 分支的旧补写条件仍存在；是否有可用连接取决于运行状态，本次未连接数据库验证，不能声称已发生越界写入 |
| 旧 JSON 模板读写 | `MedicalTemplateService` 新会话使用 `clinical_text_templates`，无会话仍走 JSON | 保留独立 SQLite 使用能力与显式旧 JSON 导入。不能直接删整个模板服务、旧模板文件或默认模板内容 |
| 旧备份／恢复包装 | `DatabaseProvider.backupDatabase` 对新版配置拒绝旧入口，但旧分支仍存在；新版备份服务仍有独立库需求 | 区分旧业务 JSON／SQL 覆盖执行器、新版归档和独立 SQLite；按调用链局部清理，保留恢复守卫 |

其中独立 SQLite 的旧补写条件与方案“独立 SQLite 不回传 MySQL”的要求不一致，值得优先收口；本报告只确认静态路径存在，不把它当作已复现的数据问题，也未修改相关业务写入逻辑。

## 4．不要误删

- `services/data_sync/` 中的队列、版本、映射、冲突、恢复及副本代码仍是新版核心，不因文件数量多就属于冗余。
- `memory_primary_store.dart`、`schema_migration_service.dart` 被现有测试使用；`main_sync_test.dart` 是有专门测试覆盖的隔离入口，不能按“普通入口没导入”判断无用。
- 原 SQLite 文件、JSON、历史日志和备份属于数据，不能按死代码清理。
- Android `utils/sync_manager.dart` 已转为调用 `SyncRuntime.synchronize()`，`DatabaseSyncService` 及设置页仍引用它；P0 中“固定返回失败”的描述是历史状态，当前不能据此删除。

## 5．上一轮首页修复及验证

- Windows 首页患者电话直接调用动态值的 `isNotEmpty`，遇到合法 `null` 会崩溃。新版 `PatientProvider` 直接保留 `row['phone']`，让旧 UI 假设暴露出来；本次改用已有 `Patient.mainPhone`，未改数据库值或放宽同步校验，并移除首页重复 JSON 解析和无用导入。
- 材料加载成功日志由错误级别改为调试级别；病历数据源就绪查询由警告改为调试，不改变就绪判定。
- 新增页面回归 `test/screens/modern_dashboard_phone_test.dart`：修改前复现同一行 `NoSuchMethodError`；修改后 1 项通过，覆盖 `null`、空字符串、普通号码、JSON 数组、列表电话及缺失号码展示。
- 全项目 `flutter analyze --no-pub` 返回 3 条既有问题：`database_targets.dart:77` 类型判断、`replica_structure_rebuild.dart:25`／`:29` 缺少括号；与本次文件无关，未顺手修改。
- 本次修改的 4 个 Dart 文件单独静态检查无问题；改动差异检查通过，涉及文本均为 LF。
- 未启动／构建应用，未连接或修改真实数据库；完整重启后的实际页面仍需手测。

## 6．患者列表不显示主库最新数据

主人确认目标为测试库 `dental_clinic_test`，并在复现后确认修复范围。

证据：`PatientProvider.getPatientsPage` 在新版会话中查询完整副本；页面“刷新”原来只调用 `_loadPatients`，没有先调用统一同步。副本更新时 Provider 会通知，但患者页未监听，页面自己的 `_patients` 可继续保留旧数据。使用替身会话／Provider 的页面测试复现了“点击刷新同步调用为 0”和“后台通知后页面仍是旧名称”两项失败；没有据此宣称已逐行核对真实测试库。

修复：`PatientsScreen` 刷新先调用 `SyncRuntime.synchronize`，复用原统一队列回传与增量拉取，再清理展示缓存、重读当前筛选／分页；订阅并合并 Provider 更新通知，离开页面时解绑。以读取序号防止较早的异步结果盖掉新结果。断网、冲突、异常和读取失败不提示刷新成功；独立 SQLite 只清理展示缓存后重读，不调用 MySQL。

验证：刷新、后台通知、离线／受阻保留副本、重复点击合并、独立 SQLite 共 5 项通过；详情／首页／新版设置及保留的权限、日志、缓存相关 22 项通过。本轮修改的 13 个 Dart 文件单独静态检查无问题，最终全项目静态检查仍只有前述 3 条既有告警。差异检查通过，涉及文本均为 LF。

扩大执行会话闭环等测试时 35 项通过、2 项失败：`patient_session_milestone_test.dart` 的“五档重连”用旧周期集合，另一个冲突测试直接解析 300 秒配置；当前 Windows 已采用 15／30／60 秒，失败为 `重连间隔不在允许集合`。本轮未修改周期配置、工厂或这些旧测试，不将其记为全量通过。

未启动应用、未连接或改写真实数据库。实际测试库新内容显示需完整重启后点击患者页刷新核对。绕过应用直接执行 SQL 且没有登记协议版本的变化，不在本轮已验证的增量同步范围内。

## 7．按授权删除旧患者直写同步与专用日志

主人明确要求删除旧 SQLite 患者同步 MySQL 功能及日志，并调整 Windows 数据管理卡的间距与底部对齐。

调用核对：患者核心服务仍有旧新增／更新／删除直写及跨库关联清理；患者材料和病历记录／模板通过专用旧服务直写 MySQL；这些路径的专用日志由设置页展示，预约、财务也向同一历史日志模型写入。新版 MySQL 业务使用 `PatientSyncSession` 和副本数据源，独立 SQLite 应只操作选中的本地数据源。

本轮删除以下专用代码文件，以及调用方的旧同步依赖、日志专用差异计算和查询：

- `lib/features/patients/services/patient_material_sync_service.dart`
- `lib/features/medical_records/services/medical_record_sync_service.dart`
- `lib/features/patients/services/patient_sync_log_helper.dart`
- `lib/models/patient_sync_log.dart`
- `lib/features/settings/widgets/patient_sync_log_dialog.dart`
- `test/features/patients/services/patient_sync_log_helper_test.dart`

删除患者核心服务的旧直写／跨库关联清理，保留当前数据源自己的级联删除；移除设置页旧日志入口、专用路径 getter 和日志测试片段；财务提示改为指向“同步与本地副本”。预约／财务服务只清理旧患者日志生产代码，不扩大删除其业务能力。仍被其他模块引用的共用连接辅助类保留。

数据管理保留数据源配置、同步与本地副本、数据库结构检测和结构检测日志共 4 项。宽高足够时各行等分剩余空间、内容垂直居中，左卡底部与右侧关于卡对齐；小窗口增加行内留白并继续滚动。

未删除磁盘中的历史 `patient_sync_logs.json`，未修改真实数据库、Android 或统一队列／冲突恢复。全项目静态检查无问题；设置布局／日志导航／退出 16 项、模板初始化／独立 SQLite 权限 6 项、统一患者入口／真实 Provider 离线回传 2 项共 24 项回归通过。布局断言覆盖五主题及宽窄窗口、四行等间距、底部留白与左右卡片底部对齐；差异与 LF 检查通过。
