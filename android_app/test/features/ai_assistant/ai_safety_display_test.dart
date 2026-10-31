import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row(
  int index, {
  String? name = '王测试',
  String? visitDate = '2026-10-20',
  String? chargeItem,
  String? receivableText,
  String? receivedText,
  String? paymentMethod,
}) => PaperRow(
  imageId: 'img',
  rowIndex: index,
  name: name,
  gender: '女',
  ageText: '30',
  visitDate: visitDate,
  chargeItem: chargeItem,
  receivableText: receivableText,
  receivedText: receivedText,
  paymentMethod: paymentMethod,
);

ScopedRows _scope(List<PaperRow> rows) =>
    applyVisitScope(rows: rows, scope: VisitScope(anchorDate: _today));

const _existing = {
  'date-1': '2026-09-01',
  'created_by_doctor-1': '张医生',
  'chart1-top-left-1': '21',
  'chart1-top-right-1': '',
  'chart1-bottom-left-1': '',
  'chart1-bottom-right-1': '6',
  'chart1-note-1': '补牙',
  'date-2': '2026-10-20',
  'chart1-top-left-2': '3',
  'chart1-top-right-2': '',
  'chart1-bottom-left-2': '',
  'chart1-bottom-right-2': '',
  'chart1-note-2': '根管',
  'chart2-top-left-2': '',
  'chart2-top-right-2': '',
  'chart2-bottom-left-2': '',
  'chart2-bottom-right-2': '',
  'chart2-note-2': '',
};

void main() {
  group('收费格：金额下方的支付方式', () {
    test('支付方式被拆成单独一行时并回上一行，不算孤立行也不算新记录', () {
      final scoped = _scope([
        _row(1, receivableText: '200', receivedText: '200'),
        const PaperRow(imageId: 'img', rowIndex: 2, chargeItem: '微信'),
      ]);
      expect(scoped.included, hasLength(1));
      expect(scoped.orphans, isEmpty);
      expect(scoped.included.single.paymentMethod, '微信');
    });

    test('只写了支付方式词的续行（paymentMethod 字段）也并回', () {
      final scoped = _scope([
        _row(1, receivedText: '80'),
        const PaperRow(
          imageId: 'img',
          rowIndex: 2,
          name: '王测试',
          visitDate: '2026-10-20',
          paymentMethod: '现金',
        ),
      ]);
      expect(scoped.included, hasLength(1));
      expect(scoped.included.single.paymentMethod, '现金');
    });

    test('金额和支付方式挤在 receivedText 里时拆开', () {
      final scoped = _scope([_row(1, receivedText: '150\n支付宝')]);
      expect(scoped.included.single.receivedText, '150');
      expect(scoped.included.single.paymentMethod, '支付宝');
    });

    test('真正的收费项目换行仍是孤立行', () {
      final scoped = _scope([
        _row(1, chargeItem: '补缴日期', receivedText: '50', paymentMethod: '微信'),
        const PaperRow(imageId: 'img', rowIndex: 2, chargeItem: '2026,11,12'),
      ]);
      expect(scoped.orphans, hasLength(1));
      expect(scoped.included.single.paymentMethod, '微信');
    });
  });

  group('牙位安全', () {
    test('同日已有一行：写入该行，现有内容逐字保留', () {
      final existing = jsonEncode(_existing);
      final merged = mergeDentalCrosses(
        existingJson: existing,
        date: '2026-10-20',
        incoming: const [
          ToothCross(
            topLeft: '7',
            topRight: '',
            bottomLeft: '',
            bottomRight: '',
            note: '拔牙',
          ),
        ],
      );
      final after = jsonDecode(merged.json) as Map<String, dynamic>;
      final changed = <String>{
        for (final key in after.keys)
          if (_existing[key] != after[key]) key,
      };
      for (final key in _existing.keys) {
        if (!key.startsWith('chart2-')) {
          expect(after[key], _existing[key], reason: key);
        }
      }
      expect(changed.every((k) => k.startsWith('chart2-')), isTrue);
      expect(after['chart2-top-left-2'], '7');
      expect(merged.slots, ['2:2']);
      final notice = toothSafetyNotice(
        existingJson: existing,
        date: '2026-10-20',
        newSlots: merged.slots,
      );
      expect(notice, contains('该患者已有 2 行牙位记录（按日期）'));
      expect(notice, contains('2026-10-20 这一行（第 2 行），该行已有 1 个十字，本次放第 2 个'));
      expect(notice, endsWith('不会覆盖已有记录'));
    });

    test('新日期：新增一行，旧行不动', () {
      final existing = jsonEncode(_existing);
      final merged = mergeDentalCrosses(
        existingJson: existing,
        date: '2026-10-21',
        incoming: const [
          ToothCross(
            topLeft: '1',
            topRight: '',
            bottomLeft: '',
            bottomRight: '',
            note: '',
          ),
        ],
      );
      final after = jsonDecode(merged.json) as Map<String, dynamic>;
      for (final entry in _existing.entries) {
        expect(after[entry.key], entry.value, reason: entry.key);
      }
      expect(
        toothSafetyNotice(existingJson: existing, date: '2026-10-21'),
        contains('本次新增第 3 行 2026-10-21'),
      );
    });

    test('满 3 个十字时不覆盖历史，旧草稿的替换选择也不生效', () {
      final full =
          Map<String, String>.of(_existing)
            ..['chart2-note-2'] = 'a'
            ..['chart3-note-2'] = 'b';
      final merged = mergeDentalCrosses(
        existingJson: jsonEncode(full),
        date: '2026-10-20',
        incoming: const [
          ToothCross(
            topLeft: '9',
            topRight: '',
            bottomLeft: '',
            bottomRight: '',
            note: '',
          ),
        ],
      );
      expect(merged.overflow, hasLength(1));
      expect(jsonDecode(merged.json), full);
      final skipped = applyDentalOverflow(
        baseJson: merged.json,
        overflow: merged.overflow,
        choices: const {'0': 'skip'},
      );
      expect(jsonDecode(skipped), full);
      final replaced =
          jsonDecode(
                applyDentalOverflow(
                  baseJson: merged.json,
                  overflow: merged.overflow,
                  choices: const {'0': '2:3'},
                ),
              )
              as Map<String, dynamic>;
      for (final entry in full.entries) {
        if (!entry.key.startsWith('chart3-') || !entry.key.endsWith('-2')) {
          expect(replaced[entry.key], entry.value, reason: entry.key);
        }
      }
      expect(replaced, full, reason: '旧草稿中显式替换的选择也不能覆盖历史牙位');
    });
  });

  group('查询详情：预约格式化', () {
    test('解析 teethData/treatments，时间 HH:mm，隐藏空 JSON', () {
      final entry = formatAppointmentEntry({
        'appointment_date': '2026-10-26 09:00:00',
        'status': 'scheduled',
        'treatment_type': jsonEncode({
          'teethData': [
            {
              'topLeft': '6',
              'topRight': '',
              'bottomLeft': '',
              'bottomRight': '',
            },
            {
              'topLeft': '',
              'topRight': '',
              'bottomLeft': '',
              'bottomRight': '',
            },
          ],
          'treatments': ['复诊'],
        }),
      }, doctor: '李医生');
      expect(entry.date, '2026-10-26');
      expect(entry.time, '09:00');
      expect(entry.items, ['复诊']);
      expect(entry.status, '已预约');
      expect(entry.doctor, '李医生');
      expect(entry.teeth, hasLength(1));
      expect(entry.dentalJson, isNotNull);
    });

    test('空 teethData 不画十字，不显示原始 JSON', () {
      final entry = formatAppointmentEntry({
        'appointment_date': '2026-10-26',
        'appointment_time': '09:10:00',
        'status': 'completed',
        'treatment_type': '{"teethData":[],"treatments":[]}',
      });
      expect(entry.items, isEmpty);
      expect(entry.teeth, isEmpty);
      expect(entry.dentalJson, isNull);
      expect(entry.time, '09:10');
      expect(entry.status, '已完成');
    });

    test('旧纯文本项目照常显示', () {
      final entry = formatAppointmentEntry({
        'appointment_date': '2026-10-26 14:30:00',
        'status': '',
        'treatment_type': '洁牙',
      });
      expect(entry.items, ['洁牙']);
      expect(entry.time, '14:30');
    });

    test('收费日期只到天', () {
      expect(formatChargeDate('2026-10-20 13:00:00'), '2026-10-20');
    });
  });
}
