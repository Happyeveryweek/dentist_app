# mysql_primary_sync_v1

这个目录是 MySQL 主库协议的迁移包。默认只允许 dry-run。

## 文件

- `schema_manifest.json`：业务列、空值、精度和关系。不含数据、地址或密码。
- `preflight.sql`：只读查看版本、字符集、时区和列定义。
- `migration.sql`：新增 4 张协议表和 `clinical_text_templates`。不使用 `IF NOT EXISTS`。执行前要逐项对比已经存在的对象。
- `baseline.sql`：给已有业务行登记 `revision=1`，并写入单行 `app_sync_meta`。不更新原业务行。
- `verify.sql`：核对元数据、版本和回执结果。

## 不能直接做的事

未拿到单独确认前，不要对 NAS 或现有业务库执行这些语句，也不要把 `:database_uuid` 换成生产值后自动运行。`SchemaMigrationService.executeAgainstRealDatabase` 会拒绝执行。

隔离库验证时必须显式给出测试库身份。脚本不包含主机、账户、密码或本机路径。

## 备份

SQLite 有 WAL 时使用 `VACUUM INTO` 或 SQLite backup API。不要只复制主文件。MySQL 备份需要包含结构和 BLOB。恢复前先看 `RestoreGuard`：没有确认过的恢复计划、旧业务备份、跨设备缓存都不能写入目标。
