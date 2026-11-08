# 数据表含义与关联关系

适用：Windows、Android。结构核对日期：2026-10-23；写入规则更新：2026-11-04，未重新审计正式库结构。

本文件解释业务含义、表的归属、关联方向和删除边界，不是数据库迁移脚本。本轮依据当前同步 manifest、两端代码及 2026-10-23 已有正式库只读审核元数据整理，没有重新连接或改写真实数据库。正式库该次共 20 张表；专属 SQLite 副本包含 14 张同步业务表和 10 张本地协议表。设备、独立 SQLite 与后续版本可能不同，执行前必须核对实际目标。

## 1．先区分“患者材料”和“材料管理”

| 业务归属 | 表 | 准确含义 |
| --- | --- | --- |
| 患者材料 | `patient_materials` | 某位患者的一组材料资料，包含描述及所属患者；不是患者与库存材料目录的中间表 |
| 患者材料 | `material_images` | **患者材料图片表**，保存某组患者材料下的图片、缩略图及图片元信息 |
| 材料管理 | `materials` | 药品、耗材等材料目录，包括编码、类型、规格、单位、默认价格、库存等 |
| 采购管理 | `purchase_items` | 采购明细，可通过 `material_id` 关联材料管理目录 |

最易混淆的两个同名字段：

```text
material_images.material_id → patient_materials.id  （患者材料图片属于哪组患者材料）
purchase_items.material_id  → materials.id          （采购的是哪条材料目录记录）
```

`patient_materials` 没有指向 `materials` 的 `material_id` 字段。不得凭表名把患者图片连接到库存材料，也不得将患者材料资料视为耗材领用／消耗记录。本次只统一说明，不重命名现有表或字段。

## 2．同步业务表总览

下列 14 张表在当前同步 manifest 中登记，均以 `id` 为业务主键。主键所属表不同，数值相同也不是同一业务对象。

| 表 | 中文名称与业务归属 | 主要内容与关系 |
| --- | --- | --- |
| `patients` | 患者信息表；患者管理 | 患者身份、联系方式、医生、牙位／治疗信息等；预约、患者材料、病历和收费记录通过患者 ID 归属到它 |
| `appointments` | 患者预约表；预约管理 | `patient_id` 属于患者；日期、独立时间、状态、治疗类型和备注；不是独立的医生关联表 |
| `patient_materials` | 患者材料资料分组表；患者材料 | `patient_id` 指向患者，`description` 是该组资料描述；一组可有多张患者材料图片 |
| `material_images` | 患者材料图片表；患者材料 | `material_id` 指向患者材料分组，保存原图、缩略图、类型、大小、名称等；不属于材料目录图片 |
| `patient_medical_records` | 患者病历表；病历管理 | `patient_id` 指向患者；保存主诉、病史、检查、诊断、治疗计划等具体病历内容 |
| `medical_record_templates` | 病历选项／分类模板表；病历管理 | `category`、`name`、`parent_name`、`description` 等，用于疾病／病史等选项及分类；不是患者实际病历 |
| `clinical_text_templates` | 常用临床文本模板表；治疗方案／医嘱 | `template_type`、`title`、`content` 等；与病历分类模板分开。`legacy_source_key` 用于旧文本模板导入去重 |
| `materials` | 材料目录／库存表；材料管理 | 材料名称、编码、类型、规格、单位、默认价格、库存与供应商文字；不是患者材料资料 |
| `financial_records` | 患者收费主记录表；财务管理 | `patient_id` 指向患者，包含备注和汇总数量；具体收费项目在 `financial_items` 中 |
| `financial_items` | 收费项目明细表；财务管理 | `financial_record_id` 指向收费主记录；包含项目名、单价、数量、金额、收费日期、加工费与支付方式 |
| `purchase_records` | 采购单主记录表；采购管理 | 采购日期、供应商文字、医生文字、备注、汇总数量与金额；具体采购内容在 `purchase_items` 中 |
| `purchase_items` | 采购项目明细表；采购管理 | `purchase_record_id` 归属采购单；可通过 `material_id` 关联材料目录，同时保留明细自己的名称、单位和价格 |
| `users` | 应用用户／权限表；账号管理 | 登录账号、密码哈希、角色、医生文字、头像与模块权限；不是患者表，也不是 MySQL 服务器登录账号表 |
| `ai_provider_settings` | 账号 AI 服务商配置表；AI 助手 | 按应用账号与主库身份读取服务商、地址、模型及加密 Key 配置；不存患者图片或对话业务记录 |

患者 `dental_condition`、`treatment_items` 等信息位于患者字段中；不能自行假定另有牙位关联表。财务明细单价为 `item_price`，采购明细单价为 `unit_price`，不应混写。

## 3．业务关联和外键约束

“有外键”指该次正式 MySQL 元数据及当前 manifest 的外键定义；独立 SQLite 历史文件仍需检查实际 `PRAGMA foreign_key_list`。manifest 的 `references` 是字段语义登记，不等于数据库已经创建外键。

| 子表字段 → 父表字段 | 关联含义 | 当前主库可空 | 正式 MySQL 有真实外键 |
| --- | --- | --- | --- |
| `appointments.patient_id → patients.id` | 预约属于患者；患者可有多条预约 | 否 | 有 |
| `patient_materials.patient_id → patients.id` | 材料资料组属于患者；患者可有多组 | 否 | 有 |
| `material_images.material_id → patient_materials.id` | 患者材料图片属于资料组；资料组可有多图 | 是 | 有 |
| `patient_medical_records.patient_id → patients.id` | 病历属于患者；患者可有多份 | 否 | 有 |
| `financial_records.patient_id → patients.id` | 收费主记录属于患者；不要假定患者只能有一条收费主记录 | 否 | 有 |
| `financial_items.financial_record_id → financial_records.id` | 收费明细属于收费主记录 | 否 | 有 |
| `purchase_items.purchase_record_id → purchase_records.id` | 采购明细属于采购单 | 是 | 无；代码维护业务归属 |
| `purchase_items.material_id → materials.id` | 采购明细可关联材料目录 | 是 | 无；语义引用 |

```mermaid
flowchart LR
  P["patients：患者"] --> A["appointments：预约"]
  P --> PM["patient_materials：患者材料资料组"]
  PM --> MI["material_images：患者材料图片"]
  P --> MR["patient_medical_records：实际病历"]
  P --> F["financial_records：收费主记录"]
  F --> FI["financial_items：收费明细"]
  PR["purchase_records：采购单"] -.-> PI["purchase_items：采购明细"]
  M["materials：材料目录"] -.-> PI
```

图中方向为父记录到子记录；实线对应上表已核对的真实外键，虚线对应代码维护的业务引用。图只展示核心 ID 关系，不能解释为数据库配置了自动级联删除。

其它没有声明为真实外键的业务关系：

- `medical_record_templates.parent_name` 按同一 `category` 下父分类的 `name` 建立层级，是名称关系，不是 `parent_id` 外键。根项按现有 `templateParentNameMeansRoot` 规则识别；同名父项有歧义时不能随意归属。
- `patient_medical_records` 没有 `template_id`。模板用于辅助填写，实际病历保存自己的文字内容；不能将模板改名／删除当成患者历史病历的级联更新／删除。
- `ai_provider_settings.account_user_id` 对应 `users.id`，`database_uuid` 对应当前主库身份；当前没有这两项的数据库外键。账号版配置使用固定账号槽位，不能仅凭 `device_id` 字段名认为配置仍只允许原设备使用；旧版本解密兼容由配置仓库处理。
- 患者／采购记录中的 `doctor`、病历中的医生文字不是 `users.id` 外键；供应商也是文字，不应编造供应商 ID 表或用相同文字代替 ID 关联。

## 4．删除、历史数据和汇总边界

以下是当前新版业务命令的行为，不是数据库自动级联规则。修改时须同时检查两端及独立库实现。

| 操作 | 当前业务处理 |
| --- | --- |
| 删除患者 | 按既有语义删除该患者的材料资料组及图片、收费主记录及明细、预约和病历，然后删除患者；新版核对关联成员、权限和版本，在事务中处理并登记同步变化 |
| 删除患者材料资料组 | 删除该组患者材料图片，再删除资料组；不操作 `materials` 材料目录 |
| 删除收费主记录／采购单 | 删除所属明细及主记录；不能只删除主记录留下明细 |
| 删除收费／采购明细 | 剩余明细存在时重算对应主记录汇总；删除最后一条时同步删除所属主记录，保持事务和回滚保护 |
| 删除材料目录记录 | 新版材料删除命令只删除该目录行；不级联删除历史采购明细，不删除患者材料或图片。采购的目录引用可能因此悬空，应使用明细自身保存的名称、单位、价格展示历史内容 |
| 删除病历分类模板 | 当前分类命令按同类别的名称层级核对并处理子选项；不删除患者病历 |

特别注意：

- 历史就诊日期、牙位、治疗文字和创建医生只允许在患者管理中被用户明确修改；追加就诊、拍照录入、只改基本资料或其他业务字段不能附带覆盖旧历史。合法旧日期格式必须兼容读取，未编辑字段保留原值，不能为统一格式批量写回；真正损坏或缺失的必填日期不能补成当前时间后保存；AI 同日满位不能替换已有十字，同患者多日期必须累计追加，提交前检查历史完整性。
- 编辑病历必须保留原 `created_at`、`created_by_doctor`；编辑预约时 `cost` 的 NULL 表示未填写，与明确填写的 0 不同。汇总数量／金额及 `updated_at` 可以按既有业务命令更新，不能因此改写旧明细、原就诊日期或创建信息。
- `material_images.material_id` 为 NULL 的历史图片允许读取；依赖患者材料父记录的保存及关联删除应给出“未关联患者材料”的明确错误，不能补成 `0`、随意关联或自动删除图片。
- 表允许 NULL 不代表常规业务表单允许创建无主单明细。采购正常录入仍按主单和明细的聚合命令执行；历史异常数据不能凭推测强行修复。
- `patients.total_cost` 不能直接当成收费明细实收金额之和。新版收费命令明确不顺带覆盖患者该字段；采购主单金额与数量由采购明细汇总。
- 预约日期和时间可能分列存储于 `appointment_date`、`appointment_time`；不得读成零点后覆盖原时间。
- Android AI 患者录入中，纸质就诊表年龄栏明确未填写时，新患者 `age` 默认写入 `0`，表示年龄未填写，不要求用户补充“改为 0”；关联已有患者时保留原年龄。原始识别和续行仍保留空年龄；字迹不清或非空但格式无效时仍需确认，不能当作空白猜成 `0`。

## 5．主库协议、维护和历史表

这 6 张表不在 14 张业务表清单中，但与之合计构成该次正式库的 20 张表。不要把它们当成患者或财务业务表，也不能因不是业务表就随意清空。

| 表 | 主键／标识 | 用途与边界 |
| --- | --- | --- |
| `app_sync_meta` | `singleton_id` | 主库唯一身份、协议／结构版本、全局 revision；`database_uuid` 用于隔离不同主库副本 |
| `app_sync_row_state` | `table_name + record_id` | 每条业务记录的版本和删除状态；记录 ID 必须连同表名解释，业务行缺失与版本索引缺失是两类问题 |
| `app_sync_receipts` | `operation_id` | 同步命令幂等回执及结果；通过设备、操作人和请求哈希判断原操作，不是收费凭证表 |
| `app_schema_migrations` | `migration_id` | 已应用迁移的脚本校验与报告；不是可重复执行迁移的授权 |
| `database_structure_logs` | `id` | 历史结构检查日志；Windows 仍有读取／清理旧库日志的兼容入口，当前诊断还有文件日志，不参与业务行同步 |
| `sync_status` | `id` | 保留的历史同步统计表，含表名、上次同步时间等；本轮未发现两端当前 `lib` 对这张 SQL 表的直接读写。新版游标使用 `app_local_sync_state`，不要凭表名重新接入旧同步机制；本次不删除历史表 |

`app_sync_row_state` 通过表名和记录 ID 形成多表业务引用，不是单表外键。正常业务写入及关联删除必须走新版事务／版本协议。管理员删除“索引存在、业务行缺失”的版本索引，只能走已实现的受控维护操作，不能在通用增量同步里任意清理。

## 6．专属 SQLite 副本的本地协议表

这 10 张表由两端 `ReplicaDatabaseFactory` 定义，属于对应设备和主库的本地工作状态，**不是 MySQL 主库的待复制业务表，也不是可随意删除的展示缓存**。

| 表 | 标识／主要关系 | 用途 |
| --- | --- | --- |
| `app_local_sync_state` | `database_uuid`，另含 `device_id` | 本机副本身份、已拉取 revision、快照完成标记和上次成功时间 |
| `app_local_outbox` | `local_seq`；`operation_id` 唯一 | 待回传命令、操作人、编辑上下文、状态及回执；离线修改不能只保存业务行而漏掉任务 |
| `app_local_dependencies` | `operation_id + depends_on_operation_id` | 任务间先后依赖，避免父记录尚未创建就回传子记录 |
| `app_local_id_map` | `table_name + temporary_id` | 临时 ID 与主库正式 ID 的映射，另有每表正式 ID 唯一约束；重映射不能串表 |
| `app_local_id_allocators` | `table_name` | 分配离线临时记录 ID；临时 ID 不等于正式主库 ID |
| `app_local_row_state` | `table_name + record_id` | 本机掌握的行版本／删除或隔离状态，不等于远端版本索引的完整替代 |
| `app_local_blobs` | `blob_sha256` | 本地任务关联的二进制内容及长度；不是患者材料分组表 |
| `app_local_conflicts` | `operation_id` | 保存编辑基准、本机输入、远端值和解决状态；不是可丢弃的错误日志 |
| `app_local_edit_contexts` | `context_id` | 表单编辑时的行、版本、成员及草稿基准，用于并发冲突判断 |
| `app_local_repairs` | `repair_id` | 整批恢复／重新编辑的阶段、冻结任务和替换映射，保证中断后可继续 |

任务的 `actor_user_id` 对应应用用户，不是数据库连接账号。专属副本按 `database_uuid` 隔离。2026-11-04 起，普通业务默认严格在线：主库确认后才更新副本业务行，连接不可用时只保留输入／操作日志，禁止自动先改副本再回传。只有用户在当前账号、主库、本次运行会话中明确开启应急离线录入时，才允许已支持的手动离线业务变更与任务在同一事务中保存；重启、登出、切库或恢复联网均终止新增离线写入授权。Android AI 拍照录入始终只允许在线写入。独立 SQLite 模式没有向 MySQL 补写的旧链。

新操作在本地 `app_local_outbox.payload_json` 的外层标明 `write_policy`（`strict_online`／`emergency_offline`），不改变业务载荷、协议哈希或表结构。启动恢复不应用尚未确认的在线命令；主库成功回执与副本应用分开保存。升级前来源未知的任务只读核对原回执，有可信回执则补副本，没有回执则保留待人工核对，不自动执行未获授权的旧业务写入。具体规则及验收限制见 [整改方案](mysql_online_write_remediation_plan_2026_11_04.md) 。

独立 SQLite 的历史文件不保证拥有全部 14 张业务表或本地协议表；不能自动补建成 MySQL 专属副本。`sqlite_sequence` 等 SQLite 内部表不属于业务实体。隔离测试使用的 SQLite 替身主库可能包含 `app_sync_*` 协议表，不能据此把真实设备独立库当成主库副本。

同步维护页的“初始化本机副本”是明确确认后的例外操作：从空文件按当前 MySQL 快照重建，不回传旧任务，丢弃原副本的未上传修改、冲突和编辑／恢复草稿；先校验新副本，再关闭会话并替换、清理旧文件。此操作不清空或改写 MySQL 的协议表、回执及业务数据，不触及独立 SQLite；普通“重新下载副本”继续受待回传／恢复保护。两端行为与中断恢复见 [本机副本初始化](mysql_replica_initialization.md) 。

## 7．代码依据与维护方式

- [同步业务结构清单](migrations/mysql_primary_sync_v1/schema_manifest.json) ：业务字段、主键、可空性、语义引用及外键定义。
- 两端运行时内嵌清单：[Windows](../windows_app/lib/services/data_sync/schema_manifest_data.dart) 、[Android](../android_app/lib/services/data_sync/schema_manifest_data.dart) 。
- 两端聚合命令及关联删除：[Windows](../windows_app/lib/services/data_sync/command_applier.dart) 、[Android](../android_app/lib/services/data_sync/command_applier.dart) 。
- 两端副本工厂及本地表：[Windows](../windows_app/lib/services/data_sync/replica_database_factory.dart) 、[Android](../android_app/lib/services/data_sync/replica_database_factory.dart) 。
- [AI 账号配置仓库](../android_app/lib/features/ai_assistant/services/ai_settings_repository.dart) 、[常用临床文本模板服务](../windows_app/lib/services/medical_template_service.dart) 。
- [结构与实库审核](data_source_schema_and_legacy_code_audit_2026_10_22.md) 、[代码适配复查](data_source_code_alignment_review_2026_10_23.md) 。

以后新增表或改变业务含义、关联、可空性、删除规则、同步归属时，更新本文件及必要的结构／测试；AGENTS.md 只保留关键易错关系和阅读索引。本文件与真实目标或代码不符时，先报告差异并核对，不擅自重命名字段、创建外键、迁移或修复生产数据。
