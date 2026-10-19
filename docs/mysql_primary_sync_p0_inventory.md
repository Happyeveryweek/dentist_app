# P0 盘点

日期：2026-10-18。依据：实施方案 1.2。代码基线：`82b0ebf`。本次开始前工作区已有未提交的 `ROADMAP.md` 和未跟踪的实施方案，均未回滚。

## 真实环境

未连接 NAS、本机业务 MySQL、旧 SQLite、模板 JSON 或现有配置。下列项目没有真实数据证据：

- MySQL 版本、引擎、字符集、时区、权限、隔离级别、`max_allowed_packet`
- 业务表行数、ID 范围、孤儿行、图片 SHA-256
- SQLite 与 MySQL 的逐行差异
- 模板 JSON 的记录数和文件哈希
- 当前模块数据源的实际值和仍在运行的旧客户端
- 一致性备份的恢复演练

没有指定隔离库，迁移工具只做脚本 dry-run，不连接 `localhost`。

## 代码侧写入口

Windows 公开写入口包括患者、预约、财务、采购、材料、病历、模板和用户 Provider。财务表单仍会先 `addFinancialRecord` 再 `addFinancialItem`。Android 财务、采购、材料和用户也有各自的数据源写入。这些入口还没有全部改成方案里的聚合命令。

已退出运行路径：

- Windows `deleteMaterialsMissingLocally`、`deleteMedicalRecordsMissingLocally` 直接抛出 `delete_missing_locally_retired`，调用方不再按本地缺失删除远端。
- Android `SyncManager.performSync` 不再清空 SQLite，也不再整表覆盖，固定返回失败。
- Windows 采购初始化在 MySQL 模式下不再调用 `addDoctorFieldToMySQL`。

尚未逐项关闭的隐式 DDL 包括两端 `ensureTablesExist`、Android `DatabaseHelper` 建库回调、财务建表、结构检测和用户角色修复。独立 SQLite 的原初始化仍保留。

## 依赖

两端已有 `mysql1`、`sqflite`、`crypto`、`image`。没有新增依赖。Windows 测试使用已有的 `sqflite_common_ffi`。Android 工程没有这个包，所以 Android 的 VM 测试没有打开真实 SQLite。
