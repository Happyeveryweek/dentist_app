import '../../../services/data_sync/replica_form_mixin.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:convert';
import 'dart:typed_data';

import '../../../models/user.dart';
import '../../../models/user_role.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../providers/user_provider.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../services/user_validation_service.dart';
import '../services/user_avatar_service.dart';

/// 用户表单对话框（对齐 user_dialog_proto：左头像 / 右账号·身份·权限）。
class UserFormDialog extends StatefulWidget {
  final User? user;
  final List<String> availableRoles;
  const UserFormDialog({
    Key? key,
    this.user,
    required this.availableRoles,
  }) : super(key: key);

  @override
  State<UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<UserFormDialog>
    with ReplicaFormMixin<UserFormDialog> {
  late final bool _isEditing;
  late final String _titleText;
  late final String _buttonText;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _emailController;
  late final TextEditingController _doctorNameController;

  late String _selectedRole;
  String? _usernameErrorMessage;
  String? _emailErrorMessage;
  List<int>? _uploadedImageData;
  String? _avatarFileName;
  late Map<String, bool> _modulePermissions;
  bool _obscurePassword = true;

  static const _configurableModules = [
    ('patients', '患者管理'),
    ('appointments', '预约管理'),
    ('financial', '财务管理'),
    ('materials', '材料管理'),
    ('purchase', '采购管理'),
    ('medical_records', '病历管理'),
  ];

  @override
  void initState() {
    super.initState();
    final initialReplicaRow = widget.user;
    initializeReplicaEdit(displayedRows: {
      if (initialReplicaRow != null && initialReplicaRow.id != null)
        'users:${initialReplicaRow.id}': initialReplicaRow.toMap(),
    });
    final user = widget.user;
    _isEditing = user != null;
    _titleText = _isEditing ? '编辑用户' : '添加用户';
    _buttonText = _isEditing ? '保存' : '添加';

    _usernameController = TextEditingController(text: user?.username ?? '');
    _passwordController = TextEditingController();
    _emailController = TextEditingController(text: user?.email ?? '');
    _doctorNameController = TextEditingController(text: user?.doctor ?? '');
    _selectedRole =
        UserRole.fromValue(user?.role ?? '')?.value ?? UserRole.assistant.value;
    _uploadedImageData = user?.imageData;
    _avatarFileName = user?.avatar;
    _modulePermissions = _isEditing && user != null
        ? user.permissionMap
        : Map.of(UserRole.defaultModulePermissions);

    _usernameController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _emailController.dispose();
    _doctorNameController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    setState(() {
      _usernameErrorMessage = null;
      _emailErrorMessage = null;
    });

    if (_formKey.currentState?.validate() != true) {
      return;
    }

    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final editingUser = widget.user;

      if (_usernameController.text.isNotEmpty) {
        final isUsernameExists =
            await UserValidationService.checkUsernameExists(
          userProvider,
          _usernameController.text,
          editingUser?.id,
        );
        if (isUsernameExists) {
          setState(() {
            _usernameErrorMessage = '该用户名已被使用';
          });
          return;
        }
      }

      if (_emailController.text.isNotEmpty) {
        final isEmailExists = await UserValidationService.checkEmailExists(
          userProvider,
          _emailController.text,
          editingUser?.id,
        );
        if (isEmailExists) {
          setState(() {
            _emailErrorMessage = '该邮箱已被使用';
          });
          return;
        }
      }

      String? permissionsJson;
      if (_selectedRole != UserRole.admin.value &&
          _modulePermissions.isNotEmpty) {
        final hasAnyPermission = _modulePermissions.entries
            .where((entry) => entry.key != 'dashboard')
            .any((entry) => entry.value == true);

        if (!hasAnyPermission) {
          if (!mounted) return;
          AppToastManager.showError(
            context,
            message: '请至少选择一个功能模块权限',
          );
          return;
        }

        permissionsJson = jsonEncode(_modulePermissions);
      }

      if (_isEditing && editingUser != null) {
        final userId = editingUser.id;
        if (userId == null) {
          if (!mounted) return;
          AppToastManager.showError(context, message: '用户 ID 为空');
          return;
        }
        await userProvider.updateUser(
          userId,
          _usernameController.text,
          null,
          _selectedRole,
          email:
              _emailController.text.isNotEmpty ? _emailController.text : null,
          doctor: _doctorNameController.text.isNotEmpty
              ? _doctorNameController.text
              : null,
          avatar: _avatarFileName,
          modulePermissions: permissionsJson,
          imageData: _uploadedImageData,
        );
      } else {
        await userProvider.addUser(
          _usernameController.text,
          _passwordController.text,
          _selectedRole,
          email:
              _emailController.text.isNotEmpty ? _emailController.text : null,
          doctor: _doctorNameController.text.isNotEmpty
              ? _doctorNameController.text
              : null,
          avatar: _avatarFileName,
          modulePermissions: permissionsJson,
          imageData: _uploadedImageData,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);

      AppToastManager.showSuccess(
        context,
        message: _isEditing ? '用户信息已更新' : '用户添加成功',
      );
    } catch (e) {
      if (!mounted) return;
      AppToastManager.showError(
        context,
        message: _isEditing ? '更新用户失败: $e' : '添加用户失败: $e',
      );
    }
  }

  String get _roleDisplayName =>
      UserRole.fromValue(_selectedRole)?.displayName ?? _selectedRole;

  String get _previewName {
    final name = _usernameController.text.trim();
    if (name.isNotEmpty) return name;
    return _isEditing ? (widget.user?.username ?? '用户') : '新用户';
  }

  bool get _hasAvatar {
    final data = _uploadedImageData;
    return data != null && data.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    return ThemedDialogShell(
      width: 820,
      maxHeight: MediaQuery.of(context).size.height * 0.92,
      header: ThemedDialogHeader(
        icon: _isEditing ? Icons.edit_rounded : Icons.person_add_alt_1_rounded,
        title: _titleText,
        subtitle:
            _isEditing ? '左头像 · 右账号 / 身份芯片 / 权限网格' : '左头像 · 右账号 / 身份芯片 / 权限网格',
        badge: _isEditing ? '编辑' : '新建',
        onClose: () => Navigator.of(context).pop(),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 640;
              if (!wide) {
                return Column(
                  children: [
                    _buildAvatarPanel(),
                    const SizedBox(height: 12),
                    _buildAccountStack(),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 200, child: _buildAvatarPanel()),
                  const SizedBox(width: 12),
                  Expanded(child: _buildAccountStack()),
                ],
              );
            },
          ),
        ),
      ),
      footer: ThemedDialogFooter(
        onCancel: () => Navigator.of(context).pop(),
        primaryLabel: _buttonText,
        onPrimary: _handleSubmit,
      ),
    );
  }

  Widget _buildAvatarPanel() {
    final tokens = context.tokens;
    final initial = _previewName.isNotEmpty
        ? String.fromCharCodes(_previewName.runes.take(1))
        : '?';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: _hasAvatar
                ? Image.memory(
                    Uint8List.fromList(_uploadedImageData!),
                    fit: BoxFit.cover,
                  )
                : Center(
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Text(
            _previewName,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: context.colors.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: tokens.primaryAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _roleDisplayName,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccent,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                UserAvatarService.pickAndUploadImage(
                  context,
                  (imageData, fileName) {
                    setState(() {
                      _uploadedImageData = imageData;
                      _avatarFileName = fileName;
                    });
                  },
                );
              },
              icon: const Icon(Icons.photo_camera_outlined, size: 16),
              label: Text(_hasAvatar || _isEditing ? '更换头像' : '上传头像'),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.onSurface,
                side: BorderSide(color: tokens.border),
                padding: const EdgeInsets.symmetric(vertical: 8),
                minimumSize: const Size(0, 32),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (_hasAvatar) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _uploadedImageData = [];
                    _avatarFileName = null;
                  });
                },
                icon: Icon(Icons.delete_outline, size: 16, color: tokens.error),
                label: Text('删除头像',
                    style: TextStyle(color: tokens.error, fontSize: 12.5)),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '建议正方形图片\nJPG / PNG，≤ 2MB',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountStack() {
    return Column(
      children: [
        _buildAccountSection(),
        const SizedBox(height: 12),
        _buildRoleSection(),
        const SizedBox(height: 12),
        _buildPermissionSection(),
      ],
    );
  }

  Widget _buildAccountSection() {
    return ThemedDialogSection(
      icon: Icons.person_outline_rounded,
      title: '账号信息',
      hint: _isEditing ? '密码请用「重置密码」' : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ThemedDialogLabeledField(
                  label: '用户名',
                  requiredField: true,
                  child: TextFormField(
                    controller: _usernameController,
                    style: const TextStyle(fontSize: 13),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return '请输入用户名';
                      return null;
                    },
                    decoration: ThemedDialogLabeledField.decoration(
                      context,
                      hint: '请输入用户名',
                    ).copyWith(errorText: _usernameErrorMessage),
                  ),
                ),
              ),
              if (!_isEditing) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: ThemedDialogLabeledField(
                    label: '密码',
                    requiredField: true,
                    child: TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      style: const TextStyle(fontSize: 13),
                      validator: (v) {
                        if (v == null || v.isEmpty) return '请输入密码';
                        if (v.length < 6) return '密码长度不能少于6位';
                        return null;
                      },
                      decoration: ThemedDialogLabeledField.decoration(
                        context,
                        hint: '请输入密码',
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          visualDensity: VisualDensity.compact,
                          splashRadius: 16,
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 12),
                Expanded(
                  child: ThemedDialogLabeledField(
                    label: '邮箱',
                    requiredField: true,
                    child: TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(fontSize: 13),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return '请输入邮箱';
                        final emailRegex =
                            RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                        if (!emailRegex.hasMatch(v.trim())) {
                          return '请输入有效的邮箱地址';
                        }
                        return null;
                      },
                      decoration: ThemedDialogLabeledField.decoration(
                        context,
                        hint: '请输入邮箱地址',
                      ).copyWith(errorText: _emailErrorMessage),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!_isEditing) ...[
            const SizedBox(height: 10),
            ThemedDialogLabeledField(
              label: '邮箱',
              requiredField: true,
              child: TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(fontSize: 13),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return '请输入邮箱';
                  final emailRegex =
                      RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                  if (!emailRegex.hasMatch(v.trim())) {
                    return '请输入有效的邮箱地址';
                  }
                  return null;
                },
                decoration: ThemedDialogLabeledField.decoration(
                  context,
                  hint: '请输入邮箱地址',
                ).copyWith(errorText: _emailErrorMessage),
              ),
            ),
          ],
          if (_isEditing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '在列表操作中可单独重置密码 →',
                style: TextStyle(
                  fontSize: 11.5,
                  color: context.tokens.primaryAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRoleSection() {
    final roles = UserRole.values
        .where((r) => widget.availableRoles.contains(r.value))
        .toList();
    final displayRoles = roles.isEmpty ? UserRole.values : roles;

    return ThemedDialogSection(
      icon: Icons.shield_outlined,
      iconColor: const Color(0xFFC9923A),
      title: '身份',
      hint: '四选一',
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < displayRoles.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _RoleChip(
                    role: displayRoles[i],
                    selected: _selectedRole == displayRoles[i].value,
                    onTap: () {
                      final value = displayRoles[i].value;
                      setState(() {
                        final previous = _selectedRole;
                        _selectedRole = value;
                        if (value == UserRole.admin.value) {
                          _modulePermissions.clear();
                        } else if (previous == UserRole.admin.value) {
                          _modulePermissions =
                              Map.of(UserRole.defaultModulePermissions);
                        }
                      });
                    },
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          ThemedDialogLabeledField(
            label: '医生姓名',
            child: TextFormField(
              controller: _doctorNameController,
              style: const TextStyle(fontSize: 13),
              decoration: ThemedDialogLabeledField.decoration(
                context,
                hint: '选填 · 对外显示名',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionSection() {
    final isAdmin = _selectedRole == UserRole.admin.value;
    return ThemedDialogSection(
      icon: Icons.verified_user_outlined,
      iconColor: context.tokens.success,
      title: '模块权限',
      hint: isAdmin ? '管理员 · 全部开通' : '仪表盘默认可见',
      child: Column(
        children: [
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.6,
            children: _configurableModules.map((entry) {
              final key = entry.$1;
              final label = entry.$2;
              final selected = isAdmin || (_modulePermissions[key] == true);
              return _PermissionChip(
                label: label,
                selected: selected,
                enabled: !isAdmin,
                onTap: isAdmin
                    ? null
                    : () {
                        setState(() {
                          _modulePermissions[key] =
                              !(_modulePermissions[key] == true);
                        });
                      },
              );
            }).toList(),
          ),
          ThemedDialogTip(
            isAdmin
                ? '管理员角色自动拥有全部模块与操作权限。'
                : '请至少选择一个功能模块（管理员自动拥有全部权限，此处不展示勾选）。',
          ),
        ],
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final UserRole role;
  final bool selected;
  final VoidCallback onTap;

  const _RoleChip({
    required this.role,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dot = role.color(tokens);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        mouseCursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? tokens.primaryAccent.withValues(alpha: 0.5)
                  : tokens.border,
            ),
            color: selected
                ? Color.lerp(
                    tokens.primaryAccent.withValues(alpha: 0.12),
                    tokens.cardBackground,
                    0.4,
                  )
                : tokens.inputBackground,
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: tokens.primaryAccent.withValues(alpha: 0.08),
                      blurRadius: 0,
                      spreadRadius: 3,
                    ),
                  ]
                : null,
          ),
          child: Column(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? dot : tokens.border,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                role.displayName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  const _PermissionChip({
    required this.label,
    required this.selected,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        mouseCursor:
            enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? tokens.primaryAccent.withValues(alpha: 0.45)
                  : tokens.border,
            ),
            color: selected
                ? tokens.primaryAccent.withValues(alpha: 0.10)
                : tokens.inputBackground,
          ),
          child: Row(
            children: [
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: selected ? tokens.primaryAccent : tokens.border,
                    width: 1.5,
                  ),
                  color: selected ? tokens.primaryAccent : Colors.transparent,
                ),
                child: selected
                    ? const Icon(Icons.check, size: 11, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
