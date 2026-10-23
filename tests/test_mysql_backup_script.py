"""离线回归：不连接 MySQL，不读取真实路径配置写文件。"""
import datetime
import decimal
import fcntl
import gzip
import hashlib
import io
import json
import logging
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import MagicMock, patch


MODULE = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'mysql_backup_script.py'),
                       run_name='backup_test')
Backup = MODULE['MySQLBackup']
BackupError = MODULE['BackupError']
sql_value = MODULE['sql_value']


class BackupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.backup = Backup({'database': 'test_fixture'}, {
            'backup_dir': str(self.root / 'archives'),
            'log_dir': str(self.root / 'logs'), 'retention_days': 15,
        })
        self.backup.logger.addHandler(logging.NullHandler())

    def test_values_preserve_binary_unicode_decimal_and_time(self):
        self.assertEqual(sql_value(b'\x00\xff\x27\x5c'), "X'00ff275c'")
        self.assertEqual(sql_value(b''), "X''")
        self.assertEqual(sql_value(None), 'NULL')
        self.assertEqual(sql_value(decimal.Decimal('1234567890.123456')), '1234567890.123456')
        self.assertEqual(sql_value("中文'\\\n\x00"), "'中文\\'\\\\\\n\\0'")
        self.assertEqual(sql_value(datetime.timedelta(microseconds=-1)), "'-00:00:00.000001'")
        self.assertEqual(sql_value(datetime.timedelta(hours=120)), "'120:00:00.000000'")
        self.assertEqual(sql_value(datetime.datetime(2026, 10, 22, 12, 0, 0, 123)),
                         "'2026-10-22 12:00:00.000123'")
        for value in (float('nan'), float('inf'), decimal.Decimal('NaN'), object()):
            with self.assertRaises(BackupError):
                sql_value(value)

    def test_identifier_escaping(self):
        self.assertEqual(MODULE['identifier']('a`b'), '`a``b`')

    def mock_export(self, output):
        output.write('CREATE TABLE `sample` (`id` int);\n-- BACKUP COMPLETE\n')
        self.backup.report['tables']['sample'] = {'rows': 0}
        self.backup.report['database'] = 'test_fixture'

    def test_success_publishes_complete_manifest_and_matching_checksum(self):
        with patch.object(self.backup, 'export', side_effect=self.mock_export), \
                patch('pymysql.connect') as connect:
            self.assertTrue(self.backup.backup_database())
        connect.return_value.close.assert_called_once()
        manifest_path = next((self.root / 'archives').glob('*/*.manifest.json'))
        manifest = json.loads(manifest_path.read_text())
        archive = manifest_path.parent / manifest['archive']
        self.assertEqual(manifest['status'], 'complete')
        self.assertEqual(hashlib.sha256(archive.read_bytes()).hexdigest(), manifest['sha256'])
        self.assertTrue(gzip.decompress(archive.read_bytes()).endswith(b'-- BACKUP COMPLETE\n'))
        self.assertEqual(len(list(manifest_path.parent.glob('*.sha256'))), 1)
        self.assertFalse(list(manifest_path.parent.glob('*.partial')))

    def test_export_failure_never_publishes_success_or_cleans_history(self):
        for error in (OSError(28, 'synthetic disk full'), RuntimeError('synthetic connection lost')):
            with self.subTest(error=type(error).__name__), \
                    patch.object(self.backup, 'export', side_effect=error), \
                    patch.object(self.backup, 'cleanup_old_backups') as cleanup, \
                    patch('pymysql.connect'):
                self.assertFalse(self.backup.backup_database())
                cleanup.assert_not_called()
        self.assertFalse(list((self.root / 'archives').glob('*/*.manifest.json')))

    def test_corrupt_or_incomplete_gzip_rejected(self):
        path = self.root / 'bad.gz'
        path.write_bytes(gzip.compress(b'-- incomplete\n'))
        with self.assertRaises(BackupError):
            self.backup.verify_archive(path)
        path.write_bytes(gzip.compress(b'-- BACKUP COMPLETE\n')[:-5])
        with self.assertRaises(EOFError):
            self.backup.verify_archive(path)

    def test_manifest_write_failure_does_not_publish_archive(self):
        real_write = Path.write_text

        def write(path, *args, **kwargs):
            if path.name.endswith('.json.partial'):
                raise OSError(28, 'synthetic disk full')
            return real_write(path, *args, **kwargs)

        with patch.object(self.backup, 'export', side_effect=self.mock_export), \
                patch('pymysql.connect'), patch.object(Path, 'write_text', write), \
                patch.object(self.backup, 'cleanup_old_backups') as cleanup:
            self.assertFalse(self.backup.backup_database())
            cleanup.assert_not_called()
        self.assertFalse(list((self.root / 'archives').glob('*/*.sql.gz')))

    def test_duplicate_task_is_rejected_before_connecting(self):
        root = self.root / 'archives'
        root.mkdir()
        with (root / '.mysql_full_backup.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with patch('pymysql.connect') as connect:
                self.assertFalse(self.backup.backup_database())
                connect.assert_not_called()

    def test_timeout_and_structure_only_configuration_rejected(self):
        self.backup.started -= self.backup.MAX_SECONDS + 1
        with self.assertRaises(BackupError):
            self.backup.check_deadline()
        self.backup.backup_config['include_data'] = False
        with patch('pymysql.connect') as connect:
            self.assertFalse(self.backup.backup_database())
            connect.assert_not_called()

    def test_cleanup_only_removes_owned_complete_sets(self):
        day = self.root / 'archives' / '2000-01-01'
        day.mkdir(parents=True)
        base = 'test_fixture_full_20000101_000000_000000'
        manifest = day / (base + '.manifest.json')
        archive = day / (base + '.sql.gz')
        checksum = day / (base + '.sha256')
        archive.write_bytes(b'fixture')
        checksum.write_text('fixture')
        manifest.write_text(json.dumps({'format': Backup.FORMAT, 'status': 'complete',
            'database': 'test_fixture', 'archive': archive.name,
            'completed_at': '2000-01-01T00:00:00+00:00'}))
        unrelated = day / 'important.sql'
        unrelated.write_text('keep')
        unfinished = day / 'unfinished.sql.gz.partial'
        unfinished.write_text('keep')
        self.backup.cleanup_old_backups(manifest)
        self.assertTrue(archive.exists(), 'current backup is protected')
        self.backup.cleanup_old_backups(self.root / 'current.manifest.json')
        self.assertFalse(archive.exists())
        self.assertFalse(manifest.exists())
        self.assertTrue(unrelated.exists())
        self.assertTrue(unfinished.exists())

    def test_streaming_export_skips_generated_but_keeps_default_generated(self):
        self.backup.source_mode = ''
        self.backup.connection = MagicMock()
        cursor = self.backup.connection.cursor.return_value
        cursor.__iter__.return_value = iter([(0, b'\x00\xff')])
        columns = [dict(Field='id', Extra='DEFAULT_GENERATED', Type='int'),
                   dict(Field='image', Extra='', Type='blob'),
                   dict(Field='computed', Extra='STORED GENERATED', Type='int')]
        with patch.object(self.backup, 'definition', return_value=({}, 'CREATE TABLE `sample` (`id` int)')), \
                patch.object(self.backup, 'query', return_value=columns):
            output = io.StringIO()
            self.backup.export_table(output, 'sample')
        cursor.execute.assert_called_once_with('SELECT `id`, `image` FROM `sample`')
        self.assertIn("VALUES (0, X'00ff');", output.getvalue())
        self.assertEqual(self.backup.report['tables']['sample']['rows'], 1)

    def test_query_failure_is_not_an_empty_table(self):
        self.backup.source_mode = ''
        with patch.object(self.backup, 'definition', side_effect=RuntimeError('fixture')):
            with self.assertRaises(RuntimeError):
                self.backup.export_table(io.StringIO(), 'sample')
        self.assertEqual(self.backup.report['tables'], {})

    def test_nontransactional_table_is_rejected_before_dump(self):
        self.backup.connection = MagicMock()
        queries = [{'version': '5.7', 'sql_mode': ''}], [{'DEFAULT_CHARACTER_SET_NAME': 'utf8mb4'}]
        with patch.object(self.backup, 'check_privileges'), \
                patch.object(self.backup, 'query', side_effect=queries), \
                patch.object(self.backup, 'inventory', return_value={
                    'tables': [{'TABLE_NAME': 'legacy', 'TABLE_TYPE': 'BASE TABLE', 'ENGINE': 'MyISAM'}]}):
            with self.assertRaises(BackupError):
                self.backup.export(io.StringIO())

    def test_object_definition_uses_delimiter_and_preserves_mode(self):
        self.backup.source_mode = ''
        ddl = "CREATE PROCEDURE `p`() BEGIN SELECT 1; SELECT ';;BACKUP_END;;'; END"
        with patch.object(self.backup, 'definition', return_value=({'sql_mode': 'ANSI_QUOTES'}, ddl)):
            output = io.StringIO()
            self.backup.write_object(output, 'PROCEDURE', 'p')
        self.assertIn('DELIMITER ;;BACKUP_END;;_', output.getvalue())
        self.assertIn("sql_mode='ANSI_QUOTES'", output.getvalue())
        self.assertIn(ddl, output.getvalue())

    def test_permissions_fail_closed_without_full_visibility(self):
        with patch.object(self.backup, 'query', side_effect=[[{'account': 'fixture@localhost'}], [], []]):
            with self.assertRaises(BackupError):
                self.backup.check_privileges()

    def test_main_reports_failure_with_nonzero_status(self):
        with patch.object(Backup, 'backup_database', return_value=False), patch('os.umask'):
            self.assertEqual(MODULE['main'](), 1)


if __name__ == '__main__':
    unittest.main()
