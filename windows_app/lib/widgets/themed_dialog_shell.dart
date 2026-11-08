import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

/// 材料对话框同款外壳：渐变顶栏 + 可滚动内容 + 底栏。
class ThemedDialogShell extends StatelessWidget {
  final double width;
  final double? maxHeight;
  final Widget header;
  final Widget body;
  final Widget footer;

  const ThemedDialogShell({
    Key? key,
    this.width = 700,
    this.maxHeight,
    required this.header,
    required this.body,
    required this.footer,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final cappedHeight = maxHeight ?? MediaQuery.of(context).size.height * 0.9;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: cappedHeight.clamp(420.0, 900.0),
        ),
        child: SizedBox(
          width: width,
          child: Material(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                Flexible(child: body),
                footer,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 渐变顶栏：图标 + 标题 + 副标题 + 徽章 + 关闭。
class ThemedDialogHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final List<Widget> actions;
  final VoidCallback? onClose;
  final bool closeEnabled;

  const ThemedDialogHeader({
    Key? key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badge,
    this.actions = const [],
    this.onClose,
    this.closeEnabled = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      decoration: BoxDecoration(gradient: context.tokens.primaryHeaderGradient),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: colors.onPrimary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: colors.onPrimary.withValues(alpha: 0.88),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colors.onPrimary.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge ?? '',
                style: TextStyle(
                  color: colors.onPrimary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ...actions,
          IconButton(
            onPressed: !closeEnabled
                ? null
                : (onClose ?? () => Navigator.of(context).pop()),
            icon: Icon(Icons.close_rounded, color: colors.onPrimary, size: 20),
            tooltip: '关闭',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

/// 底栏：取消 + 主按钮（可附加额外按钮）。
class ThemedDialogFooter extends StatelessWidget {
  final VoidCallback? onCancel;
  final String cancelLabel;
  final bool cancelEnabled;
  final VoidCallback? onSecondary;
  final String? secondaryLabel;
  final VoidCallback? onPrimary;
  final String primaryLabel;
  final bool primaryEnabled;
  final List<Widget> leadingActions;

  const ThemedDialogFooter({
    Key? key,
    this.onCancel,
    this.cancelLabel = '取消',
    this.cancelEnabled = true,
    this.onSecondary,
    this.secondaryLabel,
    this.onPrimary,
    required this.primaryLabel,
    this.primaryEnabled = true,
    this.leadingActions = const [],
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.divider)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.cardBackground,
            tokens.mutedBackground.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Row(
        children: [
          ...leadingActions,
          const Spacer(),
          TextButton(
            onPressed: !cancelEnabled
                ? null
                : (onCancel ?? () => Navigator.of(context).pop()),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: tokens.border),
              ),
              foregroundColor: context.colors.onSurface,
            ),
            child: Text(
              cancelLabel,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          if (secondaryLabel != null) ...[
            const SizedBox(width: 10),
            TextButton(
              onPressed: onSecondary,
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                minimumSize: const Size(0, 34),
                backgroundColor: tokens.primaryAccent.withValues(alpha: 0.12),
                foregroundColor: tokens.primaryAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                secondaryLabel!,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: primaryEnabled ? onPrimary : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor: tokens.cardBackground,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: Text(
              primaryLabel,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// 分区卡片：圆角边框 + 图标标题行。
class ThemedDialogSection extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? hint;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool expandChild;

  const ThemedDialogSection({
    Key? key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.hint,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 12),
    this.expandChild = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = iconColor ?? tokens.primaryAccent;
    final headerAndBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    accent,
                    Color.lerp(accent, tokens.secondaryAccent, 0.45) ?? accent,
                  ],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 14, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: context.colors.onSurface,
              ),
            ),
            if (hint != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  hint!,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[
              const Spacer(),
              trailing!,
            ],
          ],
        ),
        const SizedBox(height: 10),
        if (expandChild) Expanded(child: child) else child,
      ],
    );
    return Container(
      width: double.infinity,
      padding: expandChild ? EdgeInsets.zero : padding,
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: expandChild
          ? Padding(padding: padding, child: headerAndBody)
          : headerAndBody,
    );
  }
}

/// 患者身份条（财务编辑/详情顶部）。
class ThemedPatientIdentityCard extends StatelessWidget {
  final String name;
  final String? medicalRecordNumber;
  final String? firstVisitLabel;
  final String? gender;
  final Widget? trailing;
  final VoidCallback? onNameTap;

  const ThemedPatientIdentityCard({
    Key? key,
    required this.name,
    this.medicalRecordNumber,
    this.firstVisitLabel,
    this.gender,
    this.trailing,
    this.onNameTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final initial =
        name.isNotEmpty ? String.fromCharCodes(name.runes.take(1)) : '?';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.secondaryAccent.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [
                  tokens.primaryAccent,
                  tokens.secondaryAccent,
                ],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: TextStyle(
                color: tokens.cardBackground,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (onNameTap != null)
                  Tooltip(
                    message: '查看患者详情',
                    child: TextButton(
                      onPressed: onNameTap,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: tokens.primaryAccent,
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      child: Text(name),
                    ),
                  )
                else
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.colors.onSurface,
                    ),
                  ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (medicalRecordNumber != null &&
                        medicalRecordNumber!.isNotEmpty)
                      _chip(context, '病历号 $medicalRecordNumber'),
                    if (firstVisitLabel != null && firstVisitLabel!.isNotEmpty)
                      Text(
                        firstVisitLabel!,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String text) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: tokens.primaryAccent,
        ),
      ),
    );
  }
}

/// 单层外框输入：label 在上，外层 Container 描边，TextField 自身无边框。
class ThemedDialogLabeledField extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool requiredField;
  final String? labelHint;
  final Widget child;
  final EdgeInsetsGeometry fieldPadding;
  final bool showLabel;

  const ThemedDialogLabeledField({
    Key? key,
    required this.label,
    this.icon,
    this.requiredField = false,
    this.labelHint,
    required this.child,
    this.fieldPadding = EdgeInsets.zero,
    this.showLabel = true,
  }) : super(key: key);

  static InputDecoration decoration(
    BuildContext context, {
    required String hint,
    Widget? suffixIcon,
  }) {
    final tokens = context.tokens;
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      suffixIcon: suffixIcon,
      // Keep suffix (e.g. password eye) from forcing Material 48px min height.
      suffixIconConstraints: suffixIcon == null
          ? null
          : const BoxConstraints(minWidth: 32, minHeight: 32, maxHeight: 32),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLabel) ...[
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: tokens.primaryAccent),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                  color: context.colors.onSurface,
                ),
              ),
              if (requiredField) ...[
                const SizedBox(width: 3),
                Text(
                  '*',
                  style: TextStyle(
                    color: tokens.error,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              if (labelHint != null) ...[
                const Spacer(),
                Text(
                  labelHint!,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
        ],
        Container(
          width: double.infinity,
          padding: fieldPadding,
          decoration: BoxDecoration(
            color: tokens.inputBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.border, width: 1),
          ),
          child: child,
        ),
      ],
    );
  }
}

/// 分区内提示条（淡紫底，无粗左边条）。
class ThemedDialogTip extends StatelessWidget {
  final String text;
  const ThemedDialogTip(this.text, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.45,
          color: tokens.textMuted,
        ),
      ),
    );
  }
}

/// 横向胶囊选项（如疾病类别）。
class ThemedDialogPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const ThemedDialogPill({
    Key? key,
    required this.label,
    required this.selected,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        mouseCursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? tokens.primaryAccent.withValues(alpha: 0.45)
                  : tokens.border,
            ),
            color: selected
                ? Color.lerp(
                    tokens.primaryAccent.withValues(alpha: 0.16),
                    tokens.secondaryAccent.withValues(alpha: 0.12),
                    0.4,
                  )
                : tokens.cardBackground,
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
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? tokens.primaryAccent : tokens.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 并排可选卡片（如主类型 / 子类型）。
class ThemedDialogSelectCard extends StatelessWidget {
  final String title;
  final String description;
  final bool selected;
  final VoidCallback? onTap;

  const ThemedDialogSelectCard({
    Key? key,
    required this.title,
    required this.description,
    required this.selected,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        mouseCursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? tokens.primaryAccent.withValues(alpha: 0.5)
                  : tokens.border,
            ),
            color: selected
                ? Color.lerp(
                    tokens.primaryAccent.withValues(alpha: 0.10),
                    tokens.cardBackground,
                    0.55,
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? tokens.primaryAccent : tokens.border,
                        width: 2,
                      ),
                      color:
                          selected ? tokens.primaryAccent : Colors.transparent,
                    ),
                    child: selected
                        ? const Icon(Icons.check, size: 10, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: context.colors.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 五步轨（病历表单）。
class ThemedDialogStepper extends StatelessWidget {
  final int currentIndex;
  final List<String> labels;
  final ValueChanged<int>? onStepTap;

  const ThemedDialogStepper({
    Key? key,
    required this.currentIndex,
    required this.labels,
    this.onStepTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onStepTap == null ? null : () => onStepTap!(i),
                  borderRadius: BorderRadius.circular(10),
                  mouseCursor: SystemMouseCursors.click,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(
                      color: i == currentIndex
                          ? tokens.cardBackground
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: i == currentIndex
                          ? [
                              BoxShadow(
                                color: tokens.shadow.withValues(alpha: 0.08),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < currentIndex
                                ? tokens.success.withValues(alpha: 0.15)
                                : i == currentIndex
                                    ? tokens.primaryAccent
                                    : tokens.cardBackground,
                            border: Border.all(
                              color: i < currentIndex
                                  ? Colors.transparent
                                  : i == currentIndex
                                      ? tokens.primaryAccent
                                      : tokens.border,
                            ),
                          ),
                          child: i < currentIndex
                              ? Icon(Icons.check,
                                  size: 11, color: tokens.success)
                              : Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: i == currentIndex
                                        ? Colors.white
                                        : tokens.textMuted,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            labels[i],
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: i < currentIndex
                                  ? tokens.success
                                  : i == currentIndex
                                      ? tokens.primaryAccent
                                      : tokens.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
