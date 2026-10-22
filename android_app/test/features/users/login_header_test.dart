import 'package:dentist_app/features/users/widgets/login_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('登录页顶部用黏土牙宝替换蓝色牙齿图标', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.blueGrey,
          body: Center(child: LoginHeader(logoSize: 100, fontSize: 24)),
        ),
      ),
    );
    final image = tester.widget<Image>(
      find.byKey(const ValueKey('login-clay-tooth')),
    );
    expect(
      (image.image as AssetImage).assetName,
      'assets/images/ai_clay_tooth.webp',
    );
    expect(image.width, closeTo(88, 0.01));
  });
}
