import '../services/data_sync/patient_sync_session.dart';
import '../services/data_sync/sync_protocol.dart';
import '../services/data_sync/replica_data_sources.dart';
import '../services/data_sync/replica_provider_mixin.dart';
import 'package:flutter/foundation.dart';
import 'package:dentist_app/models/purchase_item.dart';
import 'package:dentist_app/models/purchase_record.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/utils/database_operation_wrapper.dart';
import 'package:dentist_app/data_sources/purchase_data_source.dart';
import 'package:dentist_app/data_sources/sqlite_purchase_data_source.dart';
import 'package:dentist_app/data_sources/mysql_purchase_data_source.dart';
import 'package:dentist_app/features/purchases/services/purchase_cache_service.dart';
import 'package:dentist_app/features/purchases/services/purchase_permission_service.dart';
import 'package:dentist_app/features/purchases/services/purchase_connection_service.dart';
import 'package:dentist_app/features/purchases/services/purchase_initialization_service.dart';
import 'package:dentist_app/features/purchases/services/purchase_statistics_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mysql1/mysql1.dart';
import 'dart:async';
import '../utils/app_logger.dart';

class PurchaseProvider extends ChangeNotifier with ReplicaProviderMixin {
  @override
  void invalidateReplicaCaches() {
    _cacheService?.clearCache();
  }

  // 数据库连接
  Database? _database;
  MySqlConnection? _mysqlConnection;
  String _dataSourceType = 'sqlite';

  // 数据库提供者引用（用于获取最新连接）
  dynamic _databaseProvider;

  // 用户提供者引用（用于权限控制）
  UserProvider? _userProvider;
  int? _sessionRevision;

  // 数据库操作包装器
  DatabaseOperationWrapper? _dbWrapper;

  // 数据源具体实现
  SqlitePurchaseDataSource? _sqliteDataSource;
  MySqlPurchaseDataSource? _mysqlDataSource;

  // 初始化标志
  bool _isInitializedFlag = false;

  // 服务实例
  PurchaseCacheService? _cacheService;
  PurchasePermissionService? _permissionService;
  PurchaseConnectionService? _connectionService;
  PurchaseDatabaseStatisticsService? _statisticsService;
  final PurchaseInitializationService _initializationService =
      PurchaseInitializationService();
  Future<void>? _initializationFuture;

  // 刷新标志
  bool _purchasesNeedRefresh = false;

  // Getters
  bool get initialized => _isInitializedFlag && _hasActiveDataSource;
  bool get purchasesNeedRefresh => _purchasesNeedRefresh;
  bool get isConnected => _connectionService?.isConnected ?? true;
  bool get isReconnecting => _connectionService?.isReconnecting ?? false;
  String? get lastError => _connectionService?.lastError;
  bool get hasValidCache => _cacheService?.hasValidCache ?? false;
  DateTime? get lastCacheTime => _cacheService?.lastCacheTime;
  int get cachedRecordsCount => _cacheService?.cachedRecordsCount ?? 0;
  bool get hasCache => _cacheService?.hasCache ?? false;
  List<PurchaseRecord> get cachedRecords => _cacheService?.cachedRecords ?? [];

  // 检查数据库是否已初始化
  bool get isInitialized {
    if (!_isInitializedFlag) return false;
    if (_dataSourceType == 'mysql') {
      return _currentMysqlConnection != null;
    } else {
      return _database != null;
    }
  }

  bool get _hasActiveDataSource {
    if (_dataSourceType == 'mysql') {
      return _currentMysqlConnection != null;
    }
    return _database != null;
  }

  // 设置SQLite数据源
  void setSqliteDataSource(Database database) {
    _sqliteDataSource = SqlitePurchaseDataSource(database);
  }

  // 设置MySQL数据源（使用动态连接获取）
  void setMySqlDataSource(MySqlConnection connection) {
    _mysqlDataSource = MySqlPurchaseDataSource.withConnectionGetter(
      () => _currentMysqlConnection,
    );
  }

  // 设置用户提供者（用于权限控制）
  void setUserProvider(UserProvider userProvider) {
    _userProvider = userProvider;
    _permissionService?.setUserProvider(userProvider);
    final nextRevision = userProvider.sessionRevision;
    if (_sessionRevision != null && _sessionRevision != nextRevision) {
      _cacheService?.clearCache();
    }
    _sessionRevision = nextRevision;
  }

  // 获取当前数据源（必须可用，否则抛出异常）
  PurchaseDataSource get _currentDataSource {
    final session = protocolSession;
    if (session != null) return ReplicaPurchaseDataSource(session);
    if (_dataSourceType == 'mysql') {
      final dataSource = _mysqlDataSource;
      if (dataSource == null) {
        throw Exception('MySQL采购数据源未初始化');
      }
      return dataSource;
    } else {
      final dataSource = _sqliteDataSource;
      if (dataSource == null) {
        throw Exception('SQLite采购数据源未初始化');
      }
      return dataSource;
    }
  }

  // 获取最新的MySQL连接（防止连接过期）
  MySqlConnection? get _currentMysqlConnection {
    if (_dataSourceType != 'mysql' || _databaseProvider == null) {
      return _mysqlConnection;
    }

    // 每次都从DatabaseProvider获取最新连接
    try {
      final latestConnection = _databaseProvider.mysqlConnection;
      if (latestConnection != null) {
        _mysqlConnection = latestConnection;
        return latestConnection;
      }
    } catch (e) {
      AppLogger.info('获取最新MySQL连接失败: $e');
    }

    return _mysqlConnection;
  }

  // 获取当前数据源类型
  String get dataSourceType => _dataSourceType;

  // 从DatabaseProvider获取数据库连接（保持向后兼容）
  Future<void> initializeFromDatabase(dynamic dbProvider) async {
    if (protocolSession != null) _isInitializedFlag = false;
    if (_isInitializedFlag && _hasActiveDataSource) return;

    final existingFuture = _initializationFuture;
    if (existingFuture != null) {
      await existingFuture;
      return;
    }

    final future = _initializeFromDatabaseInternal(dbProvider);
    _initializationFuture = future;
    try {
      await future;
    } finally {
      if (identical(_initializationFuture, future)) {
        _initializationFuture = null;
      }
    }
  }

  Future<void> _initializeFromDatabaseInternal(dynamic dbProvider) async {
    try {
      // 保存DatabaseProvider引用
      _databaseProvider = dbProvider;
      final result = await _initializationService.initialize(
        dbProvider: dbProvider,
        userProvider: _userProvider,
        dataSourceType: _dataSourceType,
        database: _database,
        mysqlConnection: _mysqlConnection,
        log: print,
      );

      _database = result.database;
      _mysqlConnection = result.mysqlConnection;
      _dataSourceType = result.dataSourceType;
      _isInitializedFlag = result.initialized;
      _dbWrapper = result.dbWrapper;
      _cacheService = result.cacheService;
      _permissionService = result.permissionService;
      _connectionService = result.connectionService;
      _statisticsService = result.statisticsService;
      _sqliteDataSource = result.sqliteDataSource;
      _mysqlDataSource = result.mysqlDataSource;

      if (!_isInitializedFlag) {
        AppLogger.info('警告：采购Provider未完成初始化');
        Future.delayed(const Duration(milliseconds: 500), () {
          if (!_isInitializedFlag) {
            initializeFromDatabase(dbProvider);
          }
        });
      } else {
        AppLogger.info('PurchaseProvider初始化完成');
      }
    } catch (e) {
      AppLogger.info('PurchaseProvider初始化失败: $e');
      // 设置默认值，但不标记为已初始化
      _dataSourceType = 'sqlite';
      _isInitializedFlag = false;
    }

    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  /// 等待采购数据源真正就绪，避免页面把初始化期间的空缓存当成空列表。
  Future<bool> ensureReady(dynamic dbProvider) async {
    const maxAttempts = 20;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (isInitialized) return true;

      await initializeFromDatabase(dbProvider);
      if (isInitialized) return true;

      if (attempt < maxAttempts - 1) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }
    return isInitialized;
  }

  // 构造函数
  PurchaseProvider({
    Database? database,
    MySqlConnection? mysqlConnection,
    String dataSourceType = 'sqlite',
  }) {
    _database = database;
    _mysqlConnection = mysqlConnection;
    _dataSourceType = dataSourceType;
  }

  // 设置数据库连接
  void setDatabaseConnection({
    Database? database,
    MySqlConnection? mysqlConnection,
    String? dataSourceType,
  }) {
    if (database != null) _database = database;
    if (mysqlConnection != null) _mysqlConnection = mysqlConnection;
    if (dataSourceType != null) _dataSourceType = dataSourceType;
  }

  // 标记需要刷新
  void markPurchasesNeedRefresh() {
    _purchasesNeedRefresh = true;
    notifyListeners();
  }

  // 清除缓存
  void clearCache() {
    _cacheService?.clearCache();
    _purchasesNeedRefresh = true; // 标记需要刷新
    AppLogger.info('采购数据缓存已清除，标记需要刷新');
    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // =================== 采购记录相关方法 ===================

  // 获取所有采购记录（带缓存）
  Future<List<PurchaseRecord>> getAllPurchaseRecords() async {
    if (!(_permissionService?.hasAccess() ?? false)) return [];
    if (!initialized) {
      return cachedRecords; // 优雅降级而不是抛出异常
    }

    final wrapper = _dbWrapper;
    final requestSessionRevision = _sessionRevision;
    if (wrapper == null) return cachedRecords;

    return await wrapper.wrapOperation('getAllPurchaseRecords', () async {
      try {
        // 优先检查缓存（像财务管理一样）
        if (_cacheService?.isCacheValid() == true) {
          AppLogger.info('使用缓存的采购记录数据: ${cachedRecords.length} 条');
          return cachedRecords;
        }

        AppLogger.info('🔄 从数据库获取最新采购记录...');
        List<PurchaseRecord> records = [];

        // 检查是否需要权限过滤
        final doctorFilter = _permissionService?.getDoctorFilter();
        if (doctorFilter != null &&
            (_permissionService?.shouldFilterByDoctor() ?? false)) {
          // 使用数据源模式（带权限过滤）
          records = await _currentDataSource.getAllPurchases(
            doctorFilter: doctorFilter,
          );
          AppLogger.info(
            '✅ 权限过滤查询成功，获取到 ${records.length} 条采购记录（医生：$doctorFilter）',
          );
        } else {
          // 使用数据源模式（统一接口）
          records = await _currentDataSource.getAllPurchases();
          AppLogger.info('✅ 数据源模式查询成功，获取到 ${records.length} 条采购记录');
        }

        if (requestSessionRevision != _sessionRevision) return [];

        // 更新缓存
        _cacheService?.updateCache(records, {});
        _purchasesNeedRefresh = false;
        AppLogger.info('✅ 采购记录缓存已更新');
        return records;
      } catch (e) {
        AppLogger.info('❌ 获取采购记录失败: $e');
        if (requestSessionRevision != _sessionRevision) return [];

        // 缓存已在查询前返回；这里继续吞掉异常会让页面把数据库故障误判为空数据。
        if (_cacheService?.isCacheValid() == true) {
          AppLogger.info('使用缓存的采购记录数据，查询失败: $e');
          return cachedRecords;
        }

        rethrow;
      }
    });
  }

  // 搜索采购记录
  Future<List<PurchaseRecord>> searchPurchaseRecords(String keyword) async {
    if (!(_permissionService?.hasAccess() ?? false)) return [];
    if (!initialized) {
      return [];
    }

    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return await getAllPurchaseRecords();
    }

    final wrapper = _dbWrapper;
    if (wrapper == null) return [];

    return await wrapper.wrapOperation('searchPurchaseRecords', () async {
      try {
        final doctorFilter = _permissionService?.getDoctorFilter();
        if (doctorFilter != null &&
            (_permissionService?.shouldFilterByDoctor() ?? false)) {
          return await _currentDataSource.searchPurchases(
            trimmed,
            doctorFilter: doctorFilter,
          );
        }

        return await _currentDataSource.searchPurchases(trimmed);
      } catch (e) {
        AppLogger.info('搜索采购记录失败: $e');
        if (DatabaseOperationWrapper.isConnectionError(e)) rethrow;
        return [];
      }
    });
  }

  // 根据ID获取采购记录
  Future<PurchaseRecord?> getPurchaseRecordById(int id) async {
    if (!(_permissionService?.hasAccess() ?? false)) return null;
    if (!initialized) {
      return null;
    }

    try {
      // 使用数据源模式（统一接口）
      return await _currentDataSource.getPurchaseById(id);
    } catch (e) {
      AppLogger.info('获取采购记录失败: $e');
      return null;
    }
  }

  Future<int> savePurchaseAggregate(
    PurchaseRecord record,
    List<PurchaseItem> items,
  ) async {
    final session = protocolSession;
    if (session == null) throw StateError('聚合保存需要同步会话');
    final recordId = record.id;
    final parent =
        recordId == null
            ? null
            : await session.resolveRowId('purchase_records', recordId);
    final rows =
        parent == null
            ? <Map<String, Object?>>[]
            : await session.cache.query(
              'purchase_items',
              where: 'purchase_record_id = ?',
              whereArgs: [parent],
            );
    final old = [for (final row in rows) PurchaseItem.fromMap(row)];
    final previous = {
      for (final item in old)
        if (item.id case final int id) id: item.toMap(),
    };
    final kept = <int>{};
    final children = <AggregateChildInput>[];
    for (final item in items) {
      final itemId = item.id;
      final actual =
          itemId == null
              ? null
              : await session.resolveRowId('purchase_items', itemId);
      final input = item.toMap()..remove('purchase_record_id');
      final Map<String, Object?> fields;
      if (actual == null) {
        fields = replicaFields(session, 'purchase_items', input);
      } else {
        kept.add(actual);
        final baseline = previous[actual];
        if (baseline == null) {
          throw SyncProtocolException('version_conflict', '原明细已变化，请重新打开表单');
        }
        fields = replicaChangedFields(
          session,
          'purchase_items',
          input,
          baseline,
        );
        if (fields.isEmpty) continue;
      }
      children.add(
        AggregateChildInput(
          table: 'purchase_items',
          id: actual,
          mutation: actual == null ? MutationKind.create : MutationKind.update,
          fields: fields,
        ),
      );
    }
    for (final item in old) {
      final oldId = item.id;
      if (oldId != null && !kept.contains(oldId)) {
        children.add(
          AggregateChildInput(
            table: 'purchase_items',
            id: oldId,
            mutation: MutationKind.delete,
          ),
        );
      }
    }
    final id = await session.saveAggregate(
      type: CommandType.purchaseSave,
      id: record.id,
      fields: replicaFields(session, 'purchase_records', record.toMap()),
      children: children,
    );
    clearCache();
    markPurchasesNeedRefresh();
    return id;
  }

  // 添加采购记录
  Future<int> addPurchaseRecord(PurchaseRecord record) async {
    if (!(_permissionService?.hasAccess() ?? false)) {
      return replicaFailureId('权限不足或数据库未初始化');
    }
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final wrapper = _dbWrapper;
    if (wrapper == null) return replicaFailureId('权限不足或数据库未初始化');

    return await wrapper.wrapOperation('addPurchaseRecord', () async {
      try {
        // 使用数据源模式（统一接口）
        final id = await _currentDataSource.createPurchase(record);
        AppLogger.info('✅ 数据源模式添加成功，ID: $id');

        if (id > 0 || (id < 0 && boundReplicaSession != null)) {
          // 清除缓存并标记需要刷新
          clearCache();
          markPurchasesNeedRefresh();
          AppLogger.info('✅ 采购记录添加成功，已清除缓存并标记刷新');
        }

        return id;
      } catch (e) {
        AppLogger.info('添加采购记录失败: $e');
        rethrow;
      }
    }, maxRetries: 1);
  }

  // 更新采购记录
  Future<int> updatePurchaseRecord(PurchaseRecord record) async {
    if (!(_permissionService?.hasAccess() ?? false)) return 0;
    if (!initialized || record.id == null) {
      throw Exception('数据库未初始化或记录ID为空');
    }

    final wrapper = _dbWrapper;
    if (wrapper == null) return 0;

    return await wrapper.wrapOperation('updatePurchaseRecord', () async {
      try {
        // 使用数据源模式（统一接口）
        final success = await _currentDataSource.updatePurchase(record);
        final count = success ? 1 : 0;
        AppLogger.info('✅ 数据源模式更新${success ? "成功" : "失败"}');

        if (count > 0) {
          // 清除缓存并标记需要刷新
          clearCache();
          markPurchasesNeedRefresh();
          AppLogger.info('✅ 采购记录更新成功，已清除缓存并标记刷新');
        }

        return count;
      } catch (e) {
        AppLogger.info('更新采购记录失败: $e');
        rethrow;
      }
    }, maxRetries: 1);
  }

  // 删除采购记录
  Future<int> deletePurchaseRecord(int recordId) async {
    if (!(_permissionService?.hasAccess() ?? false)) return 0;
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final wrapper = _dbWrapper;
    if (wrapper == null) return 0;

    return await wrapper.wrapOperation('deletePurchaseRecord', () async {
      try {
        // 使用数据源模式（统一接口）
        final success = await _currentDataSource.deletePurchase(recordId);
        final count = success ? 1 : 0;

        if (count > 0) {
          // 清除缓存并标记需要刷新
          clearCache();
          markPurchasesNeedRefresh();
          AppLogger.info('✅ 采购记录删除成功，已清除缓存并标记刷新');
        }

        return count;
      } catch (e) {
        AppLogger.info('删除采购记录失败: $e');
        rethrow;
      }
    }, maxRetries: 1);
  }

  // =================== 采购项目明细相关方法 ===================

  // 根据采购记录ID获取项目明细
  Future<List<PurchaseItem>> getPurchaseItemsByRecordId(int recordId) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final cachedItems = _cacheService?.getCachedItems(recordId);
    if (cachedItems != null) {
      return cachedItems;
    }

    final requestSessionRevision = _sessionRevision;
    return await _wrapPurchaseItemOperation(
      'getPurchaseItemsByRecordId',
      () async {
        try {
          // 使用数据源模式（统一接口）
          final results = await _currentDataSource.getPurchaseItemsByRecordId(
            recordId,
          );
          final items =
              results
                  .map(
                    (e) => PurchaseItem.fromMap(e, dataSource: _dataSourceType),
                  )
                  .toList();
          if (requestSessionRevision != _sessionRevision) return [];
          _cacheService?.cacheItems(recordId, items);
          return items;
        } catch (e) {
          AppLogger.info('获取采购项目明细失败: $e');
          rethrow;
        }
      },
    );
  }

  // 添加采购项目明细
  Future<int> addPurchaseItem(PurchaseItem item) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    return await _wrapPurchaseItemOperation('addPurchaseItem', () async {
      try {
        // 使用数据源模式（统一接口）
        final id = await _currentDataSource.createPurchaseItemWithTotals(item);

        if (id > 0 || (id < 0 && boundReplicaSession != null)) {
          _cacheService?.clearCache();
          markPurchasesNeedRefresh();
        }

        return id;
      } catch (e) {
        AppLogger.info('添加采购项目明细失败: $e');
        rethrow;
      }
    });
  }

  // 更新采购项目明细
  Future<int> updatePurchaseItem(PurchaseItem item) async {
    if (!initialized || item.id == null) {
      throw Exception('数据库未初始化或项目ID为空');
    }

    return await _wrapPurchaseItemOperation('updatePurchaseItem', () async {
      try {
        // 使用数据源模式（统一接口）
        final success = await _currentDataSource.updatePurchaseItemWithTotals(
          item,
        );
        final count = success ? 1 : 0;

        if (count > 0) {
          _cacheService?.clearCache();
          markPurchasesNeedRefresh();
        }

        return count;
      } catch (e) {
        AppLogger.info('更新采购项目明细失败: $e');
        rethrow;
      }
    });
  }

  // 删除采购项目明细
  Future<int> deletePurchaseItem(
    int itemId, {
    required int purchaseRecordId,
  }) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    return await _wrapPurchaseItemOperation('deletePurchaseItem', () async {
      try {
        // 使用数据源模式（统一接口）
        final success = await _currentDataSource.deletePurchaseItemWithTotals(
          itemId,
          purchaseRecordId: purchaseRecordId,
        );
        final count = success ? 1 : 0;

        if (count > 0) {
          _cacheService?.clearCache();
          markPurchasesNeedRefresh();
        }

        return count;
      } catch (e) {
        AppLogger.info('删除采购项目明细失败: $e');
        rethrow;
      }
    });
  }

  Future<T> _wrapPurchaseItemOperation<T>(
    String operationName,
    Future<T> Function() operation,
  ) async {
    final wrapper = _dbWrapper;
    if (wrapper == null) {
      return await operation();
    }
    return await wrapper.wrapOperation(operationName, operation, maxRetries: 1);
  }

  // =================== 统计方法 ===================

  // 获取采购统计信息
  Future<Map<String, dynamic>> getPurchaseStatistics() async {
    if (!initialized) {
      return {
        'totalRecords': 0,
        'totalAmount': 0.0,
        'totalQuantity': 0,
        'supplierCount': 0,
      };
    }

    return await _wrapPurchaseItemOperation('getPurchaseStatistics', () async {
      try {
        // 更新统计服务的数据库连接
        _statisticsService = PurchaseDatabaseStatisticsService(
          sqliteDatabase: _database,
          mysqlConnection: _currentMysqlConnection,
          mysqlConnectionGetter: () => _currentMysqlConnection,
          dataSourceType: _dataSourceType,
          getDoctorFilter: () => _permissionService?.getDoctorFilter(),
          shouldFilterByDoctor:
              () => _permissionService?.shouldFilterByDoctor() ?? false,
          testMySqlConnection:
              () =>
                  _connectionService?.testMySqlConnection(
                    _currentMysqlConnection,
                  ) ??
                  Future.value(false),
        );

        final statisticsService = _statisticsService;
        if (statisticsService == null) {
          return {
            'totalRecords': 0,
            'totalAmount': 0.0,
            'totalQuantity': 0,
            'supplierCount': 0,
          };
        }
        return await statisticsService.getPurchaseStatistics();
      } catch (e) {
        AppLogger.info('获取采购统计信息失败: $e');
        if (DatabaseOperationWrapper.isConnectionError(e)) rethrow;
        return {
          'totalRecords': 0,
          'totalAmount': 0.0,
          'totalQuantity': 0,
          'supplierCount': 0,
        };
      }
    });
  }

  // 根据日期范围获取采购统计
  Future<Map<String, dynamic>> getPurchaseStatisticsByDateRange(
    DateTime startDate,
    DateTime endDate,
  ) async {
    if (!initialized) {
      return {'totalRecords': 0, 'totalAmount': 0.0, 'totalQuantity': 0};
    }

    return await _wrapPurchaseItemOperation(
      'getPurchaseStatisticsByDateRange',
      () async {
        try {
          // 更新统计服务的数据库连接
          _statisticsService = PurchaseDatabaseStatisticsService(
            sqliteDatabase: _database,
            mysqlConnection: _currentMysqlConnection,
            mysqlConnectionGetter: () => _currentMysqlConnection,
            dataSourceType: _dataSourceType,
            getDoctorFilter: () => _permissionService?.getDoctorFilter(),
            shouldFilterByDoctor:
                () => _permissionService?.shouldFilterByDoctor() ?? false,
            testMySqlConnection:
                () =>
                    _connectionService?.testMySqlConnection(
                      _currentMysqlConnection,
                    ) ??
                    Future.value(false),
          );

          final statisticsService = _statisticsService;
          if (statisticsService == null) {
            return {'totalRecords': 0, 'totalAmount': 0.0, 'totalQuantity': 0};
          }
          return await statisticsService.getPurchaseStatisticsByDateRange(
            startDate,
            endDate,
          );
        } catch (e) {
          AppLogger.info('获取日期范围采购统计失败: $e');
          if (DatabaseOperationWrapper.isConnectionError(e)) rethrow;
          return {'totalRecords': 0, 'totalAmount': 0.0, 'totalQuantity': 0};
        }
      },
    );
  }
}
