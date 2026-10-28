import 'dart:async';

import 'package:dentist_app/features/users/widgets/user_dialog.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/user_detail_screen.dart';
import 'package:dentist_app/screens/users_screen.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

User account(int id, String username, String doctor, String role) => User(
  id: id,
  username: username,
  doctor: doctor,
  role: role,
  password: '',
  email: '$username@example.com',
  createdAt: DateTime(2025, 10, 22),
  modulePermissions: '{"patients":true}',
);

class _Users extends UserProvider {
  _Users() : super(currentUser: account(1, 'admin', '陈医生', UserRole.admin));
  final rows = [
    account(1, 'admin', '陈医生', UserRole.admin),
    account(2, 'wanglin', '王医生', UserRole.doctor),
    account(3, 'linqing', '林晴', UserRole.user),
  ];
  User? saved;
  Completer<bool>? pending;
  int writes = 0;
  @override
  Future<List<User>> getAllUsers() async => List.of(rows);
  @override
  Future<Map<String, dynamic>> getUserStatistics() async => {
    'totalUsers': rows.length,
    'adminCount': 1,
    'doctorCount': 1,
    'userCount': 1,
  };
  @override
  Future<void> forceRefreshUsers() async {}
  @override
  Future<bool> isUsernameExists(String username, {int? excludeId}) async =>
      false;
  @override
  Future<bool> isEmailExists(String email, {int? excludeId}) async => false;
  @override
  Future<int> addUser(User user) async {
    saved = user;
    writes++;
    return 4;
  }

  @override
  Future<bool> updateUser(User user) async {
    saved = user;
    writes++;
    final operation = pending;
    return operation == null ? true : await operation.future;
  }
}

Future<void> _show(
  WidgetTester tester,
  Widget child,
  _Users users, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<UserProvider>.value(
      value: users,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, int index, String value) async {
  final field = find.byType(TextFormField).at(index);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

void main() {
  testWidgets('列表按医生姓名、用户名和邮箱搜索，角色筛选与清空可组合', (tester) async {
    await _show(tester, const UsersScreen(), _Users());
    expect(
      find
          .text('王医生', findRichText: false)
          .evaluate()
          .where((e) => e.widget is Text)
          .isNotEmpty,
      isTrue,
    );
    for (final query in ['王医生', 'wanglin', 'wanglin@example.com']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(
        find
            .text('王医生', findRichText: false)
            .evaluate()
            .where((e) => e.widget is Text)
            .isNotEmpty,
        isTrue,
      );
      expect(find.text('林晴'), findsNothing);
    }
    await tester.tap(find.widgetWithText(ChoiceChip, '普通用户'));
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的用户'), findsOneWidget);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('林晴'), findsOneWidget);
    expect(
      find
          .text('王医生', findRichText: false)
          .evaluate()
          .where((e) => e.widget is Text)
          .isNotEmpty,
      isFalse,
    );
  });

  testWidgets('普通用户详情显示现有角色，无权限分配入口', (tester) async {
    final users = _Users();
    await _show(tester, UserDetailScreen(user: users.rows.last), users);
    expect(find.text('普通用户'), findsNWidgets(2));
    expect(find.text('未知'), findsNothing);
    expect(find.textContaining('权限'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('列表编辑打开完整页面，取消不提交', (tester) async {
    final users = _Users();
    await _show(tester, const UsersScreen(), users);
    await tester.tap(find.byTooltip('编辑用户').first);
    await tester.pumpAndSettle();
    expect(find.byType(UserDialog), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await fill(tester, 0, 'modified');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(users.saved, isNull);
    expect(find.byType(UsersScreen), findsOneWidget);
  });

  testWidgets('编辑留空密码保留日期和原权限字段，保存防重复点击', (tester) async {
    final users = _Users()..pending = Completer<bool>();
    await _show(tester, UserDialog(user: users.rows[1]), users);
    await tester.tap(find.text('保存修改'));
    await tester.pump();
    expect(users.writes, 1);
    expect(users.saved?.password, '');
    expect(users.saved?.id, 2);
    expect(users.saved?.createdAt, users.rows[1].createdAt);
    expect(users.saved?.modulePermissions, users.rows[1].modulePermissions);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(users.writes, 1);
    users.pending?.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('用户更新失败，请重试'), findsOneWidget);
  });

  testWidgets('新增必填及密码确认校验，选择医生后提交现有接口', (tester) async {
    final users = _Users();
    await _show(tester, const UsersScreen(), users);
    await tester.tap(find.byIcon(Icons.person_add_alt_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加用户').last);
    await tester.pumpAndSettle();
    expect(users.writes, 0);
    await fill(tester, 0, 'newdoctor');
    await fill(tester, 1, 'new@example.com');
    await fill(tester, 2, 'abcdef');
    await fill(tester, 3, 'different');
    await fill(tester, 4, '赵医生');
    await tester.tap(find.text('添加用户').last);
    await tester.pumpAndSettle();
    expect(find.text('两次输入的密码不一致'), findsOneWidget);
    expect(users.writes, 0);
    await fill(tester, 3, 'abcdef');
    await tester.ensureVisible(find.text('医生').last);
    await tester.tap(find.text('医生').last);
    await tester.tap(find.text('添加用户').last);
    await tester.pumpAndSettle();
    expect(users.writes, 1);
    expect(users.saved?.role, UserRole.doctor);
    expect(users.saved?.doctor, '赵医生');
  });

  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('用户四页 $width 宽、$scale 倍字体和键盘无布局异常', (tester) async {
        tester.view.physicalSize = Size(width, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final users = _Users();
        for (final page in [
          const UsersScreen(),
          UserDetailScreen(user: users.rows[1]),
          const UserDialog(),
          UserDialog(user: users.rows[1]),
        ]) {
          await _show(tester, page, users, scale: scale);
          expect(tester.takeException(), isNull);
          if (page is UserDialog) {
            tester.view.viewInsets = const FakeViewPadding(bottom: 280);
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.byType(TextFormField).last);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            tester.view.resetViewInsets();
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      });
    }
  }
}
