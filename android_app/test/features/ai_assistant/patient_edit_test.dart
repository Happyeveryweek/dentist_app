import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/patient_draft_edit.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:dentist_app/features/ai_assistant/widgets/patient_edit_sheet.dart';
import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _actor = ClinicActor(userId: 1, role: 'admin', doctor: '测试医生');
const _scopes = {AiScope.patient, AiScope.finance, AiScope.appointment};
const _first = PaperRow(
  imageId: 'img',
  rowIndex: 1,
  name: '患者甲',
  gender: '女',
  visitDate: '2026-10-08',
  visitItem: '卡环',
);
const _second = PaperRow(
  imageId: 'img',
  rowIndex: 2,
  name: '患者乙',
  gender: '男',
  ageText: '79',
  visitDate: '2026-10-08',
  visitItem: '镶牙',
  receivableText: '500',
  receivedText: '500',
  paymentMethod: '微信',
);

EntryDraft _draft(List<PaperRow> rows) {
  final scope = VisitScope(anchorDate: DateTime(2026, 10, 23), allDates: true);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: _scopes,
    visitScope: scope,
    matchOf: (_) => const PatientMatch(MatchKind.none, [], '无同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

class _Store extends AiSessionStore {
  String snapshot = '';
  @override
  Future<void> save(AiSessionDocument doc) async {
    snapshot = jsonEncode(doc.toJson());
  }

  @override
  Future<AiSessionDocument?> load(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async => parseAiSession(snapshot);
}

Future<(AiAssistantController, _Store)> _controller(List<PaperRow> rows) async {
  final root = await Directory.systemTemp.createTemp('ai-patient-edit-');
  const uuid = 'abababababababababababababababab';
  final primary = await SqlitePrimaryStore.open(
    path: '${root.path}/primary.sqlite',
    databaseUuid: uuid,
  );
  await primary.ensureActor(1);
  await primary.database.update('users', {
    'password': PasswordService().hashPassword('test-password'),
  }, where: 'id = 1');
  await primary.database.close();
  final config = await Directory('${root.path}/config').create();
  await File('${config.path}/sync_profile_v2.json').writeAsString(
    jsonEncode({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': uuid,
      'device_id': 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd',
      'actor_user_id': 1,
      'mysql_reconnect_interval_seconds': 300,
      'primary_kind': 'sqlite_surrogate',
      'primary_sqlite_path': '${root.path}/primary.sqlite',
      'data_directory': '${root.path}/data',
    }),
  );
  SyncRuntime.instance.configurationRequiresRestart = false;
  final session =
      (await SyncSessionFactory.attachFromConfigDirectory(config.path))!;
  await session.recoverAfterAuthentication(1);
  session.markOffline('isolated-test');
  final store = _Store();
  final controller =
      AiAssistantController(store: store)
        ..actor = _actor
        ..boundSession = session
        ..document = AiSessionDocument(
          sessionId: 'edit',
          accountUserId: 1,
          databaseUuid: uuid,
          mode: AiSessionMode.patient,
          scopes: _scopes,
          anchorDate: DateTime(2026, 10, 23),
          allDates: true,
          rows: rows,
          draft: _draft(rows)..displayed = true,
        );
  addTearDown(() async {
    controller.dispose();
    await SyncRuntime.instance.releaseSession();
    await root.delete(recursive: true);
  });
  return (controller, store);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('纸面第一行只有就诊项目、下一行500元，收费仅归属第二行；空年龄显示0', () {
    final draft = _draft([_first, _second]);
    final charges = draft.items.where((i) => i.kind == 'charge').toList();
    expect(charges, hasLength(1));
    expect(charges.single.source, 'img 第 2 行');
    expect(charges.single.fields['totalPrice'], 500);
    expect(formatDraftAge(draft.items.first.fields['age']), '0（未填写）');
    expect(draft.items.first.action, DraftAction.create);
    expect(
      () => parseRecognition({
        'rows': [paperRowJson(_first), paperRowJson(_first)],
      }),
      throwsA(isA<RecognitionParseException>()),
    );
  });

  test('人工清空金额、修改姓名、移除预约在模型修订与历史序列化后仍有效', () {
    final edits = <String, Map<String, Object?>>{
      'img#2': {
        'name': '人工姓名',
        'receivableText': null,
        'receivedText': null,
        'removeAppointment': true,
      },
    };
    final document = AiSessionDocument(
      sessionId: 's',
      accountUserId: 1,
      databaseUuid: 'db',
      mode: AiSessionMode.patient,
      scopes: _scopes,
      anchorDate: DateTime(2026),
      patientEdits: edits,
      rows: [_first, _second],
    );
    final loaded = parseAiSession(jsonEncode(document.toJson()))!;
    final revised =
        parseRecognition({
          'rows': [
            paperRowJson(_first),
            {
              ...paperRowJson(_second),
              'name': '模型又改姓名',
              'receivedText': '900',
              'appointmentDate': '2026-10-25',
              'appointmentItem': '复诊',
            },
          ],
        }).rows;
    final effective = applyPatientEdits(revised, loaded.patientEdits);
    expect(effective.last.name, '人工姓名');
    expect(effective.last.appointmentDate, isNull);
    expect(_draft(effective).items.where((i) => i.kind == 'charge'), isEmpty);
  });

  test('控制器删除误识别收费、重开、移除及撤销患者，提交只写最新草稿', () async {
    final (controller, store) = await _controller([
      _first.copyWith(
        receivableText: '500',
        receivedText: '500',
        paymentMethod: '微信',
      ),
      _second,
    ]);
    var doc = controller.document!;
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#1': {'removeCharge': true},
      }),
      isNull,
    );
    expect(doc.draft!.items.where((i) => i.kind == 'charge'), hasLength(1));
    await controller.resume('edit');
    doc = controller.document!;
    expect(doc.patientEdits['img#1']?['removeCharge'], isTrue);
    expect(
      await controller.savePatientEdits('group-2', doc.draft!.version, {
        'img#2': {'removePatient': true},
      }),
      isNull,
    );
    expect(doc.draft!.byLabel('患者 2')!.skipped, isTrue);
    expect(
      await controller.savePatientEdits('group-2', doc.draft!.version, {
        'img#2': {'removePatient': false},
      }),
      isNull,
    );
    expect(doc.draft!.byLabel('患者 2')!.skipped, isFalse);
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#1': {'ageText': '0', 'name': '人工患者甲'},
      }),
      isNull,
    );
    expect(
      parseAiSession(store.snapshot)!.draft!.byLabel('患者 1')!.fields['age'],
      '0',
    );
    await controller.confirm(refresh: () async {});
    final cache = controller.boundSession!.cache;
    final saved = await cache.rawQuery(
      'SELECT p.name, fi.total_price FROM financial_items fi JOIN financial_records fr ON fi.financial_record_id = fr.id JOIN patients p ON p.id = fr.patient_id',
    );
    expect(saved, hasLength(1));
    expect(saved.single['name'], '患者乙');
    expect(saved.single['total_price'], 500);
    final patient =
        (await cache.query(
          'patients',
          where: 'name = ?',
          whereArgs: ['人工患者甲'],
        )).single;
    expect(patient['age'], 0);
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#1': {'name': '不能改'},
      }),
      isNotNull,
    );
  });

  test('旧会话缺少年龄拦截修复；待核实项目锁定，不覆盖原操作输入', () async {
    final (controller, store) = await _controller([_first, _second]);
    final doc = controller.document!;
    final head = doc.draft!.byLabel('患者 1')!;
    head.fields['age'] = null;
    head.action = DraftAction.incomplete;
    head.blockReason = '缺少年龄';
    await store.save(doc);
    await controller.resume('edit');
    final draft = controller.document!.draft!;
    expect(draft.byLabel('患者 1')!.action, DraftAction.create);
    expect(draft.byLabel('患者 1')!.fields['age'], '0');
    final charge = draft.items.firstWhere((i) => i.kind == 'charge');
    charge.operationId = 'uncertain-operation';
    expect(
      await controller.savePatientEdits('group-2', draft.version, {
        'img#2': {'removeCharge': true},
      }),
      contains('不可更改'),
    );
    expect(
      await controller.savePatientEdits('group-2', draft.version, {
        'img#2': {'receivedText': '20'},
      }),
      contains('不可更改'),
    );
    expect(
      await controller.savePatientEdits('group-2', draft.version, {
        'img#2': {'visitItem': '改项目'},
      }),
      contains('不可更改'),
    );
    expect(
      await controller.savePatientEdits('group-2', draft.version - 1, {
        'img#2': {'ageText': '0'},
      }),
      contains('已变化'),
    );
  });

  test('部分成功后移除最后未录入患者仍可撤销，已保存患者不重复，未保存收费可编辑', () async {
    final (controller, _) = await _controller([_first, _second]);
    await controller.submitRecord('group-1', refresh: () async {});
    final doc = controller.document!;
    expect(doc.results, isNotEmpty);
    expect(
      await controller.savePatientEdits('group-2', doc.draft!.version, {
        'img#2': {'removePatient': true},
      }),
      isNull,
    );
    expect(doc.entryCompleted, isFalse);
    expect(
      await controller.savePatientEdits('group-2', doc.draft!.version, {
        'img#2': {'removePatient': false, 'receivedText': '100'},
      }),
      isNull,
    );
    expect(
      doc.draft!.items
          .firstWhere((item) => item.kind == 'charge')
          .fields['totalPrice'],
      100,
    );
    await controller.confirm(refresh: () async {});
    final patients = await controller.boundSession!.cache.query('patients');
    expect(patients, hasLength(2));
    final charges = await controller.boundSession!.cache.query(
      'financial_items',
    );
    expect(charges, hasLength(1));
    expect(charges.single['total_price'], 100);
  });

  test('年龄0与已有年龄分别展示，编辑输入校验拒绝非法金额和无效日期', () {
    final patient = _draft([_first]).items.first;
    patient.fields['patientId'] = 42;
    patient.fields['age'] = null;
    patient.fields['db'] = {'age': 42};
    expect(patientDraftAge(patient), '42 岁');
    expect(formatDraftAge(0), '0（未填写）');
    expect(
      validatePatientPatch({
        'removeCharge': true,
        'receivedText': '看不清',
        'paymentMethod': '银行卡',
      }),
      isNull,
    );
    for (final patch in [
      {'receivedText': '-20'},
      {'receivableText': 'NaN'},
      {'ageText': '20?'},
      {'visitDate': ''},
      {'appointmentDate': 'not-a-date'},
      {'paymentMethod': '猜的'},
      {'name': ''},
    ]) {
      expect(validatePatientPatch(patch), isNotNull);
    }
  });

  test('人工清空治疗内容和支付方式不恢复旧文字；已发起预约的牙位不能通过旧入口更改', () async {
    final row =
        parseRecognition({
          'rows': [
            {
              ...paperRowJson(_second),
              'tooth': {
                'topLeft': '',
                'topRight': '',
                'bottomLeft': '6',
                'bottomRight': '',
                'note': '旧治疗文字',
                'uncertain': false,
              },
              'appointmentDate': '2026-10-25',
              'appointmentItem': '复诊',
            },
          ],
        }).rows.single;
    final (controller, _) = await _controller([row]);
    final doc = controller.document!;
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {'visitItem': null, 'paymentMethod': null},
      }),
      isNull,
    );
    final charge = doc.draft!.items.firstWhere((item) => item.kind == 'charge');
    expect(charge.fields['paymentConfirmedEmpty'], isTrue);
    expect(pendingChecks(charge), isNot(contains('payment')));
    final tooth = doc.draft!.items.firstWhere((item) => item.kind == 'tooth');
    expect(controller.toothRowsOf(tooth).single.tooth!.note, '');
    final appointment = doc.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    appointment.operationId = 'pending-appointment';
    expect(await controller.confirmTooth(tooth), isFalse);
    expect(controller.banner, contains('关联预约已发起保存'));
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {
          'tooth': {'topLeft': '1'},
        },
      }),
      contains('不可更改'),
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('编辑表单 320 宽 $scale 倍字体，删除可撤销，取消不保存，提交直接回传字段', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, Map<String, Object?>>? saved;
      await tester.pumpWidget(
        MaterialApp(
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder:
                              (_) => PatientEditSheet(
                                rows: const [_second],
                                edits: const {},
                                locks: const {},
                                scopes: _scopes,
                                onSave: (patches) async {
                                  saved = patches;
                                  return null;
                                },
                              ),
                        ),
                    child: const Text('编辑'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit-img#2-name')),
        '手动姓名',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('removeCharge-img#2')),
        200,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('removeCharge-img#2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('removeCharge-img#2')));
      await tester.pumpAndSettle();
      expect(find.text('撤销移除'), findsOneWidget);
      await tester.tap(find.text('撤销移除'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('removeCharge-img#2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存草稿'));
      await tester.pumpAndSettle();
      expect(saved?['img#2']?['removeCharge'], isTrue);
      expect(saved?['img#2']?['name'], '手动姓名');
      expect(tester.takeException(), isNull);
      saved = null;
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit-img#2-name')),
        '取消姓名',
      );
      await tester.tap(find.byTooltip('取消编辑'));
      await tester.pumpAndSettle();
      expect(find.text('放弃修改'), findsOneWidget);
      await tester.tap(find.text('放弃'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.text('编辑患者草稿'), findsNothing);
    });
  }

  Future<Future<Map<String, Map<String, Object?>>?> Function()> openSheet(
    WidgetTester tester, {
    List<PaperRow> rows = const [_second],
    Map<String, Map<String, Object?>> edits = const {},
    Map<String, Set<String>> locks = const {},
    bool existing = false,
    String? mrn,
    Object? dbAge,
  }) async {
    Map<String, Map<String, Object?>>? saved;
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder:
                            (_) => PatientEditSheet(
                              rows: rows,
                              edits: edits,
                              locks: locks,
                              scopes: _scopes,
                              patientLabel: '患者 2',
                              existingPatient: existing,
                              medicalRecordNumber: mrn,
                              dbAge: dbAge,
                              onSave: (patches) async {
                                saved = patches;
                                return null;
                              },
                            ),
                      ),
                  child: const Text('编辑'),
                ),
          ),
        ),
      ),
    );
    return () async => saved;
  }

  Finder scrollable() =>
      find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;

  testWidgets('纸上年龄为空时显示空白并提示库中年龄，不保存 0；病历号只读不回传', (tester) async {
    final result = await openSheet(
      tester,
      rows: const [_first],
      existing: true,
      mrn: '1024',
      dbAge: 19,
    );
    await tester.pump();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('患者 2 · 第1行 · 患者甲'), findsOneWidget);
    final age = tester.widget<TextField>(
      find.byKey(const ValueKey('edit-img#1-ageText')),
    );
    expect(age.controller!.text, '');
    expect(age.decoration!.labelText, '年龄');
    expect(age.decoration!.hintText, '留空沿用 19');
    final mrn = find.byKey(const ValueKey('edit-medicalRecordNumber'));
    expect(
      find.descendant(of: mrn, matching: find.text('1024')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mrn, matching: find.byType(EditableText)),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey('edit-img#1-phone')),
      '13800138000',
    );
    await tester.tap(find.text('保存草稿'));
    await tester.pumpAndSettle();
    final saved = (await result())!['img#1']!;
    expect(saved['phone'], '13800138000');
    expect(saved.containsKey('ageText'), isFalse);
    expect(
      saved.keys.any((key) => key.toLowerCase().contains('record')),
      isFalse,
    );
    expect(validatePatientPatch({'medicalRecordNumber': '1'}), isNotNull);
  });

  testWidgets('新患者病历号显示预分配号码；地址空时折叠', (tester) async {
    await openSheet(tester, rows: const [_first], mrn: '1786');
    await tester.pump();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    final mrn = find.byKey(const ValueKey('edit-medicalRecordNumber'));
    expect(
      find.descendant(of: mrn, matching: find.text('1786')),
      findsOneWidget,
    );
    expect(find.text('地址 —— 展开填写（选填）'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-img#1-address')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('edit-address-expand')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-img#1-address')), findsOneWidget);
  });

  testWidgets('添加收费、预约和牙位，移除新增条目，支付方式再点清空', (tester) async {
    final result = await openSheet(tester);
    await tester.pump();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    Future<void> tapKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.scrollUntilVisible(finder, 200, scrollable: scrollable());
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapKey('addCharge-img#2');
    await tapKey('addAppointment-img#2');
    await tapKey('addTooth-img#2');
    String extraKey(String suffix) {
      final key = tester
          .widgetList(find.byType(TextField))
          .map((w) => w.key)
          .whereType<ValueKey<String>>()
          .map((k) => k.value)
          .firstWhere((k) => k.startsWith('extra-') && k.endsWith(suffix));
      return key;
    }

    final receivable = extraKey('-receivableText');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(ValueKey(receivable)),
      200,
      scrollable: scrollable(),
    );
    await tester.ensureVisible(find.byKey(ValueKey(receivable)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ValueKey(receivable)), '80');
    final chargeId = receivable.substring(
      'extra-'.length,
      receivable.length - '-receivableText'.length,
    );
    final chips = find.byKey(ValueKey('extra-$chargeId-paymentMethod'));
    await tester.tap(find.descendant(of: chips, matching: find.text('现金')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: chips, matching: find.text('微信')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: chips, matching: find.text('微信')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: chips, matching: find.text('支付宝')));
    await tester.pumpAndSettle();
    final date = extraKey('-appointmentDate');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(ValueKey(date)),
      200,
      scrollable: scrollable(),
    );
    await tester.ensureVisible(find.byKey(ValueKey(date)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ValueKey(date)), '2026-11-01');
    await tester.enterText(
      find.byKey(ValueKey(extraKey('-appointmentItem'))),
      '复诊',
    );
    final toothItem = extraKey('-visitItem');
    final toothId = toothItem.substring(
      'extra-'.length,
      toothItem.length - '-visitItem'.length,
    );
    await tapKey('removeExtra-$toothId');
    expect(find.byKey(ValueKey(toothItem)), findsNothing);
    await tester.tap(find.text('保存草稿'));
    await tester.pumpAndSettle();
    final extras = (await result())!['img#2']!['extras'] as List;
    expect(extras, hasLength(2));
    final charge = extras.firstWhere((e) => e['kind'] == 'charge') as Map;
    expect(charge['receivableText'], '80');
    expect(charge['paymentMethod'], '支付宝');
    final appointment =
        extras.firstWhere((e) => e['kind'] == 'appointment') as Map;
    expect(appointment['appointmentDate'], '2026-11-01');
    expect(appointment['appointmentTime'], isNull);
    expect(validatePatientPatch({'extras': extras}), isNull);
  });

  testWidgets('取消：未修改直接关闭，有修改需确认，继续编辑保留输入', (tester) async {
    final result = await openSheet(tester);
    await tester.pump();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('编辑患者草稿'), findsNothing);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('edit-img#2-name')),
      '改了名字',
    );
    await tester.tap(find.byKey(const ValueKey('edit-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('改了名字'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('edit-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.text('编辑患者草稿'), findsNothing);
    expect(await result(), isNull);
  });

  test('附加收费、预约（带时间）、牙位进入草稿并按时间录入；移除后恢复，已发起的附加项锁定', () async {
    final (controller, store) = await _controller([_second]);
    var doc = controller.document!;
    expect(
      validatePatientPatch({
        'extras': [
          {'id': 'a', 'kind': 'charge'},
        ],
      }),
      contains('应收或实收'),
    );
    expect(
      validatePatientPatch({'appointmentTime': '25:00'}),
      contains('HH:mm'),
    );
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {
          'appointmentDate': '2026-10-30',
          'appointmentTime': '15:20',
          'appointmentItem': '取模',
          'extras': [
            {
              'id': 'c1',
              'kind': 'charge',
              'chargeItem': '洁牙',
              'receivableText': '120',
              'receivedText': '100',
              'paymentMethod': '现金',
            },
            {
              'id': 'a1',
              'kind': 'appointment',
              'appointmentDate': '2026-11-02',
              'appointmentTime': '14:30',
              'appointmentItem': '复诊',
            },
            {
              'id': 't1',
              'kind': 'tooth',
              'tooth': {
                'topLeft': '',
                'topRight': '12',
                'bottomLeft': '',
                'bottomRight': '',
              },
              'visitItem': '卡补',
            },
          ],
        },
      }),
      isNull,
    );
    await controller.resume('edit');
    doc = controller.document!;
    expect(doc.rows, hasLength(1));
    final items = doc.draft!.items;
    expect(items.where((i) => i.kind == 'patient'), hasLength(1));
    expect(items.where((i) => i.kind == 'charge'), hasLength(2));
    final appointments = items.where((i) => i.kind == 'appointment').toList();
    expect(
      appointments.map((i) => i.fields['time']),
      unorderedEquals(['15:20', '14:30']),
    );
    final tooth = items.singleWhere((i) => i.kind == 'tooth');
    expect(tooth.fields['count'], 2);
    expect(items.first.source, 'img 第 2 行');
    expect(controller.toothRowsOf(tooth), hasLength(1));
    await controller.confirm(refresh: () async {});
    final cache = controller.boundSession!.cache;
    final charges = await cache.query('financial_items', orderBy: 'id');
    expect(charges.map((c) => c['total_price']), unorderedEquals([500, 100]));
    final saved = await cache.query('appointments', orderBy: 'id');
    expect(saved, hasLength(2));
    expect(
      saved.map((a) => '${a['appointment_time']}'.substring(0, 5)),
      unorderedEquals(['15:20', '14:30']),
    );
    final patient = (await cache.query('patients')).single;
    expect('${patient['dental_condition'] ?? ''}', contains('12'));
    expect(jsonDecode(store.snapshot), isA<Map<String, dynamic>>());
  });

  test('新患者病历号按 max+1 预分配，同草稿依次递增，录入沿用', () async {
    final (controller, _) = await _controller([_first, _second]);
    await controller.assignDraftMedicalRecordNumbers();
    final patients =
        controller.document!.draft!.items
            .where((i) => i.kind == 'patient')
            .toList();
    expect(
      patients.map((p) => p.fields['medicalRecordNumber']),
      unorderedEquals([1, 2]),
    );
    expect(patients.map((p) => p.fields['name']).toSet(), {'患者甲', '患者乙'});
    await controller.confirm(refresh: () async {});
    final saved = await controller.boundSession!.cache.query(
      'patients',
      orderBy: 'id',
    );
    expect(
      saved.map((p) => p['medical_record_number']),
      unorderedEquals([1, 2]),
    );
  });

  test('附加条目锁定与删除：已发起的附加收费不可改，未发起的可移除', () async {
    final (controller, _) = await _controller([_second]);
    final doc = controller.document!;
    final extras = [
      {
        'id': 'c1',
        'kind': 'charge',
        'receivableText': '120',
        'receivedText': '120',
      },
      {
        'id': 'c2',
        'kind': 'charge',
        'receivableText': '60',
        'receivedText': '60',
      },
    ];
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {'extras': extras},
      }),
      isNull,
    );
    var charges = doc.draft!.items.where((i) => i.kind == 'charge').toList();
    expect(charges, hasLength(3));
    charges.firstWhere((i) => i.fields['extraId'] == 'c1').operationId =
        'pending-c1';
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {
          'extras': [extras.last],
        },
      }),
      contains('不可更改'),
    );
    expect(
      await controller.savePatientEdits('group-1', doc.draft!.version, {
        'img#2': {
          'extras': [extras.first],
        },
      }),
      isNull,
    );
    charges = doc.draft!.items.where((i) => i.kind == 'charge').toList();
    expect(charges, hasLength(2));
    expect(
      charges.firstWhere((i) => i.fields['extraId'] == 'c1').operationId,
      'pending-c1',
    );
  });
}
