import 'dart:async';
import '../../../providers/patient_image_provider.dart';
import '../../../providers/medical_record_provider.dart';
import '../../../providers/material_provider.dart';
import '../../../providers/purchase_provider.dart';
import '../../../providers/financial_provider.dart';
import '../../../providers/appointments_provider.dart';
import '../../../providers/patient_provider.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../providers/user_provider.dart';
import '../../../providers/database_provider.dart';
import '../../../utils/message_toast_helper.dart';
import '../../../utils/app_logger.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import '../../../widgets/loading_dialog.dart';
import 'login_credentials_service.dart';

/// 登录处理服务
class LoginHandler {
  static bool _loginInProgress = false;

  static Future<void> _refreshReplicaProviders(
    BuildContext context,
    DatabaseProvider database,
    UserProvider users,
  ) async {
    final patients = context.read<PatientProvider>();
    final appointments = context.read<AppointmentsProvider>();
    final financial = context.read<FinancialProvider>();
    final purchases = context.read<PurchaseProvider>();
    final materials = context.read<MaterialProvider>();
    final records = context.read<MedicalRecordProvider>();
    final images = context.read<PatientImageProvider>();
    await patients.initializeFromDatabase(database, userProvider: users);
    await appointments.initializeFromDatabase(database, userProvider: users);
    await financial.initializeFromDatabase(database);
    await purchases.initializeFromDatabase(database);
    await materials.initializeFromDatabase(database);
    await records.initializeFromDatabase(database);
    await images.initializeFromDatabase(database);
  }

  /// 处理登录
  static Future<void> handleLogin(
    BuildContext context,
    String username,
    String password,
    bool rememberPassword,
  ) async {
    if (username.isEmpty || password.isEmpty) {
      MessageToastHelper.showError(context, '请输入用户名和密码');
      return;
    }

    // 弱网下防止重复点击：第二次登录会清空/竞争会话，造成进首页又弹回登录。
    if (_loginInProgress) {
      MessageToastHelper.showWarning(context, '正在登录，请稍候...');
      return;
    }
    _loginInProgress = true;

    // 显示加载提示（保持到跳转完成，避免中途又可点登录）
    LoadingDialog.show(context, message: '正在登录...');
    var dialogVisible = true;

    void hideDialog() {
      if (!dialogVisible || !context.mounted) return;
      dialogVisible = false;
      LoadingDialog.hide(context);
    }

    try {
      final directory = SyncSessionFactory.configDirectory;
      if (directory != null) {
        await SyncSessionFactory.attachFromConfigDirectory(directory);
      }
      if (!context.mounted) return;
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);

      if (boundReplicaSession != null) await dbProvider.initDatabase();
      if (!context.mounted) return;

      // 再次确认数据库已初始化
      if (!dbProvider.isInitialized) {
        hideDialog();
        MessageToastHelper.showError(context, '数据库未初始化，请重启应用');
        return;
      }

      // 登录前确保用户认证服务已绑定到当前运行时数据源。
      await userProvider.initializeFromDatabase(dbProvider);
      if (!userProvider.initialized ||
          userProvider.dataSourceType != dbProvider.dbType) {
        if (context.mounted) {
          hideDialog();
          MessageToastHelper.showError(context, '本地数据库切换失败，请重启应用');
        }
        return;
      }

      final user = await userProvider.authenticateUser(username, password);

      if (user != null) {
        final userId = user.id;
        if (userId != null) {
          try {
            // 弱网同步不应卡住登录跳转；超时后仍进入首页，后台会继续重试。
            await SyncSessionFactory.recoverAuthenticatedUser(userId).timeout(
              const Duration(seconds: 12),
              onTimeout: () {
                AppLogger.info('登录后同步恢复超时，先进入首页');
                return null;
              },
            );
          } catch (error) {
            AppLogger.info('同步队列恢复失败: $error');
          }
        }
        if (context.mounted && boundReplicaSession != null) {
          try {
            await _refreshReplicaProviders(
              context,
              dbProvider,
              userProvider,
            ).timeout(const Duration(seconds: 8));
          } catch (error) {
            AppLogger.info('登录后刷新本地数据超时或失败: $error');
          }
        }
        // 保存登录信息
        await LoginCredentialsService.saveCredentials(
          username,
          password,
          rememberPassword,
        );

        if (context.mounted) {
          hideDialog();
          MessageToastHelper.showSuccess(context, '登录成功！欢迎回来，${user.username}');
          // 已在首页则不再二次跳转，避免闪烁。
          final route = ModalRoute.of(context);
          final name = route?.settings.name;
          if (name != '/home') {
            Navigator.of(context).pushReplacementNamed('/home');
          }
        }
      } else {
        // 登录失败
        if (context.mounted) {
          hideDialog();
          MessageToastHelper.showError(context, '用户名或密码错误');
        }
      }
    } catch (e) {
      hideDialog();

      if (context.mounted) {
        // 检查是否是数据库连接错误
        final errorMessage = e.toString().toLowerCase();
        if (errorMessage.contains('连接') ||
            errorMessage.contains('connection') ||
            errorMessage.contains('socketexception') ||
            errorMessage.contains('无法连接') ||
            errorMessage.contains('timeout')) {
          throw LoginDatabaseException();
        } else {
          MessageToastHelper.showError(context, '登录失败: ${e.toString()}');
        }
      }
    } finally {
      _loginInProgress = false;
    }
  }
}

/// 登录数据库异常
class LoginDatabaseException implements Exception {
  final String message;

  LoginDatabaseException([this.message = '数据库连接错误']);

  @override
  String toString() => message;
}
