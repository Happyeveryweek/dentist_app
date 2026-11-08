import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:dentist_app/features/patients/widgets/patient_statistics_distribution_card.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('196 类地址的完整色环不会被分隔间隙吞掉', (tester) async {
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(
                width: 390,
                child: PatientStatisticsDistributionCard(
                  title: '地址分布',
                  kind: PatientDistributionKind.address,
                  groups: {
                    for (var i = 0; i < 196; i++)
                      '示例村$i': [
                        Patient(
                          id: i,
                          name: '示例$i',
                          age: 30,
                          gender: '男',
                          phone: '',
                        ),
                      ],
                  },
                  onGroupTap: (_, __) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ring = tester.getRect(find.byType(PieChart));
    final origin = tester.getTopLeft(find.byKey(boundary));
    final object = boundary.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary) throw StateError('missing boundary');
    final bytes = await tester.runAsync(() async {
      final image = await object.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = (image.width, data);
      image.dispose();
      return result;
    });
    if (bytes == null || bytes.$2 == null) throw StateError('missing pixels');
    final rgba = bytes.$2;
    if (rgba == null) throw StateError('missing rgba');
    var colored = 0;
    for (var i = 0; i < 360; i++) {
      final angle = i / 180 * math.pi;
      final x = (ring.center.dx - origin.dx + math.cos(angle) * 39).floor();
      final y = (ring.center.dy - origin.dy + math.sin(angle) * 39).floor();
      final offset = (y * bytes.$1 + x) * 4;
      if (rgba.getUint8(offset) +
              rgba.getUint8(offset + 1) +
              rgba.getUint8(offset + 2) <
          720) {
        colored++;
      }
    }
    expect(colored, greaterThan(320), reason: '完整环至少应有九成位置可见颜色，不能被大量固定间隙擦除');
    expect(tester.takeException(), isNull);
  });
}
