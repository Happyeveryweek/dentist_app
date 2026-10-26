import 'dart:typed_data';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/paper_table_cell.dart';
import 'package:dentist_app/features/ai_assistant/services/paper_table_recognize.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _gridJpeg({
  int width = 400,
  int height = 300,
  int cols = 13,
  int dataRows = 4,
}) {
  final image = img.Image(width: width, height: height);
  image.clear(img.ColorRgb8(255, 255, 255));
  // 表头下沿 + 数据行横线
  const headerY = 40;
  final rowH = (height - headerY - 10) ~/ dataRows;
  void hLine(int y) {
    for (var x = 10; x < width - 10; x++) {
      image.setPixelRgb(x, y, 20, 20, 20);
      if (y + 1 < height) image.setPixelRgb(x, y + 1, 20, 20, 20);
    }
  }

  void vLine(int x) {
    for (var y = 10; y < height - 10; y++) {
      image.setPixelRgb(x, y, 20, 20, 20);
      if (x + 1 < width) image.setPixelRgb(x + 1, y, 20, 20, 20);
    }
  }

  hLine(headerY);
  for (var r = 1; r <= dataRows; r++) {
    hLine(headerY + r * rowH);
  }
  final usable = width - 20;
  for (var c = 0; c <= cols; c++) {
    vLine(10 + (usable * c / cols).round());
  }
  // 在第 1 行牙位格画一个简易十字数字「右下 8」
  final toothLeft = 10 + (usable * paperToothColumnIndex / cols).round();
  final toothRight = 10 + (usable * (paperToothColumnIndex + 1) / cols).round();
  const toothTop = headerY;
  final toothBottom = headerY + rowH;
  final cx = (toothLeft + toothRight) ~/ 2;
  final cy = (toothTop + toothBottom) ~/ 2;
  for (var x = toothLeft + 4; x < toothRight - 4; x++) {
    image.setPixelRgb(x, cy, 0, 0, 0);
  }
  for (var y = toothTop + 4; y < toothBottom - 4; y++) {
    image.setPixelRgb(cx, y, 0, 0, 0);
  }
  // 右下角深点，模拟数字墨迹
  for (var y = cy + 3; y < toothBottom - 3; y++) {
    for (var x = cx + 3; x < toothRight - 3; x++) {
      image.setPixelRgb(x, y, 0, 0, 0);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

void main() {
  test('toothCell 外扩 padding，压线字仍在裁图内', () {
    const cell = ToothCellRect(left: 0.4, top: 0.2, right: 0.5, bottom: 0.3);
    final padded = cell.padded(imageWidth: 1000, imageHeight: 1000);
    expect(padded.left, lessThan(cell.left));
    expect(padded.top, lessThan(cell.top));
    expect(padded.right, greaterThan(cell.right));
    expect(padded.bottom, greaterThan(cell.bottom));
    // 左右约 3%，上下约 2%（防垂直邻行渗入），且至少 minPad
    expect(cell.left - padded.left, greaterThanOrEqualTo(0.002));
    expect(cell.top - padded.top, lessThan(cell.left - padded.left + 0.001));
  });

  test('邻行 bbox 收紧后不相交；空就诊补交行清掉臆造牙位', () {
    final tightened = tightenToothCellRowBands([
      const ToothCellRect(left: 0.4, top: 0.10, right: 0.5, bottom: 0.22),
      // 与上一行重叠
      const ToothCellRect(left: 0.4, top: 0.18, right: 0.5, bottom: 0.30),
    ]);
    expect(tightened[0].bottom, lessThanOrEqualTo(tightened[1].top + 1e-9));

    final cleared = clearInventedToothWithoutVisit(
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 6,
        visitItem: null,
        chargeItem: '补交2026/09/25欠费',
        tooth: ToothCross(bottomLeft: '2'),
      ),
    );
    expect(cleared.tooth, isNull);

    final kept = clearInventedToothWithoutVisit(
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 7,
        visitItem: '隐形义齿',
        tooth: ToothCross(bottomRight: '3'),
      ),
    );
    expect(kept.tooth!.bottomRight, '3');
  });

  test('第一趟空+无就诊：二次填字不覆盖；垂直渗入保留第一趟单象限', () {
    final emptyVisit = [
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 6,
        visitItem: null,
        chargeItem: '补交欠费',
        tooth: null,
      ),
    ];
    final invented = applyToothCellPass(
      rows: emptyVisit,
      teeth: {'img-1#6': const ToothCross(bottomLeft: '2')},
    );
    expect(invented[0].tooth, isNull);

    final row7 = [
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 7,
        visitItem: '隐形义齿',
        tooth: ToothCross(bottomRight: '3'),
      ),
    ];
    final bled = applyToothCellPass(
      rows: row7,
      teeth: {
        'img-1#7': const ToothCross(
          topRight: '3',
          bottomLeft: '3',
          bottomRight: '3',
        ),
      },
    );
    expect(bled[0].tooth!.bottomRight, '3');
    expect(bled[0].tooth!.topRight, '');
    expect(bled[0].tooth!.bottomLeft, '');
    expect(
      looksLikeVerticalNeighborBleed(
        const ToothCross(bottomRight: '3'),
        const ToothCross(topRight: '3', bottomLeft: '3', bottomRight: '3'),
      ),
      isTrue,
    );
  });

  test('象限去重与邻列渗入守卫', () {
    expect(sanitizeToothQuadrant('11'), '1');
    expect(sanitizeToothQuadrant('1 1'), '1');
    expect(sanitizeToothQuadrant('135925'), '1352'); // 去 9、去重 5
    expect(sanitizeToothQuadrant('3034'), '34'); // 去 0、去重 3
    expect(sanitizeToothQuadrant('12567'), '12567');
    expect(
      toothLooksLikeColumnBleed(
        const ToothCross(topLeft: '135925', bottomLeft: '3034'),
      ),
      isTrue,
    );
    expect(
      toothLooksLikeColumnBleed(const ToothCross(topRight: '12')),
      isFalse,
    );
    expect(
      toothLooksLikeColumnBleed(
        const ToothCross(topLeft: '1', topRight: '12567', bottomLeft: '21'),
      ),
      isFalse,
      reason: '合法多象限合计可超过 8 位',
    );
    final bled = normalizeToothCross(
      const ToothCross(topLeft: '135925', bottomLeft: '3034'),
    );
    expect(toothHasQuadrant(bled), isFalse);
    expect(bled.uncertain, isTrue);
    final deduped = normalizeToothCross(const ToothCross(bottomLeft: '11'));
    expect(deduped.bottomLeft, '1');
    expect(deduped.uncertain, isFalse);
  });

  test('二次识别像电话渗入时不覆盖第一趟', () {
    final provisional = [
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 1,
        visitItem: '卡环',
        tooth: ToothCross(topRight: '12'),
      ),
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 6,
        visitItem: null,
        tooth: null,
      ),
    ];
    // 模拟二次结果经 toothCrossFromJson/normalize 后：渗入被清空
    final teeth = {
      'img-1#1': normalizeToothCross(
        const ToothCross(topLeft: '135925', bottomLeft: '3034'),
      ),
      'img-1#6': normalizeToothCross(
        const ToothCross(topLeft: '135925', bottomLeft: '3034'),
      ),
    };
    expect(toothHasQuadrant(teeth['img-1#1']), isFalse);
    final merged = applyToothCellPass(rows: provisional, teeth: teeth);
    expect(merged[0].tooth!.topRight, '12'); // 保留第一趟
    expect(merged[1].tooth, isNull); // 空行保持空，不被臆造
  });

  test('裁切牙位格得到 JPEG 小图，短边至少可读', () {
    final bytes = _gridJpeg();
    const cell = ToothCellRect(
      left: 0.35,
      top: 0.12,
      right: 0.45,
      bottom: 0.28,
    );
    final crop = cropToothCell(
      imageId: 'img-1',
      rowIndex: 1,
      imageBytes: bytes,
      cell: cell,
    );
    expect(crop, isNotNull);
    expect(crop!.mimeType, 'image/jpeg');
    final back = img.decodeJpg(crop.bytes)!;
    expect(back.width, greaterThanOrEqualTo(toothCellMinShortSide));
    expect(back.height, greaterThanOrEqualTo(1));
  });

  test('小图认到象限才覆盖；小图空则保留第一趟牙位', () {
    final cells = extractToothCells({
      'rows': [
        {
          'imageId': 'img-1',
          'rowIndex': 2,
          'toothCell': {'left': 0.1, 'top': 0.2, 'right': 0.2, 'bottom': 0.3},
        },
        {
          'imageId': 'img-1',
          'rowIndex': 3,
          'toothCell': {'left': 0.9, 'top': 0.2, 'right': 0.1, 'bottom': 0.3},
        },
      ],
    });
    expect(cells.length, 1);
    expect(cells.single.rowIndex, 2);

    final rows = [
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 2,
        visitItem: '洁牙',
        tooth: ToothCross(topLeft: '9'), // 第一趟误读，应被有字的小图覆盖
      ),
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 3,
        visitItem: '补牙',
        tooth: ToothCross(bottomLeft: '3'), // 小图空 → 必须保留
      ),
    ];
    final merged = applyToothCellPass(
      rows: rows,
      teeth: {
        'img-1#2': const ToothCross(bottomRight: '8', uncertain: false),
        'img-1#3': const ToothCross(), // 空 → 不覆盖
      },
    );
    expect(merged[0].tooth!.bottomRight, '8');
    expect(merged[0].tooth!.note, '洁牙');
    expect(merged[0].tooth!.topLeft, '');
    expect(merged[1].tooth!.bottomLeft, '3');
    expect(merged[1].visitItem, '补牙');
  });

  test('二次识别整体认空时退回第一趟整页牙位', () {
    final provisional = [
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 1,
        visitItem: '卡环',
        tooth: ToothCross(topRight: '6'),
      ),
      const PaperRow(
        imageId: 'img-1',
        rowIndex: 2,
        visitItem: '洁牙',
        tooth: ToothCross(bottomLeft: '3'),
      ),
    ];
    final wiped = applyToothCellPass(
      rows: provisional,
      teeth: {
        // 错误裁格导致小图全空：合并后仍保留原象限（单行策略）
        'img-1#1': const ToothCross(),
        'img-1#2': const ToothCross(),
      },
    );
    expect(toothHasQuadrant(wiped[0].tooth), isTrue);
    expect(toothHasQuadrant(wiped[1].tooth), isTrue);

    // 若错误路径曾清空（模拟旧 bug），整体守卫要退回 provisional
    final emptied = [
      provisional[0].copyWith(
        tooth: const ToothCross(note: '卡环'),
        visitItem: '卡环',
      ),
      provisional[1].copyWith(clearTooth: true, visitItem: '洁牙'),
    ];
    final restored = preferProvisionalTeethIfCellPassEmpty(
      provisional: provisional,
      afterCellPass: emptied,
    );
    expect(restored[0].tooth!.topRight, '6');
    expect(restored[1].tooth!.bottomLeft, '3');
  });

  test('paperTableSchema 含 toothCell；第一趟保留整页牙位后备；无 bbox', () {
    expect(paperInstructions, isNot(contains('bbox')));
    expect(paperSchema().toString(), isNot(contains('bbox')));
    expect(paperTableInstructions, contains('toothCell'));
    expect(paperTableInstructions, isNot(contains('tooth 一律填 null')));
    expect(paperTableInstructions, contains('作为后备结果'));
    expect(paperTableSchema().toString(), contains('toothCell'));
    expect(paperTableSchema().toString(), isNot(contains('bbox')));
    expect(toothCellPassInstructions, contains('四象限'));
    expect(toothCellPassSchema()['required'], contains('rows'));
  });

  test('本地格线探测能估出牙位列单元格', () {
    final bytes = _gridJpeg();
    final grid = detectPaperTableGrid(bytes);
    expect(grid, isNotNull);
    expect(grid!.verticalXs.length, paperColumnCount + 1);
    final cell = grid.toothCellForRow(1);
    expect(cell, isNotNull);
    expect(cell!.isValid, isTrue);
    // 牙位列大约在 5/13 附近
    expect(cell.left, greaterThan(0.2));
    expect(cell.right, lessThan(0.7));
  });

  group('tooth quadrant ink realign', () {
    Uint8List _crossWithBlob({
      required bool blobLeft,
      required bool blobTop,
      int size = 120,
    }) {
      final image = img.Image(width: size, height: size);
      image.clear(img.ColorRgb8(255, 255, 255));
      final cx = size ~/ 2;
      final cy = size ~/ 2;
      // Cross arms
      for (var x = 20; x < size - 20; x++) {
        image.setPixelRgb(x, cy, 15, 15, 15);
        image.setPixelRgb(x, cy + 1, 15, 15, 15);
      }
      for (var y = 20; y < size - 20; y++) {
        image.setPixelRgb(cx, y, 15, 15, 15);
        image.setPixelRgb(cx + 1, y, 15, 15, 15);
      }
      // Digit-like blob away from arms
      final bx = blobLeft ? cx - 28 : cx + 22;
      final by = blobTop ? cy - 28 : cy + 22;
      for (var dy = 0; dy < 14; dy++) {
        for (var dx = 0; dx < 10; dx++) {
          image.setPixelRgb(bx + dx, by + dy, 10, 10, 10);
        }
      }
      return Uint8List.fromList(img.encodeJpg(image, quality: 95));
    }

    test('detectInkQuadrant maps UL/UR/LL/LR blobs', () {
      expect(
        detectInkQuadrant(_crossWithBlob(blobLeft: true, blobTop: true)),
        ToothQuadrantSlot.topLeft,
      );
      expect(
        detectInkQuadrant(_crossWithBlob(blobLeft: false, blobTop: true)),
        ToothQuadrantSlot.topRight,
      );
      expect(
        detectInkQuadrant(_crossWithBlob(blobLeft: true, blobTop: false)),
        ToothQuadrantSlot.bottomLeft,
      );
      expect(
        detectInkQuadrant(_crossWithBlob(blobLeft: false, blobTop: false)),
        ToothQuadrantSlot.bottomRight,
      );
    });

    test('empty cross (arms only) returns null', () {
      final image = img.Image(width: 100, height: 100);
      image.clear(img.ColorRgb8(255, 255, 255));
      final cx = 50;
      final cy = 50;
      for (var x = 15; x < 85; x++) {
        image.setPixelRgb(x, cy, 20, 20, 20);
      }
      for (var y = 15; y < 85; y++) {
        image.setPixelRgb(cx, y, 20, 20, 20);
      }
      final bytes = Uint8List.fromList(img.encodeJpg(image, quality: 95));
      expect(detectInkQuadrant(bytes), isNull);
    });

    test('realign moves flipped single digit UL←UR (甄战锋 case)', () {
      const wrong = ToothCross(topRight: '7');
      final fixed = realignSingleQuadrantByInk(
        wrong,
        ToothQuadrantSlot.topLeft,
      );
      expect(fixed.topLeft, '7');
      expect(fixed.topRight, '');
      expect(fixed.uncertain, isTrue);
    });

    test('realign moves flipped LR←LL (田爱珍 position)', () {
      const wrong = ToothCross(bottomLeft: '2');
      final fixed = realignSingleQuadrantByInk(
        wrong,
        ToothQuadrantSlot.bottomRight,
      );
      expect(fixed.bottomRight, '2');
      expect(fixed.bottomLeft, '');
    });

    test('realign leaves multi-quadrant and matching single alone', () {
      const multi = ToothCross(topLeft: '1', bottomLeft: '1');
      expect(
        realignSingleQuadrantByInk(multi, ToothQuadrantSlot.topRight),
        same(multi),
      );
      const ok = ToothCross(topLeft: '7');
      expect(
        realignSingleQuadrantByInk(ok, ToothQuadrantSlot.topLeft),
        same(ok),
      );
    });

    test('realignTeethByCropGeometry end-to-end for UL blob', () {
      final bytes = _crossWithBlob(blobLeft: true, blobTop: true);
      final teeth = realignTeethByCropGeometry(
        teeth: {'img#4': const ToothCross(topRight: '7')},
        crops: [
          ToothCellCrop(
            imageId: 'img',
            rowIndex: 4,
            bytes: bytes,
            mimeType: 'image/jpeg',
          ),
        ],
      );
      expect(teeth['img#4']!.topLeft, '7');
      expect(teeth['img#4']!.topRight, '');
    });
  });

  group('toothCellPass prompt quadrant mapping', () {
    test('few-shots pin UL→topLeft and handwritten 3 in LR', () {
      expect(toothCellPassInstructions, contains('交点【左上】→ tooth.topLeft'));
      expect(toothCellPassInstructions, contains('仅左上「7」→ topLeft="7"'));
      expect(toothCellPassInstructions, contains('不是 topRight'));
      expect(toothCellPassInstructions, contains('仅右下手写「3」→ bottomRight="3"'));
      expect(toothCellPassInstructions, contains('不要轻易写成「2」'));
      expect(paperInstructions, contains('左上≠右上'));
      expect(paperInstructions, contains('勿误成「2」'));
    });
  });
}
