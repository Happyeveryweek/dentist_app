# P8 真实切换执行单

状态：主人已明确授权完成简化方案第 1、2 步，并说明已有正式库备份、不再重复备份。正式 MySQL 初始化、Windows 调试目录和 Android Studio 模拟器的正式配置及完整副本已落盘；应用尚未从最新源码重新启动，人工验收未执行。

## 目标

- 正式库：`dental_clinic`；UUID：`05f04bb2a04fc8b6f7c874ea2fd06040`。测试库与专用恢复库未改。
- 权威来源：主人确认正式 MySQL 最新，忽略测试电脑旧 SQLite，不做两库合并及历史差异处理。
- 备份：使用主人已有备份，本轮未创建新备份，也未进行覆盖恢复。
- Android 目标：主人指定当前 Android Studio 模拟器 `emulator-5554`，包名 `com.example.dentist_app`。
- 原客户端不可继续用旧协议录入；应用需停止后从最新 `main.dart` 重新运行，热重载不足以启用本次配置。

## 已执行

- 新增 4 张协议表：`app_sync_meta`、`app_sync_row_state`、`app_sync_receipts`、`app_schema_migrations`。
- 新增空表 `clinical_text_templates`；默认文本模板由主人在新版界面点击初始化，不导入旧 JSON。
- 在业务表 READ 锁保护下，将现有 13 张业务表的全部记录登记为 `revision=1`，并写入主库元数据与迁移记录。未 UPDATE、DELETE、重编号原业务记录，未修改原业务列。
- 按同一初始版本生成两个独立设备 ID 的完整 SQLite 副本；按现有 manifest 和本地协议 DDL 建库，逐字段核对导入结果，检查本地完整性与外键后才发布。
- Windows 配置：`windows_app/build/windows/x64/runner/Debug/data/config/sync_profile_v2.json`；副本：同级 data 下 `mysql_cache/<database_uuid>/cache_v1.sqlite`。仅此调试目录已配置，其他安装目录未改。
- Android 配置：应用私有 `files/config/sync_profile_v2.json`；副本：`files/mysql_cache/<database_uuid>/cache_v1.sqlite`。已逐字节核对传输内容，两端设备 ID 不同。
- 新配置不包含密码。Windows 沿用已有 SharedPreferences 凭据；模拟器旧加密配置的目标及密码已在内存中核对与正式库一致。新版 Android 首次启动仅在目标主机、端口、库名、用户名均匹配且安全存储尚无凭据时，将已有密码迁入安全存储。
- 原 SQLite、JSON、旧配置和所有既有备份保留。执行记录见 [正式切换记录](verification/mysql_primary_p8_activation.json) 。

## 已知结构差异

- 正式库 `users` 的部分文本／日期／JSON 列历史上为 `LONGTEXT`，manifest 定义为 VARCHAR、TEXT、DATETIME 或 JSON；`purchase_items.created_at/updated_at` 实际为 DATETIME，manifest 定义为 VARCHAR。
- 本轮保留这些原列，数据值符合现有行编码要求；严格结构检测仍会报告上述历史类型差异，不能把报告描述成零差异。未自动 ALTER 业务表。

## 待主人手测

- Windows 使用普通 `main.dart`；`main_sync_test.dart` 仍固定连接测试库，不是正式启动入口。
- Android 停止当前进程后从最新 `main.dart` 重新运行，使新增配置及安全存储迁移逻辑生效。当前已安装的旧进程不会被本次落盘操作自动切换。
- 登录后确认患者、收费、采购、材料、病历和图片可读，再测试在线新增、离线录入及恢复回传。
- 本轮按主人要求未运行 Flutter 静态检查或测试，未启动应用、构建或安装 APK；以上迁移及副本文件核对不代表实际页面或业务回传验收通过。

## 风险

- 旧版本客户端会绕过版本索引。
- 恢复后的库即使版本没有倒退，也不能沿用旧 `database_uuid`。
- 仅本次配置的 Windows 调试目录及模拟器具有正式 v2 配置，其他设备／安装目录需要各自配置，不复制设备 ID。
