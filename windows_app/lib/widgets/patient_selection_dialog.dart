import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/patient.dart';
import '../theme/medical_semantic_colors.dart';
import '../theme/theme_context_extensions.dart';

/// 预约与财务共用患者选择，查询由原入口负责，点击后返回原患者对象。
class PatientSelectionDialog extends StatefulWidget {
  const PatientSelectionDialog({
    super.key,
    required this.patients,
    required this.subtitle,
    this.selectedPatientId,
  });

  final List<Patient> patients;
  final String subtitle;
  final int? selectedPatientId;

  @override
  State<PatientSelectionDialog> createState() => _PatientSelectionDialogState();
}

class _PatientSelectionDialogState extends State<PatientSelectionDialog> {
  final _listScrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _listFocus = FocusNode();
  List<Patient> _filteredPatients = [];
  int _cursor = -1;
  int _hovered = -1;

  @override
  void initState() {
    super.initState();
    _filteredPatients = List.from(widget.patients);
  }

  void _filterPatients(String query) {
    final keyword = query.trim().toLowerCase();
    final compact = keyword.replaceAll(' ', '');
    setState(() {
      _cursor = -1;
      _hovered = -1;
      _filteredPatients = keyword.isEmpty
          ? List.from(widget.patients)
          : widget.patients.where((patient) {
              return patient.name.toLowerCase().contains(keyword) ||
                  (patient.medicalRecordNumber?.toString().contains(keyword) ??
                      false) ||
                  (patient.namePinyin
                          ?.toLowerCase()
                          .replaceAll(' ', '')
                          .contains(compact) ??
                      false) ||
                  (patient.nameInitials?.toLowerCase().contains(keyword) ??
                      false) ||
                  patient.mainPhone.toLowerCase().contains(keyword);
            }).toList();
    });
    if (_listScrollController.hasClients) _listScrollController.jumpTo(0);
  }

  void _clearSearch() {
    _searchController.clear();
    _filterPatients('');
    _searchFocus.requestFocus();
  }

  void _close([Patient? patient]) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(patient);
  }

  double _rowHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(68, 30 + scaler.scale(14) * 1.5 + scaler.scale(11) * 1.5);
  }

  void _move(int direction) {
    if (_filteredPatients.isEmpty) return;
    setState(() {
      _cursor = _cursor < 0
          ? (direction > 0 ? 0 : _filteredPatients.length - 1)
          : (_cursor + direction + _filteredPatients.length) %
              _filteredPatients.length;
    });
    if (!_listScrollController.hasClients) return;
    final position = _listScrollController.position;
    final top = _cursor * _rowHeight(context);
    final bottom = top + _rowHeight(context);
    if (top < position.pixels) {
      _listScrollController.jumpTo(top.clamp(0, position.maxScrollExtent));
    } else if (bottom > position.pixels + position.viewportDimension) {
      _listScrollController.jumpTo((bottom - position.viewportDimension)
          .clamp(0, position.maxScrollExtent));
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.slash && !_searchFocus.hasFocus) {
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (!_searchFocus.hasFocus && !_listFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      _move(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_cursor >= 0 && _cursor < _filteredPatients.length) {
        _close(_filteredPatients[_cursor]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      backgroundColor: tokens.elevatedCardBackground,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        key: const ValueKey('patient-picker-panel'),
        width: 780,
        height: 670,
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 480;
          final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
          final showPhone = constraints.maxWidth >= 720 && !largeText;
          final compact = constraints.maxHeight < 520 || narrow;
          final side = narrow ? 14.0 : 25.0;
          return Focus(
            canRequestFocus: false,
            onKeyEvent: _handleKey,
            child: Column(children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                    side, compact ? 14 : 19, side, compact ? 14 : 19),
                child: Row(children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                        color: tokens.mutedBackground,
                        borderRadius: BorderRadius.circular(13)),
                    child: Icon(Icons.person_search_outlined,
                        color: tokens.primaryAccent, size: 25),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('选择患者',
                            style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary)),
                        if (!compact || !largeText) ...[
                          const SizedBox(height: 5),
                          Text(widget.subtitle,
                              style: TextStyle(
                                  fontSize: 12, color: tokens.textMuted)),
                        ],
                      ])),
                  const SizedBox(width: 8),
                  IconButton(
                    constraints:
                        const BoxConstraints.tightFor(width: 32, height: 32),
                    padding: EdgeInsets.zero,
                    tooltip: '关闭选择患者',
                    onPressed: _close,
                    style: IconButton.styleFrom(
                        backgroundColor: tokens.mutedBackground,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9))),
                    icon: Icon(Icons.close, size: 20, color: tokens.iconMuted),
                  ),
                ]),
              ),
              Divider(height: 1, color: tokens.divider),
              Padding(
                padding: EdgeInsets.fromLTRB(side, compact ? 14 : 19, side, 0),
                child: TextField(
                  focusNode: _searchFocus,
                  controller: _searchController,
                  autofocus: true,
                  style: TextStyle(fontSize: 14, color: tokens.textPrimary),
                  decoration: InputDecoration(
                    hintText: '搜索姓名、拼音、病历号或电话',
                    hintStyle: TextStyle(
                        color: tokens.textMuted, fontSize: narrow ? 11 : 14),
                    prefixIcon:
                        Icon(Icons.search, color: tokens.iconMuted, size: 21),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: '清空搜索',
                            onPressed: _clearSearch,
                            icon: Icon(Icons.cancel_outlined,
                                size: 18, color: tokens.iconMuted),
                          )
                        : null,
                    filled: true,
                    fillColor: tokens.inputBackground,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                    border: _inputBorder(tokens.border),
                    enabledBorder: _inputBorder(tokens.border),
                    focusedBorder: _inputBorder(tokens.primaryAccent),
                  ),
                  onChanged: _filterPatients,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(side, 16, side, 12),
                child: Row(children: [
                  Expanded(
                      child: Text.rich(
                          TextSpan(children: [
                            TextSpan(
                                text: '${_filteredPatients.length}',
                                style: TextStyle(
                                    color: tokens.primaryAccent,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12)),
                            TextSpan(
                                text: _searchController.text.trim().isEmpty
                                    ? ' 位患者'
                                    : ' 位患者 · 搜索结果'),
                          ]),
                          style: TextStyle(
                              fontSize: 11, color: tokens.textMuted))),
                  if (!compact && !largeText)
                    Text('按最近就诊时间排列',
                        style:
                            TextStyle(fontSize: 10, color: tokens.textMuted)),
                ]),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Container(
                  decoration: BoxDecoration(
                      color: tokens.tableHeaderBackground,
                      borderRadius: BorderRadius.circular(8)),
                  padding: EdgeInsets.symmetric(
                      horizontal: narrow ? 6 : 20, vertical: 11),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                        fontSize: narrow ? 10 : 11, color: tokens.textMuted),
                    child: _columns(
                        narrow: narrow,
                        showPhone: showPhone,
                        patient: const Text('患者'),
                        record: const Text('病历号'),
                        phone: const Text('联系电话'),
                        date: const Text('最近就诊'),
                        trailing: const SizedBox.shrink()),
                  ),
                ),
              ),
              Expanded(
                  child: Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Focus(
                  focusNode: _listFocus,
                  child: _filteredPatients.isEmpty
                      ? _empty()
                      : Scrollbar(
                          controller: _listScrollController,
                          child: ListView.builder(
                            controller: _listScrollController,
                            itemExtent: _rowHeight(context),
                            itemCount: _filteredPatients.length,
                            itemBuilder: (context, index) => _patientRow(index,
                                narrow: narrow, showPhone: showPhone),
                          ),
                        ),
                ),
              )),
              Divider(height: 1, color: tokens.divider),
              Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: side, vertical: compact ? 10 : 14),
                child: Row(children: [
                  if (!compact && !largeText) ...[
                    Icon(Icons.keyboard_outlined,
                        color: tokens.iconMuted, size: 17),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                      child: Text(
                    compact || largeText
                        ? '点击患者行直接带入'
                        : '↑ ↓ 选择，Enter 确认 · 点击患者行直接带入',
                    style: TextStyle(fontSize: 11, color: tokens.textMuted),
                  )),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _close,
                    style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.textMuted,
                        side: BorderSide(color: tokens.border),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 8),
                        minimumSize: const Size(64, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('取消', style: TextStyle(fontSize: 11)),
                  ),
                ]),
              ),
            ]),
          );
        }),
      ),
    );
  }

  OutlineInputBorder _inputBorder(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color),
      );

  Widget _columns(
      {required bool narrow,
      required bool showPhone,
      required Widget patient,
      required Widget record,
      required Widget phone,
      required Widget date,
      required Widget trailing}) {
    final gap = SizedBox(width: narrow ? 5 : 12);
    return Row(children: [
      Expanded(flex: 18, child: patient),
      gap,
      Expanded(flex: 7, child: record),
      gap,
      if (showPhone) ...[Expanded(flex: 11, child: phone), gap],
      Expanded(flex: 9, child: date),
      gap,
      SizedBox(width: narrow ? 14 : 22, child: trailing),
    ]);
  }

  Widget _patientRow(int index,
      {required bool narrow, required bool showPhone}) {
    final tokens = context.tokens;
    final patient = _filteredPatients[index];
    final selected = widget.selectedPatientId != null &&
        patient.id == widget.selectedPatientId;
    final highlighted = _cursor == index || _hovered == index;
    final name = patient.name.trim();
    final identityColor = switch (patient.gender.toLowerCase()) {
      '女' || 'female' => MedicalSemanticColors.patientFemaleMuted,
      '男' || 'male' => MedicalSemanticColors.patientMaleMuted,
      _ => tokens.textMuted,
    };
    final date = DateFormat('yyyy-MM-dd').format(patient.updatedAt);
    return Semantics(
      selected: selected,
      child: Material(
        color: selected
            ? tokens.selectedBackground
            : highlighted
                ? tokens.listItemHoverBackground
                : tokens.elevatedCardBackground,
        child: InkWell(
          key: ValueKey('patient-choice-${patient.id ?? 'index-$index'}'),
          canRequestFocus: false,
          onTap: () => _close(patient),
          onHover: (hovered) {
            if (!hovered && _hovered != index) return;
            setState(() => _hovered = hovered ? index : -1);
          },
          child: Container(
            padding:
                EdgeInsets.symmetric(horizontal: narrow ? 6 : 20, vertical: 12),
            decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.divider))),
            child: _columns(
              narrow: narrow,
              showPhone: showPhone,
              patient: Row(children: [
                Container(
                  width: narrow ? 29 : 34,
                  height: 34,
                  decoration: BoxDecoration(
                      color: identityColor.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(11)),
                  alignment: Alignment.center,
                  child: Text(name.isEmpty ? '?' : name.characters.first,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: identityColor)),
                ),
                SizedBox(width: narrow ? 7 : 11),
                Expanded(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Tooltip(
                          message: patient.name,
                          child: Text(patient.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  fontWeight: FontWeight.w500,
                                  color: selected
                                      ? tokens.primaryAccent
                                      : tokens.textPrimary))),
                      const SizedBox(height: 5),
                      Text(
                          '${patient.gender.isEmpty ? '未设置性别' : patient.gender} · ${patient.age} 岁',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11,
                              height: 1.5,
                              color: tokens.textMuted)),
                    ])),
              ]),
              record: _value(patient.medicalRecordNumber?.toString() ?? '未设置',
                  narrow ? 10 : 13),
              phone: _value(
                  patient.mainPhone.isEmpty ? '未填写' : patient.mainPhone, 12),
              date: _value(date, narrow ? 10 : 12),
              trailing: selected || highlighted
                  ? Icon(
                      selected
                          ? Icons.check_circle_outline
                          : Icons.arrow_forward,
                      size: narrow ? 14 : 18,
                      color: tokens.primaryAccent)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _value(String value, double fontSize) => Tooltip(
        message: value,
        child: Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                TextStyle(fontSize: fontSize, color: context.tokens.textMuted)),
      );

  Widget _empty() => Center(
          child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.person_search_outlined,
              size: 38, color: context.tokens.iconMuted),
          const SizedBox(height: 15),
          Text(_searchController.text.trim().isEmpty ? '暂无患者数据' : '未找到匹配的患者',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: context.tokens.textMuted)),
          if (_searchController.text.trim().isNotEmpty) ...[
            const SizedBox(height: 9),
            Text('试试姓名、拼音、病历号或电话',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 11, color: context.tokens.textMuted)),
            const SizedBox(height: 15),
            TextButton(onPressed: _clearSearch, child: const Text('清空搜索')),
          ],
        ]),
      ));

  @override
  void dispose() {
    _listScrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _listFocus.dispose();
    super.dispose();
  }
}
