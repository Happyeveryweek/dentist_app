import '../services/data_sync/replica_provider_mixin.dart';
import '../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:mysql1/mysql1.dart';

import '../models/user.dart';
import '../models/user_role.dart';
import '../data_sources/user_data_source.dart';
import '../features/users/services/user_sync_service.dart';
import '../features/users/helpers/user_cache_helper.dart';
import '../features/users/services/user_permission_service.dart';
import '../features/users/services/user_data_source_initializer.dart';
import '../features/users/services/password_service.dart';
import '../features/users/services/user_authentication_service.dart';
import '../utils/log_manager.dart';

/// 用户管理提供者
/// 负责处理所有与用户相关的数据库操作
class UserProvider extends ChangeNotifier with ReplicaProviderMixin {
  @override
  void invalidateReplicaCaches() {
    _cacheHelper.clearCache();
    _cacheHelper.clearPermissionsCache();
    _permissionService = null;
    _usersNeedRefresh = true;
  }

  final PasswordService _passwordService = PasswordService();
  final UserAuthenticationService _authenticationService =
      UserAuthenticationService();
  // 当前用户信息
  User? _currentUser;

  // 刷新标志
  bool _usersNeedRefresh = false;

  // 缓存管理辅助类
  final UserCacheHelper _cacheHelper = UserCacheHelper();

  // 同步服务（懒加载，??= 返回非空值）
  UserSyncService? _syncServiceInstance;
  UserSyncService get _syncService => _syncServiceInstance ??= UserSyncService(
        getSyncMysqlConnection: () => _syncMysqlConnection,
        getEffectiveDataSourceType: () =>
            _dataSourceInitializerGetter.effectiveDataSourceType,
      );

  // 数据源初始化服务 getter（懒加载）
  UserDataSourceInitializer? _dataSourceInitializer;
  UserDataSourceInitializer get _dataSourceInitializerGetter =>
      _dataSourceInitializer ??= UserDataSourceInitializer();

  // 权限服务 getter（懒加载）
  UserPermissionService? _permissionService;
  UserPermissionService get _permissionServiceGetter =>
      _permissionService ??= UserPermissionService(
        dataSource: _currentDataSource,
        cacheHelper: _cacheHelper,
      );

  // 连接状态
  bool _isConnected = true;
  String? _lastError;

  // Getters
  bool get initialized =>
      protocolSession?.readyForRead == true ||
      _dataSourceInitializerGetter.database != null ||
      _dataSourceInitializerGetter.mysqlConnection != null;
  String get dataSourceType =>
      _dataSourceInitializerGetter.effectiveDataSourceType;
  bool get usersNeedRefresh => _usersNeedRefresh;
  bool get isConnected => _isConnected;
  String? get lastError => _lastError;

  // 缓存相关getters
  bool get hasValidCache => _cacheHelper.hasValidCache;
  DateTime? get lastCacheTime => _cacheHelper.lastCacheTime;
  int get cachedUsersCount => _cacheHelper.cachedUsersCount;

  // 获取当前数据源（必须可用，否则抛出异常）
  UserDataSource get _currentDataSource {
    final session = protocolSession;
    if (session != null) return ReplicaUserDataSource(session);
    return _dataSourceInitializerGetter.currentDataSource;
  }

  // 获取用于同步的MySQL连接
  MySqlConnection? get _syncMysqlConnection {
    return _dataSourceInitializerGetter.syncMysqlConnection;
  }

  // 清除错误状态
  void _clearError() {
    _lastError = null;
    notifyListeners();
  }

  // 设置错误状态
  void _setError(String error) {
    _lastError = error;
    _isConnected = false;
    notifyListeners();
  }

  // 更新缓存
  void _updateCache(List<User> users) {
    _cacheHelper.updateCache(users);
  }

  // 清除缓存
  void clearCache() {
    _cacheHelper.clearCache();
    _usersNeedRefresh = true; // 标记需要刷新
    // 清除错误状态
    _clearError();

    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // 清除权限缓存
  void clearPermissionsCache() {
    _cacheHelper.clearPermissionsCache();

    // 延迟通知以避免在build阶段调用setState
    Future.microtask(() => notifyListeners());
  }

  // 智能初始化（支持模块化配置）

  Future<void> initializeFromDatabase(
    dynamic dbProvider, {
    Map<String, String>? moduleDataSources,
    String? dataSourceMode,
  }) async {
    if (replicaInitializationPending || protocolSession != null) {
      return;
    }
    try {
      await _dataSourceInitializerGetter.initializeFromDatabase(
        dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
      );

      // 清除缓存，强制重新加载数据
      clearCache();
    } catch (e) {
      LogManager.e('UserProvider', '❌ UserProvider初始化失败', error: e);
      _setError('用户数据源初始化失败: $e');
      rethrow;
    }
  }

  // 构造函数
  UserProvider({
    User? currentUser,
  }) {
    _currentUser = currentUser;
  }

  // 标记刷新
  void markUsersNeedRefresh() {
    _usersNeedRefresh = true;
    notifyListeners();
  }

  // 重置刷新标志
  void resetUsersRefreshFlag() {
    _usersNeedRefresh = false;
  }

  // =================== 用户相关方法 ===================

  // 获取所有用户（使用缓存机制和数据源架构）
  Future<List<User>> getAllUsers({bool forceRefresh = false}) async {
    protocolSession;
    try {
      // 如果强制刷新或缓存无效，从数据源获取数据
      if (forceRefresh || !_cacheHelper.isCacheValid()) {
        LogManager.w(
            'UserProvider', '${forceRefresh ? "强制刷新" : "缓存失效"}，从数据源获取用户数据');

        // 从数据源获取数据
        final users = await _currentDataSource.getAllUsers();

        // 更新缓存
        _updateCache(users);

        // 重置刷新标志
        _usersNeedRefresh = false;

        return users;
      }

      // 使用缓存数据
      final cached = _cacheHelper.cachedUsers;
      if (cached != null) {
        return List.from(cached);
      }
      return [];
    } catch (e) {
      LogManager.e('UserProvider', '获取用户数据失败', error: e);
      _setError('获取用户数据失败: $e');

      // 如果有缓存数据，返回缓存（优雅降级）
      final cached = _cacheHelper.cachedUsers;
      if (cached != null) {
        LogManager.w('UserProvider', '使用缓存数据作为降级方案: ${cached.length} 条记录');
        return List.from(cached);
      }

      return [];
    }
  }

  // 根据ID获取用户（使用数据源架构）
  Future<User?> getUserById(int id) async {
    try {
      return await _currentDataSource.getUserById(id);
    } catch (e) {
      LogManager.e('UserProvider', '根据ID获取用户失败', error: e);
      _setError('获取用户失败: $e');
      return null;
    }
  }

  // 根据用户名获取用户（使用数据源架构）
  Future<User?> getUserByUsername(String username) async {
    try {
      return await _currentDataSource.getUserByUsername(username);
    } catch (e) {
      LogManager.e('UserProvider', '根据用户名获取用户失败', error: e);
      _setError('获取用户失败: $e');
      return null;
    }
  }

  // 用户注册
  Future<bool> registerUser(User user, String password) async {
    if (!initialized) return false;

    try {
      // 检查用户名是否已存在
      final existingUser = await getUserByUsername(user.username);
      if (existingUser != null) {
        return false; // 用户名已存在
      }

      final hashedPassword = _passwordService.hashPassword(password);

      final success = await _currentDataSource.registerUser(
        user.username,
        user.email,
        hashedPassword,
        user.role,
      );

      if (success) {
        markUsersNeedRefresh();
        return true;
      }
    } catch (e) {
      LogManager.e('UserProvider', '用户注册失败', error: e);
    }
    return false;
  }

  // 添加用户 - 兼容原有接口（调用新的数据源方法）
  Future<void> addUser(String username, String password, String role,
      {String? email,
      String? doctor,
      String? avatar,
      String? modulePermissions,
      List<int>? imageData}) async {
    try {
      final hashedPassword = _passwordService.hashPassword(password);

      // 构建User对象
      final user = User(
        username: username,
        password: hashedPassword,
        role: role,
        email: email,
        doctor: doctor,
        avatar: avatar,
        modulePermissions: modulePermissions,
        imageData: imageData,
      );

      // 调用新的数据源方法
      final id = await createUser(user);
      if (id == 0) throw StateError(lastError ?? '创建用户失败');
    } catch (e) {
      LogManager.e('UserProvider', '添加用户时出错', error: e);
      rethrow;
    }
  }

  // 更新用户信息 - 兼容原有接口（调用新的数据源方法）
  Future<void> updateUser(
      int id, String username, String? password, String role,
      {String? email,
      String? doctor,
      String? avatar,
      String? modulePermissions,
      List<int>? imageData}) async {
    try {
      // 获取现有用户数据以保留未修改的字段
      final existingUser = await getUserById(id);
      if (existingUser == null) {
        throw Exception('用户不存在');
      }

      String finalPassword = existingUser.password;
      if (password != null && password.isNotEmpty) {
        finalPassword = _passwordService.hashPassword(password);
      }

      // 构建更新后的User对象
      final updatedUser = existingUser.copyWith(
        username: username,
        password: finalPassword,
        role: role,
        email: email ?? existingUser.email,
        doctor: doctor ?? existingUser.doctor,
        avatar: avatar ?? existingUser.avatar,
        modulePermissions: modulePermissions ?? existingUser.modulePermissions,
        imageData: imageData ?? existingUser.imageData,
      );

      // 调用新的数据源方法
      final saved = await updateUserData(updatedUser);
      if (!saved) throw StateError(lastError ?? '更新用户失败');
    } catch (e) {
      LogManager.e('UserProvider', '更新用户信息时出错', error: e);
      rethrow;
    }
  }

  // 更新用户密码
  Future<int> updateUserPassword(int userId, String newPassword) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final hashedPassword = _passwordService.hashPassword(newPassword);

    try {
      final count =
          await _currentDataSource.updateUserPassword(userId, hashedPassword);
      LogManager.i('UserProvider', '更新用户密码成功，影响行数: $count');

      // 清除缓存并标记需要刷新
      clearCache();
      return count;
    } catch (e) {
      LogManager.e('UserProvider', '更新用户密码时出错', error: e);
      throw Exception('更新用户密码失败: $e');
    }
  }

  // 删除用户 - 兼容原有接口（调用新的数据源方法）
  Future<int> deleteUser(int userId) async {
    try {
      final success = await deleteUserData(userId);
      return success ? 1 : 0;
    } catch (e) {
      LogManager.e('UserProvider', '删除用户时出错', error: e);
      throw Exception('删除用户失败: $e');
    }
  }

  // 获取当前用户
  User? get currentUser => _currentUser;

  // 获取当前用户 - 兼容原有接口
  Future<User?> getCurrentUser() async {
    if (_currentUser != null) {
      return _currentUser;
    }

    // 从数据库中获取当前登录用户信息
    return _currentUser;
  }

  /// 验证用户名和密码；历史格式验证成功后会升级为当前密码格式。
  Future<User?> authenticate(String username, String password) async {
    if (!initialized) {
      throw Exception('数据库未初始化');
    }

    final user = await _authenticationService.authenticate(
      dataSource: _currentDataSource,
      username: username,
      password: password,
      upgradeMode: protocolSession != null || dataSourceType == 'mysql'
          ? PasswordUpgradeMode.deferToSyncCommand
          : PasswordUpgradeMode.legacyStandalone,
    );
    if (user != null) {
      setCurrentUser(user);
      clearCache();
    }
    return user;
  }

  // 设置当前用户
  void setCurrentUser(User user) {
    _currentUser = user;
    notifyListeners();
  }

  /// 清除当前登录会话及用户、权限缓存。
  Future<void> clearSession() async {
    _currentUser = null;
    _cacheHelper.clearCache();
    _cacheHelper.clearPermissionsCache();
    _usersNeedRefresh = false;
    _lastError = null;
    _isConnected = true;
    notifyListeners();
  }

  // 检查用户权限
  bool hasPermission(String permission) {
    final user = _currentUser;
    if (user == null) return false;

    // 管理员拥有所有权限
    return UserRole.fromValue(user.role)
            ?.operationPermissions
            .contains(permission) ??
        false;
  }

  // =================== 新增数据源架构方法 ===================

  // 分页获取用户
  Future<List<User>> getPaginatedUsers({
    int page = 1,
    int pageSize = 10,
    String sortBy = 'created_at',
    String sortOrder = 'DESC',
    String? searchQuery,
  }) async {
    try {
      return await _currentDataSource.getPaginatedUsers(
        page: page,
        pageSize: pageSize,
        sortBy: sortBy,
        sortOrder: sortOrder,
        searchQuery: searchQuery,
      );
    } catch (e) {
      LogManager.e('UserProvider', '分页获取用户失败', error: e);
      _setError('分页获取用户失败: $e');
      return [];
    }
  }

  // 获取用户总数
  Future<int> getUsersCount({String? searchQuery}) async {
    try {
      return await _currentDataSource.getUsersCount(searchQuery: searchQuery);
    } catch (e) {
      LogManager.e('UserProvider', '获取用户总数失败', error: e);
      _setError('获取用户总数失败: $e');
      return 0;
    }
  }

  // 获取用户统计信息
  Future<Map<String, dynamic>> getUserStatistics() async {
    try {
      return await _currentDataSource.getUserStatistics();
    } catch (e) {
      LogManager.e('UserProvider', '获取用户统计信息失败', error: e);
      _setError('获取用户统计信息失败: $e');
      return {
        'totalUsers': 0,
        'roleStatistics': <String, int>{},
      };
    }
  }

  // 创建用户（使用数据源架构）
  Future<int> createUser(User user) async {
    try {
      final id = await _currentDataSource.createUser(user);
      if (id > 0 || (id < 0 && boundReplicaSession != null)) {
        clearCache(); // 清除缓存

        // 如果当前使用的是SQLite数据源，需要同步到MySQL
        if (_syncService.needsSync) {
          LogManager.i('UserProvider',
              'UserProvider: SQLite用户创建成功，开始同步到MySQL: 用户ID=$id');
          _syncService.syncUserToMySQL(user.copyWith(id: id), isUpdate: false);
        }

        notifyListeners();
      }
      return id;
    } catch (e) {
      LogManager.e('UserProvider', '创建用户失败', error: e);
      _setError('创建用户失败: $e');
      return 0;
    }
  }

  // 更新用户（使用数据源架构）
  Future<bool> updateUserData(User user) async {
    try {
      final success = await _currentDataSource.updateUser(user);
      if (success) {
        clearCache(); // 清除缓存

        // 如果当前使用的是SQLite数据源，需要同步到MySQL
        if (_syncService.needsSync) {
          LogManager.i('UserProvider',
              'UserProvider: SQLite用户更新成功，开始同步到MySQL: 用户ID=${user.id}');
          _syncService.syncUserToMySQL(user, isUpdate: true);
        }

        notifyListeners();
      }
      return success;
    } catch (e) {
      LogManager.e('UserProvider', '更新用户失败', error: e);
      _setError('更新用户失败: $e');
      return false;
    }
  }

  // 删除用户（使用数据源架构）
  Future<bool> deleteUserData(int id) async {
    try {
      final success = await _currentDataSource.deleteUser(id);
      if (success) {
        clearCache(); // 清除缓存

        // 如果当前使用的是SQLite数据源，需要同步到MySQL
        if (_syncService.needsSync) {
          LogManager.i('UserProvider',
              'UserProvider: SQLite用户删除成功，开始同步删除到MySQL: 用户ID=$id');
          _syncService.syncDeleteUserToMySQL(id);
        }

        notifyListeners();
      }
      return success;
    } catch (e) {
      LogManager.e('UserProvider', '删除用户失败', error: e);
      _setError('删除用户失败: $e');
      return false;
    }
  }

  // 模块数据源配置更新（向后兼容）
  void updateModuleDataSources(Map<String, String>? moduleDataSources) {
    _dataSourceInitializerGetter.updateModuleDataSources(moduleDataSources);
  }

  // =================== 权限管理方法 ===================

  // 获取用户权限配置
  Future<Map<String, bool>> getUserPermissions(int userId) async {
    return await _permissionServiceGetter.getUserPermissions(userId);
  }

  // 检查特定模块权限
  Future<bool> hasModulePermission(int userId, String module) async {
    return await _permissionServiceGetter.hasModulePermission(userId, module);
  }

  // 更新用户权限配置
  Future<bool> updateUserPermissions(
      int userId, Map<String, bool> permissions) async {
    final success = await _permissionServiceGetter.updateUserPermissions(
        userId, permissions);

    if (success) {
      // 如果是当前用户，重新加载用户信息
      if (_currentUser?.id == userId) {
        final updatedUser = await getUserById(userId);
        if (updatedUser != null) {
          _currentUser = updatedUser;
        }
      }

      notifyListeners();
    }

    return success;
  }

  // 加载用户权限（登录时调用）
  Future<void> loadUserPermissions(User user) async {
    try {
      _currentUser = user;

      // 如果不是管理员，预加载权限到缓存
      final userId = user.id;
      if (!user.isAdmin && userId != null) {
        await getUserPermissions(userId);
      }

      notifyListeners();
      LogManager.i('UserProvider', '用户权限加载完成');
    } catch (e) {
      LogManager.e('UserProvider', '加载用户权限失败', error: e);
      _setError('加载用户权限失败: $e');

      // 即使权限加载失败，也要设置用户（使用默认权限）
      _currentUser = user;
      notifyListeners();
    }
  }

  // 刷新当前用户权限（权限变更后调用）
  Future<void> refreshCurrentUserPermissions() async {
    final user = _currentUser;
    if (user == null) {
      LogManager.w('UserProvider', '没有当前用户，无法刷新权限');
      return;
    }

    try {
      // 清除权限缓存
      clearPermissionsCache();

      // 重新加载用户信息（包含最新的权限配置）
      final userId = user.id;
      if (userId != null) {
        final updatedUser = await getUserById(userId);
        if (updatedUser != null) {
          await loadUserPermissions(updatedUser);
          LogManager.i('UserProvider', '当前用户权限刷新成功');
        }
      }
    } catch (e) {
      LogManager.e('UserProvider', '刷新当前用户权限失败', error: e);
      _setError('刷新当前用户权限失败: $e');
    }
  }

  // 确保权限数据在用户会话期间保持有效
  Future<void> ensurePermissionsValid() async {
    await _permissionServiceGetter.ensurePermissionsValid(_currentUser);
  }

  // 权限变更时的缓存清理机制
  void onPermissionChanged(int userId) {
    _permissionServiceGetter.onPermissionChanged(userId, _currentUser);

    // 如果是当前用户，清除所有缓存并重新加载
    if (_currentUser?.id == userId) {
      clearCache();
      clearPermissionsCache();

      // 重新加载当前用户信息
      if (_currentUser != null) {
        refreshCurrentUserPermissions();
      }
    }
  }

  // 初始化权限缓存（登录后调用）
  Future<void> initializePermissionsCache() async {
    await _permissionServiceGetter.initializePermissionsCache(_currentUser);
  }
}
