-- DDL for mysql_primary_sync_v1.
-- The runner must compare each existing object with this definition first.
-- Do not wrap these statements in a transaction. MySQL DDL can implicit-commit.
-- This file is not an authorization to execute against a real database.

CREATE TABLE app_sync_meta (
  singleton_id TINYINT NOT NULL PRIMARY KEY,
  database_uuid CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  protocol_version INT NOT NULL,
  schema_version INT NOT NULL,
  current_revision BIGINT NOT NULL,
  activated_at DATETIME NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_sync_row_state (
  table_name VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  record_id BIGINT NOT NULL,
  revision BIGINT NOT NULL,
  is_deleted TINYINT NOT NULL,
  PRIMARY KEY (table_name, record_id),
  KEY idx_app_sync_revision (revision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_sync_receipts (
  operation_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  device_id CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  actor_user_id INT NOT NULL,
  protocol_version INT NOT NULL,
  payload_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  outcome VARCHAR(16) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  decision_revision BIGINT NOT NULL,
  result_json LONGTEXT NOT NULL,
  decided_at DATETIME NOT NULL,
  KEY idx_app_sync_device (device_id, decision_revision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE app_schema_migrations (
  migration_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  script_sha256 CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  applied_at DATETIME NOT NULL,
  report_json LONGTEXT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE clinical_text_templates (
  id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  template_type VARCHAR(16) NOT NULL,
  title VARCHAR(255) NOT NULL,
  content LONGTEXT NOT NULL,
  sort_order INT NOT NULL DEFAULT 0,
  legacy_source_key CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  UNIQUE KEY uk_clinical_legacy_source (legacy_source_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
