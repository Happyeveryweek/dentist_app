import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/screens/user_detail_screen.dart';
import 'package:dentist_app/features/users/widgets/user_dialog.dart';
import 'package:dentist_app/features/users/widgets/user_ui.dart';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';
import 'package:dentist_app/features/users/services/user_permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/management_ui.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  List<User> _users = [];
  List<User> _filteredUsers = [];
  bool _isLoading = false;
  String _searchQuery = '';
  String? _roleFilter;
  final _searchController = TextEditingController();
  Map<String, dynamic> _statistics = {};

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canManage = UserPermissionService.canManageUsers(
      context.watch<UserProvider>().currentUser,
    );
    return Scaffold(
      backgroundColor: AppTheme.managementBackground,
      appBar: AppBar(
        title: const Text('用户管理', style: AppTheme.titleStyle),
        actions: [
          if (canManage)
            IconButton(
              tooltip: '刷新用户',
              onPressed:
                  _isLoading
                      ? null
                      : () => refreshWithSync(
                        context,
                        () => _loadData(isRefresh: true),
                      ),
              icon: const Icon(Icons.refresh, color: AppTheme.userAccent),
            ),
        ],
      ),
      body:
          !canManage
              ? const Center(child: Text('您没有用户管理权限'))
              : RefreshIndicator(
                onRefresh:
                    () => refreshWithSync(
                      context,
                      () => _loadData(isRefresh: true),
                    ),
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '用户账号',
                                        style: TextStyle(
                                          fontSize: 23,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.primaryText,
                                        ),
                                      ),
                                      SizedBox(height: 4),
                                      Text(
                                        '管理账号资料与用户身份',
                                        style: AppTheme.captionStyle,
                                      ),
                                    ],
                                  ),
                                ),
                                FilledButton(
                                  onPressed: () => _showAddUserDialog(context),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.userAccent,
                                    minimumSize: const Size(44, 44),
                                    padding: EdgeInsets.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.person_add_alt_outlined,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            _buildStatisticsCard(),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _searchController,
                              decoration: InputDecoration(
                                hintText: '搜索姓名、用户名或邮箱',
                                prefixIcon: const Icon(Icons.search, size: 21),
                                suffixIcon:
                                    _searchQuery.isEmpty
                                        ? null
                                        : IconButton(
                                          tooltip: '清空搜索',
                                          icon: const Icon(Icons.close),
                                          onPressed: () {
                                            _searchController.clear();
                                            _searchQuery = '';
                                            _filterUsers();
                                          },
                                        ),
                                fillColor: AppTheme.cardBackground,
                              ),
                              onChanged: (value) {
                                _searchQuery = value;
                                _filterUsers();
                              },
                            ),
                            const SizedBox(height: 12),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final role in [null, ...UserUi.roles])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: ChoiceChip(
                                        label: Text(
                                          role == null
                                              ? '全部'
                                              : UserUi.roleName(role),
                                        ),
                                        selected: _roleFilter == role,
                                        showCheckmark: false,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        selectedColor: AppTheme.userSoft,
                                        backgroundColor:
                                            AppTheme.cardBackground,
                                        side: const BorderSide(
                                          color: AppTheme.managementBorder,
                                        ),
                                        onSelected: (_) {
                                          _roleFilter = role;
                                          _filterUsers();
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  '账号列表',
                                  style: AppTheme.captionStyle,
                                ),
                                Text(
                                  '${_filteredUsers.length} 个账号',
                                  style: AppTheme.captionStyle,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    if (_isLoading)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_filteredUsers.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Text(
                            _searchQuery.isNotEmpty || _roleFilter != null
                                ? '没有符合条件的用户'
                                : '暂无用户',
                            style: AppTheme.bodyStyle,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        sliver: SliverList.builder(
                          itemCount: _filteredUsers.length,
                          itemBuilder:
                              (_, index) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _buildUserCard(_filteredUsers[index]),
                              ),
                        ),
                      ),
                  ],
                ),
              ),
    );
  }

  Widget _buildStatisticsCard() => ManagementCard(
    child: Row(
      children: [
        for (final stat in [
          ('总用户', 'totalUsers', AppTheme.userAccent),
          ('管理员', 'adminCount', AppTheme.errorColor),
          ('医生', 'doctorCount', AppTheme.userAccent),
          ('普通用户', 'userCount', AppTheme.navigationSettings),
        ])
          Expanded(
            child: Column(
              children: [
                Text(
                  '${_statistics[stat.$2] ?? 0}',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: stat.$3,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  stat.$1,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.secondaryText,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _buildUserCard(User user) => ManagementCard(
    onTap: () => _showUserDetails(context, user),
    child: Column(
      children: [
        Row(
          children: [
            UserAvatar(
              name: UserUi.displayName(user),
              imageData: user.imageData,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    UserUi.displayName(user),
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.subtitleStyle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '@${user.username}',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.captionStyle,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    (user.email ?? '').isEmpty ? '未设置邮箱' : (user.email ?? ''),
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.captionStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            _cardAction(
              Icons.edit_outlined,
              '编辑用户',
              AppTheme.userAccent,
              () => _editUser(user),
            ),
            const SizedBox(width: 6),
            _cardAction(
              Icons.delete_outline,
              '删除用户',
              AppTheme.errorColor,
              () => _deleteUser(user),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: AppTheme.managementBorder),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              UserRoleBadge(role: user.role),
              if (user.doctor?.isNotEmpty == true)
                Text('医生：${user.doctor}', style: AppTheme.captionStyle),
              Text(
                DateFormat('yyyy-MM-dd').format(user.createdAt),
                style: AppTheme.captionStyle,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _cardAction(
    IconData icon,
    String tooltip,
    Color color,
    VoidCallback onTap,
  ) => SizedBox(
    width: 36,
    height: 40,
    child: IconButton.outlined(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        side: const BorderSide(color: AppTheme.managementBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: color),
    ),
  );

  /// 加载数据
  Future<void> _loadData({bool isRefresh = false}) async {
    setState(() {
      _isLoading = true;
    });

    try {
      final provider = Provider.of<UserProvider>(context, listen: false);

      // 如果是刷新操作，强制清除缓存
      if (isRefresh) {
        provider.forceRefreshUsers();
      }

      // 加载用户列表
      final users = await provider.getAllUsers();

      // 加载统计信息
      final stats = await provider.getUserStatistics();

      if (mounted) {
        setState(() {
          _users = users;
          _filteredUsers = users;
          _statistics = stats;
          _isLoading = false;
        });

        _filterUsers();

        // 只在手动刷新时显示成功提示
        if (isRefresh) {
          SuccessToastManager.show(context, message: '数据已刷新');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });

        SuccessToastManager.showError(context, message: '加载数据失败: $e');
      }
    }
  }

  void _filterUsers() {
    final query = _searchQuery.trim().toLowerCase();
    setState(() {
      _filteredUsers =
          _users
              .where(
                (user) =>
                    (_roleFilter == null || user.role == _roleFilter) &&
                    (user.username.toLowerCase().contains(query) ||
                        (user.email?.toLowerCase().contains(query) ?? false) ||
                        (user.doctor?.toLowerCase().contains(query) ?? false)),
              )
              .toList();
    });
  }

  /// 显示添加用户对话框
  void _showAddUserDialog(BuildContext context) {
    UserDialog.open(context).then((result) {
      if (result == true) {
        if (!context.mounted) return;
        // 强制刷新数据，确保获取最新数据
        final provider = Provider.of<UserProvider>(context, listen: false);
        provider.forceRefreshUsers();
        _loadData(); // 刷新数据
      }
    });
  }

  /// 编辑用户
  void _editUser(User user) {
    UserDialog.open(context, user: user).then((result) {
      if (result == true) {
        if (!mounted) return;
        // 强制刷新数据，确保获取最新数据
        final provider = Provider.of<UserProvider>(context, listen: false);
        provider.forceRefreshUsers();
        _loadData(); // 刷新数据
      }
    });
  }

  /// 删除用户
  void _deleteUser(User user) async {
    if (!allowWriteEntry(context, onlineOnly: true)) return;
    // 使用公共的删除确认框组件
    final confirmed = await ModernDeleteDialogManager.showUserDelete(
      context,
      username: user.username,
    );

    if (confirmed == true) {
      _confirmDeleteUser(user);
    }
  }

  /// 确认删除用户
  Future<void> _confirmDeleteUser(User user) async {
    final userId = user.id;
    if (userId == null) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '用户ID无效，无法删除');
      }
      return;
    }
    try {
      final provider = Provider.of<UserProvider>(context, listen: false);
      final deleted = await provider.deleteUser(userId);
      if (!deleted) {
        if (mounted) {
          SuccessToastManager.showError(context, message: '用户删除失败，请重试');
        }
        return;
      }

      if (mounted) {
        // 使用公共组件的删除成功提示
        DeleteSuccessToastManager.show(context, message: '用户删除成功');
        // 强制刷新数据，确保获取最新数据
        final provider = Provider.of<UserProvider>(context, listen: false);
        provider.forceRefreshUsers();
        _loadData(); // 重新加载数据
      }
    } catch (e) {
      if (mounted) {
        // 使用公共组件的错误提示
        SuccessToastManager.showError(context, message: '删除失败: $e');
      }
    }
  }

  /// 显示用户详情
  void _showUserDetails(BuildContext context, User user) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => UserDetailScreen(user: user)),
    );

    if (result == true) {
      if (!context.mounted) return;
      // 强制刷新数据，确保获取最新数据
      final provider = Provider.of<UserProvider>(context, listen: false);
      provider.forceRefreshUsers();
      _loadData(); // 如果有变更，则刷新数据
    }
  }
}
