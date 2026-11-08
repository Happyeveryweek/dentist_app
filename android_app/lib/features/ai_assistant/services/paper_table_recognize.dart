import 'dart:convert';
import 'dart:typed_data';

import '../ai_rules.dart';
import 'ai_responses.dart';
import 'paper_table_cell.dart';
import 'recognition_document.dart';

/// 一行识别结果里附带的牙位格范围（不进 PaperRow，只用于裁图）。
class PaperRowToothCell {
  const PaperRowToothCell({
    required this.imageId,
    required this.rowIndex,
    required this.cell,
  });

  final String imageId;
  final int rowIndex;
  final ToothCellRect cell;

  String get ref => '$imageId#$rowIndex';
}

/// 从表格识别 JSON 抽出每行的 toothCell（忽略非法格）。
List<PaperRowToothCell> extractToothCells(Map<String, Object?> json) {
  final rows = json['rows'];
  if (rows is! List) return const [];
  final out = <PaperRowToothCell>[];
  final seen = <String>{};
  for (final raw in rows) {
    if (raw is! Map) continue;
    final imageId = raw['imageId'];
    final rowIndex = raw['rowIndex'];
    if (imageId is! String || imageId.trim().isEmpty) continue;
    final index = rowIndex is int ? rowIndex : int.tryParse('$rowIndex');
    if (index == null || index < 1) continue;
    final cell = toothCellRectFromJson(raw['toothCell']);
    if (cell == null) continue;
    final ref = '$imageId#$index';
    if (!seen.add(ref)) continue;
    out.add(PaperRowToothCell(imageId: imageId, rowIndex: index, cell: cell));
  }
  return out;
}

/// 模型没给 toothCell 时，用本地格线按 rowIndex 估牙位格。
List<PaperRowToothCell> toothCellsFromGrid({
  required PaperTableGrid grid,
  required String imageId,
  required Iterable<int> rowIndexes,
}) {
  final out = <PaperRowToothCell>[];
  for (final index in rowIndexes) {
    final cell = grid.toothCellForRow(index);
    if (cell == null || !cell.isValid) continue;
    out.add(PaperRowToothCell(imageId: imageId, rowIndex: index, cell: cell));
  }
  return out;
}

/// 合并：优先用模型给的格，缺的再用本地格线补。
List<PaperRowToothCell> mergeToothCellSources({
  required List<PaperRowToothCell> fromModel,
  required List<PaperRowToothCell> fromGrid,
}) {
  final map = <String, PaperRowToothCell>{for (final c in fromGrid) c.ref: c};
  for (final c in fromModel) {
    map[c.ref] = c;
  }
  return map.values.toList()..sort((a, b) {
    final byImage = a.imageId.compareTo(b.imageId);
    if (byImage != 0) return byImage;
    return a.rowIndex.compareTo(b.rowIndex);
  });
}

/// 同图内按行号收紧 toothCell，并裁出小图（小 padding + 邻行夹取 + 上下边缘内收）。
List<ToothCellCrop> cropToothCellsForRows({
  required List<PaperRowToothCell> cells,
  required Map<String, Uint8List> imageBytesById,
}) {
  final byImage = <String, List<PaperRowToothCell>>{};
  for (final cell in cells) {
    byImage.putIfAbsent(cell.imageId, () => []).add(cell);
  }
  final tightened = <PaperRowToothCell>[];
  for (final entry in byImage.entries) {
    final ordered = [...entry.value]
      ..sort((a, b) => a.rowIndex.compareTo(b.rowIndex));
    final rects = tightenToothCellRowBands([for (final c in ordered) c.cell]);
    for (var i = 0; i < ordered.length; i++) {
      tightened.add(
        PaperRowToothCell(
          imageId: ordered[i].imageId,
          rowIndex: ordered[i].rowIndex,
          cell: rects[i],
        ),
      );
    }
  }
  tightened.sort((a, b) {
    final byImageCmp = a.imageId.compareTo(b.imageId);
    if (byImageCmp != 0) return byImageCmp;
    return a.rowIndex.compareTo(b.rowIndex);
  });

  final crops = <ToothCellCrop>[];
  for (var i = 0; i < tightened.length; i++) {
    final cell = tightened[i];
    final bytes = imageBytesById[cell.imageId];
    if (bytes == null) continue;
    ToothCellRect? prev;
    ToothCellRect? next;
    if (i > 0 && tightened[i - 1].imageId == cell.imageId) {
      prev = tightened[i - 1].cell;
    }
    if (i + 1 < tightened.length && tightened[i + 1].imageId == cell.imageId) {
      next = tightened[i + 1].cell;
    }
    final crop = cropToothCell(
      imageId: cell.imageId,
      rowIndex: cell.rowIndex,
      imageBytes: bytes,
      cell: cell.cell,
      previousCell: prev,
      nextCell: next,
    );
    // 中带几乎无字：空十字或裁偏，跳过二次识别以免臆造。
    if (crop != null && !toothCropMostlyBlank(crop.bytes)) {
      crops.add(crop);
    }
  }
  return crops;
}

/// 牙位小图二次识别的请求体。
Map<String, Object?> buildToothCellPassBody({
  required String model,
  required List<ToothCellCrop> crops,
}) {
  final images = <AiImagePart>[
    for (final crop in crops)
      AiImagePart(
        mimeType: crop.mimeType,
        base64Data: base64Encode(crop.bytes),
      ),
  ];
  return buildResponsesBody(
    model: model,
    instructions: toothCellPassInstructions,
    userText: jsonEncode({
      'cells': [
        for (var i = 0; i < crops.length; i++)
          {
            'imagePosition': i + 1,
            'imageId': crops[i].imageId,
            'rowIndex': crops[i].rowIndex,
          },
      ],
      'instruction':
          '下面按顺序附上牙位列整格小图。每张小图只认这一格里的十字四象限；'
          'imagePosition 与图片顺序一一对应，imageId、rowIndex 必须原样写回。',
    }),
    images: images,
    schema: toothCellPassSchema(),
    schemaName: 'tooth_cell_pass',
  );
}

/// 解析牙位二次识别结果：key = imageId#rowIndex。
Map<String, ToothCross> parseToothCellPass(Map<String, Object?> json) {
  final rows = json['rows'];
  if (rows is! List) return const {};
  final out = <String, ToothCross>{};
  for (final raw in rows) {
    if (raw is! Map) continue;
    final imageId = raw['imageId'];
    final rowIndex = raw['rowIndex'];
    if (imageId is! String || imageId.trim().isEmpty) continue;
    final index = rowIndex is int ? rowIndex : int.tryParse('$rowIndex');
    if (index == null) continue;
    final toothRaw = raw['tooth'];
    if (toothRaw == null) {
      out['$imageId#$index'] = const ToothCross();
      continue;
    }
    final tooth = toothCrossFromJson(toothRaw);
    // normalize 可能因邻列渗入已标 uncertain；与模型 uncertain 取或。
    final uncertain =
        tooth.uncertain || (toothRaw is Map && toothRaw['uncertain'] == true);
    out['$imageId#$index'] = tooth.copyWith(
      uncertain: uncertain,
      checkReason: tooth.checkReason,
    );
  }
  return out;
}

/// 若模型只填了一个象限，但裁图墨迹质心落在另一象限，则把该字符串挪到墨迹象限。
/// 多象限 / 空牙位不动，避免破坏已有 bleed 守卫。
ToothCross realignSingleQuadrantByInk(ToothCross tooth, ToothQuadrantSlot ink) {
  String q(ToothQuadrantSlot s) => switch (s) {
    ToothQuadrantSlot.topLeft => tooth.topLeft.trim(),
    ToothQuadrantSlot.topRight => tooth.topRight.trim(),
    ToothQuadrantSlot.bottomLeft => tooth.bottomLeft.trim(),
    ToothQuadrantSlot.bottomRight => tooth.bottomRight.trim(),
  };
  final filled = <ToothQuadrantSlot>[
    if (tooth.topLeft.trim().isNotEmpty) ToothQuadrantSlot.topLeft,
    if (tooth.topRight.trim().isNotEmpty) ToothQuadrantSlot.topRight,
    if (tooth.bottomLeft.trim().isNotEmpty) ToothQuadrantSlot.bottomLeft,
    if (tooth.bottomRight.trim().isNotEmpty) ToothQuadrantSlot.bottomRight,
  ];
  if (filled.length != 1) return tooth;
  final from = filled.single;
  if (from == ink) return tooth;
  final value = q(from);
  if (value.isEmpty) return tooth;
  return ToothCross(
    topLeft: ink == ToothQuadrantSlot.topLeft ? value : '',
    topRight: ink == ToothQuadrantSlot.topRight ? value : '',
    bottomLeft: ink == ToothQuadrantSlot.bottomLeft ? value : '',
    bottomRight: ink == ToothQuadrantSlot.bottomRight ? value : '',
    note: tooth.note,
    uncertain: true,
    checkReason: tooth.checkReason ?? '牙位象限已按十字墨迹校正，请对照原图确认',
  );
}

/// 对二次识别结果做轻量几何校正：单象限内容跟裁图墨迹象限不一致时挪位。
Map<String, ToothCross> realignTeethByCropGeometry({
  required Map<String, ToothCross> teeth,
  required List<ToothCellCrop> crops,
}) {
  if (teeth.isEmpty || crops.isEmpty) return teeth;
  final byKey = <String, ToothCellCrop>{
    for (final c in crops) '${c.imageId}#${c.rowIndex}': c,
  };
  final out = <String, ToothCross>{};
  for (final e in teeth.entries) {
    final crop = byKey[e.key];
    if (crop == null) {
      out[e.key] = e.value;
      continue;
    }
    final ink = detectInkQuadrant(crop.bytes);
    if (ink == null) {
      out[e.key] = e.value;
      continue;
    }
    out[e.key] = realignSingleQuadrantByInk(e.value, ink);
  }
  return out;
}

/// 用小图识别到的象限覆盖原行牙位（仅当小图认到象限）；note 优先用本行就诊项目。
List<PaperRow> applyToothCellPass({
  required List<PaperRow> rows,
  required Map<String, ToothCross> teeth,
  bool appointmentBook = false,
}) {
  final merged = [
    for (final row in rows)
      teeth.isEmpty
          ? row
          : _withToothFromPass(row, teeth, appointmentBook: appointmentBook),
  ];
  return guardEmptyVisitTeeth(merged);
}

bool toothHasQuadrant(ToothCross? tooth) {
  if (tooth == null) return false;
  return tooth.topLeft.trim().isNotEmpty ||
      tooth.topRight.trim().isNotEmpty ||
      tooth.bottomLeft.trim().isNotEmpty ||
      tooth.bottomRight.trim().isNotEmpty;
}

/// 第一趟只有一个象限且为单字符，二次却在多个象限填了同一个字：多半是邻行十字渗入。
bool looksLikeVerticalNeighborBleed(ToothCross? previous, ToothCross next) {
  if (previous == null || !toothHasQuadrant(previous)) return false;
  String compact(String s) => compactToothQuadrant(s);
  final prevFilled =
      [
        compact(previous.topLeft),
        compact(previous.topRight),
        compact(previous.bottomLeft),
        compact(previous.bottomRight),
      ].where((q) => q.isNotEmpty).toList();
  final nextFilled =
      [
        compact(next.topLeft),
        compact(next.topRight),
        compact(next.bottomLeft),
        compact(next.bottomRight),
      ].where((q) => q.isNotEmpty).toList();
  if (prevFilled.length != 1) return false;
  if (nextFilled.length <= 1) return false;
  final digit = prevFilled.single;
  if (digit.length != 1) return false;
  return nextFilled.every((q) => q == digit);
}

PaperRow _withToothFromPass(
  PaperRow row,
  Map<String, ToothCross> teeth, {
  bool appointmentBook = false,
}) {
  final next = teeth['${row.imageId}#${row.rowIndex}'];
  if (next == null) return row;
  // 小图没认出象限：保留第一趟整页牙位，绝不能清空成空十字。
  if (!toothHasQuadrant(next)) return row;
  // 第一趟已是空牙位且无就诊项目：禁止二次识别凭空填字（邻行渗入/噪点常见）。
  if (!toothHasQuadrant(row.tooth) &&
      blankToNull(appointmentBook ? row.appointmentItem : row.visitItem) ==
          null) {
    return row;
  }
  // 第一趟单象限单字，二次多象限同一字：视为垂直邻行渗入，保留第一趟。
  if (looksLikeVerticalNeighborBleed(row.tooth, next)) {
    return row;
  }
  final note = appointmentBook ? '' : blankToNull(row.visitItem) ?? next.note;
  return row.copyWith(tooth: next.copyWith(note: note));
}

/// 无就诊项目的补交／欠费行：纸面牙位应为空，清掉臆造象限。
PaperRow clearInventedToothWithoutVisit(PaperRow row) {
  if (blankToNull(row.visitItem) != null) return row;
  if (!toothHasQuadrant(row.tooth)) return row;
  final charge = blankToNull(row.chargeItem) ?? '';
  final feeDebt = RegExp(r'补交|欠费|欠款|补缴').hasMatch(charge);
  if (!feeDebt) return row;
  return row.copyWith(clearTooth: true);
}

List<PaperRow> guardEmptyVisitTeeth(List<PaperRow> rows) => [
  for (final row in rows) clearInventedToothWithoutVisit(row),
];

/// 二次识别整体失败或几乎全空时：退回第一趟整页牙位。
List<PaperRow> preferProvisionalTeethIfCellPassEmpty({
  required List<PaperRow> provisional,
  required List<PaperRow> afterCellPass,
}) {
  final before = provisional.where((r) => toothHasQuadrant(r.tooth)).length;
  final after = afterCellPass.where((r) => toothHasQuadrant(r.tooth)).length;
  if (before > 0 && after == 0) return provisional;
  return afterCellPass;
}

/// 首次表格识别：文字列 + toothCell；牙位象限留给小图二次识别。
RecognitionDocument parseTableRecognition(Map<String, Object?> json) {
  return parseRecognition(json);
}
