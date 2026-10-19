import 'dart:io';
import 'package:file_picker/file_picker.dart';

import '../../../providers/database_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/data_sync/target_backup_service.dart';
import 'package:dentist_app_windows/utils/log_manager.dart';
import '../../../models/data_source.dart';

/// 备份恢复服务
/// 负责数据库备份和恢复的业务逻辑
class BackupRestoreService {
  final DatabaseProvider _dbProvider;
  final SettingsProvider _settingsProvider;

  BackupRestoreService({
    required DatabaseProvider dbProvider,
    required SettingsProvider settingsProvider,
  })  : _dbProvider = dbProvider,
        _settingsProvider = settingsProvider;

  /// 执行备份操作
  ///
  /// [path1] 第一个备份路径
  /// [path2] 第二个备份路径
  ///
  /// 返回备份成功的路径列表
  Future<BackupResult> performBackup({
    required String path1,
    required String path2,
  }) async {
    try {
      final result = await TargetBackupService.backup(_settingsProvider);
      return BackupResult(success: result.success,
          errorMessage: result.failures.isEmpty ? null : result.failures.entries.map((e) => '${e.key}：${e.value}').join('\n'),
          successPaths: result.files);
    } catch (error) {
      return BackupResult(success: false, errorMessage: error.toString(), successPaths: []);
    }
  }

  /// 选择备份文件
  ///
  /// 返回选中的文件路径，如果用户取消则返回 null
  Future<String?> selectBackupFile() async {
    final isMySQL = _settingsProvider.dataSourceType.isMySqlDataSource;

    // 根据数据源类型选择不同的文件扩展名
    final allowedExtensions = isMySQL ? ['sql'] : ['db', 'sqlite', 'sqlite3'];
    final dialogTitle = isMySQL ? '选择MySQL备份文件(.sql)' : '选择SQLite备份文件(.db)';

    // 使用FilePicker选择备份文件
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      dialogTitle: dialogTitle,
    );

    if (result == null || result.files.isEmpty) {
      // 用户取消了选择
      return null;
    }

    return result.files.single.path;
  }

  /// 验证备份文件
  ///
  /// [filePath] 文件路径
  ///
  /// 返回验证结果，如果验证失败则返回错误信息
  Future<String?> validateBackupFile(String filePath) async {
    // 检查文件是否存在
    final file = File(filePath);
    if (!await file.exists()) {
      return '文件不存在';
    }

    final isMySQL = _settingsProvider.dataSourceType.isMySqlDataSource;

    // 验证文件类型
    if (isMySQL && !filePath.toLowerCase().endsWith('.sql')) {
      return '请选择.sql格式的MySQL备份文件';
    } else if (!isMySQL &&
        !filePath.toLowerCase().endsWith('.db') &&
        !filePath.toLowerCase().endsWith('.sqlite') &&
        !filePath.toLowerCase().endsWith('.sqlite3')) {
      return '请选择.db/.sqlite/.sqlite3格式的SQLite备份文件';
    }

    return null; // 验证通过
  }

  /// 执行恢复操作
  ///
  /// [filePath] 备份文件路径
  ///
  /// 返回恢复结果
  Future<RestoreResult> performRestore(String filePath) async {
    final isMySQL = _settingsProvider.dataSourceType.isMySqlDataSource;
    String? preBackup;

    try {
      if (isMySQL) {
        // MySQL 恢复使用 mysql.exe
        final mysqlSettings = _settingsProvider.getCompleteMySQLSettings();

        // 先验证还原策略
        final isValid = await _settingsProvider.validateRestoreStrategy(
          filePath: filePath,
          targetDataSource: 'mysql',
        );

        if (!isValid) {
          throw Exception('还原策略验证失败');
        }

        // 创建还原前备份
        preBackup = await _settingsProvider.createPreRestoreBackup(
          executeBackup: ({
            String? backupPath,
            String? backupDataSource,
          }) =>
              _dbProvider.backupDatabase(
            backupPath: backupPath,
            backupDataSource: backupDataSource,
          ),
          backupDataSource: 'mysql',
        );
        if (preBackup == null || preBackup.isEmpty) {
          throw Exception('创建还原前备份失败，已终止恢复以避免不可回滚');
        }

        // 执行还原
        final restoreResult = await _dbProvider.restoreFromMySQLDump(
          filePath,
          mysqlSettings: mysqlSettings,
          onLogOperation: (message) =>
              LogManager.i('BackupRestoreService', 'MySQL还原: $message'),
        );

        if (!restoreResult.isSuccess) {
          throw Exception(
            'MySQL还原未完成：共 ${restoreResult.totalStatements} 条，成功 ${restoreResult.successCount} 条，失败 ${restoreResult.failedCount} 条',
          );
        }

        // 还原后清理
        await _settingsProvider.cleanupAfterRestore(
          success: true,
          restorePath: filePath,
          preRestoreBackupPath: preBackup,
        );

        // 记录还原操作
        await _settingsProvider.logRestoreOperation(
          operation: 'MySQL还原完成',
          filePath: filePath,
          success: true,
          preRestoreBackupPath: preBackup,
        );
      } else {
        // SQLite 恢复使用原有方法
        await _dbProvider.restoreDatabase(filePath);
      }

      return RestoreResult(
        success: true,
        errorMessage: null,
      );
    } catch (e) {
      if (isMySQL) {
        await _settingsProvider.cleanupAfterRestore(
          success: false,
          restorePath: filePath,
          preRestoreBackupPath: preBackup,
        );
        await _settingsProvider.logRestoreOperation(
          operation: 'MySQL还原失败',
          filePath: filePath,
          success: false,
          errorMessage: e.toString(),
          preRestoreBackupPath: preBackup,
        );
      }
      return RestoreResult(
        success: false,
        errorMessage: e.toString(),
      );
    }
  }
}

/// 备份结果
class BackupResult {
  final bool success;
  final String? errorMessage;
  final List<String> successPaths;

  BackupResult({
    required this.success,
    required this.errorMessage,
    required this.successPaths,
  });
}

/// 恢复结果
class RestoreResult {
  final bool success;
  final String? errorMessage;

  RestoreResult({
    required this.success,
    required this.errorMessage,
  });
}
