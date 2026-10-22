import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 19);

PaperRow _row(
  int index, {
  String? name = '王测试',
  String? receivableText,
  String? receivedText,
  String? paymentMethod,
}) => PaperRow(
  imageId: 'img',
  rowIndex: index,
  name: name,
  gender: '女',
  ageText: '30',
  visitDate: '2026-10-19',
  receivableText: receivableText,
  receivedText: receivedText,
  paymentMethod: paymentMethod,
);

PaperRow _methodOnly(int index, String method) =>
    PaperRow(imageId: 'img', rowIndex: index, paymentMethod: method);

List<PaperRow> _included(List<PaperRow> rows) =>
    applyVisitScope(rows: rows, scope: VisitScope(anchorDate: _today)).included;

void main() {
  group('金额格里金额和支付方式顺序不固定', () {
    test('金额在上或支付方式在上都能拆开', () {
      for (final raw in ['200\n微信', '微信\n200', '200 微信', '微信200', '200微信']) {
        final split = splitMoneyAndPayment(raw);
        expect(split, isNotNull, reason: raw);
        expect(split!.amount, '200', reason: raw);
        expect(split.method, '微信', reason: raw);
      }
      expect(splitMoneyAndPayment('Alipay 50')!.method, '支付宝');
      expect(splitMoneyAndPayment('现金')!.amount, '');
      expect(splitMoneyAndPayment('补牙 200'), isNull);
      expect(splitMoneyAndPayment('200'), isNull);
    });

    test('收费格：支付方式写在金额上方', () {
      final row = normalizeReceivedCell(_row(1, receivedText: '支付宝\n300'));
      expect(row.receivedText, '300');
      expect(row.paymentMethod, '支付宝');
    });

    test('应收费格里的金额和支付方式两样都填，顺序无关', () {
      for (final raw in ['800\n微信', '微信\n800']) {
        final row = normalizeReceivedCell(
          _row(1, receivableText: raw, receivedText: '500'),
        );
        expect(row.receivableText, '800', reason: raw);
        expect(row.receivedText, '500', reason: raw);
        expect(row.paymentMethod, '微信', reason: raw);
      }
    });

    test('只写支付方式时金额留空；已识别的支付方式不被覆盖', () {
      final only = normalizeReceivedCell(_row(1, receivedText: '现金'));
      expect(only.receivedText, isNull);
      expect(only.paymentMethod, '现金');
      final kept = normalizeReceivedCell(
        _row(1, receivedText: '100 微信', paymentMethod: '支付宝'),
      );
      expect(kept.receivedText, '100');
      expect(kept.paymentMethod, '支付宝');
    });

    test('支付方式被拆成单独一行：在金额下方并回上一行', () {
      final rows = _included([
        _row(1, receivedText: '300'),
        _methodOnly(2, '微信'),
        _row(3, name: '李测试', receivedText: '100', paymentMethod: '现金'),
      ]);
      expect(rows, hasLength(2));
      expect(rows.first.paymentMethod, '微信');
      expect(rows.last.paymentMethod, '现金');
    });

    test('支付方式被拆成单独一行：在金额上方并到下一行', () {
      final rows = _included([
        _row(1, receivedText: '300', paymentMethod: '支付宝'),
        _methodOnly(2, '现金'),
        _row(3, name: '李测试', receivedText: '100'),
      ]);
      expect(rows, hasLength(2));
      expect(rows.first.paymentMethod, '支付宝');
      expect(rows.last.name, '李测试');
      expect(rows.last.paymentMethod, '现金');
    });
  });
}
