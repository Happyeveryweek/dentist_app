-- Read-only verification after baseline. Do not repair from this script.

SELECT COUNT(*) AS meta_rows FROM app_sync_meta WHERE singleton_id = 1;

SELECT table_name, COUNT(*) AS state_rows
FROM app_sync_row_state
GROUP BY table_name
ORDER BY table_name;

SELECT outcome, COUNT(*) AS receipt_rows
FROM app_sync_receipts
GROUP BY outcome;

SELECT COUNT(*) AS revision_above_current
FROM app_sync_row_state
WHERE revision > (SELECT current_revision FROM app_sync_meta WHERE singleton_id = 1);

SELECT COUNT(*) AS illegal_outcome
FROM app_sync_receipts
WHERE outcome NOT IN ('committed', 'cancelled');
