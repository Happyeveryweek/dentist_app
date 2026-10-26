import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('退出登录立即清空唯一当前用户状态', () {
    final provider = UserProvider(
      currentUser: User(
        id: 1,
        username: 'doctor-a',
        password: 'password',
        role: 'doctor',
        doctor: '医生甲',
      ),
    );
    var notifications = 0;
    provider.addListener(() => notifications++);
    final previousRevision = provider.sessionRevision;

    provider.logout();

    expect(provider.currentUser, isNull);
    expect(provider.sessionRevision, previousRevision + 1);
    expect(notifications, greaterThan(0));
  });

  test('认证服务缺失时不提前清空已有当前用户', () async {
    final provider = UserProvider(
      currentUser: User(
        id: 2,
        username: 'doctor-b',
        password: 'password',
        role: 'doctor',
        doctor: '医生乙',
      ),
    );
    final previousRevision = provider.sessionRevision;

    // 未绑定认证服务时 authenticateUser 应直接返回 null，且保持现有会话，
    // 避免弱网登录竞态把首页打回登录页。
    final result = await provider.authenticateUser('doctor-b', 'password');

    expect(result, isNull);
    expect(provider.currentUser?.username, 'doctor-b');
    expect(provider.sessionRevision, previousRevision);
  });
}
