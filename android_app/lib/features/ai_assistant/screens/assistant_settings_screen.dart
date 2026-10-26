import 'package:flutter/material.dart';

import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../ai_assistant_controller.dart';
import '../services/ai_responses.dart';
import '../widgets/assistant_avatar.dart';
import '../widgets/assistant_chrome.dart';
import '../widgets/assistant_visual.dart';

/// AI 配置：选服务商 → Key → 测试/保存 → 高级（地址、模型）。
/// 保存后只读，点“编辑”才能改；必须用当前填写的值测试连接成功才能保存。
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
  bool _editing = false;
  bool _advanced = false;
  bool _busy = false;
  bool _storageOpen = false;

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
    _key.clear();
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
    final typed = _key.text.trim();
    if (typed.isNotEmpty) return typed;
    final saved = _savedKey(_provider)?.trim();
    return saved == null || saved.isEmpty ? null : saved;
  }

  String get _signature =>
      '${_provider.name}|${_base.text.trim()}|${_model.text.trim()}|'
      '${_effectiveKey?.hashCode}';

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
        _key.text.trim().isNotEmpty;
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
      _key.clear();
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
    final key = _effectiveKey;
    if (key == null || _tested != _signature) return;
    setState(() => _busy = true);
    final label = await widget.controller.saveKey(
      apiKey: key,
      baseUrl: _base.text.trim(),
      modelId: _model.text.trim(),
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
      } else if (config.provider != _provider &&
          config.others[_provider] == null) {
        // 清的是非当前选用：留在编辑态，输入框已空。
      } else {
        _editing = false;
        _advanced = false;
        _restore();
      }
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
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '连接你的 AI 服务',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: AssistantVisual.ink,
                            ),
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
              _editing ? (picked) => _choose(picked.single) : null,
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
            hint: hasSaved ? '已保存 ····$hint，留空沿用' : '输入后加密保存',
            obscure: true,
          )
        else
          _value(hint == null ? '未保存' : '已保存 ····$hint'),
        if (_editing && hint != null && !hasSaved)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('配置尚未解锁，请重新登录；旧配置需先在原设备转换。', style: _helpStyle),
          ),
        const SizedBox(height: 14),
        if (_editing) ...[
          Row(
            children: [
              if (widget.controller.config != null) ...[
                Expanded(
                  child: AssistantSecondaryButton(
                    label: '取消',
                    expanded: true,
                    onPressed: _busy ? null : _cancel,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: AssistantSecondaryButton(
                  label: _busy ? '请稍候' : (tested ? '已测试 ✓' : '测试连接'),
                  expanded: true,
                  onPressed: _busy ? null : _probe,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AssistantPrimaryButton(
                  label: '保存',
                  onPressed: _busy || !tested ? null : _save,
                ),
              ),
            ],
          ),
          if (hasSaved) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy ? null : _clear,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFC62828),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('清除此服务商 Key'),
              ),
            ),
          ],
          if (!tested)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('先用当前填写的内容测试连接，成功后才能保存。', style: _helpStyle),
            ),
        ] else
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (hasSaved)
                TextButton(
                  onPressed: _busy ? null : _clear,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFC62828),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('清除'),
                ),
              AssistantSecondaryButton(
                label: '编辑',
                icon: Icons.edit_outlined,
                onPressed: () => setState(() => _editing = true),
              ),
            ],
          ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => setState(() => _advanced = !_advanced),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Text('高级：服务地址、模型标识', style: _helpStyle),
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
          const SizedBox(height: 12),
          _label('模型标识'),
          const SizedBox(height: 8),
          _editing ? _input(_model, hint: '支持图片输入的模型') : _value(_model.text),
          if (_provider == AiProvider.minimax)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('思考深度 medium；识别等待上限 5 分钟。', style: _helpStyle),
            ),
          if (_provider == AiProvider.doubao)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '默认关思考求快；识别等待上限 5 分钟。Key 在方舟「API Key 管理」创建。',
                style: _helpStyle,
              ),
            ),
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
  }) {
    return TextField(
      controller: controller,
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
