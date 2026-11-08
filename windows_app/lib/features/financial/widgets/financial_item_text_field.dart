import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../helpers/amount_input_formatter.dart';
import '../helpers/financial_item_input.dart';

/// 所有收费项名称、金额输入共用字体、提示、格式和默认值选中行为。
class FinancialItemTextField extends StatefulWidget {
  const FinancialItemTextField(
      {super.key,
      required this.controller,
      required this.hint,
      this.numeric = false,
      this.compact = true,
      this.onChanged});
  final TextEditingController controller;
  final String hint;
  final bool numeric;
  final bool compact;
  final ValueChanged<String>? onChanged;
  @override
  State<FinancialItemTextField> createState() => _FinancialItemTextFieldState();
}

class _FinancialItemTextFieldState extends State<FinancialItemTextField> {
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _selectDefault() {
    final controller = widget.controller;
    if (controller.text ==
        (widget.numeric ? '0' : FinancialItemInput.defaultName)) {
      controller.selection =
          TextSelection(baseOffset: 0, extentOffset: controller.text.length);
    }
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _selectDefault();
    } else if (widget.numeric && widget.controller.text.isEmpty) {
      widget.controller.text = '0';
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
        fontSize: widget.compact ? 12 : 14,
        height: widget.compact ? 1 : 1.2,
        leadingDistribution: TextLeadingDistribution.even);
    return TextField(
      controller: widget.controller,
      focusNode: _focus,
      onTap: _selectDefault,
      onChanged: widget.onChanged,
      textAlign: widget.compact ? TextAlign.center : TextAlign.start,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: widget.numeric ? TextInputType.number : TextInputType.text,
      inputFormatters:
          widget.numeric ? <TextInputFormatter>[amountInputFormatter] : null,
      style: style,
      strutStyle: widget.compact ? StrutStyle.disabled : null,
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: style.copyWith(color: Theme.of(context).hintColor),
        isCollapsed: widget.compact,
        isDense: true,
        // 外框已固定高度；桌面紧凑密度会让折叠装饰额外下移输入区域。
        visualDensity: widget.compact ? VisualDensity.standard : null,
        contentPadding: widget.compact
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        filled: false,
        maintainHintSize: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
      ),
    );
  }
}
