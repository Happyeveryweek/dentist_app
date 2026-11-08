import '../services/data_sync/replica_provider_mixin.dart';
import '../services/data_sync/patient_sync_session.dart';
import '../services/data_sync/sync_protocol.dart';
import '../services/data_sync/replica_data_sources.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:mysql1/mysql1.dart';

import '../providers/patient_provider.dart';
import '../providers/user_provider.dart';
// 随访记录相关导入已移除
import '../models/user.dart';
import '../models/financial_record.dart';
import '../models/financial_item.dart';
import '../models/data_source.dart';
import '../data_sources/financial_data_source.dart';
import '../features/financial/services/financial_query_service.dart';
import '../features/financial/services/financial_permission_service.dart';
import '../features/financial/services/financial_data_source_initializer.dart';
import '../features/financial/helpers/financial_cache_helper.dart';
import '../utils/log_manager.dart';

/// 财务管理提供者
/// 负责处理所有与财务相关的数据库操作
class FinancialProvider extends ChangeNotifier with ReplicaProviderMixin {
  @override
  void invalidateReplicaCaches() {
    _cacheHelper.clearCache();
    _financialsNeedRefresh = true;
  }

  // 数据库实例
  Database? _database;
  MySqlConnection? _mysqlConnection;

  // 数据源类型
  String _dataSourceType = 'sqlite';

  // 模块数据源配置
  Map<String, String>? _moduleDataSources;

  // 标志：是否使用了临时覆盖的模块数据源配置（降级时）
  bool _isUsingTemporaryModuleDataSources = false;

  // 刷新标志
  bool _financialsNeedRefresh = false;

  // 缓存助手
  final FinancialCacheHelper _cacheHelper = FinancialCacheHelper();

  /// 按收费记录缓存明细（避免编辑弹窗每次空等 DB/MySQL）
  final Map<int, List<FinancialItem>> _itemsByRecordCache = {};

  // 数据库提供者引用（用于获取最新连接）
  dynamic _databaseProvider;

  // 患者提供者引用（用于获取患者信息）
  PatientProvider? _patientProvider;

  // 用户权限提供者引用
  UserProvider? _userProvider;

  // 连接状态
  final bool _isConnected = true;
  String? _lastError;

  // 查询服务
  FinancialQueryService? _queryServiceInstance;
  FinancialQueryService get _queryService =>
      _queryServiceInstance ??= FinancialQueryService(
        getCurrentDataSource: () => _currentDataSource,
        getDoctorFilter: () => _permissionService.getDoctorFilter(),
        isInitialized: () => initialized,
      );
  FinancialPermissionService? _permissionServiceInstance;
  FinancialPermissionService get _permissionService =>
      _permissionServiceInstance ??= FinancialPermissionService(
        patientProvider: _patientProvider,
        userProvider: _userProvider,
      );
  FinancialDataSourceInitializer? _dataSourceInitializerInstance;
  FinancialDataSourceInitializer get _dataSourceInitializer =>
      _dataSourceInitializerInstance ??= FinancialDataSourceInitializer();

  // Getters
  bool get initialized {
    if (replicaInitializationPending) return false;
    final session = protocolSession;
    if (session != null) return session.readyForRead;
    return _database != null || _mysqlConnection != null;
  }

  bool get financialsNeedRefresh => _financialsNeedRefresh;
  String get dataSourceType => _dataSourceType;
  bool get isConnected => _isConnected;
  String? get lastError => _lastError;

  // 缓存相关getters
  bool get hasValidCache => _cacheHelper.hasValidCache;
  DateTime? get lastCacheTime => _cacheHelper.lastCacheTime;
  int get cachedRecordsCount => _cacheHelper.cachedRecordsCount;

  // 获取有效的数据源类型（考虑模块化配置）
  String get _effectiveDataSourceType =>
      _dataSourceInitializer.effectiveDataSourceType;

  // 设置SQLite数据源
  void setSqliteDataSource(Database database) {
    _dataSourceInitializer.setSqliteDataSource(database);
  }

  // 设置MySQL数据源（使用动态连接获取）
  void setMySqlDataSource(MySqlConnection connection) {
    _dataSourceInitializer.setMySqlDataSource(
      connection: connection,
      databaseProvider: _databaseProvider,
    );
  }

  // 设置患者提供者
  void setPatientProvider(PatientProvider patientProvider) {
    _patientProvider = patientProvider;

    // 更新权限服务的患者提供者引用
    _permissionServiceInstance = FinancialPermissionService(
      patientProvider: _patientProvider,
      userProvider: _userProvider,
    );

    // 清除缓存，强制重新加载数据以应用权限过滤
    _cacheHelper.clearCache();
    _financialsNeedRefresh = true;

    LogManager.w('FinancialProvider', 'FinancialProvider已设置PatientProvider引用');
  }

  // 设置用户权限提供者
  void setUserProvider(UserProvider userProvider) {
    _userProvider = userProvider;

    // 更新权限服务的用户提供者引用
    _permissionServiceInstance = FinancialPermissionService(
      patientProvider: _patientProvider,
      userProvider: _userProvider,
    );

    // 清除缓存，强制重新加载数据以应用权限过滤
    _cacheHelper.clearCache();
    _financialsNeedRefresh = true;

    LogManager.w(
        'FinancialProvider', 'FinancialProvider已设置UserProvider引用，权限过滤已启用');
  }

  // 获取当前数据源（必须可用，否则抛出异常）
  FinancialDataSource get _currentDataSource {
    final session = protocolSession;
    if (session != null) return ReplicaFinancialDataSource(session);
    return _dataSourceInitializer.getCurrentDataSource();
  }

  // 清除缓存
  void clearCache() {
    _cacheHelper.clearCache();
    _itemsByRecordCache.clear();
    _financialsNeedRefresh = true; // 标记需要刷新
    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  /// 同步窥视缓存（不触发 IO）
  List<FinancialItem>? peekFinancialItemsByRecordId(int recordId) {
    final cached = _itemsByRecordCache[recordId];
    if (cached == null) return null;
    return List<FinancialItem>.from(cached);
  }

  void cacheFinancialItemsForRecord(int recordId, List<FinancialItem> items) {
    _itemsByRecordCache[recordId] = List<FinancialItem>.from(items);
  }

  void invalidateFinancialItemsCache([int? recordId]) {
    if (recordId == null) {
      _itemsByRecordCache.clear();
    } else {
      _itemsByRecordCache.remove(recordId);
    }
  }

  // 处理数据变更后的缓存清理
  void _handleAfterDataChange({bool clearCache = true}) {
    if (clearCache) {
      this.clearCache();
    }
    markFinancialsNeedRefresh();
  }

  // 构造函数
  FinancialProvider({
    Database? database,
    MySqlConnection? mysqlConnection,
    String dataSourceType = 'sqlite',
    User? currentUser,
    Map<String, String>? moduleDataSources,
  }) {
    _database = database;
    _mysqlConnection = mysqlConnection;
    _dataSourceType = dataSourceType;
    _moduleDataSources = moduleDataSources;

    // 服务实例通过 getter 懒加载
  }

  // 设置数据库连接
  void setDatabaseConnection({
    Database? database,
    MySqlConnection? mysqlConnection,
    String? dataSourceType,
    User? currentUser,
    Map<String, String>? moduleDataSources,
  }) {
    if (database != null) _database = database;
    if (mysqlConnection != null) _mysqlConnection = mysqlConnection;
    if (dataSourceType != null) _dataSourceType = dataSourceType;
    if (moduleDataSources != null) _moduleDataSources = moduleDataSources;

    // 不再自动检查表是否存在，表结构检测由SettingsProvider统一管理
  }

  // 标记刷新
  void markFinancialsNeedRefresh() {
    _cacheHelper.clearCache();
    _financialsNeedRefresh = true;
    notifyListeners();
  }

  // 从DatabaseProvider初始化（支持模块化配置）
  Future<void> initializeFromDatabase(dynamic dbProvider,
      {Map<String, String>? moduleDataSources,
      String? dataSourceMode,
      PatientProvider? patientProvider,
      UserProvider? userProvider}) async {
    if (replicaInitializationPending || protocolSession != null) {
      if (userProvider != null) _userProvider = userProvider;
      if (patientProvider != null) _patientProvider = patientProvider;
      return;
    }
    try {
      LogManager.w(
          'FinancialProvider', 'FinancialProvider开始从DatabaseProvider初始化...');

      // 保存DatabaseProvider引用
      _databaseProvider = dbProvider;

      // 仅在没有使用临时覆盖时更新模块配置
      // 这样可以避免ChangeNotifierProxyProvider的update覆盖降级时的临时配置
      if (!_isUsingTemporaryModuleDataSources) {
        _moduleDataSources = moduleDataSources;
      } else {
        LogManager.w(
            'FinancialProvider', '⏸️ initializeFromDatabase：已使用临时模块数据源配置，跳过覆盖');
      }

      // 保存患者提供者和用户权限提供者引用
      if (patientProvider != null) {
        _patientProvider = patientProvider;
        LogManager.w(
            'FinancialProvider', '✅ FinancialProvider已设置PatientProvider引用');
      }

      if (userProvider != null) {
        _userProvider = userProvider;
        LogManager.w(
            'FinancialProvider', '✅ FinancialProvider已设置UserProvider引用');
      }

      // 使用数据源初始化服务
      await _dataSourceInitializer.initialize(
        databaseProvider: dbProvider,
        moduleDataSources: _moduleDataSources,
        dataSourceMode: dataSourceMode,
      );

      // 更新本地数据源类型
      _dataSourceType = _dataSourceInitializer.effectiveDataSourceType;

      // 更新本地数据库连接字段
      if (_dataSourceType.isSqliteDataSource) {
        _database = dbProvider.database;
      } else if (_dataSourceType.isMySqlDataSource) {
        _mysqlConnection = dbProvider.mysqlConnection;
      }

      LogManager.i('FinancialProvider',
          'FinancialProvider初始化完成，数据源类型: $_dataSourceType');
    } catch (e) {
      LogManager.e('FinancialProvider', 'FinancialProvider初始化失败', error: e);
      _dataSourceType = 'sqlite';
    }

    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // 更新模块数据源配置
  void updateModuleDataSources(Map<String, String> moduleDataSources) {
    _moduleDataSources = moduleDataSources;
    _isUsingTemporaryModuleDataSources = true; // 标记为使用了临时覆盖
    LogManager.i('FinancialProvider',
        'FinancialProvider.updateModuleDataSources - 模块数据源配置已更新: $_moduleDataSources');
    LogManager.w('FinancialProvider',
        '⏸️ FinancialProvider.updateModuleDataSources - 已设置临时覆盖标志');

    // 使用数据源初始化服务更新模块配置
    _dataSourceInitializer.updateModuleDataSources(moduleDataSources);

    // 更新本地数据源类型
    _dataSourceType = _dataSourceInitializer.effectiveDataSourceType;

    // 检查当前需要的数据源是否已初始化
    final requiredType = _effectiveDataSourceType;
    LogManager.w('FinancialProvider',
        'FinancialProvider.updateModuleDataSources - 当前需要的数据源类型: $requiredType');

    if (requiredType.isMySqlDataSource &&
        _dataSourceInitializer.mysqlDataSource == null) {
      LogManager.w('FinancialProvider', '⚠️ 警告：模块配置要求使用MySQL，但MySQL数据源未初始化');
      LogManager.w('FinancialProvider', '⚠️ MySQL连接状态');

      // 尝试从DatabaseProvider获取MySQL连接并初始化
      if (_databaseProvider != null) {
        try {
          final mysqlConnection = _databaseProvider.mysqlConnection;
          if (mysqlConnection != null) {
            _mysqlConnection = mysqlConnection;
            _dataSourceInitializer.setMySqlDataSource(
              connection: mysqlConnection,
              databaseProvider: _databaseProvider,
            );
          } else {
            LogManager.w('FinancialProvider', '❌ 无法获取MySQL连接');
          }
        } catch (e) {
          LogManager.e('FinancialProvider', '❌ 获取MySQL连接失败', error: e);
        }
      }
    } else if (requiredType.isSqliteDataSource &&
        _dataSourceInitializer.sqliteDataSource == null) {
      LogManager.w('FinancialProvider', '⚠️ 警告：模块配置要求使用SQLite，但SQLite数据源未初始化');
      LogManager.w('FinancialProvider', '⚠️ SQLite连接状态');

      // 尝试从DatabaseProvider获取SQLite连接并初始化
      if (_databaseProvider != null) {
        try {
          final database = _databaseProvider.database;
          if (database != null) {
            _database = database;
            setSqliteDataSource(database);
          } else {}
        } catch (e) {
          LogManager.e('FinancialProvider', '❌ 获取SQLite数据库失败', error: e);
        }
      }
    }

    // 通知所有监听者配置已更新
    notifyListeners();
  }

  // 重置刷新标志
  void resetFinancialsRefreshFlag() {
    _financialsNeedRefresh = false;
  }

  // =================== 新的数据源模式方法 ===================

  Future<int> saveFinancialAggregate(
      FinancialRecord record, List<FinancialItem> items) async {
    final session = protocolSession;
    if (session == null) throw StateError('聚合保存需要同步会话');
    final recordId = record.id;
    final parent = recordId == null
        ? null
        : await session.resolveRowId('financial_records', recordId);
    final rows = parent == null
        ? <Map<String, Object?>>[]
        : await session.cache.query('financial_items',
            where: 'financial_record_id = ?', whereArgs: [parent]);
    final old = [for (final row in rows) FinancialItem.fromMap(row)];
    final previous = {
      for (final item in old)
        if (item.id case final int id) id: item.toMap()
    };
    final children = <AggregateChildInput>[];
    for (final item in items) {
      final itemId = item.id;
      final actual = itemId == null
          ? null
          : await session.resolveRowId('financial_items', itemId);
      final input = item.toMap()..remove('financial_record_id');
      final Map<String, Object?> fields;
      if (actual == null) {
        fields = replicaFields(session, 'financial_items', input);
      } else {
        final baseline = previous[actual];
        if (baseline == null) {
          throw SyncProtocolException('version_conflict', '原明细已变化，请重新打开表单');
        }
        fields =
            replicaChangedFields(session, 'financial_items', input, baseline);
        if (fields.isEmpty) continue;
      }
      children.add(AggregateChildInput(
          table: 'financial_items',
          id: actual,
          mutation: actual == null ? MutationKind.create : MutationKind.update,
          fields: fields));
    }
    final id = await session.saveAggregate(
        type: CommandType.financialSave,
        id: record.id,
        fields: replicaFields(session, 'financial_records', record.toMap()),
        children: children);
    _handleAfterDataChange();
    return id;
  }

  // 添加财务记录
  Future<int> addFinancialRecord(FinancialRecord record) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 调试日志
      LogManager.w('FinancialProvider',
          '📝 addFinancialRecord: 当前_moduleDataSources = $_moduleDataSources');
      LogManager.w('FinancialProvider',
          '📝 addFinancialRecord: 当前_effectiveDataSourceType = $_effectiveDataSourceType');
      LogManager.w('FinancialProvider',
          '📝 addFinancialRecord: 当前_sqliteDataSource = ${_dataSourceInitializer.sqliteDataSource != null ? "已初始化" : "未初始化"}');
      LogManager.w('FinancialProvider',
          '📝 addFinancialRecord: 当前_mysqlDataSource = ${_dataSourceInitializer.mysqlDataSource != null ? "已初始化" : "未初始化"}');

      // 使用数据源模式（统一接口）
      final recordId = await _currentDataSource.createFinancialRecord(record);

      // 处理数据变更后的缓存清理
      _handleAfterDataChange(clearCache: true);

      return recordId;
    } catch (e) {
      LogManager.e('FinancialProvider', '添加财务记录时出错', error: e);
      throw Exception('添加财务记录失败: $e');
    }
  }

  // 更新财务记录
  Future<bool> updateFinancialRecord(FinancialRecord record) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.updateFinancialRecord(record);
      if (success) {
        // 更新不触发整页刷新，避免界面闪烁
        _cacheHelper.clearCache();
        _financialsNeedRefresh = false;
      }
      return success;
    } catch (e) {
      LogManager.e('FinancialProvider', '更新财务记录时出错', error: e);
      return false;
    }
  }

  // 删除财务记录
  Future<bool> deleteFinancialRecord(int id) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.deleteFinancialRecord(id);
      if (success) {
        // 处理数据变更后的缓存清理
        _handleAfterDataChange(clearCache: true);
      }
      return success;
    } catch (e) {
      LogManager.e('FinancialProvider', '删除财务记录时出错', error: e);
      return false;
    }
  }

  /// 后台用 MySQL 主库刷新收费明细缓存（不阻塞 UI）。
  void _softRefreshFinancialItemsFromMysql(int recordId) {
    if (protocolSession != null) return;
    if (!_effectiveDataSourceType.isMySqlDataSource) return;
    final mysql = _dataSourceInitializer.mysqlDataSource;
    if (mysql == null) return;
    unawaited(() async {
      try {
        final items = await mysql.getFinancialItemsByRecordId(recordId);
        cacheFinancialItemsForRecord(recordId, items);
      } catch (e) {
        LogManager.w(
            'FinancialProvider', '财务明细 MySQL 软刷新失败 recordId=$recordId: $e');
      }
    }());
  }

  /// 获取财务明细：内存 → SQLite 本地副本 →（本地为空时）当前数据源。
  /// 查看/编辑弹窗优先本地，避免每次等 MySQL 转圈。
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int recordId) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final cached = _itemsByRecordCache[recordId];
    // 仅非空内存缓存直接返回；空列表仍走 SQLite/MySQL。
    if (cached != null && cached.isNotEmpty) {
      _softRefreshFinancialItemsFromMysql(recordId);
      return List<FinancialItem>.from(cached);
    }

    try {
      final sqlite = _dataSourceInitializer.sqliteDataSource;
      if (protocolSession == null && sqlite != null) {
        try {
          final local = await sqlite.getFinancialItemsByRecordId(recordId);
          if (local.isNotEmpty || !_effectiveDataSourceType.isMySqlDataSource) {
            cacheFinancialItemsForRecord(recordId, local);
            if (local.isNotEmpty) {
              _softRefreshFinancialItemsFromMysql(recordId);
            }
            return List<FinancialItem>.from(local);
          }
        } catch (e) {
          LogManager.w('FinancialProvider', '财务明细读 SQLite 失败，回退当前数据源: $e');
        }
      }

      final items =
          await _currentDataSource.getFinancialItemsByRecordId(recordId);
      cacheFinancialItemsForRecord(recordId, items);
      return List<FinancialItem>.from(items);
    } catch (e) {
      return List<FinancialItem>.from(
          _itemsByRecordCache[recordId] ?? const []);
    }
  }

  /// 按患者读财务记录头：优先 SQLite 本地副本（详情页首屏）。
  Future<List<FinancialRecord>> getFinancialRecordsByPatientIdLocalFirst(
      int patientId) async {
    if (!initialized) return [];
    final sqlite = _dataSourceInitializer.sqliteDataSource;
    if (protocolSession == null && sqlite != null) {
      try {
        final local = await sqlite.getFinancialRecordsByPatientId(patientId);
        if (local.isNotEmpty || !_effectiveDataSourceType.isMySqlDataSource) {
          return local;
        }
      } catch (e) {
        LogManager.w('FinancialProvider', '患者财务记录读 SQLite 失败，回退当前数据源: $e');
      }
    }
    return getFinancialRecordsByPatientId(patientId);
  }

  // 添加财务项目
  Future<int> addFinancialItem(FinancialItem item) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 调试日志
      LogManager.w('FinancialProvider',
          '📝 addFinancialItem: 当前_moduleDataSources = $_moduleDataSources');
      LogManager.w('FinancialProvider',
          '📝 addFinancialItem: 当前_effectiveDataSourceType = $_effectiveDataSourceType');
      LogManager.w('FinancialProvider',
          '📝 addFinancialItem: 当前_sqliteDataSource = ${_dataSourceInitializer.sqliteDataSource != null ? "已初始化" : "未初始化"}');
      LogManager.w('FinancialProvider',
          '📝 addFinancialItem: 当前_mysqlDataSource = ${_dataSourceInitializer.mysqlDataSource != null ? "已初始化" : "未初始化"}');

      // 使用数据源模式（统一接口）
      final id = await _currentDataSource.createFinancialItem(item);
      invalidateFinancialItemsCache(item.financialRecordId);

      // 处理数据变更后的缓存清理（财务项目不清理缓存，只标记刷新）
      _handleAfterDataChange(clearCache: false);

      return id;
    } catch (e) {
      LogManager.e('FinancialProvider', '添加财务项目时出错', error: e);
      throw Exception('添加财务项目失败: $e');
    }
  }

  // 更新财务项目
  Future<bool> updateFinancialItem(FinancialItem item) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.updateFinancialItem(item);
      if (success) {
        invalidateFinancialItemsCache(item.financialRecordId);
        // 更新不触发整页刷新，避免界面闪烁
        _cacheHelper.clearCache();
        _financialsNeedRefresh = false;
      }
      return success;
    } catch (e) {
      LogManager.e('FinancialProvider', '更新财务项目时出错', error: e);
      return false;
    }
  }

  // 删除财务项目
  Future<bool> deleteFinancialItem(int id) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      // 先清该记录明细缓存（删除后列表需重取）
      invalidateFinancialItemsCache();
      final success = await _currentDataSource.deleteFinancialItem(id);
      if (success) {
        _handleAfterDataChange();
      }
      return success;
    } catch (e) {
      LogManager.e('FinancialProvider', '删除财务项目时出错', error: e);
      return false;
    }
  }

  Future<bool> deleteFinancialItemAndCleanupRecord({
    required int itemId,
    required int recordId,
  }) async {
    if (!initialized) throw Exception('数据库未初始化');
    final session = protocolSession;
    final actualItemId = session == null
        ? itemId
        : await session.resolveRowId('financial_items', itemId);
    final items =
        await _currentDataSource.getFinancialItemsByRecordId(recordId);
    if (!items.any((item) => item.id == actualItemId)) return false;
    return deleteFinancialItem(actualItemId);
  }

  // 获取财务统计信息
  Future<Map<String, dynamic>> getFinancialStatistics() async {
    if (!initialized) {
      return {
        'totalReceivable': 0.0,
        'totalReceived': 0.0,
        'totalPending': 0.0,
      };
    }

    try {
      // 使用数据源模式（统一接口）
      final stats = await _currentDataSource.getFinancialStatistics();
      return stats;
    } catch (e) {
      LogManager.e('FinancialProvider', '获取财务统计信息时出错', error: e);
      return {
        'totalReceivable': 0.0,
        'totalReceived': 0.0,
        'totalPending': 0.0,
      };
    }
  }

  // =================== 向后兼容的方法 ===================

  // 获取所有财务记录（向后兼容）
  Future<List<FinancialRecord>> getAllFinancialRecords() async {
    if (!initialized) {
      return _cacheHelper.cachedRecords ?? [];
    }

    try {
      // 优先检查缓存
      final cachedRecords = _cacheHelper.cachedRecords;
      if (_cacheHelper.hasValidCache &&
          cachedRecords != null &&
          !_financialsNeedRefresh) {
        LogManager.w(
            'FinancialProvider', '使用缓存的财务记录数据: ${cachedRecords.length} 条');
        return cachedRecords;
      }

      // 使用数据源模式（统一接口）
      final records = await _currentDataSource.getAllFinancialRecords();
      // 更新缓存
      _cacheHelper.updateCache(records);
      _financialsNeedRefresh = false;

      return records;
    } catch (e) {
      LogManager.e('FinancialProvider', '获取财务记录失败', error: e);

      // 优雅降级：如果有缓存就返回缓存，否则返回空列表
      final cachedRecords = _cacheHelper.cachedRecords;
      if (cachedRecords != null) {
        return cachedRecords;
      }

      return [];
    }
  }

  // 患者维度分页聚合（用于"按患者显示"Route B）
  Future<Map<String, dynamic>> getPatientAggregatesPage({
    int page = 1,
    int pageSize = 10,
    String sortBy = 'updated_at',
    String sortOrder = 'DESC',
    List<int>? patientIds,
    DateTime? startDate,
    DateTime? endDate,
    bool debtOnly = false,
  }) async {
    final key = FinancialCacheHelper.buildQueryKey([
      _effectiveDataSourceType,
      _permissionService.getDoctorFilter(),
      page,
      pageSize,
      sortBy,
      sortOrder,
      patientIds ?? const <int>[],
      startDate,
      endDate,
      debtOnly,
    ]);
    final cached = _cacheHelper.getPatientPage(key);
    if (cached != null) return cached;

    final result = await _queryService.getPatientAggregatesPage(
      page: page,
      pageSize: pageSize,
      sortBy: sortBy,
      sortOrder: sortOrder,
      patientIds: patientIds,
      startDate: startDate,
      endDate: endDate,
      debtOnly: debtOnly,
    );
    _cacheHelper.putPatientPage(key, result);
    return result;
  }

  // 获取某患者"最近更新"的代表财务记录
  Future<FinancialRecord?> getLatestRecordForPatient(int patientId) =>
      _queryService.getLatestRecordForPatient(patientId);

  Future<Map<int, FinancialRecord>> getLatestRecordsForPatients(
      List<int> patientIds) async {
    if (!initialized || patientIds.isEmpty) return {};
    return _currentDataSource.getLatestRecordsForPatients(patientIds);
  }

  // 其他向后兼容方法
  Future<void> updatePatientFinancialSummary(int patientId) async {
    // 该方法保留给旧调用点使用，但现在改为触发一次静默刷新，
    // 让列表页在不显示整页 loading 的情况下重新拉取最新数据。
    _cacheHelper.clearCache();
    _financialsNeedRefresh = true;
    notifyListeners();
  }

  Future<List<FinancialRecord>> getFinancialRecordsByPatientId(int patientId) =>
      _queryService.getFinancialRecordsByPatientId(patientId);

  Future<FinancialRecord?> getFinancialRecordById(int id) =>
      _queryService.getFinancialRecordById(id);

  // 获取收费项总数和分页收费项等方法
  Future<int> getFinancialItemsCount({
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? patientIds,
    String? chargeItemQuery,
    double? receivableMin,
    double? receivableMax,
    double? receivedMin,
    double? receivedMax,
    double? processingMin,
    double? processingMax,
  }) async {
    final key = FinancialCacheHelper.buildQueryKey([
      _effectiveDataSourceType,
      _permissionService.getDoctorFilter(),
      searchQuery,
      startDate,
      endDate,
      patientIds ?? const <int>[],
      chargeItemQuery,
      receivableMin,
      receivableMax,
      receivedMin,
      receivedMax,
      processingMin,
      processingMax,
    ]);
    final cached = _cacheHelper.getItemCount(key);
    if (cached != null) return cached;

    final count = await _queryService.getFinancialItemsCount(
      searchQuery: searchQuery,
      startDate: startDate,
      endDate: endDate,
      patientIds: patientIds,
      chargeItemQuery: chargeItemQuery,
      receivableMin: receivableMin,
      receivableMax: receivableMax,
      receivedMin: receivedMin,
      receivedMax: receivedMax,
      processingMin: processingMin,
      processingMax: processingMax,
    );
    _cacheHelper.putItemCount(key, count);
    return count;
  }

  Future<List<Map<String, dynamic>>> getFinancialItemsWithDetails({
    int page = 1,
    int pageSize = 10,
    String sortBy = 'charge_date',
    String sortOrder = 'DESC',
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? patientIds,
    String? chargeItemQuery,
    double? receivableMin,
    double? receivableMax,
    double? receivedMin,
    double? receivedMax,
    double? processingMin,
    double? processingMax,
  }) async {
    final key = FinancialCacheHelper.buildQueryKey([
      _effectiveDataSourceType,
      _permissionService.getDoctorFilter(),
      page,
      pageSize,
      sortBy,
      sortOrder,
      searchQuery,
      startDate,
      endDate,
      patientIds ?? const <int>[],
      chargeItemQuery,
      receivableMin,
      receivableMax,
      receivedMin,
      receivedMax,
      processingMin,
      processingMax,
    ]);
    final cached = _cacheHelper.getItemPage(key);
    if (cached != null) return cached;

    final items = await _queryService.getFinancialItemsWithDetails(
      page: page,
      pageSize: pageSize,
      sortBy: sortBy,
      sortOrder: sortOrder,
      searchQuery: searchQuery,
      startDate: startDate,
      endDate: endDate,
      patientIds: patientIds,
      chargeItemQuery: chargeItemQuery,
      receivableMin: receivableMin,
      receivableMax: receivableMax,
      receivedMin: receivedMin,
      receivedMax: receivedMax,
      processingMin: processingMin,
      processingMax: processingMax,
    );
    _cacheHelper.putItemPage(key, items);
    return items;
  }

  Future<List<Map<String, dynamic>>> getAllFinancialItemsWithDetailsFiltered({
    String sortBy = 'charge_date',
    String sortOrder = 'DESC',
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
    List<int>? patientIds,
    String? chargeItemQuery,
    double? receivableMin,
    double? receivableMax,
    double? receivedMin,
    double? receivedMax,
    double? processingMin,
    double? processingMax,
    bool forceRefresh = false,
  }) async {
    final key = FinancialCacheHelper.buildQueryKey([
      'statistics',
      _effectiveDataSourceType,
      _permissionService.getDoctorFilter(),
      sortBy,
      sortOrder,
      searchQuery,
      startDate,
      endDate,
      patientIds ?? const <int>[],
      chargeItemQuery,
      receivableMin,
      receivableMax,
      receivedMin,
      receivedMax,
      processingMin,
      processingMax,
    ]);
    if (!forceRefresh) {
      final cached = _cacheHelper.getItemPage(key);
      if (cached != null) return cached;
    }

    final items = await _queryService.getAllFinancialItemsWithDetailsFiltered(
      sortBy: sortBy,
      sortOrder: sortOrder,
      searchQuery: searchQuery,
      startDate: startDate,
      endDate: endDate,
      patientIds: patientIds,
      chargeItemQuery: chargeItemQuery,
      receivableMin: receivableMin,
      receivableMax: receivableMax,
      receivedMin: receivedMin,
      receivedMax: receivedMax,
      processingMin: processingMin,
      processingMax: processingMax,
    );
    _cacheHelper.putItemPage(key, items);
    return items;
  }
}
