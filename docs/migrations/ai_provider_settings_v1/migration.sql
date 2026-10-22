-- AI 助手配置表。只保存服务地址、模型标识和 API Key 密文。
-- 本脚本不会由应用自动执行。确认后再在目标库手工执行。
-- 不要把明文 Key 写入本表或本脚本。

CREATE TABLE IF NOT EXISTS ai_provider_settings (
  id INT(11) NOT NULL AUTO_INCREMENT,
  account_user_id INT(11) NOT NULL,
  device_id CHAR(32) NOT NULL,
  database_uuid CHAR(32) NOT NULL,
  provider_name VARCHAR(32) NOT NULL,
  base_url VARCHAR(255) NOT NULL,
  model_id VARCHAR(64) NOT NULL,
  key_ciphertext TEXT NOT NULL,
  key_nonce VARCHAR(64) NOT NULL,
  encryption_version INT(11) NOT NULL,
  key_hint VARCHAR(8) NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_ai_provider_account_device (account_user_id, device_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
