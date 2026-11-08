import 'package:flutter/material.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:provider/provider.dart';
import 'dart:typed_data';
import 'dart:io';
import 'package:file_picker/file_picker.dart';

import '../../../models/user.dart';
import '../../../providers/user_provider.dart';
import '../../../utils/image_compressor.dart';
import '../../../widgets/toast_manager.dart';
import '../../../utils/app_logger.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/management_ui.dart';
import 'user_ui.dart';

/// 用户添加／编辑整页表单
class UserDialog extends StatefulWidget {
  final User? user; // 如果是编辑模式，传入现有用户

  const UserDialog({super.key, this.user});

  static Future<bool?> open(BuildContext context, {User? user}) => Navigator.of(
    context,
  ).push<bool>(MaterialPageRoute(builder: (_) => UserDialog(user: user)));

  @override
  State<UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<UserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _doctorController = TextEditingController();

  String _selectedRole = 'user';
  bool _isLoading = false;
  bool _isEditMode = false;

  // 头像相关
  List<int>? _uploadedImageData;
  String? _avatarFileName;

  final List<String> _roles = UserUi.roles;
  bool _showPassword = false;
  bool _showConfirmPassword = false;

  @override
  void initState() {
    super.initState();
    _initializeForm();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _doctorController.dispose();
    super.dispose();
  }

  /// 初始化表单
  void _initializeForm() {
    final existingUser = widget.user;
    if (existingUser != null) {
      // 编辑模式
      _isEditMode = true;
      final user = existingUser;
      _usernameController.text = user.username;
      _emailController.text = user.email ?? '';

      // 确保角色值在有效范围内
      final userRole = user.role;
      if (_roles.contains(userRole)) {
        _selectedRole = userRole;
      } else {
        // 如果角色不在预定义列表中，使用默认值并记录日志
        AppLogger.info('警告：用户角色 "$userRole" 不在预定义列表中，使用默认值 "user"');
        _selectedRole = 'user';
      }

      _doctorController.text = user.doctor ?? '';

      // 编辑模式下密码字段可以为空
      _passwordController.text = '';
      _confirmPasswordController.text = '';

      // 加载现有的头像数据
      final imageData = user.imageData;
      if (imageData != null && imageData.isNotEmpty) {
        _uploadedImageData = imageData;
        _avatarFileName = user.avatar;
      }
    } else {
      // 新增模式
      _isEditMode = false;
      _selectedRole = 'user';
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_isLoading,
    child: Scaffold(
      backgroundColor: AppTheme.managementBackground,
      appBar: AppBar(
        title: Text(_isEditMode ? '编辑用户' : '添加用户', style: AppTheme.titleStyle),
      ),
      bottomNavigationBar: ManagementActionBar(
        label: _isEditMode ? '保存修改' : '添加用户',
        loading: _isLoading,
        onCancel: () => Navigator.of(context).pop(),
        onSave: _saveUser,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: AbsorbPointer(
          absorbing: _isLoading,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildAvatarUploadSection(),
                  const SizedBox(height: 14),
                  ManagementCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const ManagementSectionTitle(
                          icon: Icons.person_outline,
                          title: '账号信息',
                        ),
                        const SizedBox(height: 22),
                        _fieldLabel('用户名 *'),
                        TextFormField(
                          controller: _usernameController,
                          decoration: _decoration('请输入用户名'),
                          textInputAction: TextInputAction.next,
                          validator:
                              (value) =>
                                  value == null || value.isEmpty
                                      ? '请输入用户名'
                                      : value.length < 3
                                      ? '用户名至少3个字符'
                                      : null,
                        ),
                        const SizedBox(height: 18),
                        _fieldLabel('邮箱 *'),
                        TextFormField(
                          controller: _emailController,
                          decoration: _decoration('请输入邮箱地址'),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return '请输入邮箱地址';
                            }
                            if (!RegExp(
                              r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                            ).hasMatch(value)) {
                              return '请输入有效的邮箱地址';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 18),
                        _fieldLabel(_isEditMode ? '新密码' : '密码 *'),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: !_showPassword,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          decoration: _decoration(
                            _isEditMode ? '留空则不修改密码' : '至少 6 个字符',
                          ).copyWith(
                            suffixIcon: IconButton(
                              tooltip: _showPassword ? '隐藏密码' : '显示密码',
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed:
                                  () => setState(
                                    () => _showPassword = !_showPassword,
                                  ),
                            ),
                          ),
                          validator: (value) {
                            if (!_isEditMode &&
                                (value == null || value.isEmpty)) {
                              return '请输入密码';
                            }
                            return value != null &&
                                    value.isNotEmpty &&
                                    value.length < 6
                                ? '密码至少6个字符'
                                : null;
                          },
                        ),
                        const SizedBox(height: 18),
                        _fieldLabel(_isEditMode ? '确认新密码' : '确认密码 *'),
                        TextFormField(
                          controller: _confirmPasswordController,
                          obscureText: !_showConfirmPassword,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          decoration: _decoration(
                            _isEditMode ? '修改密码时请再次输入' : '请再次输入密码',
                          ).copyWith(
                            suffixIcon: IconButton(
                              tooltip:
                                  _showConfirmPassword ? '隐藏确认密码' : '显示确认密码',
                              icon: Icon(
                                _showConfirmPassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed:
                                  () => setState(
                                    () =>
                                        _showConfirmPassword =
                                            !_showConfirmPassword,
                                  ),
                            ),
                          ),
                          validator: (value) {
                            if (!_isEditMode &&
                                (value == null || value.isEmpty)) {
                              return '请确认密码';
                            }
                            return (value ?? '') != _passwordController.text
                                ? '两次输入的密码不一致'
                                : null;
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  ManagementCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const ManagementSectionTitle(
                          icon: Icons.badge_outlined,
                          title: '角色与身份',
                        ),
                        const SizedBox(height: 22),
                        _fieldLabel('用户角色 *'),
                        LayoutBuilder(
                          builder: (_, constraints) {
                            final vertical =
                                constraints.maxWidth < 260 ||
                                MediaQuery.textScalerOf(context).scale(14) > 20;
                            final options = [
                              for (final role in _roles) _roleOption(role),
                            ];
                            return vertical
                                ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final option in options)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: option,
                                      ),
                                  ],
                                )
                                : Row(
                                  children: [
                                    for (
                                      var i = 0;
                                      i < options.length;
                                      i++
                                    ) ...[
                                      if (i > 0) const SizedBox(width: 8),
                                      Expanded(child: options[i]),
                                    ],
                                  ],
                                );
                          },
                        ),
                        const SizedBox(height: 12),
                        Text(
                          UserUi.roleDescription(_selectedRole),
                          style: AppTheme.bodyStyle,
                        ),
                        const SizedBox(height: 18),
                        _fieldLabel('医生姓名 *'),
                        TextFormField(
                          controller: _doctorController,
                          decoration: _decoration('请输入医生姓名'),
                          validator:
                              (value) =>
                                  value == null || value.trim().isEmpty
                                      ? '请输入医生姓名'
                                      : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _fieldLabel(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      label,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
  );

  InputDecoration _decoration(String hint) => InputDecoration(
    hintText: hint,
    fillColor: AppTheme.managementField,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.managementBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.managementBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.userAccent),
    ),
  );

  Widget _roleOption(String role) {
    final selected = _selectedRole == role;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selectedRole = role),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 5),
          decoration: BoxDecoration(
            color: selected ? AppTheme.userSoft : AppTheme.managementField,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppTheme.userAccent : AppTheme.managementBorder,
            ),
          ),
          child: Column(
            children: [
              Icon(
                UserUi.roleIcon(role),
                color: selected ? AppTheme.userAccent : AppTheme.secondaryText,
              ),
              const SizedBox(height: 7),
              Text(
                UserUi.roleName(role),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: selected ? AppTheme.userAccent : AppTheme.primaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarUploadSection() => ManagementCard(
    child: Column(
      children: [
        const ManagementSectionTitle(
          icon: Icons.account_circle_outlined,
          title: '用户头像',
          trailing: Text('可选', style: AppTheme.captionStyle),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            UserAvatar(
              name: _doctorController.text,
              imageData: _uploadedImageData,
              size: 66,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('设置一个容易辨认的头像', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 6),
                  const Text('支持 JPG、PNG 图片', style: AppTheme.captionStyle),
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: _pickAndCompressImage,
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.userAccent,
                        ),
                        icon: const Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 18,
                        ),
                        label: const Text('选择图片'),
                      ),
                      if (_uploadedImageData != null)
                        TextButton(
                          onPressed:
                              () => setState(() {
                                _uploadedImageData = null;
                                _avatarFileName = null;
                              }),
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.errorColor,
                          ),
                          child: const Text('移除'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );

  /// 选择并压缩图片
  Future<void> _pickAndCompressImage() async {
    try {
      AppLogger.info('开始选择图片...');

      final result = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true, // 确保获取字节数据
      );

      AppLogger.info('文件选择结果: ${result != null ? "有文件" : "无文件"}');

      if (result != null && result.files.isNotEmpty) {
        final file = result.files.single;
        AppLogger.info('选中文件: ${file.name}, 路径: ${file.path}');

        // 获取字节数据
        Uint8List? bytes;

        // 优先使用bytes属性
        final fileBytes = file.bytes;
        if (fileBytes != null) {
          bytes = fileBytes;
          AppLogger.info('从bytes属性获取数据: ${fileBytes.length} 字节');
        }
        // 如果bytes为空，尝试从路径读取
        else {
          final filePath = file.path;
          if (filePath != null) {
            try {
              final imageFile = File(filePath);
              bytes = await imageFile.readAsBytes();
              AppLogger.info('从文件路径读取数据: ${bytes.length} 字节');
            } catch (e) {
              AppLogger.info('从文件路径读取失败: $e');
            }
          }
        }

        if (bytes == null) {
          AppLogger.info('无法获取图片数据');
          if (!mounted) return;
          SuccessToastManager.showError(context, message: '无法读取图片数据，请重试');
          return;
        }

        AppLogger.info('开始验证图片格式...');
        // 验证图片格式
        if (!ImageCompressor.isValidImageFormat(bytes)) {
          AppLogger.info('图片格式验证失败');
          if (!mounted) return;
          SuccessToastManager.showError(
            context,
            message: '不支持的图片格式，请选择JPG、PNG等常见格式',
          );
          return;
        }

        AppLogger.info('图片格式验证通过');

        // 获取原始图片信息
        final dimensions = ImageCompressor.getImageDimensions(bytes);
        if (dimensions != null) {
          AppLogger.info(
            '原始图片尺寸: ${dimensions['width']}x${dimensions['height']}',
          );
        }

        AppLogger.info('开始压缩图片...');
        // 压缩图片
        final compressedBytes = await ImageCompressor.compressAvatar(bytes);

        if (compressedBytes == null) {
          AppLogger.info('图片压缩失败');
          if (!mounted) return;
          SuccessToastManager.showError(context, message: '图片处理失败，请重试');
          return;
        }

        AppLogger.info('图片压缩成功: ${compressedBytes.length} 字节');

        // 检查压缩后的大小
        if (compressedBytes.length > 500 * 1024) {
          // 超过500KB
          AppLogger.info('压缩后图片仍然过大: ${compressedBytes.length} 字节');
          if (!mounted) return;
          SuccessToastManager.showError(context, message: '图片过大，请选择较小的图片');
          return;
        }

        AppLogger.info('调用setState更新图片数据...');
        if (!mounted) return;
        setState(() {
          _uploadedImageData = compressedBytes;
          _avatarFileName = file.name;
        });

        AppLogger.info('头像上传完成');
        if (!mounted) return;
        SuccessToastManager.show(context, message: '头像上传成功');
      } else {
        AppLogger.info('用户取消了文件选择');
      }
    } catch (e, stackTrace) {
      AppLogger.info('选择图片失败: $e');
      AppLogger.info('堆栈跟踪: $stackTrace');
      if (!mounted) return;
      SuccessToastManager.showError(context, message: '选择图片失败: $e');
    }
  }

  /// 保存用户
  Future<void> _saveUser() async {
    if (!allowWriteEntry(context, onlineOnly: true)) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final provider = Provider.of<UserProvider>(context, listen: false);

      // 检查用户名是否已存在
      final exists = await provider.isUsernameExists(
        _usernameController.text,
        excludeId: widget.user?.id,
      );

      if (exists) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('用户名已存在，请使用其他用户名'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      // 检查邮箱是否已存在
      final emailExists = await provider.isEmailExists(
        _emailController.text,
        excludeId: widget.user?.id,
      );

      if (emailExists) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('邮箱已存在，请使用其他邮箱'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      final user = User(
        id: widget.user?.id,
        username: _usernameController.text,
        email: _emailController.text,
        password:
            _passwordController.text.isNotEmpty ? _passwordController.text : '',
        role: _selectedRole,
        createdAt: widget.user?.createdAt,
        modulePermissions: widget.user?.modulePermissions,
        doctor:
            _doctorController.text.trim().isNotEmpty
                ? _doctorController.text.trim()
                : null,
        avatar: _avatarFileName ?? 'avatar_1', // 使用上传的文件名或默认头像
        imageData: _uploadedImageData, // 传递头像图片数据
      );

      if (_isEditMode) {
        // 更新模式
        final updated = await provider.updateUser(user);
        if (!updated) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('用户更新失败，请重试'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('用户更新成功'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        // 新增模式
        final id = await provider.addUser(user);
        if (id <= 0) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('用户创建失败，请重试'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('用户创建成功，ID: $id'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop(true); // 返回true表示操作成功
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }
}
