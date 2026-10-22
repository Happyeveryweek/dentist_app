# ai_provider_settings 迁移

状态：脚本已提供，生产库未执行。

## 做什么

在 MySQL 主库新增 `ai_provider_settings`。表里只放服务地址、模型标识、所属账号、设备、数据库 UUID，以及用本机密钥加密后的 API Key 密文、随机 nonce 和加密版本。不放明文 Key，也不放解密密钥。

应用打开已有本地副本时，会在副本里补这张空表，避免旧缓存因清单新增而无法打开。主库没有这张表，或表还是空的时，完整快照不会用空结果覆盖本机已保存的密文。结构检测仍会报告主库缺少该表，直到本脚本执行成功。

## 风险

- 未执行本脚本时，配置只能留在当前设备的本地副本，不能同步到主库，换设备也不能靠数据库还原出 Key。
- 执行后，其他尚未更新的客户端不认识新命令 `ai_provider_settings.save`，会把这条同步命令判为未知命令。Android 与 Windows 需要同时使用包含该命令的版本。
- 脚本只建表和唯一索引，不插入业务行，不改已有患者、预约、财务、采购或材料。

## 执行

在确认过的目标库、用已有备份之后手工执行 [migration.sql](migration.sql)。不要对未确认的正式库执行。

## 核对

在同一库执行 [verify.sql](verify.sql)。

- 列应为 13 个：`id`、`account_user_id`、`device_id`、`database_uuid`、`provider_name`、`base_url`、`model_id`、`key_ciphertext`、`key_nonce`、`encryption_version`、`key_hint`、`created_at`、`updated_at`。
- `secret_plaintext_columns` 应为 0。
- `uk_ai_provider_account_device` 应存在，且 `non_unique` 为 0。

本轮没有连接业务库，因此上述核对尚未在 MySQL 上执行。
