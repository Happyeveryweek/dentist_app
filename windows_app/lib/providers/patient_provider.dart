import '../services/data_sync/replica_data_sources.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mysql1/mysql1.dart';

import '../models/patient.dart';
import '../models/user.dart';
import '../models/data_source.dart';
import '../models/patient_material.dart';
import '../models/material_image.dart';
import '../models/patient_material_with_images.dart';
import '../data_sources/patient_data_source.dart';
import '../utils/mysql_sync_connection_helper.dart';
import 'database_provider.dart';
import 'user_provider.dart';
import '../features/patients/services/patient_material_service.dart';
import '../features/patients/services/patient_material_sync_service.dart';
import '../features/patients/services/patient_search_service.dart';
import '../features/patients/services/patient_core_service.dart';
import '../features/patients/services/patient_default_doctor_resolver.dart';
import '../features/patients/services/patient_list_service.dart';
import '../features/patients/services/patient_initialization_service.dart';
import '../utils/pinyin_util.dart';
import '../utils/log_manager.dart';
import '../utils/timed_cache.dart';
import '../services/data_sync/patient_sync_session.dart';
import '../services/data_sync/sync_protocol.dart';
import '../services/data_sync/sync_runtime.dart';

export '../models/patient_material_with_images.dart'
    show PatientMaterialWithImages;

Map<String, int> sessionSummaryFromPatients(List<Patient> patients) {
  var male = 0;
  var female = 0;
  var unknown = 0;
  for (final patient in patients) {
    if (patient.gender == '男') {
      male += 1;
    } else if (patient.gender == '女') {
      female += 1;
    } else {
      unknown += 1;
    }
  }
  return {
    'total': patients.length,
    'male': male,
    'female': female,
    'unknown': unknown,
  };
}

/// 患者管理提供者
/// 负责维护患者相关的 UI 状态，并将具体业务逻辑委托给专门的服务层
class PatientProvider extends ChangeNotifier {
  // 数据源实例
  SqlitePatientDataSource? _sqliteDataSource;
  MySqlPatientDataSource? _mysqlDataSource;

  // 患者相关服务（通过 getter 懒加载，闭包依赖 Provider 实时状态）
  PatientMaterialService? _materialServiceInstance;
  PatientMaterialService get _materialService =>
      _materialServiceInstance ??= PatientMaterialService(
        getCurrentDataSource: () => _currentDataSource,
        syncService: PatientMaterialSyncService(
          getSyncMysqlConnection: () => _syncMysqlConnection,
          getEffectiveDataSourceType: () =>
              _effectiveDataSourceType ?? _dataSourceType,
        ),
      );
  PatientSearchService? _searchServiceInstance;
  PatientSearchService get _searchService =>
      _searchServiceInstance ??= PatientSearchService(
        getCurrentDataSource: () => _currentDataSource,
      );
  PatientCoreService? _coreServiceInstance;
  PatientCoreService get _coreService =>
      _coreServiceInstance ??= PatientCoreService(
        getCurrentDataSource: () => _currentDataSource,
        getSyncMysqlConnection: () => _syncMysqlConnection,
        getMysqlConnection: () => _currentMysqlConnection,
        getDatabase: () => _database,
        getEffectiveDataSourceType: () =>
            _effectiveDataSourceType ?? _dataSourceType,
      );
  PatientListService? _listServiceInstance;
  PatientListService get _listService =>
      _listServiceInstance ??= PatientListService(
        getCurrentDataSource: () => _currentDataSource,
      );

  // 用户权限提供者引用
  UserProvider? _userProvider;

  // 缓存机制
  List<Patient>? _cachedPatients;
  DateTime? _lastCacheTime;
  static const Duration _cacheValidDuration = Duration(minutes: 20);
  final TimedCache<String, Map<String, dynamic>> _pageCache =
      TimedCache(validDuration: _cacheValidDuration);
  final TimedCache<String, List<Patient>> _searchCache =
      TimedCache(validDuration: _cacheValidDuration);
  final TimedCache<String, List<Patient>> _patientsByIdsCache =
      TimedCache(validDuration: _cacheValidDuration);

  // 连接状态
  bool _isConnected = true;
  String? _lastError;
  Future<void>? _initializationFuture;
  String? _lastInitializationSignature;

  // 数据库提供者引用
  dynamic _databaseProvider;

  // 数据库实例
  Database? _database;
  MySqlConnection? _mysqlConnection;

  // 数据源类型
  String _dataSourceType = 'sqlite';
  String? _effectiveDataSourceType;

  // 当前用户信息
  User? _currentUser;

  // 刷新标志
  bool _patientsNeedRefresh = false;

  int? openDetailPatientId;
  int? openFormPatientId;
  final Map<int, int> _patientIdRemaps = <int, int>{};

  PatientSyncSession? _boundPatientSession() {
    final current = SyncRuntime.instance.session;
    if (current is! PatientSyncSession) return null;
    current.onPatientIdRemapped = adoptPatientId;
    current.onStateChanged = _syncStateChanged;
    return current;
  }

  void _syncStateChanged() {
    clearCache();
    notifyListeners();
  }

  void noteOpenDetail(int id) {
    openDetailPatientId = id;
  }

  void noteOpenForm(int? id) {
    openFormPatientId = id;
  }

  void adoptPatientId(int from, int to) {
    clearCache();
    _patientIdRemaps[from] = to;
    if (openDetailPatientId == from) openDetailPatientId = to;
    if (openFormPatientId == from) openFormPatientId = to;
    notifyListeners();
  }

  int resolveDisplayedPatientId(int id) {
    var current = id;
    final seen = <int>{};
    while (_patientIdRemaps.containsKey(current) && seen.add(current)) {
      final next = _patientIdRemaps[current];
      if (next == null) return current;
      current = next;
    }
    return current;
  }

  String? get patientSyncNotice {
    final session = _boundPatientSession();
    if (session == null) return null;
    return session.blockedMessage ?? session.degradedNotice;
  }

  // Getters
  bool get initialized =>
      boundReplicaSession?.readyForRead == true ||
      _boundPatientSession()?.readyForRead == true ||
      _currentDataSource != null ||
      _database != null ||
      _mysqlConnection != null;
  bool get patientsNeedRefresh => _patientsNeedRefresh;
  String get dataSourceType => _effectiveDataSourceType ?? _dataSourceType;
  Database? get database => _database;
  MySqlConnection? get mysqlConnection => _mysqlConnection;
  bool get isConnected => _isConnected;
  String? get lastError => _lastError;

  // 获取当前数据源
  PatientDataSource? get _currentDataSource {
    final session = boundReplicaSession;
    if (session != null) {
      return ReplicaPatientDataSource(session,
          doctorName: (_userProvider?.currentUser ?? _currentUser)?.doctor,
          isAdmin:
              (_userProvider?.currentUser ?? _currentUser)?.isAdmin ?? false);
    }
    switch (DataSourceType.tryParse(_effectiveDataSourceType)) {
      case DataSourceType.mysql:
        return _mysqlDataSource;
      case DataSourceType.sqlite:
        return _sqliteDataSource;
      case null:
        return null;
    }
  }

  PatientDataSource? _dataSourceForType(String? effectiveDataSourceType) {
    final requestedType = effectiveDataSourceType ?? dataSourceType;
    if (requestedType == dataSourceType) {
      return _currentDataSource;
    }

    final requestedDataSourceType = DataSourceType.tryParse(requestedType);
    if (requestedDataSourceType == DataSourceType.sqlite) {
      final database = _database;
      if (_sqliteDataSource == null && database != null) {
        final user = _userProvider?.currentUser ?? _currentUser;
        final doctor = user?.doctor;
        final isAdmin = user?.isAdmin ?? false;
        _sqliteDataSource = SqlitePatientDataSource(
          database,
          doctorName: doctor,
          isAdmin: isAdmin,
        );
      }
      return _sqliteDataSource;
    }

    if (requestedDataSourceType == DataSourceType.mysql) {
      MySqlConnection? mysqlConnection = _currentMysqlConnection;
      if (mysqlConnection == null && _databaseProvider != null) {
        try {
          mysqlConnection = _databaseProvider.mysqlConnection;
        } catch (e) {
          LogManager.e('PatientProvider', 'PatientProvider: 获取指定MySQL连接失败',
              error: e);
        }
      }
      if (_mysqlDataSource == null && mysqlConnection != null) {
        final user = _userProvider?.currentUser ?? _currentUser;
        final doctor = user?.doctor;
        final isAdmin = user?.isAdmin ?? false;
        _mysqlConnection = mysqlConnection;
        _mysqlDataSource = MySqlPatientDataSource.withConnectionGetter(
          () async => _currentMysqlConnection,
          doctorName: doctor,
          isAdmin: isAdmin,
          reconnectCallback: () async {
            if (_databaseProvider != null) {
              await _databaseProvider.initializeMySQL();
            }
          },
        );
      }
      return _mysqlDataSource;
    }

    return _currentDataSource;
  }

  // MySQL 动态连接获取
  MySqlConnection? get _currentMysqlConnection {
    if (!_effectiveDataSourceType.isMySqlDataSource ||
        _databaseProvider == null) {
      return _mysqlConnection;
    }
    try {
      final latestConnection = _databaseProvider.mysqlConnection;
      if (latestConnection != null) return latestConnection;
    } catch (e) {
      LogManager.e('PatientProvider', 'PatientProvider: 获取最新MySQL连接失败',
          error: e);
    }
    return _mysqlConnection;
  }

  MySqlConnection? get _syncMysqlConnection {
    return MySqlSyncConnectionHelper.getSyncConnection(
      databaseProvider: _databaseProvider is DatabaseProvider
          ? _databaseProvider as DatabaseProvider
          : null,
      cachedConnection: _mysqlConnection,
      onConnectionUpdate: (newConnection) {
        _mysqlConnection = newConnection;
      },
    );
  }

  // 构造函数
  PatientProvider({
    Database? database,
    MySqlConnection? mysqlConnection,
    String dataSourceType = 'sqlite',
    User? currentUser,
  }) {
    _database = database;
    _mysqlConnection = mysqlConnection;
    _dataSourceType = dataSourceType;
    _currentUser = currentUser;

    // 服务实例通过 getter 懒加载
  }

  // 智能初始化 (委托至 PatientInitializationService)
  Future<void> initializeFromDatabase(
    dynamic dbProvider, {
    Map<String, String>? moduleDataSources,
    String? dataSourceMode,
    UserProvider? userProvider,
  }) async {
    if (boundReplicaSession != null) { if (userProvider != null) _userProvider = userProvider; return; }
    final signature = _buildInitializationSignature(
      dbProvider: dbProvider,
      moduleDataSources: moduleDataSources,
      dataSourceMode: dataSourceMode,
      userProvider: userProvider,
    );

    if (_initializationFuture != null) {
      await _initializationFuture;
      return;
    }

    if (_lastInitializationSignature == signature &&
        (_sqliteDataSource != null || _mysqlDataSource != null)) {
      return;
    }

    _initializationFuture = _initializeFromDatabaseInternal(
      dbProvider: dbProvider,
      moduleDataSources: moduleDataSources,
      dataSourceMode: dataSourceMode,
      userProvider: userProvider,
      signature: signature,
    );
    try {
      await _initializationFuture;
    } finally {
      _initializationFuture = null;
    }
  }

  String _buildInitializationSignature({
    required dynamic dbProvider,
    required Map<String, String>? moduleDataSources,
    required String? dataSourceMode,
    required UserProvider? userProvider,
  }) {
    final currentUserId =
        userProvider?.currentUser?.id ?? _currentUser?.id ?? 'none';
    final moduleSignature = moduleDataSources == null
        ? 'none'
        : (() {
            final entries = moduleDataSources.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key));
            return entries.map((e) => '${e.key}:${e.value}').join(',');
          })();
    final dbType = () {
      try {
        return dbProvider.dataSourceType?.toString() ?? 'unknown';
      } catch (_) {
        return 'unknown';
      }
    }();
    return '${dataSourceMode ?? 'global'}|$moduleSignature|$currentUserId|$dbType';
  }

  Future<void> _initializeFromDatabaseInternal({
    required dynamic dbProvider,
    required Map<String, String>? moduleDataSources,
    required String? dataSourceMode,
    required UserProvider? userProvider,
    required String signature,
  }) async {
    try {
      LogManager.w(
          'PatientProvider', 'PatientProvider.initializeFromDatabase: 开始初始化');
      _databaseProvider = dbProvider;
      _userProvider = userProvider;

      final config = await PatientInitializationService.initializeDataSources(
        dbProvider: dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
        currentUser: _userProvider?.currentUser ?? _currentUser,
      );

      _effectiveDataSourceType = config['effectiveType'];
      _sqliteDataSource = config['sqliteDataSource'];
      _mysqlDataSource = config['mysqlDataSource'];
      _database = config['database'];
      _mysqlConnection = config['mysqlConnection'];

      if (_effectiveDataSourceType.isSqliteDataSource &&
          _sqliteDataSource == null) {
        throw Exception('SQLite数据库连接不可用');
      }
      if (_effectiveDataSourceType.isMySqlDataSource &&
          _mysqlDataSource == null) {
        throw Exception('MySQL数据库连接不可用');
      }

      _isConnected = true;
      _lastError = null;
      _lastInitializationSignature = signature;
      clearCache();
      LogManager.i('PatientProvider',
          'PatientProvider.initializeFromDatabase: 完成，数据源类型: $_effectiveDataSourceType');
    } catch (e) {
      LogManager.e(
          'PatientProvider', 'PatientProvider.initializeFromDatabase: 失败',
          error: e);
      _lastError = '初始化失败: $e';
      _isConnected = false;
    }
  }

  // 重新初始化数据源以应用新的用户信息 (委托至 PatientInitializationService)
  void _reinitializeDataSourcesWithUser() {
    final result = PatientInitializationService.reinitializeWithUser(
      effectiveType: _effectiveDataSourceType ?? _dataSourceType,
      user: _userProvider?.currentUser ?? _currentUser,
      database: _database,
      mysqlConnection: _currentMysqlConnection,
      mysqlConnectionGetter: () async => _currentMysqlConnection,
      onReconnect: () async {
        if (_databaseProvider != null) {
          await _databaseProvider.initializeMySQL();
        }
      },
    );

    _sqliteDataSource = result['sqliteDataSource'];
    _mysqlDataSource = result['mysqlDataSource'];
  }

  // 缓存管理
  bool _isCacheValid() {
    final patients = _cachedPatients;
    final lastTime = _lastCacheTime;
    return patients != null &&
        lastTime != null &&
        DateTime.now().difference(lastTime) < _cacheValidDuration;
  }

  void _updateCache(List<Patient> patients) {
    _cachedPatients = patients;
    _lastCacheTime = DateTime.now();
  }

  void clearCache() {
    _cachedPatients = null;
    _lastCacheTime = null;
    _pageCache.clear();
    _searchCache.clear();
    _patientsByIdsCache.clear();
  }

  // =================== 患者列表与查询 (委托至 ListService/SearchService) ===================

  Future<List<Patient>> getAllPatients() async {
    final session = _boundPatientSession();
    if (session != null) {
      final patients = _patientsFromRows(await session.listPatients());
      _updateCache(patients);
      _patientsNeedRefresh = false;
      return patients;
    }
    if (!initialized) throw Exception('数据库未初始化');
    if (_isCacheValid()) {
      final cached = _cachedPatients;
      if (cached != null) return cached;
    }
    final patients = await _listService.getAllPatients();
    _updateCache(patients);
    _patientsNeedRefresh = false;
    return patients;
  }

  Future<List<Patient>> getAllPatientsInDataSource(
    String effectiveDataSourceType,
  ) async {
    if (_boundPatientSession() != null) return getAllPatients();
    final ds = _dataSourceForType(effectiveDataSourceType);
    if (ds == null) return [];
    return ds.getAllPatients();
  }

  Future<List<Patient>> getPatientsByDoctor(String doctorName) async {
    final session = _boundPatientSession();
    if (session != null) {
      final patients = _patientsFromRows(await session.listPatients());
      _patientsNeedRefresh = false;
      return [
        for (final patient in patients)
          if (patient.doctor == doctorName) patient,
      ];
    }
    _patientsNeedRefresh = false;
    return _listService.getPatientsByDoctor(doctorName);
  }

  Future<List<Patient>> getPatientsByIds(
    List<int> ids, {
    bool enforceDoctorFilter = true,
    String? effectiveDataSourceType,
    bool forceRefresh = false,
  }) async {
    final session = _boundPatientSession();
    if (session != null) {
      final wanted = <int>{};
      for (final id in ids) {
        wanted
            .add(await session.resolvePatientId(resolveDisplayedPatientId(id)));
      }
      return [
        for (final patient in _patientsFromRows(await session.listPatients()))
          if (wanted.contains(patient.id)) patient,
      ];
    }
    final key = buildCacheKey([
      effectiveDataSourceType ?? dataSourceType,
      _userProvider?.currentUser?.id ?? _currentUser?.id,
      enforceDoctorFilter,
      ids,
    ]);
    if (!forceRefresh) {
      final cached = _patientsByIdsCache.get(key);
      if (cached != null) return List<Patient>.from(cached);
    }

    final ds = _dataSourceForType(effectiveDataSourceType);
    if (ds == null) return [];
    final patients = await ds.getPatientsByIds(ids);
    _patientsByIdsCache.put(key, List<Patient>.from(patients));
    return patients;
  }

  Future<Patient?> getPatient(int id, {String? effectiveDataSourceType}) async {
    final session = _boundPatientSession();
    if (session != null) {
      final resolved = await session.resolvePatientId(
        resolveDisplayedPatientId(id),
      );
      final row = await session.readPatient(resolved);
      if (row == null) return null;
      await session.captureEditBaseline(resolved);
      noteOpenDetail(resolved);
      return _patientFromCacheRow(row);
    }
    if (!initialized) throw Exception('数据库未初始化');
    final ds = _dataSourceForType(effectiveDataSourceType);
    return ds?.getPatientById(id);
  }

  /// 对比 SQLite 与 MySQL 中同一患者的基本信息、材料和图片是否一致。
  /// 返回 true=一致 / false=不一致 / null=无法比较
  Future<bool?> comparePatientSyncStatus(int patientId) async {
    if (_boundPatientSession() != null) return null;
    final patientStatus =
        await _coreService.comparePatientSyncStatus(patientId);
    if (patientStatus != true) return patientStatus;
    return _materialService.comparePatientMaterialsSyncStatus(patientId);
  }

  /// 手动同步单个患者的基本信息、材料和图片到 MySQL。
  Future<bool> syncSinglePatientToMySQL(int patientId) async {
    final session = _boundPatientSession();
    if (session != null) return (await session.synchronize()).ok;
    final patientSynced = await _coreService.syncPatientToMySQL(patientId);
    if (!patientSynced) return false;
    return _materialService.syncAllPatientMaterialsToMySQL(patientId);
  }

  Future<List<Patient>> searchPatientsInDataSource(
    String query, {
    String? effectiveDataSourceType,
  }) async {
    if (_boundPatientSession() != null) return searchPatients(query);
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) return [];
    final ds = _dataSourceForType(effectiveDataSourceType);
    if (ds == null) return [];
    return ds.searchPatients(normalizedQuery);
  }

  Future<Patient?> resolvePatientForDataSource(
    Patient sourcePatient, {
    required String targetDataSourceType,
  }) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final sourceId = sourcePatient.id;
    if (sourceId != null) {
      final directMatches = await getPatientsByIds(
        [sourceId],
        effectiveDataSourceType: targetDataSourceType,
      );
      if (directMatches.isNotEmpty &&
          _matchesPatientIdentity(sourcePatient, directMatches.first)) {
        return directMatches.first;
      }
    }

    final candidates = <Patient>[];
    final seenIds = <int?>{};

    void addCandidates(Iterable<Patient> patients) {
      for (final patient in patients) {
        final key = patient.id;
        if (seenIds.add(key)) {
          candidates.add(patient);
        }
      }
    }

    final mrn = sourcePatient.medicalRecordNumber;
    if (mrn != null) {
      addCandidates(await searchPatientsInDataSource(
        mrn.toString(),
        effectiveDataSourceType: targetDataSourceType,
      ));
    }

    final identificationNumber =
        _normalizeIdentity(sourcePatient.identificationNumber);
    if (identificationNumber.isNotEmpty) {
      addCandidates(await searchPatientsInDataSource(
        identificationNumber,
        effectiveDataSourceType: targetDataSourceType,
      ));
    }

    final name = sourcePatient.name.trim();
    if (name.isNotEmpty) {
      addCandidates(await searchPatientsInDataSource(
        name,
        effectiveDataSourceType: targetDataSourceType,
      ));
    }

    for (final candidate in candidates) {
      if (_matchesPatientIdentity(sourcePatient, candidate)) {
        return candidate;
      }
    }

    return null;
  }

  Future<Patient?> ensurePatientInDataSource(
    Patient sourcePatient, {
    required String targetDataSourceType,
  }) async {
    if (_boundPatientSession() != null) {
      throw SyncProtocolException(
        'not_ready',
        '患者写入已绑定新协议，不能补写旧数据源',
      );
    }
    if (targetDataSourceType.isMySqlDataSource) {
      return _upsertPatientToMySQL(sourcePatient);
    }

    final existing = await resolvePatientForDataSource(
      sourcePatient,
      targetDataSourceType: targetDataSourceType,
    );
    if (existing != null) {
      return existing;
    }

    return null;
  }

  Future<Patient?> _upsertPatientToMySQL(Patient sourcePatient) async {
    final mysqlConnection = _currentMysqlConnection;
    if (mysqlConnection == null) {
      LogManager.w('PatientProvider', '无法补齐财务侧患者：MySQL连接不可用');
      return null;
    }

    final patientMap = sourcePatient.toMap();
    final sourceId = sourcePatient.id;
    if (sourceId == null) {
      LogManager.w('PatientProvider', '无法补齐财务侧患者：SQLite患者ID为空');
      return null;
    }

    patientMap['name_pinyin'] =
        sourcePatient.namePinyin ?? PinyinUtil.toPinyin(sourcePatient.name);
    patientMap['name_initials'] = sourcePatient.nameInitials ??
        PinyinUtil.getInitials(sourcePatient.name);
    final address = sourcePatient.address;
    if (address != null && address.isNotEmpty) {
      patientMap['address_pinyin'] =
          sourcePatient.addressPinyin ?? PinyinUtil.toPinyin(address);
    }

    try {
      final existById = await mysqlConnection.query(
        'SELECT id FROM patients WHERE id = ? LIMIT 1',
        [sourceId],
      );
      if (existById.isNotEmpty) {
        await mysqlConnection.query(
          '''
            UPDATE patients SET
              name = ?, name_pinyin = ?, name_initials = ?, age = ?, gender = ?, phone = ?,
              medical_record_number = ?, address = ?, address_pinyin = ?, identification_number = ?,
              doctor = ?, dental_condition = ?, treatment_items = ?, first_visit_date = ?, total_cost = ?, created_at = ?, updated_at = ?
            WHERE id = ?
          ''',
          [
            patientMap['name'],
            patientMap['name_pinyin'],
            patientMap['name_initials'],
            patientMap['age'],
            patientMap['gender'],
            patientMap['phone'],
            patientMap['medical_record_number'],
            patientMap['address'],
            patientMap['address_pinyin'],
            patientMap['identification_number'],
            patientMap['doctor'],
            patientMap['dental_condition'],
            patientMap['treatment_items'],
            patientMap['first_visit_date'],
            patientMap['total_cost'],
            patientMap['created_at'],
            patientMap['updated_at'],
            sourceId,
          ],
        );
        return getPatient(sourceId, effectiveDataSourceType: 'mysql');
      }

      await mysqlConnection.query(
        '''
          INSERT INTO patients
          (id, name, name_pinyin, name_initials, age, gender, phone, medical_record_number, address, address_pinyin, identification_number, doctor, dental_condition, treatment_items, first_visit_date, total_cost, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
          sourceId,
          patientMap['name'],
          patientMap['name_pinyin'],
          patientMap['name_initials'],
          patientMap['age'],
          patientMap['gender'],
          patientMap['phone'],
          patientMap['medical_record_number'],
          patientMap['address'],
          patientMap['address_pinyin'],
          patientMap['identification_number'],
          patientMap['doctor'],
          patientMap['dental_condition'],
          patientMap['treatment_items'],
          patientMap['first_visit_date'],
          patientMap['total_cost'],
          patientMap['created_at'],
          patientMap['updated_at'],
        ],
      );
    } catch (e) {
      LogManager.e('PatientProvider', '补齐目标数据源患者失败', error: e);
      return null;
    }

    return getPatient(sourceId, effectiveDataSourceType: 'mysql');
  }

  Future<Map<String, dynamic>> getPatientsPage({
    required int page,
    required int pageSize,
    String? searchQuery,
    String? sortField,
    bool sortAscending = false,
    DateTime? startDate,
    DateTime? endDate,
    String dateFilterType = 'first_visit_date',
  }) async {
    final key = buildCacheKey([
      dataSourceType,
      _userProvider?.currentUser?.id ?? _currentUser?.id,
      page,
      pageSize,
      searchQuery,
      sortField,
      sortAscending,
      startDate,
      endDate,
      dateFilterType,
    ]);
    final session = _boundPatientSession();
    if (session != null) {
      final filtered = _searchService.applyLoaded(
        _patientsFromRows(await session.listPatients()),
        query: searchQuery ?? '',
        sortField: sortField,
        sortAscending: sortAscending,
        startDate: startDate,
        endDate: endDate,
        dateFilterType: dateFilterType,
      );
      final start = (page - 1) * pageSize;
      final end = start + pageSize;
      final pagePatients = start >= filtered.length
          ? <Patient>[]
          : filtered.sublist(
              start,
              end > filtered.length ? filtered.length : end,
            );
      final result = {
        'patients': pagePatients,
        'totalCount': filtered.length,
      };
      _pageCache.put(key, {
        'patients': List<Patient>.from(pagePatients),
        'totalCount': filtered.length,
      });
      return result;
    }
    final cached = _pageCache.get(key);
    if (cached != null) {
      return {
        'patients': List<Patient>.from(cached['patients'] as List),
        'totalCount': cached['totalCount'],
      };
    }

    final result = await _listService.getPatientsPage(
      page: page,
      pageSize: pageSize,
      searchQuery: searchQuery,
      sortField: sortField,
      sortAscending: sortAscending,
      startDate: startDate,
      endDate: endDate,
      dateFilterType: dateFilterType,
    );
    _pageCache.put(key, {
      'patients': List<Patient>.from(result['patients'] as List),
      'totalCount': result['totalCount'],
    });
    return result;
  }

  Future<List<int>> searchPatientIds(
    String query, {
    String? effectiveDataSourceType,
  }) async {
    if (query.trim().isEmpty) return [];
    final session = _boundPatientSession();
    if (session != null) {
      final rows = await session.searchPatients(query);
      return [
        for (final row in rows)
          if (row['id'] is int) row['id'] as int,
      ];
    }
    final ds = _dataSourceForType(effectiveDataSourceType);
    if (ds == null) return [];
    return ds.searchPatientIds(query);
  }

  Future<List<Patient>> searchPatients(
    String query, {
    String? sortField,
    bool sortAscending = false,
    DateTime? startDate,
    DateTime? endDate,
    String dateFilterType = 'first_visit_date',
    Map<String, String>? advancedCriteria,
  }) async {
    final key = buildCacheKey([
      dataSourceType,
      _userProvider?.currentUser?.id ?? _currentUser?.id,
      query,
      sortField,
      sortAscending,
      startDate,
      endDate,
      dateFilterType,
      advancedCriteria ?? const <String, String>{},
    ]);
    final session = _boundPatientSession();
    if (session != null) {
      final patients = _searchService.applyLoaded(
        _patientsFromRows(await session.listPatients()),
        query: query,
        sortField: sortField,
        sortAscending: sortAscending,
        startDate: startDate,
        endDate: endDate,
        dateFilterType: dateFilterType,
        advancedCriteria: advancedCriteria,
      );
      _searchCache.put(key, List<Patient>.from(patients));
      return patients;
    }
    final cached = _searchCache.get(key);
    if (cached != null) return List<Patient>.from(cached);

    final patients = await _searchService.searchPatients(
      query,
      sortField: sortField,
      sortAscending: sortAscending,
      startDate: startDate,
      endDate: endDate,
      dateFilterType: dateFilterType,
      advancedCriteria: advancedCriteria,
    );
    _searchCache.put(key, List<Patient>.from(patients));
    return patients;
  }

  // =================== 患者核心业务 (委托至 CoreService) ===================

  Future<int> addPatient(Patient patient) async {
    final doctor = patient.doctor?.trim();
    final resolvedDoctor = doctor == null || doctor.isEmpty
        ? PatientDefaultDoctorResolver.resolve(
            _userProvider?.currentUser ?? _currentUser,
          )
        : doctor;
    if (resolvedDoctor == null) {
      throw StateError('新增患者失败：请先填写当前用户的医生姓名或患者主治医生');
    }

    _boundPatientSession();
    final id =
        await _coreService.addPatient(patient.copyWith(doctor: resolvedDoctor));
    clearCache();
    markPatientsNeedRefresh();
    return id;
  }

  Future<int> addPatientWithAppointments(
    Patient patient,
    List<Map<String, Object?>> appointments,
  ) async {
    final doctor = patient.doctor?.trim();
    final resolvedDoctor = doctor == null || doctor.isEmpty
        ? PatientDefaultDoctorResolver.resolve(
            _userProvider?.currentUser ?? _currentUser,
          )
        : doctor;
    if (resolvedDoctor == null) {
      throw StateError('新增患者失败：请先填写当前用户的医生姓名或患者主治医生');
    }
    _boundPatientSession();
    final id = await _coreService.addPatientWithAppointments(
      patient.copyWith(doctor: resolvedDoctor),
      appointments,
    );
    clearCache();
    markPatientsNeedRefresh();
    return id;
  }

  Future<Map<String, int>> patientGenderSummary() async {
    final session = _boundPatientSession();
    if (session != null) {
      return session.summarizePatients(await session.listPatients());
    }
    final patients = await getAllPatients();
    return sessionSummaryFromPatients(patients);
  }

  List<Patient> _patientsFromRows(List<Map<String, Object?>> rows) {
    return [for (final row in rows) _patientFromCacheRow(row)];
  }

  Patient _patientFromCacheRow(Map<String, Object?> row) {
    final id = row['id'];
    final name = row['name'];
    final gender = row['gender'];
    final firstVisit = row['first_visit_date'];
    final createdAt = row['created_at'];
    final updatedAt = row['updated_at'];
    if (id is! int ||
        name is! String ||
        name.isEmpty ||
        gender is! String ||
        firstVisit is! String ||
        createdAt is! String ||
        updatedAt is! String) {
      throw SyncProtocolException('schema_mismatch', '缓存患者行缺少必填字段');
    }
    final age = row['age'];
    if (age is! int) {
      throw SyncProtocolException('schema_mismatch', '缓存患者年龄不是整数');
    }
    final recordNumber = row['medical_record_number'];
    if (recordNumber != null && recordNumber is! int) {
      throw SyncProtocolException('schema_mismatch', '缓存病历号不是整数');
    }
    final totalCost = row['total_cost'];
    final parsedCost = _cacheCost(totalCost);
    return Patient(
      id: id,
      syncRevision: row['_sync_revision'] as int?,
      name: name,
      namePinyin: _optionalText(row['name_pinyin']),
      nameInitials: _optionalText(row['name_initials']),
      age: age,
      gender: gender,
      phone: row['phone'],
      medicalRecordNumber: recordNumber is int ? recordNumber : null,
      address: _optionalText(row['address']),
      addressPinyin: _optionalText(row['address_pinyin']),
      identificationNumber: _optionalText(row['identification_number']),
      doctor: _optionalText(row['doctor']),
      dentalCondition: _optionalText(row['dental_condition']),
      treatmentItems: _optionalText(row['treatment_items']),
      firstVisitDate: _requireDbTime(firstVisit),
      totalCost: parsedCost,
      medicalHistory: _optionalText(row['medical_history']),
      createdAt: _requireDbTime(createdAt),
      updatedAt: _requireDbTime(updatedAt),
    );
  }

  DateTime _requireDbTime(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw SyncProtocolException('schema_mismatch', '缓存患者时间无效');
    }
    return parsed;
  }

  double _cacheCost(Object? value) {
    // 历史费用允许 NULL；仅在界面模型中按 0 展示，不改写缓存原值。
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw SyncProtocolException('schema_mismatch', '缓存患者费用不是数字');
  }

  String? _optionalText(Object? value) {
    if (value == null) return null;
    if (value is String) return value;
    throw SyncProtocolException('schema_mismatch', '缓存患者文本字段类型无效');
  }

  static String _normalizeIdentity(String? value) {
    return value?.trim().toLowerCase() ?? '';
  }

  static bool _matchesPatientIdentity(Patient source, Patient candidate) {
    final sourceMrn = source.medicalRecordNumber;
    final candidateMrn = candidate.medicalRecordNumber;
    final sourceName = source.name.trim();
    final candidateName = candidate.name.trim();
    final sourceIdentity = _normalizeIdentity(source.identificationNumber);
    final candidateIdentity =
        _normalizeIdentity(candidate.identificationNumber);

    if (sourceMrn != null &&
        candidateMrn != null &&
        sourceMrn == candidateMrn &&
        sourceName.isNotEmpty &&
        sourceName == candidateName) {
      return true;
    }

    if (sourceIdentity.isNotEmpty &&
        candidateIdentity.isNotEmpty &&
        sourceIdentity == candidateIdentity) {
      return true;
    }

    return false;
  }

  Future<void> updatePatientWithAppointments(
      Patient patient, List<Map<String, Object?>> appointments,
      {Map<String, Object?>? changedFields}) async {
    _boundPatientSession();
    await _coreService.updatePatientWithAppointments(patient, appointments,
        changedFields: changedFields);
    clearCache();
    markPatientsNeedRefresh();
  }

  Future<int> updatePatient(Patient patient) async {
    _boundPatientSession();
    final success = await _coreService.updatePatient(patient);
    if (success) {
      clearCache();
      markPatientsNeedRefresh();
      return 1;
    }
    return 0;
  }

  Future<void> deletePatient(int patientId) async {
    _boundPatientSession();
    Patient? p;
    try {
      p = await getPatient(patientId);
    } catch (_) {}
    final success = await _coreService.deletePatient(patientId,
        patientName: p?.name, medicalRecordNumber: p?.medicalRecordNumber);
    if (success) {
      clearCache();
      markPatientsNeedRefresh();
    }
  }

  Future<void> updateAllPatientsPinyin() async {
    await _searchService.updateAllPatientsPinyin();
    markPatientsNeedRefresh();
  }

  Future<bool> checkMedicalRecordExists(int mrn, [int? excludeId]) =>
      _coreService.checkMedicalRecordExists(mrn, excludeId);
  Future<bool> checkPatientNameExists(String name, [int? excludeId]) =>
      _coreService.checkPatientNameExists(name, excludeId);
  String processDentalConditionFormat(String sql) =>
      _coreService.processDentalConditionFormat(sql);

  // =================== 状态管理辅助 ===================

  void markPatientsNeedRefresh() {
    _patientsNeedRefresh = true;
    notifyListeners();
  }

  void resetPatientsRefreshFlag() => _patientsNeedRefresh = false;

  void setCurrentUser(User user) {
    _currentUser = user;
    _reinitializeDataSourcesWithUser();
    clearCache();
  }

  void setUserProvider(UserProvider userProvider) {
    _userProvider = userProvider;
    _reinitializeDataSourcesWithUser();
    clearCache();
  }

  // =================== 患者材料委托 ===================

  Future<PatientMaterial> savePatientMaterialAggregate(PatientMaterial material,
      List<MaterialImage> images, Set<int> deletedIds) async {
    final session = boundReplicaSession;
    if (session == null) throw StateError('同步会话未绑定');
    final id = await session.saveAggregate(
      type: CommandType.patientMaterialSave,
      id: material.id,
      fields: replicaFields(session, 'patient_materials', material.toMap()),
      children: [
        for (final imageId in deletedIds)
          AggregateChildInput(
              table: 'material_images',
              id: imageId,
              mutation: MutationKind.delete),
        for (final image in images)
          AggregateChildInput(
              table: 'material_images',
              fields: replicaFields(session, 'material_images', image.toMap())),
      ],
    );
    clearCache();
    return material.copyWith(
        id: id, patientId: await session.resolvePatientId(material.patientId));
  }

  Future<PatientMaterial> addPatientMaterial(PatientMaterial m) =>
      _materialService.addPatientMaterial(m);
  Future<List<PatientMaterial>> getPatientMaterials(int id) =>
      _materialService.getPatientMaterials(id);
  Future<bool> updatePatientMaterial(PatientMaterial m) =>
      _materialService.updatePatientMaterial(m);
  Future<bool> deletePatientMaterial(int id) =>
      _materialService.deletePatientMaterial(id);
  Future<MaterialImage> addMaterialImage(MaterialImage i) =>
      _materialService.addMaterialImage(i);
  Future<MaterialImage?> getMaterialImage(int id) =>
      _materialService.getMaterialImage(id);
  Future<List<MaterialImage>> getMaterialImages(int id) =>
      _materialService.getMaterialImages(id);
  Future<bool> deleteMaterialImage(int id) =>
      _materialService.deleteMaterialImage(id);
  Future<List<PatientMaterialWithImages>> getPatientMaterialsWithImages(
          int id) =>
      _materialService.getPatientMaterialsWithImages(id);
  Future<List<PatientMaterialWithImages>> getPatientMaterialsWithThumbnails(
          int id) =>
      _materialService.getPatientMaterialsWithThumbnails(id);

  // 向后兼容方法
  User? get currentUser => _currentUser;

  // 模块数据源配置更新
  void updateModuleDataSources(Map<String, String>? moduleDataSources) {
    LogManager.i('PatientProvider',
        'PatientProvider.updateModuleDataSources - 模块数据源配置已更新: $moduleDataSources');

    final databaseProvider = _databaseProvider;
    if (databaseProvider == null) {
      return;
    }

    final newDataSourceType = moduleDataSources?['patients'];
    if (newDataSourceType != null &&
        newDataSourceType != (_effectiveDataSourceType ?? _dataSourceType)) {
      LogManager.w('PatientProvider',
          '患者模块数据源类型变更: ${_effectiveDataSourceType ?? _dataSourceType} -> $newDataSourceType');
      initializeFromDatabase(
        databaseProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: 'modular',
        userProvider: _userProvider,
      );
    }
  }

  // 设置数据库连接（向后兼容，不建议新代码使用）
  void setDatabaseConnection({
    Database? database,
    MySqlConnection? mysqlConnection,
    String? dataSourceType,
    User? currentUser,
  }) {
    if (database != null) _database = database;
    if (mysqlConnection != null) _mysqlConnection = mysqlConnection;
    if (dataSourceType != null) _dataSourceType = dataSourceType;
    if (currentUser != null) {
      _currentUser = currentUser;
      _reinitializeDataSourcesWithUser();
    }
  }
}
