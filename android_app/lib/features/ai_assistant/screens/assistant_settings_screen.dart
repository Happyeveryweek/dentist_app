import 'package:flutter/material.dart';

import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../ai_assistant_controller.dart';
import '../services/ai_responses.dart';
import '../widgets/assistant_avatar.dart';
import '../widgets/assistant_chrome.dart';
import '../widgets/assistant_visual.dart';

/// AI 配置：服务商、Key、模型和推理强度；高级区只保留服务地址。
/// 保存后只读，点“编辑”才能改；更换配置须测试成功，删除星号后保存可清除 Key。
/// 头像不受编辑锁限制，点一下立即生效。
class AssistantSettingsScreen extends StatefulWidget {
  const AssistantSettingsScreen({
    super.key,
    required this.controller,
    this.onOpenHistory,
  });

  final AiAssistantController controller;
  final VoidCallback? onOpenHistory;

  @override
  State<AssistantSettingsScreen> createState() =>
      _AssistantSettingsScreenState();
}

class _AssistantSettingsScreenState extends State<AssistantSettingsScreen> {
  final _base = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  AiProvider _provider = AiProvider.deepseek;
  String? _reasoningEffort;
  bool _editing = false;
  bool _advanced = false;
  bool _busy = false;
  bool _storageOpen = false;
  static const _savedKeyMask = '********';
  bool _keyEdited = false;

  /// 最近一次测试成功时的取值；当前值与它不同就不能保存。
  String? _tested;

  @override
  void initState() {
    super.initState();
    _restore();
    _editing = widget.controller.config == null;
    for (final c in [_base, _model, _key]) {
      c.addListener(_onEdit);
    }
    widget.controller.addListener(_onController);
    AssistantAvatarSelection.instance.ensureLoaded();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _base.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  void _onEdit() {
    if (mounted) setState(() {});
  }

  void _onController() {
    if (!mounted || _editing) return;
    _restore();
    setState(() {});
  }

  /// 回到已保存的值（只读状态、取消编辑时）。
  void _restore() {
    final config = widget.controller.config;
    _provider = config?.provider ?? AiProvider.deepseek;
    final preset = aiPresetOf(_provider);
    _base.text = config?.baseUrl ?? preset.baseUrl;
    _model.text = config?.modelId ?? preset.modelId;
    _reasoningEffort = config?.reasoningEffort;
    _restoreKeyField();
    _tested = null;
  }

  /// 这个服务商已保存的 Key（当前选用的那条，或本机缓存的另一家）。
  String? _savedKey(AiProvider provider) {
    final config = widget.controller.config;
    if (config == null) return null;
    if (config.provider == provider) return config.apiKey;
    return config.others[provider]?.apiKey;
  }

  String? _savedHint(AiProvider provider) {
    final config = widget.controller.config;
    if (config == null) return null;
    if (config.provider == provider) return config.hint;
    return config.others[provider]?.hint;
  }

  String? get _effectiveKey {
    final keepsMask = _hasStoredKey && _key.text == _savedKeyMask;
    final value =
        (_keyEdited && !keepsMask ? _key.text : _savedKey(_provider))?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  bool get _hasStoredKey =>
      _savedKey(_provider) != null || _savedHint(_provider) != null;

  bool get _clearRequested =>
      _hasStoredKey && _keyEdited && _key.text.trim().isEmpty;

  void _restoreKeyField() {
    _keyEdited = false;
    _key.text = _hasStoredKey ? _savedKeyMask : '';
  }

  String get _signature =>
      '${_provider.name}|${_base.text.trim()}|${_model.text.trim()}|'
      '${_reasoningEffort ?? 'default'}|${_effectiveKey?.hashCode}';

  bool get _dirty {
    if (!_editing) return false;
    final config = widget.controller.config;
    if (config == null) return _key.text.trim().isNotEmpty;
    final savedBase =
        config.provider == _provider
            ? config.baseUrl
            : (config.others[_provider]?.baseUrl ??
                aiPresetOf(_provider).baseUrl);
    final savedModel =
        config.provider == _provider
            ? config.modelId
            : (config.others[_provider]?.modelId ??
                aiPresetOf(_provider).modelId);
    return _base.text.trim() != savedBase ||
        _model.text.trim() != savedModel ||
        _reasoningEffort !=
            (config.provider == _provider
                ? config.reasoningEffort
                : config.others[_provider]?.reasoningEffort) ||
        _keyEdited;
  }

  void _choose(AiProvider provider) {
    if (!_editing || provider == _provider) return;
    final config = widget.controller.config;
    final remembered =
        config?.provider == provider
            ? (config!.baseUrl, config.modelId)
            : config?.others[provider] == null
            ? null
            : (
              config!.others[provider]!.baseUrl,
              config.others[provider]!.modelId,
            );
    final preset = aiPresetOf(provider);
    setState(() {
      _provider = provider;
      _base.text = remembered?.$1 ?? preset.baseUrl;
      _model.text = remembered?.$2 ?? preset.modelId;
      _reasoningEffort =
          config?.provider == provider
              ? config?.reasoningEffort
              : config?.others[provider]?.reasoningEffort;
      _restoreKeyField();
      _advanced = provider == AiProvider.custom;
    });
  }

  Future<void> _probe() async {
    final key = _effectiveKey;
    if (key == null) {
      SuccessToastManager.showError(context, message: '请先填写这个服务商的 API Key。');
      return;
    }
    if (_base.text.trim().isEmpty || _model.text.trim().isEmpty) {
      SuccessToastManager.showError(context, message: '请填写服务地址和模型标识。');
      setState(() => _advanced = true);
      return;
    }
    final signature = _signature;
    setState(() => _busy = true);
    final label = await widget.controller.probeKey(
      apiKey: key,
      baseUrl: _base.text.trim(),
      modelId: _model.text.trim(),
      reasoningEffort: _reasoningEffort,
    );
    if (!mounted) return;
    final ok = label.startsWith('连接成功');
    setState(() {
      _busy = false;
      _tested = ok ? signature : null;
    });
    if (ok) {
      SuccessToastManager.show(context, message: '连接成功，可以保存');
    } else {
      SuccessToastManager.showError(context, message: label);
    }
  }

  Future<void> _save() async {
    if (_clearRequested) {
      await _clear();
      return;
    }
    final key = _effectiveKey;
    if (key == null || _tested != _signature) return;
    setState(() => _busy = true);
    final label = await widget.controller.saveKey(
      apiKey: key,
      baseUrl: _base.text.trim(),
      modelId: _model.text.trim(),
      reasoningEffort: _reasoningEffort,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _editing = false;
      _advanced = false;
      _restore();
    });
    SuccessToastManager.show(context, message: '已保存：$label');
  }

  Future<void> _clear() async {
    final label = aiPresetOf(_provider).label;
    final ok = await DeleteConfirmDialogManager.show(
      context,
      title: '清除 $label 的 Key？',
      message: '只清除当前服务商已保存的 API Key，其他服务商不受影响。清除后需重新填写才能使用。',
      confirmText: '清除',
      cancelText: '取消',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final result = await widget.controller.clearKey(_provider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _key.clear();
      _tested = null;
      final config = widget.controller.config;
      if (config == null) {
        _editing = true;
        _provider = AiProvider.deepseek;
        final preset = aiPresetOf(_provider);
        _base.text = preset.baseUrl;
        _model.text = preset.modelId;
        _reasoningEffort = null;
      } else if (config.provider != _provider &&
          config.others[_provider] == null) {
        // 清的是非当前选用：留在编辑态，输入框已空。
      } else {
        _editing = false;
        _advanced = false;
        _restore();
      }
      _restoreKeyField();
    });
    SuccessToastManager.show(context, message: result);
  }

  Future<void> _cancel() async {
    if (_dirty && !await _confirmDiscard()) return;
    setState(() {
      _editing = false;
      _advanced = false;
      _restore();
    });
  }

  Future<bool> _confirmDiscard() => DeleteConfirmDialogManager.show(
    context,
    title: '放弃修改？',
    message: '填写的配置还没有保存，放弃后恢复为已保存的内容。',
    confirmText: '放弃',
    cancelText: '继续编辑',
  );

  Future<void> _leave() async {
    if (_dirty && !await _confirmDiscard()) return;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.controller.config;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: AssistantVisual.bg,
        body: SafeArea(
          child: Column(
            children: [
              AssistantHeader(
                title: 'AI 配置',
                subtitle:
                    config == null
                        ? '未配置'
                        : '${aiPresetOf(config.provider).label} · ${config.statusLabel}',
                onBack: _leave,
                onHistory:
                    widget.onOpenHistory == null
                        ? null
                        : () {
                          Navigator.pop(context);
                          widget.onOpenHistory!();
                        },
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          '连接你的 AI 服务',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: AssistantVisual.ink,
                          ),
                        ),
                        _statusChip(),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '助手形象（点一下立即切换）',
                      style: TextStyle(
                        fontSize: 11,
                        color: AssistantVisual.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const AssistantAvatarPicker(),
                    const SizedBox(height: 16),
                    AssistantCard(child: _form()),
                    _storageLine(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusChip() {
    final c = widget.controller.config;
    if (c == null) {
      return const AssistantTag('未配置', tone: AssistantTagTone.amber);
    }
    final hint = c.hint == null ? '' : ' · ····${c.hint}';
    return AssistantTag(
      '${aiPresetOf(c.provider).label}$hint',
      tone: c.apiKey == null ? AssistantTagTone.amber : AssistantTagTone.green,
    );
  }

  Widget _form() {
    final preset = aiPresetOf(_provider);
    final hint = _savedHint(_provider);
    final hasSaved = _savedKey(_provider) != null;
    final tested = _tested != null && _tested == _signature;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('服务商'),
        const SizedBox(height: 8),
        SegmentedButton<AiProvider>(
          segments: [
            for (final p in aiProviderPresets)
              ButtonSegment(
                value: p.provider,
                // 窄屏上 DeepSeek 等英文名会按字母换行；禁止换行并按需缩小。
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(p.label, maxLines: 1, softWrap: false),
                ),
              ),
          ],
          selected: {_provider},
          showSelectedIcon: false,
          onSelectionChanged:
              _editing && !_busy ? (picked) => _choose(picked.single) : null,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
            textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12)),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.selected)
                      ? AssistantVisual.blueLight
                      : AssistantVisual.surface,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.selected)
                      ? AssistantVisual.primary
                      : AssistantVisual.muted,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(preset.note, style: _helpStyle),
        const SizedBox(height: 14),
        _label('API Key'),
        const SizedBox(height: 8),
        if (_editing)
          _input(
            _key,
            hint: '输入新的 API Key',
            obscure: true,
            onChanged: (_) => setState(() => _keyEdited = true),
            onTap: () {
              if (!_keyEdited && _hasStoredKey) {
                _key.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: _key.text.length,
                );
              }
            },
          )
        else
          _value(hint == null ? '未保存' : '已保存 ····$hint'),
        if (_editing && _hasStoredKey)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '保留星号沿用原 Key；输入新 Key 可替换；删除全部内容后保存可清除。',
              style: _helpStyle,
            ),
          ),
        if (_editing && hint != null && !hasSaved)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('配置尚未解锁，请重新登录；旧配置需先在原设备转换。', style: _helpStyle),
          ),
        const SizedBox(height: 14),
        _label('默认模型'),
        const SizedBox(height: 8),
        _editing ? _input(_model, hint: '填写支持图片输入的模型标识') : _value(_model.text),
        const SizedBox(height: 14),
        _label('推理强度'),
        const SizedBox(height: 8),
        if (_editing)
          DropdownButtonFormField<String>(
            key: ValueKey('reasoning-${_provider.name}'),
            initialValue: _reasoningEffort ?? '',
            isExpanded: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(aiReasoningDefaultLabel(_provider)),
              ),
              for (final effort in aiReasoningEffortsFor(_provider))
                DropdownMenuItem(
                  value: effort,
                  child: Text(aiReasoningLabel(effort)),
                ),
            ],
            onChanged:
                _busy
                    ? null
                    : (value) => setState(() {
                      _reasoningEffort = value == '' ? null : value;
                    }),
          )
        else
          _value(
            _reasoningEffort == null
                ? aiReasoningDefaultLabel(_provider)
                : aiReasoningLabel(_reasoningEffort ?? ''),
          ),
        const SizedBox(height: 6),
        Text(
          _provider == AiProvider.minimax
              ? '该服务商默认模型必须开启思考，可调整深度。模型或强度修改后需重新测试。'
              : '用于识别、牙位复核和查询；具体档位由所填模型支持，修改后需重新测试。',
          style: _helpStyle,
        ),
        const SizedBox(height: 14),
        if (_editing) ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final buttons = <Widget>[
                if (widget.controller.config != null)
                  AssistantSecondaryButton(
                    label: '取消',
                    expanded: true,
                    onPressed: _busy ? null : _cancel,
                  ),
                AssistantSecondaryButton(
                  label: _busy ? '请稍候' : (tested ? '已测试 ✓' : '测试连接'),
                  expanded: true,
                  onPressed: _busy ? null : _probe,
                ),
                AssistantPrimaryButton(
                  label: '保存',
                  onPressed:
                      _busy || (!tested && !_clearRequested) ? null : _save,
                ),
              ];
              final vertical =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(240);
              return vertical
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < buttons.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        buttons[i],
                      ],
                    ],
                  )
                  : Row(
                    children: [
                      for (var i = 0; i < buttons.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: buttons[i]),
                      ],
                    ],
                  );
            },
          ),
          if (!tested)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _clearRequested
                    ? '保存将清除当前服务商的 Key，其他服务商不受影响。'
                    : '先用当前填写的内容测试连接，成功后才能保存。',
                style: _helpStyle,
              ),
            ),
        ] else
          AssistantPrimaryButton(
            label: '编辑配置',
            onPressed: _busy ? null : () => setState(() => _editing = true),
          ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => setState(() => _advanced = !_advanced),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Text('高级：服务地址', style: _helpStyle),
                const Spacer(),
                Icon(
                  _advanced ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: AssistantVisual.muted,
                ),
              ],
            ),
          ),
        ),
        if (_advanced) ...[
          _label('服务地址'),
          const SizedBox(height: 8),
          _editing
              ? _input(_base, hint: 'https://…（OpenAI 兼容地址）')
              : _value(_base.text),
        ],
      ],
    );
  }

  Widget _storageLine() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _storageOpen = !_storageOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 14,
                    color: AssistantVisual.muted,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      '保存位置：Key 按账号加密入库，同账号设备同步后可用',
                      style: _helpStyle,
                    ),
                  ),
                  Icon(
                    _storageOpen ? Icons.expand_less : Icons.info_outline,
                    size: 16,
                    color: AssistantVisual.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_storageOpen)
            const Text(
              '会话和照片：仅当前手机\n'
              '各服务商 API Key 密文：按服务商分别加密写入 MySQL / SQLite\n'
              '切换服务商保存时不会覆盖其他服务商的 Key\n'
              '同账号其他设备同步后可读取已保存的各服务商 Key\n'
              '推理强度：按账号、数据库和服务商保存在当前手机\n'
              '解密方式：登录当前账号后自动解锁\n'
              '管理员重置密码或旧客户端改密后，可能需要重新配置 Key',
              style: _helpStyle,
            ),
        ],
      ),
    );
  }

  static const _helpStyle = TextStyle(
    fontSize: 10,
    height: 1.7,
    color: AssistantVisual.muted,
  );

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AssistantVisual.ink,
    ),
  );

  Widget _value(String text) => Text(
    text.isEmpty ? '未填写' : text,
    style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
  );

  Widget _input(
    TextEditingController controller, {
    required String hint,
    bool obscure = false,
    ValueChanged<String>? onChanged,
    VoidCallback? onTap,
  }) {
    return TextField(
      controller: controller,
      enabled: !_busy,
      onChanged: onChanged,
      onTap: onTap,
      obscureText: obscure,
      obscuringCharacter: '*',
      style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 11, color: AssistantVisual.muted),
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AssistantVisual.previewLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AssistantVisual.primary),
        ),
      ),
    );
  }
}
