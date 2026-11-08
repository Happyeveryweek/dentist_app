import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 牙位列在 13 列表头中的 0-based 下标：
/// 就诊日期、姓名、性别、年龄、地址、牙位、…
const paperToothColumnIndex = 5;
const paperColumnCount = 13;

/// 裁格时相对单元格的外扩：左右要小，避免吃进地址/就诊项目/电话列。
const toothCellPadFractionX = 0.03;

/// 上下外扩必须很小，否则会吃进上一行/下一行牙位数字（垂直渗入）。
const toothCellPadFractionY = 0.02;

/// 兼容旧名：取左右外扩。
const toothCellPadFraction = toothCellPadFractionX;

/// 外扩下限（像素），小格也至少留出几像素。
const toothCellMinPadPx = 2;

/// 裁图后上下再内收的比例（去掉贴边的邻行墨迹），相对裁图高度。
const toothCellEdgeErodeFraction = 0.08;

/// 判断空白时忽略上下边缘的比例（邻行数字常落在裁图顶/底）。
const toothCropBlankEdgeIgnore = 0.20;

/// 裁出的牙位小图短边至少这么大，便于模型看清十字数字。
const toothCellMinShortSide = 128;

/// 牙位格在整图上的归一化范围（0~1，相对准备后的识别图）。
class ToothCellRect {
  const ToothCellRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  bool get isValid =>
      left.isFinite &&
      top.isFinite &&
      right.isFinite &&
      bottom.isFinite &&
      left >= 0 &&
      top >= 0 &&
      right <= 1 &&
      bottom <= 1 &&
      right > left &&
      bottom > top &&
      (right - left) >= 0.01 &&
      (bottom - top) >= 0.005;

  ToothCellRect padded({
    double fractionX = toothCellPadFractionX,
    double fractionY = toothCellPadFractionY,
    double? fraction,
    int minPadPx = toothCellMinPadPx,
    required int imageWidth,
    required int imageHeight,
  }) {
    if (imageWidth <= 0 || imageHeight <= 0) return this;
    final fx = fraction ?? fractionX;
    final fy = fraction ?? fractionY;
    final w = right - left;
    final h = bottom - top;
    final padX = math.max(w * fx, minPadPx / imageWidth);
    final padY = math.max(h * fy, minPadPx / imageHeight);
    return ToothCellRect(
      left: (left - padX).clamp(0.0, 1.0),
      top: (top - padY).clamp(0.0, 1.0),
      right: (right + padX).clamp(0.0, 1.0),
      bottom: (bottom + padY).clamp(0.0, 1.0),
    );
  }

  /// 像素矩形（含右下开区间宽高）。
  ({int x, int y, int width, int height}) pixelBox(
    int imageWidth,
    int imageHeight,
  ) {
    final x0 = (left * imageWidth).floor().clamp(0, imageWidth - 1);
    final y0 = (top * imageHeight).floor().clamp(0, imageHeight - 1);
    final x1 = (right * imageWidth).ceil().clamp(x0 + 1, imageWidth);
    final y1 = (bottom * imageHeight).ceil().clamp(y0 + 1, imageHeight);
    return (x: x0, y: y0, width: x1 - x0, height: y1 - y0);
  }
}

class ToothCellCrop {
  const ToothCellCrop({
    required this.imageId,
    required this.rowIndex,
    required this.bytes,
    required this.mimeType,
  });

  final String imageId;
  final int rowIndex;
  final Uint8List bytes;
  final String mimeType;
}

/// 从模型返回的 toothCell 对象解析归一化格；非法返回 null。
ToothCellRect? toothCellRectFromJson(Object? raw) {
  if (raw is! Map) return null;
  double? numOf(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  final left = numOf(raw['left']);
  final top = numOf(raw['top']);
  final right = numOf(raw['right']);
  final bottom = numOf(raw['bottom']);
  if (left == null || top == null || right == null || bottom == null) {
    return null;
  }
  final rect = ToothCellRect(
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
  return rect.isValid ? rect : null;
}

/// 把外扩后的格裁进本行带：不超过上一行下沿与下一行上沿的中线，避免垂直渗入。
ToothCellRect clipPaddedToothCellToRowBand({
  required ToothCellRect cell,
  required ToothCellRect padded,
  ToothCellRect? previous,
  ToothCellRect? next,
}) {
  var top = padded.top;
  var bottom = padded.bottom;
  if (previous != null) {
    final gapMid = (previous.bottom + cell.top) / 2;
    final floor = math.max(previous.bottom, gapMid);
    if (top < floor) top = floor;
  }
  if (next != null) {
    final gapMid = (cell.bottom + next.top) / 2;
    final ceil = math.min(next.top, gapMid);
    if (bottom > ceil) bottom = ceil;
  }
  // 即便没有邻格，也不让外扩超过本格高度的一小部分。
  final maxOut = (cell.bottom - cell.top) * 0.04;
  if (top < cell.top - maxOut) top = cell.top - maxOut;
  if (bottom > cell.bottom + maxOut) bottom = cell.bottom + maxOut;
  if (top < 0) top = 0;
  if (bottom > 1) bottom = 1;
  if (bottom - top < 0.004) {
    return cell; // 退化：邻格重叠严重时退回未外扩本格
  }
  return ToothCellRect(
    left: padded.left,
    top: top,
    right: padded.right,
    bottom: bottom,
  );
}

/// 裁图上下边缘涂白，去掉贴边渗入的邻行数字。
img.Image erodeToothCropVerticalEdges(
  img.Image crop, {
  double fraction = toothCellEdgeErodeFraction,
}) {
  if (crop.height < 8 || fraction <= 0) return crop;
  final band = math.max(1, (crop.height * fraction).round());
  final white = img.ColorRgb8(255, 255, 255);
  for (var y = 0; y < band; y++) {
    for (var x = 0; x < crop.width; x++) {
      crop.setPixel(x, y, white);
      crop.setPixel(x, crop.height - 1 - y, white);
    }
  }
  return crop;
}

/// 裁切牙位整格（带 padding，并夹到本行带），必要时放大短边。失败返回 null。
ToothCellCrop? cropToothCell({
  required String imageId,
  required int rowIndex,
  required Uint8List imageBytes,
  required ToothCellRect cell,
  ToothCellRect? previousCell,
  ToothCellRect? nextCell,
  double padFractionX = toothCellPadFractionX,
  double padFractionY = toothCellPadFractionY,
  int minPadPx = toothCellMinPadPx,
  int jpegQuality = 90,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(imageBytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) return null;
  var padded = cell.padded(
    fractionX: padFractionX,
    fractionY: padFractionY,
    minPadPx: minPadPx,
    imageWidth: decoded.width,
    imageHeight: decoded.height,
  );
  padded = clipPaddedToothCellToRowBand(
    cell: cell,
    padded: padded,
    previous: previousCell,
    next: nextCell,
  );
  if (!padded.isValid) return null;
  final box = padded.pixelBox(decoded.width, decoded.height);
  if (box.width < 4 || box.height < 4) return null;
  var crop = img.copyCrop(
    decoded,
    x: box.x,
    y: box.y,
    width: box.width,
    height: box.height,
  );
  crop = erodeToothCropVerticalEdges(crop);
  final short = math.min(crop.width, crop.height);
  if (short > 0 && short < toothCellMinShortSide) {
    final scale = toothCellMinShortSide / short;
    crop = img.copyResize(
      crop,
      width: math.max(1, (crop.width * scale).round()),
      height: math.max(1, (crop.height * scale).round()),
      interpolation: img.Interpolation.cubic,
    );
  }
  final jpeg = img.encodeJpg(crop, quality: jpegQuality);
  return ToothCellCrop(
    imageId: imageId,
    rowIndex: rowIndex,
    bytes: Uint8List.fromList(jpeg),
    mimeType: 'image/jpeg',
  );
}

/// 轻量格线探测：投影峰值找横竖线。扫描件较稳，手机斜拍可能失败，仅作模型 toothCell 的后备。
class PaperTableGrid {
  const PaperTableGrid({
    required this.verticalXs,
    required this.horizontalYs,
    this.toothColumnIndex = paperToothColumnIndex,
  });
  final int toothColumnIndex;

  /// 竖线 x，归一化，长度应为列数 + 1。
  final List<double> verticalXs;

  /// 横线 y，归一化；第一条通常是表头下沿，之后每隔一行一条。
  final List<double> horizontalYs;

  ToothCellRect? toothCellForRow(int rowIndex) {
    if (rowIndex < 1) return null;
    if (verticalXs.length < toothColumnIndex + 2) return null;
    // horizontalYs[0] = 表头下／第一数据行上沿；rowIndex 对应 ys[rowIndex-1]..ys[rowIndex]
    if (horizontalYs.length < rowIndex + 1) return null;
    return ToothCellRect(
      left: verticalXs[toothColumnIndex],
      top: horizontalYs[rowIndex - 1],
      right: verticalXs[toothColumnIndex + 1],
      bottom: horizontalYs[rowIndex],
    );
  }
}

/// 从准备后的识别图估计表格格线。失败返回 null。
PaperTableGrid? detectPaperTableGrid(
  Uint8List imageBytes, {
  int? columnCount,
  int toothColumnIndex = paperToothColumnIndex,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(imageBytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null || decoded.width < 80 || decoded.height < 80) return null;
  final gray = img.grayscale(decoded);
  final w = gray.width;
  final h = gray.height;
  // 暗像素：低于整图均值的 85%。
  var sum = 0;
  for (final p in gray) {
    sum += p.r.toInt();
  }
  final mean = sum / (w * h);
  final darkCut = (mean * 0.85).clamp(0.0, 250.0);

  final hProj = List<int>.filled(h, 0);
  final vProj = List<int>.filled(w, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (gray.getPixel(x, y).r < darkCut) {
        hProj[y] += 1;
        vProj[x] += 1;
      }
    }
  }
  final hLines = _projectionPeaks(
    hProj,
    minGap: math.max(6, h ~/ 80),
    minValue: (w * 0.35).round(),
  );
  final vLines = _projectionPeaks(
    vProj,
    minGap: math.max(4, w ~/ 100),
    minValue: (h * 0.35).round(),
  );
  final columns =
      columnCount ??
      (vLines.length >= paperColumnCount + 1 ? paperColumnCount : 11);
  if (vLines.length < columns + 1 || toothColumnIndex >= columns) return null;
  if (hLines.length < 3) return null;

  // 竖线取最接近 14 条的一组（覆盖最宽跨度）。
  final vertical = _pickEvenlySpaced(vLines, columns + 1);
  if (vertical.length < columns + 1) return null;

  return PaperTableGrid(
    toothColumnIndex: toothColumnIndex,
    verticalXs: [for (final x in vertical) x / w],
    horizontalYs: [for (final y in hLines) y / h],
  );
}

List<int> _projectionPeaks(
  List<int> proj, {
  required int minGap,
  required int minValue,
}) {
  final peaks = <int>[];
  for (var i = 1; i < proj.length - 1; i++) {
    final v = proj[i];
    if (v < minValue) continue;
    if (v < proj[i - 1] || v < proj[i + 1]) continue;
    if (peaks.isNotEmpty && i - peaks.last < minGap) {
      if (v > proj[peaks.last]) peaks[peaks.length - 1] = i;
      continue;
    }
    peaks.add(i);
  }
  return peaks;
}

/// 从已排序的峰值里挑 [count] 条，尽量均匀覆盖首尾。
List<int> _pickEvenlySpaced(List<int> sorted, int count) {
  if (sorted.length <= count) return List<int>.from(sorted);
  final first = sorted.first;
  final last = sorted.last;
  if (last <= first) return sorted.take(count).toList();
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final target = first + ((last - first) * i / (count - 1)).round();
    var best = sorted.first;
    var bestDist = (best - target).abs();
    for (final p in sorted) {
      final d = (p - target).abs();
      if (d < bestDist) {
        best = p;
        bestDist = d;
      }
    }
    if (out.isEmpty || out.last != best) out.add(best);
  }
  // 去重后若不足，补回原峰值。
  if (out.length < count) {
    for (final p in sorted) {
      if (!out.contains(p)) out.add(p);
      if (out.length >= count) break;
    }
    out.sort();
  }
  return out.take(count).toList();
}

/// 裁出的牙位小图中心区域几乎无数字墨迹：二次识别不宜覆盖第一趟。
/// 只统计去掉上下边缘后的中带，避免把邻行渗入的墨点当成「本格有字」。
bool toothCropMostlyBlank(
  Uint8List imageBytes, {
  double maxInkRatio = 0.015,
  int darkBelow = 140,
  double edgeIgnore = toothCropBlankEdgeIgnore,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(imageBytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) return true;
  final gray = img.grayscale(decoded);
  final h = gray.height;
  final w = gray.width;
  if (h <= 0 || w <= 0) return true;
  final y0 = (h * edgeIgnore).floor().clamp(0, h - 1);
  final y1 = (h * (1 - edgeIgnore)).ceil().clamp(y0 + 1, h);
  var dark = 0;
  var total = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = 0; x < w; x++) {
      total += 1;
      if (gray.getPixel(x, y).r.toInt() < darkBelow) dark += 1;
    }
  }
  if (total <= 0) return true;
  return dark / total < maxInkRatio;
}

/// 收紧各行 toothCell，使相邻行 bbox 不重叠（模型常把下一行上沿画进本格）。
List<ToothCellRect> tightenToothCellRowBands(
  List<ToothCellRect> cellsInRowOrder,
) {
  if (cellsInRowOrder.length <= 1) {
    return List<ToothCellRect>.from(cellsInRowOrder);
  }
  final tops = [for (final c in cellsInRowOrder) c.top];
  final bottoms = [for (final c in cellsInRowOrder) c.bottom];
  for (var i = 0; i < cellsInRowOrder.length - 1; i++) {
    final mid = (bottoms[i] + tops[i + 1]) / 2;
    if (bottoms[i] > mid) bottoms[i] = mid;
    if (tops[i + 1] < mid) tops[i + 1] = mid;
  }
  return [
    for (var i = 0; i < cellsInRowOrder.length; i++)
      ToothCellRect(
        left: cellsInRowOrder[i].left,
        top: tops[i].clamp(0.0, 1.0),
        right: cellsInRowOrder[i].right,
        bottom: math.max(bottoms[i], tops[i] + 0.004).clamp(0.0, 1.0),
      ),
  ];
}

enum ToothQuadrantSlot { topLeft, topRight, bottomLeft, bottomRight }

/// 在牙位格裁图里找十字交点与非十字墨迹质心，推断「纸面坐标」下数字所在象限。
/// 仅当能稳定检出十字臂、且格内有足够离臂墨迹时返回；空十字 / 不可靠返回 null。
/// 坐标相对裁图像素：左=纸面 Left，上=纸面 Top（调用方须保证裁图已按 EXIF 正向）。
ToothQuadrantSlot? detectInkQuadrant(Uint8List jpegBytes) {
  final decoded = img.decodeImage(jpegBytes);
  if (decoded == null) return null;
  final gray = img.grayscale(decoded);
  final w = gray.width;
  final h = gray.height;
  if (w < 20 || h < 20) return null;

  final x0 = (w * 0.08).round();
  final x1 = (w * 0.92).round();
  final y0 = (h * 0.08).round();
  final y1 = (h * 0.92).round();
  if (x1 <= x0 + 4 || y1 <= y0 + 4) return null;

  var sumLum = 0;
  var nLum = 0;
  for (var y = y0; y < y1; y += 2) {
    for (var x = x0; x < x1; x += 2) {
      sumLum += gray.getPixel(x, y).r.toInt();
      nLum += 1;
    }
  }
  if (nLum == 0) return null;
  final meanLum = sumLum / nLum;
  final darkBelow = math.min(150, (meanLum * 0.72).round()).clamp(40, 150);

  bool dark(int x, int y) => gray.getPixel(x, y).r.toInt() < darkBelow;

  final hProj = List<int>.filled(h, 0);
  final vProj = List<int>.filled(w, 0);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (!dark(x, y)) continue;
      hProj[y] += 1;
      vProj[x] += 1;
    }
  }

  final cy0 = (h * 0.22).round();
  final cy1 = (h * 0.78).round();
  final cx0 = (w * 0.22).round();
  final cx1 = (w * 0.78).round();
  var cy = (y0 + y1) ~/ 2;
  var cx = (x0 + x1) ~/ 2;
  var bestH = -1;
  var bestV = -1;
  for (var y = cy0; y < cy1; y++) {
    if (hProj[y] > bestH) {
      bestH = hProj[y];
      cy = y;
    }
  }
  for (var x = cx0; x < cx1; x++) {
    if (vProj[x] > bestV) {
      bestV = vProj[x];
      cx = x;
    }
  }
  final minArmH = math.max(3, ((x1 - x0) * 0.12).round());
  final minArmV = math.max(3, ((y1 - y0) * 0.12).round());
  if (bestH < minArmH || bestV < minArmV) return null;

  final arm = math.max(2, (math.min(w, h) * 0.05).round());
  var sumX = 0;
  var sumY = 0;
  var count = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (!dark(x, y)) continue;
      if ((x - cx).abs() <= arm || (y - cy).abs() <= arm) continue;
      sumX += x;
      sumY += y;
      count += 1;
    }
  }
  // 空十字只有臂墨，count 应很小；单数字通常数十像素以上
  final minInk = math.max(10, (w * h * 0.0015).round());
  if (count < minInk) return null;

  final mx = sumX / count;
  final my = sumY / count;
  final dx = mx - cx;
  final dy = my - cy;
  final clear = math.max(2.5, math.min(w, h) * 0.055);
  if (dx.abs() < clear && dy.abs() < clear) return null;

  final left = dx < 0;
  final top = dy < 0;
  if (top && left) return ToothQuadrantSlot.topLeft;
  if (top && !left) return ToothQuadrantSlot.topRight;
  if (!top && left) return ToothQuadrantSlot.bottomLeft;
  return ToothQuadrantSlot.bottomRight;
}
