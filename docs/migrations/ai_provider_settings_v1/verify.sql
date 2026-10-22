-- 只读核对。不写入、不改数据。
-- 期望：表存在，13 列，密文列存在，没有 api_key 明文列。

SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND table_name = 'ai_provider_settings'
ORDER BY ordinal_position;

SELECT COUNT(*) AS secret_plaintext_columns
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND table_name = 'ai_provider_settings'
  AND column_name IN ('api_key', 'key', 'secret');

SELECT index_name, non_unique
FROM information_schema.statistics
WHERE table_schema = DATABASE()
  AND table_name = 'ai_provider_settings'
  AND index_name = 'uk_ai_provider_account_device';
