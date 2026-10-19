-- Read-only preflight for mysql_primary_sync_v1.
-- Do not add statements that modify data. Supply the target explicitly.

SELECT VERSION() AS server_version;
SELECT @@transaction_isolation AS transaction_isolation;
SELECT @@character_set_server AS character_set_server;
SELECT @@collation_server AS collation_server;
SELECT @@time_zone AS time_zone;
SELECT @@max_allowed_packet AS max_allowed_packet;

SELECT table_name, engine, table_collation
FROM information_schema.tables
WHERE table_schema = DATABASE()
ORDER BY table_name;

SELECT table_name, column_name, column_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = DATABASE()
ORDER BY table_name, ordinal_position;
