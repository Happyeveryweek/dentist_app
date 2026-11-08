import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/picker_sheet.dart';

/// 病历录入与选择面板共用的尺寸及患者模块颜色。
abstract final class MedicalRecordUi {
  static const accent = AppTheme.pagePatient;
  static const soft = AppTheme.patientSoft;
  static const background = AppTheme.managementBackground;
  static const border = AppTheme.managementBorder;
  static const field = AppTheme.managementField;
  static const radius = 14.0;
  static const buttonHeight = 48.0;
  static Color surface(BuildContext context) =>
      Theme.of(context).cardTheme.color ?? Theme.of(context).cardColor;
  static ButtonStyle button(BuildContext context, {bool primary = false}) =>
      (primary
              ? FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
              )
              : OutlinedButton.styleFrom(
                foregroundColor: accent,
                backgroundColor: MedicalRecordUi.surface(context),
                side: const BorderSide(color: border),
              ))
          .copyWith(
            minimumSize: const WidgetStatePropertyAll(Size(0, buttonHeight)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            textStyle: WidgetStatePropertyAll(
              Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
}

class MedicalRecordCard extends StatelessWidget {
  const MedicalRecordCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: MedicalRecordUi.surface(context),
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: MedicalRecordUi.border),
        borderRadius: BorderRadius.circular(MedicalRecordUi.radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}

class MedicalRecordSheet extends StatelessWidget {
  const MedicalRecordSheet({
    super.key,
    required this.title,
    required this.description,
    required this.child,
    required this.actions,
  });
  final String title;
  final String description;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .9,
    child: Theme(
      data: AppTheme.patientTheme(Theme.of(context)),
      child: Material(
        color: MedicalRecordUi.surface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: MedicalRecordUi.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            description,
                            style: TextStyle(
                              fontSize: 12,
                              color:
                                  Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: MedicalRecordUi.border),
              Expanded(child: child),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: MedicalRecordUi.border),
                  ),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: actions[i]),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class MedicalRecordChoiceSheet extends StatefulWidget {
  const MedicalRecordChoiceSheet({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    this.labels = const {},
    this.allowNone = false,
  });
  final String title;
  final Map<String, List<String>> options;
  final Set<String> selected;
  final Map<String, String> labels;
  final bool allowNone;
  @override
  State<MedicalRecordChoiceSheet> createState() =>
      _MedicalRecordChoiceSheetState();
}

class _MedicalRecordChoiceSheetState extends State<MedicalRecordChoiceSheet> {
  late final Set<String> _draft = {...widget.selected};
  final _search = TextEditingController();
  String _query = '';
  void _toggle(String value, bool checked, {bool parent = false}) {
    setState(() {
      if (checked) {
        _draft.add(value);
      } else {
        _draft.remove(value);
        if (parent) _draft.removeWhere((v) => v.startsWith('$value - '));
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options =
        widget.options.entries
            .where(
              (e) =>
                  (widget.labels[e.key] ?? e.key).toLowerCase().contains(
                    _query,
                  ) ||
                  e.value.any((v) => v.toLowerCase().contains(_query)),
            )
            .toList();
    return MedicalRecordSheet(
      title: widget.title,
      description: '可多选 · 已选 ${_draft.length} 项，确认后生效',
      actions: [
        OutlinedButton(
          style: MedicalRecordUi.button(context),
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          style: MedicalRecordUi.button(context, primary: true),
          onPressed: () => Navigator.pop(context, Set<String>.of(_draft)),
          child: const Text('确认选择'),
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: '搜索名称或子类型',
                prefixIcon: const Icon(Icons.search),
                suffixIcon:
                    _query.isEmpty
                        ? null
                        : IconButton(
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                filled: true,
                fillColor: MedicalRecordUi.field,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: MedicalRecordUi.border),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                if (widget.allowNone)
                  MedicalRecordCard(
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('不关联牙齿记录'),
                      value: _draft.isEmpty,
                      onChanged: (v) {
                        if (v == true) setState(_draft.clear);
                      },
                    ),
                  ),
                if (options.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('没有匹配的选项，可返回填写其他情况'),
                  ),
                for (final entry in options)
                  MedicalRecordCard(
                    child: Column(
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(widget.labels[entry.key] ?? entry.key),
                          value: _draft.contains(entry.key),
                          onChanged:
                              (v) =>
                                  _toggle(entry.key, v == true, parent: true),
                        ),
                        if (entry.value.isNotEmpty)
                          ExpansionTile(
                            key: ValueKey('${entry.key}:$_query'),
                            initiallyExpanded: _query.isNotEmpty,
                            tilePadding: EdgeInsets.zero,
                            title: Text(
                              '子类型（${entry.value.length}）',
                              style: const TextStyle(fontSize: 13),
                            ),
                            subtitle: Text(
                              '已选 ${_draft.where((v) => v.startsWith('${entry.key} - ')).length} 项',
                              style: const TextStyle(fontSize: 12),
                            ),
                            children: [
                              for (final item in entry.value.where(
                                (v) =>
                                    entry.key.toLowerCase().contains(_query) ||
                                    v.toLowerCase().contains(_query),
                              ))
                                CheckboxListTile(
                                  contentPadding: const EdgeInsets.only(
                                    left: 8,
                                  ),
                                  title: Text(item),
                                  value: _draft.contains(
                                    '${entry.key} - $item',
                                  ),
                                  onChanged:
                                      (v) => _toggle(
                                        '${entry.key} - $item',
                                        v == true,
                                      ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                // 模板已删除的历史选项仍可查看和取消，不静默丢弃。
                for (final value
                    in _draft
                        .where(
                          (v) =>
                              !widget.options.keys.any(
                                (key) =>
                                    v == key ||
                                    (widget.options[key] ?? []).any(
                                      (sub) => v == '$key - $sub',
                                    ),
                              ),
                        )
                        .toList())
                  CheckboxListTile(
                    title: Text(widget.labels[value] ?? value),
                    subtitle: const Text('历史已选项'),
                    value: true,
                    onChanged: (v) => _toggle(value, false),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class MedicalRecordTemplateSheet extends StatefulWidget {
  const MedicalRecordTemplateSheet({
    super.key,
    required this.title,
    required this.rows,
    required this.append,
  });
  final String title;
  final List<Map<String, Object?>> rows;
  final bool append;
  @override
  State<MedicalRecordTemplateSheet> createState() =>
      _MedicalRecordTemplateSheetState();
}

class _MedicalRecordTemplateSheetState
    extends State<MedicalRecordTemplateSheet> {
  final _search = TextEditingController();
  String _query = '';
  Map<String, Object?>? _preview;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return MedicalRecordSheet(
      title: preview == null ? widget.title : '模板预览',
      description: widget.append ? '应用后追加到现有医嘱末尾' : '应用后替换当前治疗方案',
      actions: [
        OutlinedButton(
          style: MedicalRecordUi.button(context),
          onPressed: () {
            if (preview == null) {
              Navigator.pop(context);
            } else {
              setState(() => _preview = null);
            }
          },
          child: Text(preview == null ? '取消' : '返回列表'),
        ),
        FilledButton(
          style: MedicalRecordUi.button(context, primary: true),
          onPressed:
              preview == null ? null : () => Navigator.pop(context, preview),
          child: Text(widget.append ? '追加到医嘱' : '应用此方案'),
        ),
      ],
      child:
          preview != null
              ? ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  MedicalRecordCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preview['title'] as String? ?? '',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          preview['content'] as String? ?? '',
                          style: const TextStyle(fontSize: 14, height: 1.8),
                        ),
                      ],
                    ),
                  ),
                ],
              )
              : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: _search,
                      onChanged:
                          (v) =>
                              setState(() => _query = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        hintText: '搜索模板标题或内容',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: MedicalRecordUi.field,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: MedicalRecordUi.border,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        if (widget.rows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('暂无文本模板，请在 Windows 病历管理中维护'),
                          ),
                        for (final row in widget.rows.where(
                          (r) => '${r['title']} ${r['content']}'
                              .toLowerCase()
                              .contains(_query),
                        ))
                          MedicalRecordCard(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(row['title'] as String? ?? ''),
                              subtitle: Text(
                                row['content'] as String? ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => setState(() => _preview = row),
                            ),
                          ),
                        if (widget.rows.isNotEmpty &&
                            !widget.rows.any(
                              (r) => '${r['title']} ${r['content']}'
                                  .toLowerCase()
                                  .contains(_query),
                            ))
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('没有匹配的模板'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
    );
  }
}

Future<bool> confirmMedicalRecordAction(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
}) async =>
    await showPickerSheet<bool>(
      context: context,
      builder:
          (context) => FractionallySizedBox(
            heightFactor: .48,
            child: MedicalRecordSheet(
              title: title,
              description: description,
              actions: [
                OutlinedButton(
                  style: MedicalRecordUi.button(context),
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('继续填写'),
                ),
                FilledButton(
                  style: MedicalRecordUi.button(context, primary: true),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(confirmLabel),
                ),
              ],
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Text(
                  title == '确认保存病历'
                      ? '请核对患者、日期、诊断和治疗方案。确认后按当前权限保存病历。'
                      : '离开后，本次尚未保存的填写内容将丢失。',
                ),
              ),
            ),
          ),
    ) ??
    false;
