import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:dentist_app/features/ai_assistant/widgets/patient_edit_sheet.dart';
import 'package:dentist_app/features/ai_assistant/widgets/duplicate_notice_card.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uuid = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

AiSessionDocument _doc(
  String id,
  AiSessionMode mode,
  String ask, {
  DateTime? at,
  EntryDraft? draft,
}) => AiSessionDocument(
  sessionId: id.padRight(32, '0'),
  accountUserId: 1,
  databaseUuid: _uuid,
  mode: mode,
  scopes: mode == AiSessionMode.patient ? {AiScope.patient} : {},
  anchorDate: DateTime(2026, 10, 20),
  messages: [AiChatLine('user', ask)],
  draft: draft,
)..savedAt = at ?? DateTime.now();

AiAssistantController _controller() {
  final now = DateTime.now();
  return AiAssistantController(cipher: AiKeyCipher(MemoryDeviceKeyStore()))
    ..showSetup = true
    ..history = [
      _doc('a', AiSessionMode.query, '今天有哪些预约', at: now),
      _doc('b', AiSessionMode.purchase, '华南齿科采购单', at: now),
      _doc(
        'c',
        AiSessionMode.patient,
        '录一下登记表',
        at: now.subtract(const Duration(days: 1)),
        draft: EntryDraft(
          version: 1,
          mode: AiSessionMode.patient,
          scopes: {AiScope.patient},
          items: [],
        ),
      ),
    ];
}

Widget _app(AiAssistantController controller) => ChangeNotifierProvider(
  create: (_) => UserProvider(),
  child: MaterialApp(home: AssistantScreen(controller: controller)),
);

class _DuplicateController extends AiAssistantController {
  _DuplicateController(AiSessionDocument doc)
    : super(cipher: AiKeyCipher(MemoryDeviceKeyStore())) {
    document = doc;
    showSetup = false;
  }
  final choices = <String>[];
  @override
  Future<void> chooseDuplicate(String label, {required bool keep}) async {
    choices.add('$label/$keep');
  }
}

class _SkipUiController extends _DuplicateController {
  _SkipUiController(super.doc);
  final skips = <String>[];
  @override
  Future<String?> setPatientSkipped(
    String groupKey, {
    required bool skipped,
  }) async {
    skips.add('$groupKey/$skipped');
    for (final item in document!.draft!.items.where(
      (item) => item.groupKey == groupKey,
    )) {
      item.skipped = skipped;
      item.blockReason = skipped ? '已从本次草稿移除' : null;
    }
    notifyListeners();
    return null;
  }

  @override
  Future<String?> togglePurchaseLineSkip(String itemId) async {
    skips.add(itemId);
    final line = document!.draft!.items.firstWhere((item) => item.id == itemId);
    line.skipped = !line.skipped;
    line.blockReason = line.skipped ? purchaseLineSkippedReason : null;
    notifyListeners();
    return null;
  }
}

void main() {
  AnimatedAssistantAvatar.debugDisableIdle = true;

  for (final purchase in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      final width = scale == 1.0 ? 320.0 : 480.0;
      testWidgets('${purchase ? '采购逐行' : '患者本条'}跳过和撤销，$width宽$scale倍字体，已发起禁用', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final rows =
            purchase
                ? const [
                  PaperRow(
                    imageId: 'img',
                    rowIndex: 1,
                    materialName: '手套',
                    quantityText: '2',
                    unit: '盒',
                    unitPriceText: '10',
                  ),
                  PaperRow(
                    imageId: 'img',
                    rowIndex: 2,
                    materialName: '口罩',
                    quantityText: '3',
                    unit: '盒',
                    unitPriceText: '5',
                  ),
                ]
                : const [
                  PaperRow(
                    imageId: 'img',
                    rowIndex: 1,
                    name: '甲',
                    gender: '男',
                    ageText: '40',
                    visitDate: '2026-10-20',
                    visitItem: '补牙',
                    tooth: ToothCross(bottomLeft: '6', uncertain: true),
                  ),
                ];
        final scope = VisitScope(
          anchorDate: DateTime(2026, 10, 20),
          allDates: true,
        );
        final draft =
            purchase
                ? buildPurchaseDraft(
                  rows: rows,
                  imageIds: ['img'],
                  sheets: const [
                    PurchaseSheet(
                      imageId: 'img',
                      purchaseDate: '2026-10-20',
                      supplier: '供应商',
                    ),
                  ],
                  materials: [],
                )
                : buildPatientDraft(
                  scoped: applyVisitScope(rows: rows, scope: scope),
                  scopes: {AiScope.patient, AiScope.finance},
                  visitScope: scope,
                  matchOf: (_) => const PatientMatch(MatchKind.none, [], '新患者'),
                  dentalJsonOf: (_) => null,
                  existingCharges: [],
                  existingAppointments: [],
                );
        final controller = _SkipUiController(
          AiSessionDocument(
            sessionId: 'skip-ui',
            accountUserId: 1,
            databaseUuid: _uuid,
            mode: draft.mode,
            scopes: draft.scopes,
            anchorDate: DateTime(2026, 10, 20),
            rows: rows,
            draft: draft,
          ),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_app(controller));
        await tester.pumpAndSettle();
        final button = find.byKey(
          ValueKey(
            purchase ? 'purchase-line-skip-purchase-1' : 'patient-skip-group-1',
          ),
        );
        await tester.scrollUntilVisible(
          button,
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<TextButton>(button).onPressed, isNotNull);
        expect(find.text('跳过本单'), findsNothing);
        await tester.tap(button);
        await tester.pumpAndSettle();
        if (purchase) {
          final skipped = find.text('本次已跳过 · 1 条');
          await tester.ensureVisible(skipped);
          await tester.pumpAndSettle();
          await tester.tap(skipped);
          await tester.pumpAndSettle();
          final undo = find.byKey(
            const ValueKey('purchase-line-skip-purchase-1'),
          );
          await tester.ensureVisible(undo);
          await tester.pumpAndSettle();
          await tester.tap(undo);
          expect(controller.skips, ['purchase-1', 'purchase-1']);
        } else {
          expect(find.textContaining('本次已跳过'), findsOneWidget);
          await tester.ensureVisible(find.text('撤销跳过'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('撤销跳过'));
          expect(controller.skips, ['group-1/true', 'group-1/false']);
        }
        await tester.pumpAndSettle();
        draft.items.first.operationId = 'pending-original';
        controller.notifyListeners();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          button,
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<TextButton>(button).onPressed, isNull);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final purchase in [false, true]) {
    testWidgets('${purchase ? '采购' : '预约'}判重默认只显示摘要，展开保留完整证据，原操作仍可使用', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      DraftItem item(String id, String kind, Map<String, Object?> fields) =>
          DraftItem(
            id: id,
            label: id,
            kind: kind,
            action: DraftAction.create,
            groupKey: 'g',
            source: 'img 第 3 行',
            fields: fields,
          );
      final target = item(
        purchase ? '采购单 1' : '预约 1',
        purchase ? 'purchaseSheet' : 'appointment',
        {
          'date': '2026-11-05',
          'supplier': '测试供应商',
          'item': '根管复诊',
          'patientId': 1,
          'duplicateMatches': ['已有记录：完整日期、项目、数量和原记录证据'],
          'duplicateSignature': 'signature',
          'imageId': 'img',
          'imageIds': ['img'],
          'lineCount': 2,
        },
      );
      final head = item('患者 1', 'patient', {
        'name': '测试患者',
        'patientId': 1,
        'recordNumber': '42',
      });
      head.action = DraftAction.exists;
      final draft = EntryDraft(
        version: 1,
        mode: purchase ? AiSessionMode.purchase : AiSessionMode.patient,
        scopes: purchase ? {} : {AiScope.appointment},
        displayed: true,
        items:
            purchase
                ? [
                  target,
                  item('采购明细 1', 'purchase', {
                    'name': '手套',
                    'quantity': 2,
                    'unit': '盒',
                    'unitPrice': 10,
                  }),
                  item('采购明细 2', 'purchase', {
                    'name': '口罩',
                    'quantity': 3,
                    'unit': '盒',
                    'unitPrice': 5,
                  }),
                ]
                : [head, target],
      );
      final controller = _DuplicateController(
        AiSessionDocument(
          sessionId: 'duplicate',
          accountUserId: 1,
          databaseUuid: _uuid,
          mode: draft.mode,
          scopes: draft.scopes,
          anchorDate: DateTime(2026, 11, 2),
          draft: draft,
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(controller));
      await tester.pumpAndSettle();
      final card = find.byKey(ValueKey('item-duplicate-${target.id}'));
      await tester.scrollUntilVisible(
        card,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(DuplicateNoticeCard), findsOneWidget);
      expect(find.textContaining('已有记录：完整日期'), findsNothing);
      expect(
        find.textContaining(purchase ? '疑似重复采购 · 2 项明细' : '疑似重复预约 · 根管复诊'),
        findsOneWidget,
      );
      final toggle = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('duplicate-details-toggle')),
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.textContaining('已有记录：完整日期'), findsOneWidget);
      if (purchase) {
        expect(find.textContaining('手套 × 2盒'), findsOneWidget);
        expect(find.textContaining('口罩 × 3盒'), findsOneWidget);
      } else {
        expect(find.textContaining('病历号 42'), findsOneWidget);
      }
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final skip = find.text('跳过${target.label}');
      await tester.scrollUntilVisible(
        skip.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(skip);
      await tester.tap(find.text('${target.label}仍然录入'));
      expect(controller.choices, [
        '${target.label}/false',
        '${target.label}/true',
      ]);
      expect(find.text('对照原图'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (visitDate, chargeDate) in [
    ('2026-10-27', null),
    (null, null),
    (null, '2026-11-05'),
  ]) {
    testWidgets('编辑入口续行日期$visitDate、收费日期$chargeDate时同日标签及收费日期完整回填', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rows = [
        const PaperRow(
          imageId: 'img',
          rowIndex: 3,
          name: '多牙位患者',
          visitDate: '2026-10-27',
          visitItem: '隐形义齿',
          receivableText: '770',
          receivedText: '0',
          paymentMethod: '现金',
          tooth: ToothCross(
            topLeft: '5',
            topRight: '5',
            bottomLeft: '5',
            bottomRight: '5',
          ),
        ),
        PaperRow(
          imageId: 'img',
          rowIndex: 4,
          continuesPrevious: true,
          visitDate: visitDate,
          chargeDate: chargeDate,
          visitItem: '拔除',
          receivableText: '30',
          receivedText: '0',
          paymentMethod: '现金',
          tooth: const ToothCross(bottomRight: '5'),
        ),
      ];
      final scope = VisitScope(
        anchorDate: DateTime(2026, 11, 1),
        allDates: true,
      );
      final draft = buildPatientDraft(
        scoped: applyVisitScope(rows: rows, scope: scope),
        scopes: {AiScope.patient, AiScope.finance},
        visitScope: scope,
        matchOf:
            (_) => const PatientMatch(MatchKind.unique, [
              PatientCandidate(
                id: 7,
                name: '多牙位患者',
                gender: '未填',
                age: 0,
                medicalRecordNumber: '751',
              ),
            ], '已关联'),
        dentalJsonOf: (_) => null,
        existingCharges: [],
        existingAppointments: [],
      );
      final controller = _controller()..showSetup = false;
      addTearDown(controller.dispose);
      controller.document = AiSessionDocument(
        sessionId: 'multi',
        accountUserId: 1,
        databaseUuid: _uuid,
        mode: AiSessionMode.patient,
        scopes: {AiScope.patient, AiScope.finance},
        anchorDate: DateTime(2026, 11, 1),
        messages: const [AiChatLine('user', '录入全部')],
        draft: draft,
        rows: rows,
      );
      await tester.pumpWidget(_app(controller));
      await tester.pumpAndSettle();
      expect(find.text('调整'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('编辑').hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<PatientEditSheet>(
        find.byType(PatientEditSheet),
      );
      expect(sheet.rows.map((row) => row.rowIndex), [3, 4]);
      expect(sheet.rows.map((row) => row.visitDate), [
        '2026-10-27',
        '2026-10-27',
      ]);
      expect(rows.last.visitDate, visitDate);
      final tab = find.byKey(const ValueKey('edit-tooth-tab-img#4'));
      await tester.scrollUntilVisible(
        tab.hitTestable(),
        180,
        scrollable:
            find
                .descendant(
                  of: find.byType(PatientEditSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.tap(tab);
      await tester.pumpAndSettle();
      final cross = find.byKey(const ValueKey('edit-img#4-cross'));
      await tester.scrollUntilVisible(
        cross.hitTestable(),
        180,
        scrollable:
            find
                .descendant(
                  of: find.byType(PatientEditSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      await tester.tap(cross);
      await tester.pumpAndSettle();
      final note = find.byKey(const ValueKey('tooth-adjust-note-img#4'));
      expect(tester.widget<TextFormField>(note).initialValue, '拔除');
      await tester.scrollUntilVisible(
        note.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.enterText(note, '');
      await tester.tap(find.byKey(const ValueKey('tooth-adjust-save')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('edit-img#4-visitItem')),
            )
            .controller!
            .text,
        '',
      );
      final fee = find.byKey(const ValueKey('edit-img#4-chargeDate'));
      await tester.scrollUntilVisible(
        fee.hitTestable(),
        150,
        scrollable:
            find
                .descendant(
                  of: find.byType(PatientEditSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      expect(
        tester.widget<TextField>(fee).controller!.text,
        chargeDate ?? '2026-10-27',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('edit-img#3-chargeDate')),
            )
            .controller!
            .text,
        '2026-10-27',
      );
      expect(find.byKey(const ValueKey('edit-img#4-visitDate')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('首页：三种模式卡、最近对话、模式选择规则', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final controller = _controller();
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    expect(find.text('患者相关'), findsOneWidget);
    expect(find.text('采购信息'), findsOneWidget);
    expect(find.text('只读查询'), findsWidgets);
    expect(find.text('最近对话'), findsOneWidget);
    expect(find.text('今天有哪些预约'), findsOneWidget);
    expect(find.text('开始只读查询'), findsOneWidget);
    await tester.tap(find.text('患者相关'));
    await tester.pumpAndSettle();
    expect(find.text('开始「患者＋财务录入」对话'), findsOneWidget);
    expect(find.textContaining('默认勾选患者和财务'), findsOneWidget);
    // 再点一次取消选择 → 回到只读查询
    await tester.tap(find.text('患者相关'));
    await tester.pumpAndSettle();
    expect(find.text('开始只读查询'), findsOneWidget);
    await tester.tap(find.text('采购信息'));
    await tester.pumpAndSettle();
    expect(find.text('开始「采购信息」对话'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('历史页：按日分组、状态筛选、搜索、删除需确认', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final controller = _controller();
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部 ›'));
    await tester.pumpAndSettle();
    expect(find.text('历史对话'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(find.text('全部 3'), findsOneWidget);
    expect(find.text('待核对 1'), findsOneWidget);
    expect(find.textContaining('失败'), findsNothing); // 没有失败会话时不显示
    await tester.tap(find.text('只读 1'));
    await tester.pumpAndSettle();
    expect(find.text('今天有哪些预约'), findsOneWidget);
    expect(find.text('录一下登记表'), findsNothing);
    await tester.tap(find.text('全部 3'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '采购');
    await tester.pumpAndSettle();
    expect(find.text('华南齿科采购单'), findsOneWidget);
    expect(find.text('今天有哪些预约'), findsNothing);
    await tester.tap(find.text('删除').first);
    await tester.pumpAndSettle();
    expect(find.text('删除这段对话？'), findsOneWidget);
    controller.dispose();
  });

  test('会话状态：进行中、失败（出错或中断且未写入）、部分录入优先于失败', () {
    final failed =
        const AiProgress([
          AiProgressStep('识别表格', AiStepState.error),
        ], error: '网络超时').toLine();
    final interrupted =
        const AiProgress([AiProgressStep('识别表格', AiStepState.active)]).toLine();
    final ok =
        const AiProgress([AiProgressStep('识别表格', AiStepState.done)]).toLine();
    AiSessionDocument doc(List<AiChatLine> lines, {List<String>? results}) =>
        AiSessionDocument(
          sessionId: 'x' * 32,
          accountUserId: 1,
          databaseUuid: _uuid,
          mode: AiSessionMode.patient,
          scopes: {AiScope.patient},
          anchorDate: DateTime(2026, 10, 20),
          messages: lines,
          results: results ?? [],
        );
    expect(sessionStatusOf(doc([ok]), running: true), AiSessionStatus.running);
    expect(
      sessionStatusOf(doc([])..submitting = true),
      AiSessionStatus.running,
    );
    expect(sessionStatusOf(doc([failed])), AiSessionStatus.failed);
    expect(sessionStatusOf(doc([interrupted])), AiSessionStatus.failed);
    // 已有草稿，后续修改出错且未写入：仍是待核对
    final revised = doc([ok, failed])
      ..draft = EntryDraft(
        version: 2,
        mode: AiSessionMode.patient,
        scopes: {AiScope.patient},
        items: [],
      );
    expect(sessionStatusOf(revised), AiSessionStatus.waitingReview);
    expect(sessionStatusOf(doc([failed, ok])), AiSessionStatus.waitingUpload);
    expect(
      sessionStatusOf(doc([failed], results: ['患者 1 已录入'])),
      AiSessionStatus.written,
    );
  });

  test('标题栏连接说明', () {
    expect(aiConnectionLabel(null), '未配置');
    const config = AiProviderConfig(
      baseUrl: 'https://api.minimax.cn/v1',
      modelId: 'MiniMax-M3.1-Flash',
      hint: null,
      statusLabel: '',
      apiKey: 'k',
    );
    expect(aiConnectionLabel(config), '在线 · MiniMax-M3.1-Flash');
    const empty = AiProviderConfig(
      baseUrl: 'x',
      modelId: 'm',
      hint: null,
      statusLabel: '',
      apiKey: '',
    );
    expect(aiConnectionLabel(empty), '未配置');
  });

  testWidgets('对话页标题栏：连接说明 + 模式标签，保留历史与设置按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller =
        _controller()
          ..showSetup = false
          ..document = _doc('q', AiSessionMode.query, '问一下');
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    expect(find.text('未配置'), findsOneWidget);
    expect(find.textContaining('草稿核对'), findsNothing);
    expect(find.text('问一下'), findsWidgets);
    expect(find.text('只读查询'), findsWidgets);
    expect(find.byTooltip('历史会话'), findsOneWidget);
    expect(find.byTooltip('AI 设置'), findsOneWidget);
    controller.dispose();
  });
}
