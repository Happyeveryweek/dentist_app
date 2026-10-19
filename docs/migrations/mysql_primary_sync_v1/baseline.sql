-- DML baseline. Run only after DDL comparison, a consistent backup,
-- and an explicit confirmation. It registers existing business rows.
-- It must not UPDATE the 12 existing business tables.

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'users', id, 1, 0 FROM users;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'patients', id, 1, 0 FROM patients;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'materials', id, 1, 0 FROM materials;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'purchase_records', id, 1, 0 FROM purchase_records;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'financial_records', id, 1, 0 FROM financial_records;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'patient_materials', id, 1, 0 FROM patient_materials;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'appointments', id, 1, 0 FROM appointments;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'patient_medical_records', id, 1, 0 FROM patient_medical_records;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'medical_record_templates', id, 1, 0 FROM medical_record_templates;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'clinical_text_templates', id, 1, 0 FROM clinical_text_templates;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'purchase_items', id, 1, 0 FROM purchase_items;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'financial_items', id, 1, 0 FROM financial_items;

INSERT INTO app_sync_row_state (table_name, record_id, revision, is_deleted)
SELECT 'material_images', id, 1, 0 FROM material_images;

INSERT INTO app_sync_meta (
  singleton_id, database_uuid, protocol_version, schema_version,
  current_revision, activated_at
) VALUES (
  1, :database_uuid, 1, 1, 1, UTC_TIMESTAMP()
);
