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
import '../providers/database_provider.dart';

// 随访记录相关导入已移除
import '../models/user.dart';
import '../models/purchase_record.dart';
import '../models/purchase_item.dart';
import '../models/app_module.dart';
import '../models/data_source.dart';
import '../providers/user_provider.dart';
import '../data_sources/purchase_data_source.dart';
import '../utils/purchase_migration.dart';
import '../services/module_mysql_connection_service.dart';
import '../utils/log_manager.dart';
import '../utils/timed_cache.dart';

/// 采购管理提供者
/// 负责处理所有与采购相关的数据库操作
class PurchaseProvider extends ChangeNotifier with ReplicaProviderMixin {
  @override
  void invalidateReplicaCaches() {
    _cachedRecords = null;
    _lastCacheTime = null;
    _countCache.clear();
    _pageCache.clear();
    _searchCache.clear();
    _statisticsItemsCache.clear();
    _itemsByRecordCache.clear();
    _purchasesNeedRefresh = true;
  }

  static const String _noPurchaseAccessDoctor = '__NO_PURCHASE_ACCESS__';
  // 数据库实例
  Database? _database;
  MySqlConnection? _mysqlConnection;

  // 数据源类型
  String _dataSourceType = 'sqlite';

  // 模块数据源配置
  Map<String, String>? _moduleDataSources;

  // 标志：是否使用了临时覆盖的模块数据源配置（降级时）
  bool _isUsingTemporaryModuleDataSources = false;

  // 当前用户信息
  User? _currentUser;

  // 刷新标志
  bool _purchasesNeedRefresh = false;

  // 缓存机制（类似安卓端）
  List<PurchaseRecord>? _cachedRecords;
  DateTime? _lastCacheTime;
  static const Duration _cacheValidDuration =
      Duration(minutes: 20); // 采购数据缓存20分钟
  final TimedCache<String, int> _countCache =
      TimedCache(validDuration: _cacheValidDuration);
  final TimedCache<String, List<PurchaseRecord>> _pageCache =
      TimedCache(validDuration: _cacheValidDuration);
  final TimedCache<String, List<PurchaseRecord>> _searchCache =
      TimedCache(validDuration: _cacheValidDuration);
  final TimedCache<String, List<PurchaseItem>> _statisticsItemsCache =
      TimedCache(validDuration: _cacheValidDuration);

  /// 按采购记录 ID 缓存明细（供编辑弹窗首帧预载，对齐财务）。
  final Map<int, List<PurchaseItem>> _itemsByRecordCache = {};

  // 数据库提供者引用（用于获取最新连接）
  dynamic _databaseProvider;

  // 用户权限提供者引用
  UserProvider? _userProvider;

  // 数据源具体实现
  SqlitePurchaseDataSource? _sqliteDataSource;
  MySqlPurchaseDataSource? _mysqlDataSource;

  // 同步服务
  ModuleMysqlConnectionService? _mysqlConnectionServiceInstance;
  ModuleMysqlConnectionService get _mysqlConnectionService =>
      _mysqlConnectionServiceInstance ??= ModuleMysqlConnectionService(
        logTag: 'PurchaseMysqlConnectionService',
        getDatabaseProvider: () => _databaseProvider is DatabaseProvider
            ? _databaseProvider as DatabaseProvider
            : null,
        getCachedConnection: () => _mysqlConnection,
        setCachedConnection: (connection) {
          _mysqlConnection = connection;
        },
        getEffectiveDataSourceType: () => _effectiveDataSourceType,
      );

  // 连接状态
  final bool _isConnected = true;
  String? _lastError;

  // Getters
  bool get initialized =>
      protocolSession?.readyForRead == true ||
      _database != null ||
      _mysqlConnection != null;
  String get dataSourceType => _effectiveDataSourceType;
  bool get purchasesNeedRefresh => _purchasesNeedRefresh;
  bool get isConnected => _isConnected;
  String? get lastError => _lastError;
  User? get currentUser => _currentUser;

  // 缓存相关getters
  bool get hasValidCache => _isCacheValid();
  DateTime? get lastCacheTime => _lastCacheTime;
  int get cachedRecordsCount => _cachedRecords?.length ?? 0;

  // 获取有效的数据源类型（考虑模块化配置）
  String get _effectiveDataSourceType {
    final moduleType =
        _moduleDataSources?[AppModule.purchase.dataSourceConfigKey];
    if (moduleType != null) {
      return moduleType;
    }
    return _dataSourceType;
  }

  // 设置SQLite数据源
  void setSqliteDataSource(Database database) {
    _sqliteDataSource = SqlitePurchaseDataSource(database);
  }

  // 设置MySQL数据源（使用动态连接获取）
  void setMySqlDataSource(MySqlConnection connection) {
    _mysqlConnection = connection;
    _mysqlDataSource = MySqlPurchaseDataSource.withConnectionGetter(
      () async {
        final conn = await _currentMysqlConnection;
        return conn;
      },
      reconnectCallback: () async {
        // 重连回调：尝试重新初始化MySQL连接
        if (_databaseProvider != null) {
          try {
            await _databaseProvider.initializeMySQL();
            LogManager.i('PurchaseProvider', '✅ PurchaseProvider: MySQL重连成功');
          } catch (e) {
            LogManager.e('PurchaseProvider', '❌ PurchaseProvider: MySQL重连失败',
                error: e);
          }
        }
      },
    );
  }

  // 设置用户权限提供者
  void setUserProvider(UserProvider userProvider) {
    _userProvider = userProvider;

    // 清除缓存，强制重新加载数据以应用权限过滤
    clearCache();

    LogManager.w(
        'PurchaseProvider', '✅ PurchaseProvider已设置UserProvider引用，权限过滤已启用');
  }

  // 获取当前数据源（必须可用，否则抛出异常）
  PurchaseDataSource get _currentDataSource {
    final session = protocolSession;
    if (session != null) return ReplicaPurchaseDataSource(session);
    final effectiveType = DataSourceType.tryParse(_effectiveDataSourceType);

    if (effectiveType == DataSourceType.mysql) {
      // 如果要求使用MySQL但未初始化，尝试降级到SQLite
      final mysqlDataSource = _mysqlDataSource;
      if (mysqlDataSource == null) {
        final sqliteDataSource = _sqliteDataSource;
        if (sqliteDataSource != null) {
          LogManager.w('PurchaseProvider', 'MySQL采购数据源未初始化，自动降级到SQLite');
          return sqliteDataSource;
        }
        throw Exception('MySQL采购数据源未初始化 - 模块配置要求使用MySQL但数据源未设置');
      }
      return mysqlDataSource;
    } else if (effectiveType == DataSourceType.sqlite) {
      final sqliteDataSource = _sqliteDataSource;
      if (sqliteDataSource == null) {
        throw Exception('SQLite采购数据源未初始化');
      }
      return sqliteDataSource;
    }
    throw StateError('未知采购数据源类型: $_effectiveDataSourceType');
  }

  // 获取最新的MySQL连接（防止连接过期）
  Future<MySqlConnection?> get _currentMysqlConnection =>
      _mysqlConnectionService.getCurrentConnection();

  // 检查缓存是否有效
  bool _isCacheValid() {
    final cached = _cachedRecords;
    final lastTime = _lastCacheTime;
    return cached != null &&
        lastTime != null &&
        DateTime.now().difference(lastTime) < _cacheValidDuration;
  }

  // 更新缓存
  void _updateCache(List<PurchaseRecord> records) {
    _cachedRecords = List.from(records);
    _lastCacheTime = DateTime.now();
  }

  // 清除缓存
  void clearCache() {
    _cachedRecords = null;
    _lastCacheTime = null;
    _countCache.clear();
    _pageCache.clear();
    _searchCache.clear();
    _statisticsItemsCache.clear();
    _itemsByRecordCache.clear();
    _purchasesNeedRefresh = true; // 标记需要刷新
    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // 分页：获取采购记录总数
  Future<int> getPurchaseRecordsCount({
    String? searchQuery,
  }) async {
    if (!initialized) {
      throw Exception(
          '数据库未初始化 - SQLite: ${_database != null}, MySQL: ${_mysqlConnection != null}');
    }

    try {
      // 获取权限过滤条件
      final doctorFilter = _getDoctorFilter();
      final key = buildCacheKey([
        _effectiveDataSourceType,
        doctorFilter,
        searchQuery,
      ]);
      final cached = _countCache.get(key);
      if (cached != null) return cached;

      // 使用数据源模式（统一接口）
      final count = await _currentDataSource.getPurchasesCount(
        searchQuery: searchQuery,
        doctorFilter: doctorFilter,
      );
      _countCache.put(key, count);
      return count;
    } catch (e) {
      LogManager.e('PurchaseProvider', 'getPurchaseRecordsCount 出错', error: e);
      return 0;
    }
  }

  // 分页：获取采购记录
  Future<List<PurchaseRecord>> getPurchaseRecords({
    int page = 1,
    int pageSize = 10,
    String sortBy = 'updated_at',
    String sortOrder = 'DESC',
    String? searchQuery,
  }) async {
    if (!initialized) {
      throw Exception(
          '数据库未初始化 - SQLite: ${_database != null}, MySQL: ${_mysqlConnection != null}');
    }

    try {
      // 获取权限过滤条件
      final doctorFilter = _getDoctorFilter();
      final key = buildCacheKey([
        _effectiveDataSourceType,
        doctorFilter,
        page,
        pageSize,
        sortBy,
        sortOrder,
        searchQuery,
      ]);
      final cached = _pageCache.get(key);
      if (cached != null) return List<PurchaseRecord>.from(cached);

      // 使用数据源模式（统一接口）
      List<PurchaseRecord> records =
          await _currentDataSource.getPaginatedPurchases(
        page: page,
        pageSize: pageSize,
        sortBy: sortBy,
        sortOrder: sortOrder,
        searchQuery: searchQuery,
        doctorFilter: doctorFilter,
      );
      _pageCache.put(key, List<PurchaseRecord>.from(records));
      return records;
    } catch (e) {
      LogManager.e('PurchaseProvider', 'getPurchaseRecords 出错', error: e);
      return [];
    }
  }

  Future<List<PurchaseRecord>> searchPurchaseRecords(
    String keyword, {
    bool forceRefresh = false,
  }) async {
    if (!initialized) {
      return [];
    }

    try {
      final doctorFilter = _getDoctorFilter();
      final key = buildCacheKey([
        _effectiveDataSourceType,
        doctorFilter,
        keyword,
      ]);
      if (!forceRefresh) {
        final cached = _searchCache.get(key);
        if (cached != null) return List<PurchaseRecord>.from(cached);
      }

      final records = await _currentDataSource.searchPurchases(
        keyword,
        doctorFilter: doctorFilter,
      );
      _searchCache.put(key, List<PurchaseRecord>.from(records));
      return records;
    } catch (e) {
      LogManager.e('PurchaseProvider', 'searchPurchaseRecords 出错', error: e);
      return [];
    }
  }

  // 构造函数
  PurchaseProvider({
    Database? database,
    MySqlConnection? mysqlConnection,
    String dataSourceType = 'sqlite',
    User? currentUser,
    Map<String, String>? moduleDataSources,
  }) {
    _database = database;
    _mysqlConnection = mysqlConnection;
    _dataSourceType = dataSourceType;
    _currentUser = currentUser;
    _moduleDataSources = moduleDataSources;

    // 服务实例通过 getter 懒加载
  }

  // 设置数据库连接
  Future<void> setDatabaseConnection({
    Database? database,
    MySqlConnection? mysqlConnection,
    String? dataSourceType,
    User? currentUser,
    Map<String, String>? moduleDataSources,
  }) async {
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 开始设置数据库连接');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 当前数据源类型: $_dataSourceType');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 新的数据源类型: $dataSourceType');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 当前SQLite数据库');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 当前MySQL连接');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 新的SQLite数据库');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 新的MySQL连接');

    if (database != null) {
      _database = database;
      LogManager.w('PurchaseProvider',
          'PurchaseProvider.setDatabaseConnection - SQLite数据库连接已设置');
    }
    if (mysqlConnection != null) {
      _mysqlConnection = mysqlConnection;
      LogManager.w('PurchaseProvider',
          'PurchaseProvider.setDatabaseConnection - MySQL连接已设置');
    }
    if (dataSourceType != null) {
      _dataSourceType = dataSourceType;
      LogManager.w('PurchaseProvider',
          'PurchaseProvider.setDatabaseConnection - 数据源类型已设置为: $_dataSourceType');
    }
    if (currentUser != null) {
      _currentUser = currentUser;
      LogManager.w('PurchaseProvider',
          'PurchaseProvider.setDatabaseConnection - 当前用户已设置');
    }
    if (moduleDataSources != null) {
      _moduleDataSources = moduleDataSources;
      LogManager.w('PurchaseProvider',
          'PurchaseProvider.setDatabaseConnection - 模块数据源配置已设置: $_moduleDataSources');
    }

    LogManager.i('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 设置完成后的状态:');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 数据源类型: $_dataSourceType');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - SQLite数据库');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 模块数据源配置: $_moduleDataSources');
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.setDatabaseConnection - 初始化状态: $initialized');
  }

  // 标记刷新
  void markPurchasesNeedRefresh() {
    _cachedRecords = null;
    _lastCacheTime = null;
    _countCache.clear();
    _pageCache.clear();
    _searchCache.clear();
    _statisticsItemsCache.clear();
    _itemsByRecordCache.clear();
    _purchasesNeedRefresh = true;
    notifyListeners();
  }

  // 重置刷新标志
  void resetPurchasesRefreshFlag() {
    _purchasesNeedRefresh = false;
  }

  // 更新模块数据源配置
  void updateModuleDataSources(Map<String, String> moduleDataSources) {
    _moduleDataSources = moduleDataSources;
    _isUsingTemporaryModuleDataSources = true; // 标记为使用了临时覆盖
    LogManager.i('PurchaseProvider',
        'PurchaseProvider.updateModuleDataSources - 模块数据源配置已更新: $_moduleDataSources');
    LogManager.w('PurchaseProvider',
        '⏸️ PurchaseProvider.updateModuleDataSources - 已设置临时覆盖标志');

    // 检查当前需要的数据源是否已初始化
    final requiredType = _effectiveDataSourceType;
    LogManager.w('PurchaseProvider',
        'PurchaseProvider.updateModuleDataSources - 当前需要的数据源类型: $requiredType');

    if (requiredType.isMySqlDataSource && _mysqlDataSource == null) {
      LogManager.w('PurchaseProvider', '⚠️ 警告：模块配置要求使用MySQL，但MySQL数据源未初始化');
      LogManager.w('PurchaseProvider', '⚠️ MySQL连接状态');

      // 尝试从DatabaseProvider获取MySQL连接并初始化
      if (_databaseProvider != null) {
        try {
          final mysqlConnection = _databaseProvider.mysqlConnection;
          if (mysqlConnection != null) {
            _mysqlConnection = mysqlConnection;
            setMySqlDataSource(mysqlConnection);
          } else {
            LogManager.w('PurchaseProvider', '❌ 无法获取MySQL连接');
          }
        } catch (e) {
          LogManager.e('PurchaseProvider', '❌ 获取MySQL连接失败', error: e);
        }
      }
    } else if (requiredType.isSqliteDataSource && _sqliteDataSource == null) {
      LogManager.w('PurchaseProvider', '⚠️ 警告：模块配置要求使用SQLite，但SQLite数据源未初始化');
      LogManager.w('PurchaseProvider', '⚠️ SQLite连接状态');

      // 尝试从DatabaseProvider获取SQLite连接并初始化
      if (_databaseProvider != null) {
        try {
          final database = _databaseProvider.database;
          if (database != null) {
            _database = database;
            setSqliteDataSource(database);
          } else {}
        } catch (e) {
          LogManager.e('PurchaseProvider', '❌ 获取SQLite数据库失败', error: e);
        }
      }
    }

    // 通知所有监听者配置已更新
    notifyListeners();
  }

  // 从DatabaseProvider初始化（支持模块化配置）
  Future<void> initializeFromDatabase(dynamic dbProvider,
      {Map<String, String>? moduleDataSources,
      String? dataSourceMode,
      UserProvider? userProvider}) async {
    if (replicaInitializationPending || protocolSession != null) {
      if (userProvider != null) _userProvider = userProvider;
      return;
    }
    try {
      // 确定要使用的数据源类型
      String dbType = 'sqlite';

      // 如果是模块化模式且有模块配置，优先使用模块配置
      final purchaseType = moduleDataSources?['purchase'];
      if (dataSourceMode.isModularDataSourceMode && purchaseType != null) {
        dbType = purchaseType;
      } else {
        // 否则使用全局配置
        try {
          if (dbProvider.dataSourceType != null) {
            dbType = dbProvider.dataSourceType;
          }
        } catch (e) {
          // 使用默认值
        }
      }

      // 检查是否需要重新初始化
      if (_isInitialized && _lastInitializedDataSource == dbType) {
        if (dbType.isMySqlDataSource && _mysqlDataSource == null) {
          LogManager.w(
              'PurchaseProvider', '⚠️ PurchaseProvider检测到MySQL数据源未就绪，继续尝试初始化');
        } else if (dbType.isSqliteDataSource && _sqliteDataSource == null) {
          LogManager.w(
              'PurchaseProvider', '⚠️ PurchaseProvider检测到SQLite数据源未就绪，继续尝试初始化');
        } else {
          // 已经初始化过相同的数据源且数据源对象可用，跳过
          return;
        }
      }

      LogManager.w(
          'PurchaseProvider', 'PurchaseProvider开始从DatabaseProvider初始化...');

      // 保存DatabaseProvider引用
      _databaseProvider = dbProvider;

      // 仅在没有使用临时覆盖时更新模块配置
      // 这样可以避免ChangeNotifierProxyProvider的update覆盖降级时的临时配置
      if (!_isUsingTemporaryModuleDataSources) {
        _moduleDataSources = moduleDataSources;
      } else {
        LogManager.w(
            'PurchaseProvider', '⏸️ initializeFromDatabase：已使用临时模块数据源配置，跳过覆盖');
      }

      // 保存用户权限提供者引用
      if (userProvider != null) {
        _userProvider = userProvider;
      }

      // 输出使用的数据源类型
      if (dataSourceMode.isModularDataSourceMode &&
          moduleDataSources != null &&
          moduleDataSources.containsKey('purchase')) {
        LogManager.w(
            'PurchaseProvider', 'PurchaseProvider使用模块化配置: purchase -> $dbType');
      } else {
        // 否则使用全局配置
        try {
          if (dbProvider.dataSourceType != null) {
            dbType = dbProvider.dataSourceType;
          }
        } catch (e) {
          LogManager.e('PurchaseProvider', '获取dataSourceType失败，使用默认值',
              error: e);
        }
      }

      // 设置数据源类型
      _dataSourceType = dbType;

      // 根据确定的数据源类型初始化对应的数据源
      if (dbType.isSqliteDataSource) {
        // 初始化SQLite数据源
        try {
          if (dbProvider.database != null) {
            _database = dbProvider.database;

            // 执行数据库迁移，添加doctor字段
            await _migratePurchaseRecordsTable();

            setSqliteDataSource(dbProvider.database);
          }
        } catch (e) {
          LogManager.e('PurchaseProvider', '获取SQLite数据库失败', error: e);
        }
      } else if (dbType.isMySqlDataSource) {
        // 初始化MySQL数据源
        try {
          final mysqlConnection = dbProvider.mysqlConnection;
          if (mysqlConnection != null) {
            _mysqlConnection = mysqlConnection;

            // 执行数据库迁移，添加doctor字段
            await _migratePurchaseRecordsTable();

            setMySqlDataSource(mysqlConnection);
          } else {
            LogManager.w('PurchaseProvider', '⚠️ MySQL连接为null，自动降级到SQLite');
            _dataSourceType = 'sqlite';
            final moduleDataSources = _moduleDataSources;
            if (moduleDataSources != null) {
              moduleDataSources['purchase'] = 'sqlite';
            }

            // 降级到SQLite
            if (dbProvider.database != null) {
              _database = dbProvider.database;
              await _migratePurchaseRecordsTable();
              setSqliteDataSource(dbProvider.database);
              LogManager.w(
                  'PurchaseProvider', '✅ PurchaseProvider已降级到SQLite数据源');
            } else {
              LogManager.w('PurchaseProvider', '❌ SQLite数据库也不可用');
            }
          }
        } catch (e) {
          LogManager.e('PurchaseProvider', '获取MySQL连接失败', error: e);
          // 尝试降级到SQLite
          _dataSourceType = 'sqlite';
          final moduleDataSources = _moduleDataSources;
          if (moduleDataSources != null) {
            moduleDataSources['purchase'] = 'sqlite';
          }
          if (dbProvider.database != null) {
            _database = dbProvider.database;
            try {
              await _migratePurchaseRecordsTable();
              setSqliteDataSource(dbProvider.database);
              LogManager.w(
                  'PurchaseProvider', '✅ PurchaseProvider已降级到SQLite数据源');
            } catch (fallbackError) {
              LogManager.e(
                  'PurchaseProvider', '❌ 降级到SQLite也失败: $fallbackError');
            }
          }
        }
      }

      // 标记初始化完成
      _isInitialized = true;
      _lastInitializedDataSource = _dataSourceType;

      LogManager.i(
          'PurchaseProvider', 'PurchaseProvider初始化完成，数据源类型: $_dataSourceType');
    } catch (e) {
      LogManager.e('PurchaseProvider', 'PurchaseProvider初始化失败', error: e);
      _dataSourceType = 'sqlite';
    }

    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // =================== 数据库迁移方法 ===================

  // 初始化状态跟踪
  bool _isInitialized = false;
  String? _lastInitializedDataSource;

  // 迁移状态跟踪 - 按数据源类型分别跟踪
  static bool _sqliteMigrationCompleted = false;
  static bool _mysqlMigrationCompleted = false;

  /// 迁移采购记录表，添加doctor字段（仅在需要时执行）
  Future<void> _migratePurchaseRecordsTable() async {
    final effectiveDataSourceType = _effectiveDataSourceType;

    // 根据数据源类型检查是否已完成迁移
    if (effectiveDataSourceType.isSqliteDataSource &&
        _sqliteMigrationCompleted) {
      return;
    }
    if (effectiveDataSourceType.isMySqlDataSource && _mysqlMigrationCompleted) {
      return;
    }

    try {
      final database = _database;
      final mysqlConnection = _mysqlConnection;
      if (effectiveDataSourceType.isSqliteDataSource && database != null) {
        await PurchaseMigration.addDoctorFieldToSQLite(database);
        _sqliteMigrationCompleted = true;
      } else if (effectiveDataSourceType.isMySqlDataSource &&
          mysqlConnection != null) {
        LogManager.w(
          'PurchaseProvider',
          'MySQL 模式不再自动补采购列，结构差异只报告，不执行 ALTER',
        );
        _mysqlMigrationCompleted = true;
      }
    } catch (e) {
      LogManager.e('PurchaseProvider', '❌ 采购记录表迁移失败', error: e);
      // 迁移失败不应该阻止应用启动，只记录错误
    }
  }

  // =================== 采购相关方法 ===================

  // 添加采购记录
  Future<int> savePurchaseAggregate(
      PurchaseRecord record, List<PurchaseItem> items) async {
    final session = protocolSession;
    if (session == null) throw StateError('聚合保存需要同步会话');
    final recordId = record.id;
    final parent = recordId == null
        ? null
        : await session.resolveRowId('purchase_records', recordId);
    final rows = parent == null
        ? <Map<String, Object?>>[]
        : await session.cache.query('purchase_items',
            where: 'purchase_record_id = ?', whereArgs: [parent]);
    final old = [for (final row in rows) PurchaseItem.fromMap(row)];
    final previous = {
      for (final item in old)
        if (item.id case final int id) id: item.toMap()
    };
    final kept = <int>{};
    final children = <AggregateChildInput>[];
    for (final item in items) {
      final itemId = item.id;
      final actual = itemId == null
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
        fields =
            replicaChangedFields(session, 'purchase_items', input, baseline);
        if (fields.isEmpty) continue;
      }
      children.add(AggregateChildInput(
          table: 'purchase_items',
          id: actual,
          mutation: actual == null ? MutationKind.create : MutationKind.update,
          fields: fields));
    }
    for (final item in old) {
      final oldId = item.id;
      if (oldId != null && !kept.contains(oldId)) {
        children.add(AggregateChildInput(
            table: 'purchase_items', id: oldId, mutation: MutationKind.delete));
      }
    }
    final id = await session.saveAggregate(
        type: CommandType.purchaseSave,
        id: record.id,
        fields: replicaFields(session, 'purchase_records', record.toMap()),
        children: children);
    clearCache();
    return id;
  }

  Future<int> addPurchaseRecord(PurchaseRecord record) async {
    if (!initialized) {
      throw Exception(
          '数据库未初始化 - SQLite: ${_database != null}, MySQL: ${_mysqlConnection != null}');
    }

    try {
      // 使用数据源模式（统一接口）
      final recordId = await _currentDataSource.createPurchase(record);
      // 清除缓存并通知刷新
      clearCache();

      return recordId;
    } catch (e) {
      LogManager.e('PurchaseProvider', '添加采购记录时出错', error: e);
      throw Exception('添加采购记录失败: $e');
    }
  }

  // =================== 权限过滤方法 ===================

  // 获取医生过滤条件（用于数据库层面过滤）
  String? _getDoctorFilter() {
    try {
      // 只有明确管理员可查看全部采购记录。
      final userProvider = _userProvider;
      if (userProvider == null) return _noPurchaseAccessDoctor;

      final currentUser = userProvider.currentUser;
      if (currentUser == null) return _noPurchaseAccessDoctor;
      if (currentUser.isAdmin) return null;

      // 获取当前用户的医生字段
      final doctorName = currentUser.doctor;
      if (doctorName == null || doctorName.isEmpty) {
        // 如果没有医生字段，返回一个不存在的值，确保查询结果为空
        return _noPurchaseAccessDoctor;
      }

      return doctorName;
    } catch (e) {
      LogManager.e('PurchaseProvider', '❌ 获取医生过滤条件失败', error: e);
      // 出错时返回安全的过滤条件
      return _noPurchaseAccessDoctor;
    }
  }

  // 获取所有采购记录（纯数据源模式，支持权限过滤）

  Future<List<PurchaseRecord>> getAllPurchaseRecords({
    bool forceRefresh = false,
  }) async {
    if (!initialized) {
      return _cachedRecords ?? []; // 优雅降级而不是抛出异常
    }

    try {
      // 优先检查缓存
      final cachedRecords = _cachedRecords;
      if (!forceRefresh &&
          cachedRecords != null &&
          _isCacheValid() &&
          !_purchasesNeedRefresh) {
        LogManager.w(
            'PurchaseProvider', '使用缓存的采购记录数据: ${cachedRecords.length} 条');
        return cachedRecords;
      }

      LogManager.w('PurchaseProvider', '从数据库获取最新采购记录...');

      // 获取权限过滤条件
      final doctorFilter = _getDoctorFilter();

      // 使用数据源模式（统一接口）
      List<PurchaseRecord> records =
          await _currentDataSource.getAllPurchases(doctorFilter: doctorFilter);
      // 更新缓存
      _updateCache(records);
      _purchasesNeedRefresh = false; // 清除刷新标志
      LogManager.i('PurchaseProvider', '采购记录缓存已更新');

      return records;
    } catch (e) {
      LogManager.e('PurchaseProvider', '获取采购记录失败', error: e);

      // 优雅降级：如果有缓存就返回缓存，否则返回空列表
      final cachedRecords = _cachedRecords;
      if (cachedRecords != null && _isCacheValid()) {
        LogManager.e('PurchaseProvider', '使用缓存的采购记录数据，查询失败', error: e);
        return cachedRecords;
      }

      return []; // 返回空列表而不是抛出异常
    }
  }

  // 更新采购记录
  Future<bool> updatePurchaseRecord(PurchaseRecord record) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.updatePurchase(record);
      if (success) {
        // 更新不触发整页刷新，避免界面闪烁
        _cachedRecords = null;
        _lastCacheTime = null;
        _countCache.clear();
        _pageCache.clear();
        _searchCache.clear();
        _statisticsItemsCache.clear();
        _itemsByRecordCache.clear();
        _purchasesNeedRefresh = false;
      }
      return success;
    } catch (e) {
      LogManager.e('PurchaseProvider', '更新采购记录时出错', error: e);
      return false;
    }
  }

  // 删除采购记录
  Future<bool> deletePurchaseRecord(int id) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.deletePurchase(id);
      if (success) {
        // 清除缓存并通知刷新
        clearCache();
      }
      return success;
    } catch (e) {
      LogManager.e('PurchaseProvider', '删除采购记录时出错', error: e);
      return false;
    }
  }

  // 添加采购项目
  Future<int?> addPurchaseItem(PurchaseItem item) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 确保采购项目表存在
      await ensurePurchaseItemsTableExists();

      // 使用数据源模式（统一接口）
      final id = await _currentDataSource.createPurchaseItem(item);
      markPurchasesNeedRefresh();

      return id;
    } catch (e) {
      LogManager.e('PurchaseProvider', '添加采购项目时出错', error: e);
      throw Exception('添加采购项目失败: $e');
    }
  }

  // 删除采购项目
  Future<bool> deletePurchaseItem(int id) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.deletePurchaseItem(id);
      if (success) {
        markPurchasesNeedRefresh();
      }
      return success;
    } catch (e) {
      LogManager.e('PurchaseProvider', '删除采购项目时出错', error: e);
      return false;
    }
  }

  /// 同步窥视缓存（不触发 IO），供编辑弹窗首帧展示。
  List<PurchaseItem>? peekPurchaseItemsByRecordId(int recordId) {
    final cached = _itemsByRecordCache[recordId];
    if (cached == null) return null;
    return List<PurchaseItem>.from(cached);
  }

  void cachePurchaseItemsForRecord(int recordId, List<PurchaseItem> items) {
    _itemsByRecordCache[recordId] = List<PurchaseItem>.from(items);
  }

  void invalidatePurchaseItemsCache([int? recordId]) {
    if (recordId == null) {
      _itemsByRecordCache.clear();
    } else {
      _itemsByRecordCache.remove(recordId);
    }
  }

  /// 后台用 MySQL 主库刷新明细缓存（不阻塞 UI，不 notify）。
  void _softRefreshPurchaseItemsFromMysql(int recordId) {
    if (protocolSession != null) return;
    if (!_effectiveDataSourceType.isMySqlDataSource) return;
    final mysql = _mysqlDataSource;
    if (mysql == null) return;
    unawaited(() async {
      try {
        final items = await mysql.getPurchaseItemsByRecordId(recordId);
        cachePurchaseItemsForRecord(recordId, items);
      } catch (e) {
        LogManager.w(
            'PurchaseProvider', '采购明细 MySQL 软刷新失败 recordId=$recordId: $e');
      }
    }());
  }

  /// 获取采购记录明细：内存 → SQLite 本地副本 →（本地为空时）当前数据源。
  /// 打开查看/编辑弹窗时优先本地，避免每次等 MySQL 转圈。
  Future<List<PurchaseItem>> getPurchaseItemsByRecordId(int recordId) async {
    if (!initialized) {
      LogManager.w('PurchaseProvider', '获取采购项目时数据库未初始化，返回空列表');
      return [];
    }

    final cached = _itemsByRecordCache[recordId];
    // 仅非空内存缓存直接返回；空列表仍走 SQLite/MySQL。
    if (cached != null && cached.isNotEmpty) {
      _softRefreshPurchaseItemsFromMysql(recordId);
      return List<PurchaseItem>.from(cached);
    }

    try {
      await ensurePurchaseItemsTableExists();

      // 协议会话中走副本通道；否则优先 SQLite 本地副本。
      final sqlite = _sqliteDataSource;
      if (protocolSession == null && sqlite != null) {
        try {
          final local = await sqlite.getPurchaseItemsByRecordId(recordId);
          if (local.isNotEmpty || !_effectiveDataSourceType.isMySqlDataSource) {
            cachePurchaseItemsForRecord(recordId, local);
            if (local.isNotEmpty) {
              _softRefreshPurchaseItemsFromMysql(recordId);
            }
            return List<PurchaseItem>.from(local);
          }
          // 本地为空且模块配置为 MySQL：继续问主库（可能尚未同步）。
        } catch (e) {
          LogManager.w('PurchaseProvider', '采购明细读 SQLite 失败，回退当前数据源: $e');
        }
      }

      final items =
          await _currentDataSource.getPurchaseItemsByRecordId(recordId);
      cachePurchaseItemsForRecord(recordId, items);
      return List<PurchaseItem>.from(items);
    } catch (e) {
      LogManager.e('PurchaseProvider', '获取采购项目时出错', error: e);
      return List<PurchaseItem>.from(_itemsByRecordCache[recordId] ?? const []);
    }
  }

  Future<List<PurchaseItem>> getPurchaseStatisticsItems(
    Iterable<int> recordIds, {
    bool forceRefresh = false,
  }) async {
    final ids = recordIds.toSet().toList()..sort();
    if (ids.isEmpty) return [];

    final key = buildCacheKey([
      _effectiveDataSourceType,
      _getDoctorFilter(),
      ids,
    ]);
    if (!forceRefresh) {
      final cached = _statisticsItemsCache.get(key);
      if (cached != null) return List<PurchaseItem>.from(cached);
    }

    final items = <PurchaseItem>[];
    for (final recordId in ids) {
      items.addAll(await getPurchaseItemsByRecordId(recordId));
    }
    _statisticsItemsCache.put(key, List<PurchaseItem>.from(items));
    return items;
  }

  // 确保采购项目表存在
  Future<void> ensurePurchaseItemsTableExists() async {
    try {
      await _currentDataSource.ensureTablesExist();
    } catch (e) {
      LogManager.e('PurchaseProvider', '检查purchase_items表时出错', error: e);
    }
  }

  // 更新采购项目
  Future<bool> updatePurchaseItem(PurchaseItem item) async {
    try {
      // 使用数据源模式（统一接口）
      final success = await _currentDataSource.updatePurchaseItem(item);
      if (success) {
        // 更新不触发整页刷新，避免界面闪烁
        _cachedRecords = null;
        _lastCacheTime = null;
        _countCache.clear();
        _pageCache.clear();
        _searchCache.clear();
        _statisticsItemsCache.clear();
        _itemsByRecordCache.clear();
        _purchasesNeedRefresh = false;
      }
      return success;
    } catch (e) {
      LogManager.e('PurchaseProvider', '更新采购项目时出错', error: e);
      return false;
    }
  }
}
