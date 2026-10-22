import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_chrome.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_visual.dart';
import 'package:dentist_app/features/ai_assistant/widgets/submit_receipt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DraftItem _item(
  String label,
  String kind,
  Map<String, Object?> fields, {
  DraftAction action = DraftAction.create,
}) => DraftItem(
  id: label,
  label: label,
  kind: kind,
  action: action,
  source: 'img 第 1 行',
  fields: fields,
);

void main() {
  test('患者回执按所属分组：同名分开、交错重试归组、患者置顶、未知回执保留', () {
    DraftItem item(String label, String kind, String group) => DraftItem(
      id: label,
      label: label,
      kind: kind,
      action: DraftAction.skip,
      source: '',
      groupKey: group,
      fields: {'name': '同名患者'},
    );
    final items = [
      item('患者 1', 'patient', 'g1'),
      item('牙位 1', 'tooth', 'g1'),
      item('收费 1', 'charge', 'g1'),
      item('预约 1', 'appointment', 'g1'),
      item('患者 2', 'patient', 'g2'),
      item('收费 2', 'charge', 'g2'),
    ];
    final lines = [
      '收费 1：写入失败。测试',
      '患者 2：主库已确认。病历号 2',
      '患者 1：主库已确认。病历号 1',
      '牙位 1：主库已确认。已回查牙位',
      '收费 2：主库已确认。已回查',
      '预约 1：本地已保存／待同步。预约编号 -1',
      '收费 1：主库已确认。已回查',
      '未知：写入失败。未知原因',
    ];
    expect(patientReceiptGroups(lines, items), [
      [lines[2], lines[0], lines[3], lines[5], lines[6]],
      [lines[1], lines[4]],
      [lines[7]],
    ]);
    expect(patientReceiptGroups([], items), isEmpty);
    expect(patientReceiptGroups(['未匹配'], []), [
      ['未匹配'],
    ]);
  });
  test('患者锁定后按回执区分新增、关联和更新，展示字段变化', () {
    final patient = _item('患者 1', 'patient', {
      'name': '王老',
    }, action: DraftAction.skip)..skipped = true;
    String title(String result) =>
        receiptEntryOf('患者 1：$result', [patient]).text;
    expect(title('主库已确认。新增患者；病历号 6'), '患者 王老 · 新建（病历号 6）');
    expect(title('已关联。病历号 6'), '患者 王老 · 已匹配老患者（病历号 6）');
    expect(
      title('本地已保存／待同步。更新资料：年龄：40 → 41；病历号 6'),
      '患者 王老 · 更新资料（病历号 6）\n更新资料：年龄：40 → 41',
    );
    expect(title('主库已确认。病历号 6'), contains('历史回执未记录新增或更新'));
    final appointment = _item(
      '预约 1',
      'appointment',
      {},
      action: DraftAction.skip,
    )..skipped = true;
    final draft = EntryDraft(
      version: 1,
      mode: AiSessionMode.patient,
      scopes: {},
      items: [patient, appointment],
    );
    expect(
      writtenCount(draft, [
        '预约 1：主库已确认。预约编号 7',
        '预约 1：主库已确认。预约编号 7',
      ], 'appointment'),
      1,
    );
    expect(writtenCount(draft, ['预约 1：写入失败。日期无效'], 'appointment'), 0);
  });

  test('资料变化只列出实际修改字段及前后值', () {
    expect(
      patientChangesSummary(
        {'age': 40, 'gender': '男', 'phone': ''},
        {
          'age': 41,
          'gender': '男',
          'phone': '13800000000',
          'updated_at': 'now',
          'name_pinyin': 'x',
        },
      ),
      '年龄：40 → 41、电话：未填 → 13800000000',
    );
    expect(
      patientChangesSummary({'age': 40}, {'age': 40, 'updated_at': 'now'}),
      '基础资料无变化',
    );
  });
  test('采购回执锁定后仍显示三项新增、一项关联，重复回执不重复计数', () {
    final materials = [
      for (var i = 1; i <= 4; i++)
        _item('材料 $i', 'material', {'name': '材料名称$i'}, action: DraftAction.skip)
          ..skipped = true,
    ];
    final lines = [
      '材料 1：主库已确认。新增材料编号 11',
      '材料 2：主库已确认。新增材料编号 12',
      '材料 3：本地已保存／待同步。新增材料编号 -13',
      '材料 4：已关联。材料编号 14，不修改材料',
    ];
    expect(createdMaterialCount([...lines, lines.first]), 3);
    for (var i = 0; i < 3; i++) {
      expect(receiptEntryOf(lines[i], materials).text, '材料 材料名称${i + 1} · 新增');
    }
    expect(receiptEntryOf(lines.last, materials).text, '材料 材料名称4 · 关联已有');
    expect(
      receiptEntryOf('材料 4：已关联。材料库已有同名材料（编号 14），改为关联', materials).text,
      '材料 材料名称4 · 关联已有',
    );
  });

  test('新增材料计数排除失败、待核实、关联及无效回执', () {
    expect(
      createdMaterialCount([
        '材料 1：写入失败。新增材料编号 11',
        '材料 2：结果待核实。新增材料编号 12',
        '材料 3：已关联。材料编号 13',
        '材料 4：主库已确认。新增材料编号 无效',
        '无效回执',
      ]),
      0,
    );
    expect(createdMaterialCount([]), 0);
  });

  final items = [
    _item('患者 3', 'patient', {'name': '李明远'}),
    _item('患者 4', 'patient', {'name': '王老'}, action: DraftAction.exists),
    _item('患者 3 牙位', 'tooth', {
      'date': '2026-10-20',
      'crosses': [
        {'bottomLeft': '6', 'note': '种植咨询'},
        {'topRight': '21', 'note': '拍片'},
      ],
    }),
    _item('收费 2', 'charge', {
      'itemName': '种植检查费',
      'totalPrice': 50,
      'paymentMethod': '微信',
    }),
    _item('预约 1', 'appointment', {
      'date': '2026-11-03',
      'time': '09:10',
      'item': '种植一期',
    }),
    _item('采购单 1', 'purchaseSheet', {'supplier': '华南齿科', 'date': '2026-10-20'}),
    _item('采购 1', 'purchase', {'name': '种植体'}),
  ];

  test('回执写成用户看得懂的一行，不带内部编号', () {
    String t(String line) => receiptEntryOf(line, items).text;
    expect(t('患者 3：主库已确认。病历号 39'), '患者 李明远 · 新建（病历号 39）');
    expect(t('患者 4：已关联。病历号 12'), '患者 王老 · 已匹配老患者（病历号 12）');
    expect(t('患者 3 牙位：主库已确认。已回查牙位'), '更新牙位 2026-10-20 · 左下6 种植咨询、右上21 拍片');
    expect(t('收费 2：主库已确认。财务主记录 3'), '新增收费明细 种植检查费 ¥50 · 微信');
    expect(t('预约 1：主库已确认。预约编号 8'), '新增预约 2026-11-03 09:10 种植一期');
    expect(
      t('采购单 1、采购 1：主库已确认。采购单编号 5，明细 1 条'),
      '采购单 华南齿科 · 2026-10-20 · 明细 1 条',
    );
  });

  test('失败项给出原因并去掉编号；底部说明', () {
    final failed = receiptEntryOf('患者 4：写入失败。库里没有找到关联的患者（编号 9）', items);
    expect(failed.ok, isFalse);
    expect(failed.reason, '写入失败：库里没有找到关联的患者');
    final ok = receiptEntryOf('收费 2：主库已确认。财务主记录 3', items);
    final local = receiptEntryOf('预约 1：本地已保存／待同步。预约编号 8', items);
    expect(receiptFooter([ok]), '已与主库核对');
    expect(receiptFooter([ok, local]), '已保存在本机，待回传主库');
    expect(receiptFooter([ok, failed]), contains('未录入'));
  });

  test('病历号说明', () {
    expect(recordNumberNote({'medical_record_number': 39}), '病历号 39');
    expect(recordNumberNote({'medical_record_number': null}), '未分配病历号');
  });

  test('性别：空白／未知按未填，与表单一致', () {
    expect(paperGender(null), isNull);
    expect(paperGender('未知'), isNull);
    expect(paperGender('未填'), isNull);
    expect(paperGender('女'), '女');
    expect(genderForNewPatient(null), '未填');
    expect(genderForNewPatient('未知'), '未填');
    expect(
      newPatientFieldError(
        name: '张三',
        gender: null,
        ageText: '30',
        phone: null,
      ),
      isNull,
    );
    expect(
      newPatientFieldError(
        name: '张三',
        gender: '不详',
        ageText: '30',
        phone: null,
      ),
      '性别无法识别',
    );
  });

  test('对话名兜底', () {
    final d = DateTime(2026, 10, 20);
    expect(sessionFallbackName(AiSessionMode.patient, d), '10-20 登记表');
    expect(sessionFallbackName(AiSessionMode.purchase, d), '10-20 采购单');
  });

  testWidgets('回执列表：成功绿色勾、失败红色原因、底部核对说明', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubmitReceiptList(
            lines: const ['患者 3：主库已确认。病历号 39', '收费 2：写入失败。收费字段不完整'],
            items: items,
          ),
        ),
      ),
    );
    expect(find.text('患者 李明远 · 新建（病历号 39）'), findsOneWidget);
    expect(find.text('写入失败：收费字段不完整'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.textContaining('未录入'), findsOneWidget);
  });

  testWidgets('标题栏状态：在线绿色、未配置灰色', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AssistantConnectionStatus(label: '在线 · M3', online: true),
              AssistantConnectionStatus(label: '未配置', online: false),
            ],
          ),
        ),
      ),
    );
    final on = tester.widget<Text>(find.text('在线 · M3'));
    final off = tester.widget<Text>(find.text('未配置'));
    expect(on.style!.color, AssistantVisual.green);
    expect(off.style!.color, AssistantVisual.quiet);
  });
}
