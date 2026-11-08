import 'dart:async';

import 'package:flutter/material.dart';

import '../../../models/database_models.dart';
import 'assistant_visual.dart';
import '../services/patient_phone_rules.dart';

/// 编辑患者草稿里：按姓名／病历号／电话搜本地库，点选后返回 [Patient]。
///
/// [onConfirm] 若提供：点选后先在本页显示「正在关联患者…」，确认成功再关闭；
/// 失败则留在本页并提示，不关闭。
class DraftPatientSearchSheet extends StatefulWidget {
  const DraftPatientSearchSheet({
    super.key,
    required this.onSearch,
    this.initialQuery = '',
    this.onConfirm,
    this.helpText = '点选后将按「更新」关联该患者；搜不到则保持新增。',
  });

  final Future<List<Patient>> Function(String query) onSearch;
  final String initialQuery;
  final String helpText;

  /// 点选某位患者后执行绑定；返回 true 关闭并带回该患者，false 留在搜索页。
  final Future<bool> Function(Patient patient)? onConfirm;

  static Future<Patient?> show(
    BuildContext context, {
    required Future<List<Patient>> Function(String query) onSearch,
    String initialQuery = '',
    Future<bool> Function(Patient patient)? onConfirm,
    String helpText = '点选后将按「更新」关联该患者；搜不到则保持新增。',
  }) {
    return showModalBottomSheet<Patient>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => DraftPatientSearchSheet(
            onSearch: onSearch,
            initialQuery: initialQuery,
            onConfirm: onConfirm,
            helpText: helpText,
          ),
    );
  }

  @override
  State<DraftPatientSearchSheet> createState() =>
      _DraftPatientSearchSheetState();
}

class _DraftPatientSearchSheetState extends State<DraftPatientSearchSheet> {
  late final TextEditingController _query;
  Timer? _debounce;
  var _request = 0;
  var _loading = false;
  var _picking = false;
  String? _error;
  List<Patient> _results = const [];

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.initialQuery);
    _runSearch(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    if (_picking) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      _runSearch(value);
    });
  }

  Future<void> _runSearch(String raw) async {
    if (_picking) return;
    final query = raw.trim();
    final id = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.onSearch(query);
      if (!mounted || id != _request) return;
      setState(() {
        _results = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || id != _request) return;
      setState(() {
        _results = const [];
        _loading = false;
        _error = '搜索失败，请稍后重试';
      });
    }
  }

  Future<void> _pick(Patient patient) async {
    if (_picking) return;
    final confirm = widget.onConfirm;
    if (confirm == null) {
      Navigator.pop(context, patient);
      return;
    }
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final ok = await confirm(patient);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, patient);
        return;
      }
      setState(() {
        _picking = false;
        _error = '关联失败：未找到该患者，请重试或重新选择';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = '关联失败，请稍后重试';
      });
    }
  }

  String _shown(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '未填写' : text;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.9;
    return PopScope(
      canPop: !_picking,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: AssistantVisual.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Stack(
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(19, 8, 8, 8),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: AssistantVisual.line),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '搜索已有患者',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AssistantVisual.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              onPressed:
                                  _picking
                                      ? null
                                      : () => Navigator.pop(context),
                              icon: const Icon(Icons.close, size: 20),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: TextField(
                          controller: _query,
                          autofocus: true,
                          enabled: !_picking,
                          textInputAction: TextInputAction.search,
                          onChanged: _onChanged,
                          onSubmitted: _runSearch,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: '姓名 / 病历号 / 电话',
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon:
                                _query.text.isEmpty || _picking
                                    ? null
                                    : IconButton(
                                      tooltip: '清空',
                                      icon: const Icon(Icons.clear, size: 18),
                                      onPressed: () {
                                        _query.clear();
                                        _runSearch('');
                                        setState(() {});
                                      },
                                    ),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: AssistantVisual.line,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: AssistantVisual.line,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            widget.helpText,
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.5,
                              color: AssistantVisual.muted,
                            ),
                          ),
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      Flexible(
                        child:
                            _loading
                                ? const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                        SizedBox(height: 12),
                                        Text(
                                          '正在搜索…',
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: AssistantVisual.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                : _results.isEmpty
                                ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      _query.text.trim().isEmpty
                                          ? '输入关键词搜索患者'
                                          : '没有找到匹配的患者',
                                      style: const TextStyle(
                                        color: AssistantVisual.quiet,
                                      ),
                                    ),
                                  ),
                                )
                                : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    16,
                                  ),
                                  itemCount: _results.length,
                                  separatorBuilder:
                                      (_, __) => const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final patient = _results[index];
                                    return Material(
                                      color: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(11),
                                        side: const BorderSide(
                                          color: AssistantVisual.line,
                                        ),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(11),
                                        onTap:
                                            _picking
                                                ? null
                                                : () => _pick(patient),
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${patient.name}  ${_shown(patient.gender)} · ${patient.age} 岁',
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: AssistantVisual.ink,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '病历号 ${_shown(patient.medicalRecordNumber)} · 电话 ${patientPhoneDisplay(patient.phone)}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AssistantVisual.muted,
                                                ),
                                              ),
                                              Text(
                                                '地址 ${_shown(patient.address)}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AssistantVisual.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                      ),
                    ],
                  ),
                  if (_picking)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.28),
                        child: const Center(
                          child: Card(
                            elevation: 4,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(28, 22, 28, 22),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  Text(
                                    '正在关联患者…',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AssistantVisual.ink,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    '请稍候，正在加载库中资料',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AssistantVisual.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
