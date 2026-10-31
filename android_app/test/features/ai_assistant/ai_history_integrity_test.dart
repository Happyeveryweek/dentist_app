import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test(
    'audit: same patient on two dates must retain both appended visits',
    () async {
      final (session, root) = await _openAuditSession();
      try {
        final baseline = jsonEncode({
          'date-0': '2025-11-06',
          'chart1-note-0': '旧记录',
        });
        final id = await session.saveAggregate(
          type: CommandType.patientSave,
          fields: replicaFields(
            session,
            'patients',
            Patient(
              name: '审计测试患者',
              gender: '男',
              age: 40,
              phone: '',
              firstVisitDate: DateTime(2025, 11, 6),
              dentalCondition: baseline,
            ).toMap(),
          ),
        );
        final initial = await session.readPatient(id);
        final candidate = PatientCandidate(
          id: id,
          name: '审计测试患者',
          gender: '男',
          age: 40,
          revision: initial?['_sync_revision'] as int?,
        );
        final rows = [
          const PaperRow(
            imageId: 'audit-image',
            rowIndex: 1,
            name: '审计测试患者',
            visitDate: '2026-10-30',
            visitItem: '新记录甲',
          ),
          const PaperRow(
            imageId: 'audit-image',
            rowIndex: 2,
            name: '审计测试患者',
            visitDate: '2026-10-31',
            visitItem: '新记录乙',
          ),
        ];
        final draft = buildPatientDraft(
          scoped: applyVisitScope(
            rows: rows,
            scope: VisitScope(
              anchorDate: DateTime(2026, 10, 31),
              allDates: true,
            ),
          ),
          scopes: const {AiScope.patient},
          visitScope: VisitScope(
            anchorDate: DateTime(2026, 10, 31),
            allDates: true,
          ),
          matchOf: (_) => PatientMatch(MatchKind.unique, [candidate], '唯一患者'),
          dentalJsonOf: (_) => baseline,
          existingCharges: const [],
          existingAppointments: const [],
        );
        final result = await submitEntryDraft(
          session: session,
          actor: const ClinicActor(userId: 1, role: 'admin', doctor: '审计医生'),
          draft: draft,
          plan: planSubmit(
            draft,
            shownVersion: draft.version,
            displayed: true,
            partial: true,
          ),
          persist: () async {},
          lookupPatients: (_) async => [candidate],
        );
        final stored = await session.readPatient(id);
        final notes =
            parseDentalCondition(
              stored?['dental_condition'] as String?,
            ).expand((v) => v.charts).map((c) => c.treatment).toList();
        expect(
          notes,
          containsAll(['旧记录', '新记录甲', '新记录乙']),
          reason: result.map((x) => '${x.label}:${x.state}').join(','),
        );
        await submitEntryDraft(
          session: session,
          actor: const ClinicActor(userId: 1, role: 'admin', doctor: '审计医生'),
          draft: draft,
          plan: planSubmit(
            draft,
            shownVersion: draft.version,
            displayed: true,
            partial: true,
          ),
          persist: () async {},
          lookupPatients: (_) async => [candidate],
        );
        expect(
          (await session.readPatient(id))?['dental_condition'],
          stored?['dental_condition'],
          reason: '重试同一批操作必须沿用原回执，不重复追加或覆盖',
        );
      } finally {
        await session.close();
        await SyncRuntime.instance.releaseSession();
        await root.delete(recursive: true);
      }
    },
  );
  test('手工仅修改基本字段时保留旧牙位、日期、NULL 和原始资料格式', () async {
    final (session, root) = await _openAuditSession();
    try {
      final legacy = jsonEncode({
        'date-0': '2022/7/27 00:00:00',
        'chart1-top-right-0': '123',
        'chart1-note-0': '烤瓷',
      });
      final fields = replicaFields(
        session,
        'patients',
        Patient(
          name: '保留旧史',
          gender: '男',
          age: 40,
          phone: '13800138000',
          firstVisitDate: DateTime(2022, 7, 27),
          dentalCondition: legacy,
        ).toMap(),
      );
      fields['gender'] = 'nan';
      fields['identification_number'] = '';
      final id = await session.saveAggregate(
        type: CommandType.patientSave,
        fields: fields,
      );
      final before = await session.readPatient(id);
      final patient = Patient.fromMap(Map<String, dynamic>.from(before!));
      patient.address = '本次手工修改';
      await ReplicaPatientDataSource(
        session,
      ).updatePatient(patient, changedFields: {'address': patient.address});
      final after = await session.readPatient(id);
      for (final entry in before.entries) {
        if (!{
          'address',
          'address_pinyin',
          'updated_at',
          '_sync_revision',
        }.contains(entry.key)) {
          expect(after?[entry.key], entry.value, reason: entry.key);
        }
      }
    } finally {
      await session.close();
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
  for (final raw in [
    '2025/11/6 00:00:00',
    '2024/3/5 19:29:06.434',
    '2022/3/7 00:00:00',
    '2025/11/10 00:00:00',
  ]) {
    test('audit: preserve legacy dental date $raw', () {
      final expected = raw.split(' ').first.split('/').map(int.parse).toList();
      final before = jsonEncode({
        'date-0': raw,
        'chart1-bottom-right-0': '5',
        'chart1-note-0': '治疗',
      });
      final merged = mergeDentalCrosses(
        existingJson: before,
        date: '2026-10-31',
        incoming: const [ToothCross(topLeft: '7', note: '拔除')],
      );
      final persisted = jsonDecode(merged.json) as Map<String, dynamic>;
      expect(
        persisted['date-0'],
        raw,
        reason: 'AI merge must not change stored history',
      );
      final visits = parseDentalCondition(merged.json);
      final history = visits.singleWhere(
        (v) => v.charts.any((c) => c.treatment == '治疗'),
      );
      expect(
        history.date,
        DateTime(expected[0], expected[1], expected[2]),
        reason: 'History UI and manual save must retain original date',
      );
    });
  }
}

Future<(PatientSyncSession, Directory)> _openAuditSession() async {
  final root = await Directory.systemTemp.createTemp('dental-history-audit-');
  const uuid = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
  const device = 'ffffffffffffffffffffffffffffffff';
  SyncRuntime.instance.configurationRequiresRestart = false;
  final primary = await SqlitePrimaryStore.open(
    path: '${root.path}/primary.sqlite',
    databaseUuid: uuid,
  );
  await primary.ensureActor(1);
  await primary.database.update(
    'users',
    {'password': PasswordService().hashPassword('audit-test-password')},
    where: 'id = ?',
    whereArgs: [1],
  );
  await primary.database.close();
  final config = await Directory('${root.path}/config').create();
  await File('${config.path}/sync_profile_v2.json').writeAsString(
    jsonEncode({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': uuid,
      'device_id': device,
      'actor_user_id': 1,
      'mysql_reconnect_interval_seconds': 300,
      'primary_kind': 'sqlite_surrogate',
      'primary_sqlite_path': '${root.path}/primary.sqlite',
      'data_directory': '${root.path}/data',
    }),
  );
  final session =
      (await SyncSessionFactory.attachFromConfigDirectory(config.path))!;
  await session.recoverAfterAuthentication(1);
  session.markOffline('isolated-audit-only');
  return (session, root);
}
