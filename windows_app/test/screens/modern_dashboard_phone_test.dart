import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/database_provider.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/screens/modern_dashboard_screen.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Patients extends PatientProvider {
  _Patients(this.patients);
  final List<Patient> patients;

  @override
  Future<List<Patient>> getAllPatients() async => patients;
}

class _Appointments extends AppointmentProvider {
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

class _Database extends DatabaseProvider {
  _Database([this.user]);
  final User? user;

  @override
  Future<User?> getCurrentUser() async => user;
}

// 1x1 透明 PNG，用于头像测试。
final _avatarPng = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130
]);

void main() {
  testWidgets('首页兼容空电话、普通电话、JSON 和列表电话', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final phoneCases = <Object?>[
      null,
      '',
      '13800138000',
      '["13900139000"]',
      ['13700137000']
    ];
    final patients = [
      for (var i = 0; i < phoneCases.length; i++)
        Patient(
            name: '患者$i',
            age: 30,
            gender: '男',
            phone: phoneCases[i],
            firstVisitDate: DateTime(2026)),
    ];
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<PatientProvider>(
            create: (_) => _Patients(patients)),
        ChangeNotifierProvider<AppointmentProvider>(
            create: (_) => _Appointments()),
        ChangeNotifierProvider<DatabaseProvider>(create: (_) => _Database()),
        ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const ModernDashboardScreen()),
    ));
    await tester.pump();
    // 首页有持续动画，使用固定帧推进，避免 pumpAndSettle 一直等待。
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.text('未设置'), findsNWidgets(2));
    for (final phone in ['13800138000', '13900139000', '13700137000']) {
      expect(find.text(phone), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('欢迎横幅显示时段问候、今日统计与刷新，各主题与窄窗口无溢出', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final variant in WindowsThemeVariant.values) {
      for (final width in [1600.0, 700.0]) {
        await tester.binding.setSurfaceSize(Size(width, 1200));
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<PatientProvider>(
                create: (_) => _Patients(const [])),
            ChangeNotifierProvider<AppointmentProvider>(
                create: (_) => _Appointments()),
            ChangeNotifierProvider<DatabaseProvider>(
                create: (_) => _Database()),
            ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
          ],
          child: MaterialApp(
              theme: AppTheme.resolve(variant),
              home: const ModernDashboardScreen()),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull, reason: '$variant / $width');
        final banner = find.byKey(const ValueKey('dashboard-welcome-banner'));
        expect(banner, findsOneWidget);
        final greeting = tester
                .widget<Text>(find.byKey(const ValueKey('dashboard-greeting')))
                .data ??
            '';
        expect(['上午好', '下午好', '晚上好'].any(greeting.startsWith), isTrue);
        expect(find.text('今天暂无待处理预约，祝您今天心情愉快！'), findsOneWidget);
        expect(find.byKey(const ValueKey('dashboard-refresh')), findsOneWidget);
        expect(find.byKey(const ValueKey('dashboard-avatar-fallback')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('dashboard-banner-decor')),
            findsOneWidget);
        if (width >= 1600) {
          // 今日标签与刷新按钮组靠横幅右侧对齐。
          final bannerRect = tester.getRect(banner);
          final chipsRect = tester
              .getRect(find.byKey(const ValueKey('dashboard-today-chips')));
          final refreshRect =
              tester.getRect(find.byKey(const ValueKey('dashboard-refresh')));
          expect(bannerRect.right - refreshRect.right, lessThanOrEqualTo(40));
          expect(refreshRect.left - chipsRect.right, lessThanOrEqualTo(24));
          // 今日统计只在横幅中出现一次，不再重复显示在今日预约标题栏。
          for (final label in ['已预约 0', '已完成 0', '未完成 0', '合计 0']) {
            expect(find.descendant(of: banner, matching: find.text(label)),
                findsOneWidget);
            expect(find.text(label), findsOneWidget);
          }
        } else {
          expect(find.byKey(const ValueKey('dashboard-today-chips')),
              findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });

  testWidgets('欢迎横幅有头像时显示用户头像', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<PatientProvider>(
            create: (_) => _Patients(const [])),
        ChangeNotifierProvider<AppointmentProvider>(
            create: (_) => _Appointments()),
        ChangeNotifierProvider<DatabaseProvider>(
            create: (_) => _Database(User(
                username: 'doctor',
                password: 'x',
                role: 'admin',
                imageData: _avatarPng))),
        ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const ModernDashboardScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const ValueKey('dashboard-avatar-image')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('dashboard-avatar-fallback')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
