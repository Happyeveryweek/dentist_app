import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../providers/user_provider.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../../../models/user.dart';

/// 重置密码对话框（对齐 user_dialog_proto/reset_password）。
class ResetPasswordDialog extends StatefulWidget {
  final User user;

  const ResetPasswordDialog({
    Key? key,
    required this.user,
  }) : super(key: key);

  @override
  State<ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<ResetPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _obscure = true;
  bool _saving = false;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_formKey.currentState?.validate() != true) {
      return;
    }

    final userId = widget.user.id;
    if (userId == null) {
      AppToastManager.showError(
        context,
        message: '用户ID为空，无法修改密码',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      await userProvider.updateUserPassword(
        userId,
        _passwordController.text,
      );

      if (!mounted) return;
      Navigator.of(context).pop();
      AppToastManager.showSuccess(
        context,
        message: '密码修改成功',
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToastManager.showError(
        context,
        message: '密码修改失败: $e',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ThemedDialogShell(
      width: 420,
      header: ThemedDialogHeader(
        icon: Icons.key_rounded,
        title: '重置密码',
        subtitle: '列表入口 · 独立小弹窗',
        badge: '安全',
        onClose: _saving ? null : () => Navigator.of(context).pop(),
        closeEnabled: !_saving,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: ThemedDialogSection(
            icon: Icons.key_rounded,
            iconColor: const Color(0xFFC9923A),
            title: '为用户设置新密码',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.tokens.textMuted,
                    ),
                    children: [
                      const TextSpan(text: '正在修改 '),
                      TextSpan(
                        text: widget.user.username,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.colors.onSurface,
                        ),
                      ),
                      const TextSpan(text: ' 的登录密码'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ThemedDialogLabeledField(
                  label: '新密码',
                  requiredField: true,
                  child: TextFormField(
                    controller: _passwordController,
                    obscureText: _obscure,
                    style: const TextStyle(fontSize: 13),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return '请输入新密码';
                      }
                      if (value.length < 6) {
                        return '密码长度不能少于6位';
                      }
                      return null;
                    },
                    decoration: ThemedDialogLabeledField.decoration(
                      context,
                      hint: '请输入新密码',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure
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
                          setState(() => _obscure = !_obscure);
                        },
                      ),
                    ),
                  ),
                ),
                const ThemedDialogTip('保存后立即生效；不会改动该用户的角色与模块权限。'),
              ],
            ),
          ),
        ),
      ),
      footer: ThemedDialogFooter(
        cancelEnabled: !_saving,
        onCancel: () => Navigator.of(context).pop(),
        primaryLabel: '保存',
        primaryEnabled: !_saving,
        onPrimary: _saving ? null : _save,
      ),
    );
  }
}
