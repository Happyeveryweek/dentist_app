import 'dart:io';
import 'dart:typed_data';
import '../services/patient_row_duplicates.dart';
import '../widgets/patient_row_duplicate_card.dart';
import '../widgets/duplicate_notice_card.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../widgets/app_color_icon.dart';
import '../services/entry_start_review.dart';
import '../widgets/entry_start_review_card.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../providers/appointments_provider.dart';
import '../../../providers/financial_provider.dart';
import '../../../providers/material_provider.dart';
import '../../../providers/patient_provider.dart';
import '../../../providers/purchase_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../theme/app_theme.dart';
import '../../purchases/widgets/purchase_ui_style.dart';
import '../../../widgets/toast_manager.dart';
import '../ai_assistant_controller.dart';
import '../ai_rules.dart';
import '../services/ai_query_executor.dart';
import '../services/ai_session_store.dart';
import '../services/image_upload_queue.dart';
import '../services/ai_settings_repository.dart';
import '../services/ai_responses.dart';
import '../services/record_workflow.dart';
import '../services/patient_draft_edit.dart';
import '../services/patient_phone_rules.dart';
import '../widgets/patient_edit_sheet.dart';
import '../widgets/appointment_book_editor.dart';
import '../widgets/appointment_patient_link.dart';
import '../widgets/draft_patient_search_sheet.dart';
import '../widgets/assistant_avatar.dart';
import '../widgets/assistant_chrome.dart';
import '../widgets/assistant_visual.dart';
import '../widgets/assistant_working.dart';
import '../widgets/chat_image_message.dart';
import '../widgets/tooth_adjust_sheet.dart';
import '../../patients/models/dental_chart_data.dart';
import '../widgets/compact_dental_chart.dart';
import '../widgets/draft_detail_view.dart';
import '../widgets/field_choice_tag.dart';
import '../widgets/query_result_cards.dart';
import '../widgets/record_correction_status.dart';
import '../widgets/submit_receipt.dart';
import 'assistant_settings_screen.dart';

export '../widgets/field_choice_tag.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, required this.controller});

  final AiAssistantController controller;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _scopes = <AiScope>{};
  bool _history = false;
  final _historySearch = TextEditingController();
  String _historyFilter = '全部';
  bool _preferDraft = true;
  bool _viewConversation = false;
  AiSessionMode _picked = AiSessionMode.query;

  /// 正在填写“补充”的记录（groupKey → 输入框）。
  final _corrections = <String, TextEditingController>{};

  /// 展开了“已有牙位记录”的牙位条目 id。
  final _expandedTeeth = <String>{};

  /// 草稿页的滚动；单条补充时用来把那条记录固定在视口原位。
  final _reviewScroll = ScrollController();

  /// 每条记录卡片的稳定 key（按 recordKeyOf）。
  final _cardKeys = <String, GlobalKey>{};
  String? _anchorKey;
  double? _anchorTop;

  GlobalKey _cardKey(String recordKey) =>
      _cardKeys.putIfAbsent(recordKey, () => GlobalKey(debugLabel: recordKey));

  AiAssistantController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_rebuild);
    AssistantAvatarSelection.instance.ensureLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) => _attach());
  }

  @override
  void dispose() {
    controller.removeListener(_rebuild);
    _input.dispose();
    _historySearch.dispose();
    _reviewScroll.dispose();
    for (final input in _corrections.values) {
      input.dispose();
    }
    super.dispose();
  }

  void _rebuild() {
    if (!mounted) return;
    setState(() {});
    if (_anchorKey != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreAnchor());
    }
  }

  double? _cardTop(String key) {
    if (!_reviewScroll.hasClients) return null;
    final box = _cardKeys[key]?.currentContext?.findRenderObject();
    final viewport =
        _reviewScroll.position.context.notificationContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || viewport is! RenderBox) {
      return null;
    }
    return box.localToGlobal(Offset.zero, ancestor: viewport).dy;
  }

  /// 草稿重建、上方插入消息后，把滚动位置补回去，让被修改的记录留在原处。
  void _restoreAnchor() {
    final before = _anchorTop;
    final key = _anchorKey;
    if (!mounted || key == null || before == null) return;
    if (!_reviewScroll.hasClients) return;
    var after = _cardTop(key);
    final moved = controller.lastCorrectedRecord;
    if (after == null && moved != null) after = _cardTop(moved);
    if (after == null) return;
    final position = _reviewScroll.position;
    final next = anchoredScrollOffset(
      current: position.pixels,
      cardTopBefore: before,
      cardTopAfter: after,
      min: position.minScrollExtent,
      max: position.maxScrollExtent,
    );
    if ((next - position.pixels).abs() > 0.5) _reviewScroll.jumpTo(next);
  }

  /// 单条补充：处理期间和结束后都保持这条记录在视口里的位置，不跳到顶部或底部。
  Future<void> _anchored(String recordKey, Future<void> Function() run) async {
    _anchorKey = recordKey;
    _anchorTop = _cardTop(recordKey);
    try {
      await run();
    } finally {
      if (mounted) {
        _anchorKey = controller.lastCorrectedRecord ?? recordKey;
        // 收键盘、状态行变化可能跨两帧才稳定，连续补两帧再放开。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _restoreAnchor();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _restoreAnchor();
            _anchorKey = null;
            _anchorTop = null;
          });
          WidgetsBinding.instance.scheduleFrame();
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    }
  }

  Future<void> _attach() async {
    final user = context.read<UserProvider>().currentUser;
    final id = user?.id;
    if (user == null || id == null) return;
    final session = context.read<PatientProvider>().protocolSession;
    await controller.attach(
      ClinicActor(userId: id, role: user.role, doctor: user.doctor),
      session,
    );
    // 首页“最近对话”用本机历史。
    await controller.openHistory();
  }

  Future<void> _refreshClinic() async {
    context.read<PatientProvider>().invalidateReplicaCaches();
    final financial = context.read<FinancialProvider>();
    financial.clearCache();
    financial.markFinancialsNeedRefresh();
    final purchase = context.read<PurchaseProvider>();
    purchase.clearCache();
    purchase.markPurchasesNeedRefresh();
    context.read<MaterialProvider>().markMaterialsNeedRefresh();
    context.read<AppointmentsProvider>().invalidateReplicaCaches();
  }

  @override
  Widget build(BuildContext context) {
    final document = controller.document;
    final pane = _pane(document);
    return PopScope(
      canPop: pane == _Pane.setup && !_history,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back(pane);
      },
      child: Scaffold(
        backgroundColor: AssistantVisual.bg,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              _header(pane, document),
              // 进度条位置常驻 2px，忙/闲切换时下面的列表不会上下错动。
              if (document != null && document.mode != AiSessionMode.query)
                SizedBox(
                  height: 2,
                  child:
                      controller.busy
                          ? const LinearProgressIndicator(minHeight: 2)
                          : null,
                )
              else if (controller.busy && document?.mode != AiSessionMode.query)
                const LinearProgressIndicator(minHeight: 2),
              if (controller.busy &&
                  controller.activity != null &&
                  document?.mode == AiSessionMode.query)
                Column(
                  children: [
                    const LinearProgressIndicator(minHeight: 2),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      child: Text(
                        controller.activity!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AssistantVisual.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              if (_showsStrip(pane, document)) _scopeStrip(document!),
              Expanded(child: _body(pane, document)),
              if (_showsComposer(pane) &&
                  document?.entryCompleted != true &&
                  !_viewConversation)
                _composer(document),
            ],
          ),
        ),
      ),
    );
  }

  void _back(_Pane pane) {
    if (pane == _Pane.history) {
      setState(() => _history = false);
    } else if (pane != _Pane.setup) {
      _openSetup();
    } else {
      Navigator.pop(context);
    }
  }

  _Pane _pane(AiSessionDocument? document) {
    if (_history) return _Pane.history;
    if (document == null || controller.showSetup) return _Pane.setup;
    if (document.mode == AiSessionMode.query) return _Pane.query;
    if (entryStartReview(document) != null) return _Pane.upload;
    // 逐条录入保持草稿页；全部录入或主动查看结果可查看含失败项的摘要。
    if (!_preferDraft && !controller.busy && document.results.isNotEmpty) {
      return _Pane.result;
    }
    if (document.draft != null) return _Pane.review;
    return _Pane.upload;
  }

  bool _showsStrip(_Pane pane, AiSessionDocument? document) {
    return document != null &&
        (pane == _Pane.upload || pane == _Pane.review || pane == _Pane.query);
  }

  bool _showsComposer(_Pane pane) {
    return pane == _Pane.upload || pane == _Pane.review || pane == _Pane.query;
  }

  Widget _header(_Pane pane, AiSessionDocument? document) {
    final purchase = document?.mode == AiSessionMode.purchase;
    final title = switch (pane) {
      _Pane.history => '历史对话',
      _Pane.setup => '新建对话',
      _Pane.query => 'AI 查询助手',
      _Pane.result => '录入结果',
      _ => 'AI 录入助手',
    };
    final subtitle = switch (pane) {
      _Pane.history => '仅保存在本机 · ${controller.history.length} 段',
      _Pane.setup => '选择本次录入内容',
      _Pane.query => '这个对话只查不改',
      _Pane.result => '当前会话回执',
      _Pane.upload => purchase ? '采购单 · 核对后才录入' : '就诊表 · 核对后才录入',
      _Pane.review => purchase ? '采购单 · 草稿核对' : '就诊表 · 草稿核对',
    };
    final chat =
        pane == _Pane.upload || pane == _Pane.review || pane == _Pane.query;
    final online = aiConnectionOnline(controller.config);
    return AssistantHeader(
      // 对话页标题用本次对话名（首条提问或按模式命名），副标题只放连接状态。
      title: chat && document != null ? _sessionName(document) : title,
      subtitle: chat ? null : subtitle,
      status:
          chat
              ? AssistantConnectionStatus(
                label: aiConnectionLabel(controller.config),
                online: online,
              )
              : null,
      modeChip: chat && document != null ? _modeChip(document) : null,
      avatar:
          pane == _Pane.upload || pane == _Pane.review || pane == _Pane.query,
      onBack: () => _back(pane),
      onHistory: _openHistory,
      onSettings: _openSettings,
    );
  }

  Widget _body(_Pane pane, AiSessionDocument? document) {
    return switch (pane) {
      _Pane.history => _historyList(),
      _Pane.setup => _setup(),
      _Pane.upload => _upload(document!),
      _Pane.review => _review(document!),
      _Pane.query => _query(document!),
      _Pane.result => _result(document!),
    };
  }

  Widget _setup() {
    final patient = _picked == AiSessionMode.patient;
    final purchase = _picked == AiSessionMode.purchase;
    final recent = controller.history.take(2).toList();
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              _hero(),
              _sectionHead('新建对话'),
              _modeCard(
                title: '患者相关',
                subtitle: '就诊本录患者／财务，预约本单独录预约',
                icon: AppColorIconKind.patients,
                tint: const Color(0xFFE8F1FF),
                badge: ('最常用', AssistantTagTone.blue),
                selected: patient,
                onTap: () => _pickMode(AiSessionMode.patient),
              ),
              if (patient) _scopePanel(),
              _modeCard(
                title: '采购信息',
                subtitle: '采购单 → 材料、数量、单价草稿',
                icon: AppColorIconKind.purchase,
                tint: const Color(0xFFFFF3E2),
                selected: purchase,
                onTap: () => _pickMode(AiSessionMode.purchase),
              ),
              _modeCard(
                title: '只读查询',
                subtitle: '问预约、收费、采购，只查不改',
                icon: AppColorIconKind.query,
                tint: AssistantVisual.greenLight,
                badge: ('不写入', AssistantTagTone.gray),
                selected: !patient && !purchase,
                onTap: () => _pickMode(AiSessionMode.query),
              ),
              if (recent.isNotEmpty) ...[
                _sectionHead('最近对话', action: '全部', onAction: _openHistory),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: _softCard(),
                  child: Column(
                    children: [
                      for (final (i, item) in recent.indexed)
                        _recentRow(item, last: i == recent.length - 1),
                    ],
                  ),
                ),
              ],
              if (controller.banner != null) ...[
                const SizedBox(height: 10),
                AssistantNotice(controller.banner!),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: _bigButton(
            label:
                purchase
                    ? '开始「采购信息」对话'
                    : patient
                    ? '开始「${entryBookLabel(AiSessionMode.patient, _scopes)}」对话'
                    : '开始只读查询',
            sub:
                patient
                    ? '当前：${_scopes.map(_scopeName).join('、')}'
                    : purchase
                    ? '下一步上传采购单'
                    : '查询模式不能新增、更新或删除数据',
            onPressed:
                controller.busy || controller.checkingOnline ? null : _start,
          ),
        ),
      ],
    );
  }

  BoxDecoration _softCard() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    boxShadow: const [
      BoxShadow(color: Color(0x0F142850), blurRadius: 6, offset: Offset(0, 1)),
    ],
  );

  Widget _hero() {
    final hour = DateTime.now().hour;
    final hello =
        hour < 11
            ? '上午好'
            : hour < 13
            ? '中午好'
            : hour < 18
            ? '下午好'
            : '晚上好';
    return Container(
      height: 156,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A73E8), Color(0xFF4F8FF0), Color(0xFF7FB0F6)],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(
            right: -4,
            bottom: -10,
            child: AssistantAvatarImage(size: 128),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 130, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hello,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                const Text(
                  '这次，想让助手\n帮你整理什么？',
                  style: TextStyle(
                    fontSize: 19,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                const Text(
                  '拍照或选图，我来识别并生成草稿，确认后才会写入。',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHead(String title, {String? action, VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AssistantVisual.ink,
              ),
            ),
          ),
          if (action != null)
            InkWell(
              onTap: onAction,
              child: Text(
                '$action ›',
                style: const TextStyle(
                  fontSize: 12,
                  color: AssistantVisual.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modeChip(AiSessionDocument document) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AssistantVisual.entryColor(
        document.mode,
        document.scopes,
      ).withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      _modeName(document),
      style: TextStyle(
        fontSize: 11,
        color: AssistantVisual.entryColor(document.mode, document.scopes),
      ),
    ),
  );

  Widget _bigButton({
    required String label,
    String? sub,
    required VoidCallback? onPressed,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.add, size: 18),
            label: Text(
              label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AssistantVisual.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              sub,
              style: const TextStyle(
                fontSize: 10,
                color: AssistantVisual.muted,
              ),
            ),
          ),
      ],
    );
  }

  Widget _scopePanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final scope in AiScope.values) ...[
                Expanded(child: _scopeChip(scope)),
                if (scope != AiScope.finance) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '默认勾选患者和财务，可按需取消。财务空白不新增收费；本子与库中同日财务都为空，也会结合资料和牙位判重。预约须单独选择并拍摄预约本；全部取消为只读查询。',
            style: TextStyle(
              fontSize: 10,
              height: 1.7,
              color: AssistantVisual.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _scopeChip(AiScope scope) {
    final selected = _scopes.contains(scope);
    return Material(
      color: selected ? AssistantVisual.blueLight : AssistantVisual.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color:
              selected ? AssistantVisual.selectionBorder : AssistantVisual.line,
        ),
      ),
      child: InkWell(
        onTap: () => _toggleScope(scope),
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 38,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(
                    Icons.check,
                    size: 14,
                    color: AssistantVisual.primary,
                  ),
                  const SizedBox(width: 3),
                ],
                Text(
                  _scopeName(scope),
                  style: TextStyle(
                    fontSize: 12,
                    color:
                        selected
                            ? AssistantVisual.primary
                            : AssistantVisual.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeCard({
    required String title,
    required String subtitle,
    required AppColorIconKind icon,
    required Color tint,
    required bool selected,
    required VoidCallback onTap,
    (String, AssistantTagTone)? badge,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? const Color(0xFFF3F8FF) : Colors.white,
        elevation: selected ? 0 : 0.6,
        shadowColor: const Color(0x22142850),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? AssistantVisual.primary : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: tint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(child: AppColorIcon(kind: icon, size: 23)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AssistantVisual.ink,
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 6),
                            AssistantTag(badge.$1, tone: badge.$2),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: AssistantVisual.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.chevron_right,
                  size: 20,
                  color:
                      selected
                          ? AssistantVisual.primary
                          : AssistantVisual.quiet,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _recentRow(AiSessionDocument item, {required bool last}) {
    final status = _sessionStatus(item);
    return InkWell(
      onTap: () => _resumeSession(item),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border:
              last
                  ? null
                  : const Border(bottom: BorderSide(color: Color(0xFFF0F2F6))),
        ),
        child: Row(
          children: [
            _modeIcon(item, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _sessionName(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AssistantVisual.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_modeName(item)} · ${_sessionStamp(item) ?? ''}',
                    style: TextStyle(
                      fontSize: 11,
                      color: AssistantVisual.entryColor(item.mode, item.scopes),
                    ),
                  ),
                ],
              ),
            ),
            AssistantTag(status.$1, tone: status.$2),
          ],
        ),
      ),
    );
  }

  Widget _modeIcon(AiSessionDocument item, {double size = 36}) {
    final color = AssistantVisual.entryColor(item.mode, item.scopes);
    final tint = color.withValues(alpha: 0.1);
    final icon =
        item.mode == AiSessionMode.query
            ? Icons.search
            : item.mode == AiSessionMode.purchase
            ? Icons.inventory_2_outlined
            : isAppointmentBook(item.scopes)
            ? Icons.event_outlined
            : item.scopes.length == 2
            ? Icons.library_books_outlined
            : item.scopes.contains(AiScope.finance)
            ? Icons.payments_outlined
            : Icons.people_outline;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.5, color: color),
    );
  }

  String _modeName(AiSessionDocument item) =>
      entryBookLabel(item.mode, item.scopes);

  /// 会话状态（只用本机会话里已有的数据）。
  (String, AssistantTagTone) _sessionStatus(AiSessionDocument item) =>
      switch (sessionStatusOf(
        item,
        running:
            controller.busy && controller.document?.sessionId == item.sessionId,
      )) {
        AiSessionStatus.running => ('进行中', AssistantTagTone.blue),
        AiSessionStatus.failed => ('失败', AssistantTagTone.red),
        AiSessionStatus.readOnly => ('只读', AssistantTagTone.gray),
        AiSessionStatus.partial => ('部分录入', AssistantTagTone.amber),
        AiSessionStatus.written => ('已录入', AssistantTagTone.green),
        AiSessionStatus.waitingUpload => ('待上传', AssistantTagTone.blue),
        AiSessionStatus.waitingReview => ('待核对', AssistantTagTone.amber),
      };

  Future<void> _resumeSession(AiSessionDocument item) async {
    await controller.resume(item.sessionId);
    if (!mounted) return;
    setState(() {
      _history = false;
      _preferDraft = true;
      _viewConversation = item.results.isNotEmpty;
    });
  }

  static const _historyFilters = [
    '全部',
    '进行中',
    '待上传',
    '待核对',
    '部分录入',
    '已录入',
    '失败',
    '只读',
  ];

  bool _matchesSearch(AiSessionDocument item, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    if (_sessionName(item).toLowerCase().contains(q)) return true;
    if ((_sessionStamp(item) ?? '').contains(q)) return true;
    if (_modeName(item).contains(q)) return true;
    for (final line in item.messages) {
      if (line.role == 'user' && line.text.toLowerCase().contains(q)) {
        return true;
      }
    }
    for (final draftItem in item.draft?.items ?? const <DraftItem>[]) {
      for (final key in const ['name', 'materialName', 'item', 'supplier']) {
        final value = draftItem.fields[key]?.toString().toLowerCase();
        if (value != null && value.contains(q)) return true;
      }
    }
    return false;
  }

  String _dayLabel(DateTime? at) {
    if (at == null) return '更早';
    final local = at.toLocal();
    final today = DateTime.now();
    final day = DateTime(local.year, local.month, local.day);
    final diff = DateTime(today.year, today.month, today.day).difference(day);
    if (diff.inDays == 0) return '今天';
    if (diff.inDays == 1) return '昨天';
    return _day(day);
  }

  Widget _historyList() {
    final query = _historySearch.text.trim();
    final searched = [
      for (final item in controller.history)
        if (_matchesSearch(item, query)) item,
    ];
    final counts = <String, int>{'全部': searched.length};
    for (final item in searched) {
      final label = _sessionStatus(item).$1;
      counts[label] = (counts[label] ?? 0) + 1;
    }
    final shown = [
      for (final item in searched)
        if (_historyFilter == '全部' || _sessionStatus(item).$1 == _historyFilter)
          item,
    ];
    final rows = <Widget>[];
    String? lastDay;
    for (final item in shown) {
      final day = _dayLabel(item.savedAt);
      if (day != lastDay) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
            child: Text(
              day,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AssistantVisual.quiet,
              ),
            ),
          ),
        );
        lastDay = day;
      }
      rows.add(_historyCard(item));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _historySearch,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              hintText: '搜索提问、日期、患者或材料',
              hintStyle: const TextStyle(
                fontSize: 13,
                color: AssistantVisual.quiet,
              ),
              prefixIcon: const Icon(
                Icons.search,
                size: 18,
                color: AssistantVisual.quiet,
              ),
              suffixIcon:
                  query.isEmpty
                      ? null
                      : IconButton(
                        tooltip: '清除搜索',
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setState(() => _historySearch.clear()),
                      ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            children: [
              for (final filter in _historyFilters)
                if (filter == '全部' || (counts[filter] ?? 0) > 0)
                  _filterPill(filter, counts[filter] ?? 0),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              if (controller.history.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text(
                      '还没有历史对话。',
                      style: TextStyle(
                        fontSize: 12,
                        color: AssistantVisual.muted,
                      ),
                    ),
                  ),
                )
              else if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text(
                      '没有符合条件的对话。',
                      style: TextStyle(
                        fontSize: 12,
                        color: AssistantVisual.muted,
                      ),
                    ),
                  ),
                ),
              ...rows,
              const SizedBox(height: 6),
              const AssistantNotice('对话只保存在本机。关闭对话会保留草稿，打开历史不会重复录入。左滑可删除。'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Row(
            children: [
              if (controller.history.isNotEmpty) ...[
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: _confirmClearHistory,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC2410C),
                        side: const BorderSide(color: Color(0xFFF3D3C8)),
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text('清空全部'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _openSetup,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('新建对话'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AssistantVisual.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterPill(String label, int count) {
    final on = _historyFilter == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? AssistantVisual.ink : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _historyFilter = label),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              '$label $count',
              style: TextStyle(
                fontSize: 12,
                color: on ? Colors.white : AssistantVisual.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _historyCard(AiSessionDocument item) {
    final title = _sessionName(item);
    final stamp = _sessionStamp(item);
    final status = _sessionStatus(item);
    final draft = item.draft;
    final detail = <String>[_modeName(item)];
    if (draft != null && item.mode == AiSessionMode.patient) {
      final patients = draft.items.where((i) => i.kind == 'patient').length;
      final charges = draft.items.where((i) => i.kind == 'charge').length;
      final appointments =
          draft.items.where((i) => i.kind == 'appointment').length;
      detail.add(
        isAppointmentBook(item.scopes)
            ? '$appointments 条预约'
            : '$patients 位患者 · 收费 $charges',
      );
    } else if (draft != null && item.mode == AiSessionMode.purchase) {
      final lines = draft.items.where((i) => i.kind == 'material').length;
      detail.add('$lines 项材料');
    }
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 0.6,
      shadowColor: const Color(0x22142850),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _resumeSession(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _modeIcon(item, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AssistantVisual.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AssistantTag(status.$1, tone: status.$2),
                  const SizedBox(width: 6),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 7, right: 6),
                child: Text(
                  detail.join(' · '),
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AssistantVisual.entryColor(item.mode, item.scopes),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      stamp ?? '',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AssistantVisual.quiet,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _confirmDeleteHistory(item, title),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFC2410C),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('删除', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('history-${item.sessionId}'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) async {
          await _confirmDeleteHistory(item, title);
          // 列表由 controller.history 驱动，删除成功后自然消失。
          return false;
        },
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          decoration: BoxDecoration(
            color: const Color(0xFFEF4444),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Text(
            '删除',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ),
        child: card,
      ),
    );
  }

  /// 会话名：取第一条用户提问（约 20 字），没有提问时用模式名。
  String _sessionName(AiSessionDocument item) {
    for (final line in item.messages) {
      if (line.role != 'user') continue;
      final text = line.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      return text.length > 20 ? '${text.substring(0, 20)}…' : text;
    }
    return sessionFallbackName(item.mode, item.anchorDate);
  }

  String? _sessionStamp(AiSessionDocument item) {
    final at = item.savedAt?.toLocal();
    if (at == null) return null;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}';
  }

  Future<bool> _confirm(
    String title,
    String body,
    String action, {
    String? itemName,
  }) {
    return ModernDeleteDialogManager.show(
      context,
      title: title,
      message: body,
      confirmText: action,
      itemName: itemName,
      itemType: '对话',
      icon: Icons.delete_outline,
    );
  }

  Future<void> _confirmDeleteHistory(
    AiSessionDocument item,
    String title,
  ) async {
    final stamp = _sessionStamp(item);
    if (!await _confirm(
      '删除这段对话？',
      '将删除这段${stamp == null ? '' : ' $stamp 的'}本机对话记录和草稿，不影响已经录入或同步的业务数据。',
      '删除',
      itemName: title,
    )) {
      return;
    }
    final error = await controller.deleteHistory(item.sessionId);
    if (!mounted) return;
    if (error != null) {
      SuccessToastManager.showError(context, message: error);
    } else {
      DeleteSuccessToastManager.show(context, message: '已删除对话。');
    }
  }

  Future<void> _confirmClearHistory() async {
    if (!await _confirm(
      '清空全部历史对话？',
      '将删除本机保存的全部 AI 对话和草稿，不影响已经录入或同步的业务数据。',
      '清空',
    )) {
      return;
    }
    final skipped = await controller.clearHistory();
    if (!mounted) return;
    DeleteSuccessToastManager.show(
      context,
      message: skipped == 0 ? '已清空历史对话。' : '已清空，$skipped 个正在保存的会话保留。',
    );
  }

  Widget _upload(AiSessionDocument document) {
    final purchase = document.mode == AiSessionMode.purchase;
    final startReview = entryStartReview(document);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 20),
      children: [
        Text(
          '本次对话 · ${_day(document.anchorDate)}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 9, color: AssistantVisual.quiet),
        ),
        const SizedBox(height: 17),
        ..._messages(document),
        if (startReview != null)
          EntryStartReviewCard(
            key: ValueKey(
              '${document.sessionId}:${document.startName}:${document.startRowIndex}:${document.startImageId}',
            ),
            review: startReview,
            imageIds: document.images.map((image) => image.id).toList(),
            appointment: isAppointmentBook(document.scopes),
            busy: controller.busy,
            onSource:
                (row) => _openSourceImage('${row.imageId} 第 ${row.rowIndex} 行'),
            onConfirm: controller.chooseStart,
          ),
        _uploadZone(purchase),
        if (controller.unsentImages(document).isNotEmpty ||
            controller.uploads.isNotEmpty) ...[
          Text(
            controller.preparingImages
                ? '正在处理图片 · ${controller.uploadDone}/${controller.uploadTotal}'
                : '待发送图片 · ${controller.unsentImages(document).length} 张 · 点发送开始识别',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AssistantVisual.ink,
            ),
          ),
          if (controller.preparingImages && controller.uploadTotal > 1) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(
              key: const ValueKey('upload-progress'),
              value: controller.uploadDone / controller.uploadTotal,
              minHeight: 3,
              color: AssistantVisual.primary,
              backgroundColor: AssistantVisual.line,
            ),
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < document.images.length; i++)
                if (controller
                    .unsentImages(document)
                    .contains(document.images[i]))
                  _PaperThumb(
                    controller: controller,
                    document: document,
                    image: document.images[i],
                    index: i,
                    onOpen: () => _previewImage(document, document.images[i]),
                    onRemove:
                        () => controller.removeImage(document.images[i].id),
                    onMoveEarlier:
                        i == 0
                            ? null
                            : () =>
                                controller.moveImage(document.images[i].id, -1),
                  ),
              for (final upload in controller.uploads)
                _UploadTile(
                  key: ValueKey('upload-${upload.id}'),
                  upload: upload,
                  onDismiss: () => controller.dismissUpload(upload.id),
                ),
            ],
          ),
        ],
        _rangeBox(document),
        if (controller.banner != null) AssistantNotice(controller.banner!),
        const Text(
          '照片会发送给所配置的 AI 服务识别。Key 不会进入聊天或日志。',
          style: TextStyle(
            fontSize: 9,
            height: 1.8,
            color: AssistantVisual.quiet,
          ),
        ),
      ],
    );
  }

  Widget _uploadZone(bool purchase) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 14),
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      decoration: BoxDecoration(
        color: AssistantVisual.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AssistantVisual.borderStrong),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.upload_outlined,
            color: AssistantVisual.primary,
            size: 34,
          ),
          const SizedBox(height: 10),
          Text(
            purchase ? '拍一张，或选择多张采购单' : '拍一张，或选择多张纸表',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AssistantVisual.ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '推荐带表头的完整页 · 可连续拍多张后一起发送',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              height: 1.9,
              color: AssistantVisual.muted,
            ),
          ),
          const SizedBox(height: 17),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              AssistantSecondaryButton(
                label: '拍照',
                icon: Icons.photo_camera_outlined,
                onPressed: _uploadLocked ? null : _capture,
              ),
              AssistantSecondaryButton(
                label: '选择图片',
                icon: Icons.image_outlined,
                onPressed: _uploadLocked ? null : () => _pick(FileType.image),
              ),
              AssistantSecondaryButton(
                label: '选择文件',
                icon: Icons.folder_open_outlined,
                onPressed: _uploadLocked ? null : () => _pick(FileType.custom),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rangeBox(AiSessionDocument document) {
    final purchase = document.mode == AiSessionMode.purchase;
    final strong =
        purchase
            ? (document.purchaseDate ?? '从单头识别')
            : document.allDates
            ? '全部日期'
            : document.explicitStart != null
            ? VisitScope(
              anchorDate: document.anchorDate,
              explicitStart: document.explicitStart,
              explicitEnd: document.explicitEnd,
            ).label
            : '今天 · ${_day(document.anchorDate)}';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AssistantVisual.surface,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                purchase ? '采购日期' : '处理范围',
                style: const TextStyle(
                  fontSize: 11,
                  color: AssistantVisual.ink,
                ),
              ),
              const Spacer(),
              Text(
                strong,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AssistantVisual.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            purchase
                ? '日期、供应商不在照片里时，可以补一张单头，或在聊天中说明。'
                : isAppointmentBook(document.scopes)
                ? '默认识别整页所有日期。疑似重复单独核对，其余预约确认后录入；也可在对话中明确指定预约日期范围。'
                : '可按姓名、行号或两者指定起点，包含本行及后续日期；同时说明日期则取交集。起点不明确时请对照原图确认。',
            style: const TextStyle(
              fontSize: 10,
              height: 1.9,
              color: AssistantVisual.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _review(AiSessionDocument document) {
    final draft = document.draft;
    if (draft == null) return const SizedBox.shrink();
    if (document.entryCompleted || _viewConversation) {
      return ListView(
        controller: _reviewScroll,
        padding: const EdgeInsets.fromLTRB(14, 15, 14, 20),
        children: [
          AssistantNotice(
            document.entryCompleted
                ? '本次录入已结束，此会话仅供查看。如需录入新内容，请新建会话。'
                : '当前查看完整会话，还有未完成项，可返回继续处理。',
            icon: Icons.lock_outline,
          ),
          const SizedBox(height: 16),
          ..._messages(document),
          if (document.images.isNotEmpty &&
              !document.messages.any((line) => line.role == aiImagesRole))
            ChatImageMessage(
              images: document.images,
              load: (image) => controller.store.readImage(document, image),
            ),
          const SizedBox(height: 16),
          Text(
            document.entryCompleted ? '最终确认内容（只读）' : '当前核对内容（只读）',
            style: AssistantVisual.detailLabel,
          ),
          for (final head in draft.items.where(isRecordHead))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child:
                  isAppointmentBook(document.scopes)
                      ? _appointmentCard(document, draft, head, readOnly: true)
                      : DraftDetailView(
                        items: recordItems(draft, head.groupKey ?? head.id),
                        rowOffsets: rowDisplayOffsets(document.rows),
                        showDebug: false,
                      ),
            ),
          AssistantSecondaryButton(
            label: '查看录入结果',
            expanded: true,
            onPressed: () => setState(() => _preferDraft = false),
          ),
          if (!document.entryCompleted)
            AssistantSecondaryButton(
              label: '继续处理未完成项',
              expanded: true,
              onPressed: () => setState(() => _viewConversation = false),
            ),
          const SizedBox(height: 12),
          AssistantPrimaryButton(label: '新建对话', onPressed: _openSetup),
        ],
      );
    }
    final purchase = draft.mode == AiSessionMode.purchase;
    return ListView(
      controller: _reviewScroll,
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 20),
      children: [
        Text(
          purchase
              ? '采购单 · ${_day(document.anchorDate)}'
              : '本次范围 · ${draft.rangeLabel.isEmpty ? _day(document.anchorDate) : draft.rangeLabel}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 9, color: AssistantVisual.quiet),
        ),
        const SizedBox(height: 17),
        ..._messages(document, draftView: true),
        if (document.results.isNotEmpty)
          AssistantSecondaryButton(
            label: '查看录入结果',
            expanded: true,
            onPressed: () => setState(() => _preferDraft = false),
          ),
        ..._duplicateNotices(document),
        if (purchase)
          _purchaseDraft(document, draft)
        else if (isAppointmentBook(document.scopes))
          _appointmentDraft(document, draft)
        else
          _patientDraft(draft),
        if (controller.banner != null) AssistantNotice(controller.banner!),
      ],
    );
  }

  List<Widget> _duplicateNotices(AiSessionDocument document) => [
    if (document.draft case final EntryDraft draft
        when isAppointmentBook(document.scopes) &&
            draft.items.any(
              (item) => !item.skipped && hasUnconfirmedDuplicate(item),
            ))
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          '疑似重复预约 · ${draft.items.where((item) => !item.skipped && item.kind == 'appointment' && hasUnconfirmedDuplicate(item)).length} 条',
          style: AssistantVisual.detailLabel,
        ),
      ),
    if (document.draft case final EntryDraft draft)
      for (final row in patientRowDuplicateNotices(draft))
        PatientRowDuplicateCard(
          key: ValueKey('row-duplicate-${row['ref']}'),
          name: '${row['name']}',
          date: '${row['date']}',
          source: paperRowsLabel('${row['imageId']} 第 ${row['rowIndex']} 行', [
            for (final image in document.images) image.id,
          ]),
          paper: '${row['paper']}',
          suspected: row['suspected'] != false,
          summary: row['summary']?.toString() ?? '',
          matches: [for (final match in row['matches'] as List) '$match'],
          offline: controller.boundSession?.offline == true,
          onOpenImage:
              document.images.any((image) => image.id == row['imageId'])
                  ? () => _openFullImage(
                    '${row['imageId']}',
                    rowIndex: row['rowIndex'] as int,
                  )
                  : null,
          onSkip:
              controller.busy
                  ? null
                  : () => controller.chooseRowDuplicate(
                    '${row['ref']}',
                    keep: false,
                  ),
          onKeep:
              controller.busy
                  ? null
                  : () => controller.chooseRowDuplicate(
                    '${row['ref']}',
                    keep: true,
                  ),
        ),
    for (final item in document.draft?.items ?? <DraftItem>[])
      if (!item.skipped &&
          hasUnconfirmedDuplicate(item) &&
          item.fields['rowDuplicateMatches'] == null)
        _itemDuplicateNotice(document, item),
  ];

  Widget _itemDuplicateNotice(AiSessionDocument document, DraftItem item) {
    final head =
        document.draft?.items
            .where(
              (head) =>
                  head.kind == 'patient' && head.groupKey == item.groupKey,
            )
            .firstOrNull;
    final source = paperRowsLabel(item.source, [
      for (final image in document.images) image.id,
    ]);
    final matches = item.fields['duplicateMatches'];
    final evidence = [
      for (final match in matches is List ? matches : const [])
        match.toString(),
    ].join('\n');
    final appointment = item.kind == 'appointment';
    final purchase = item.kind == 'purchaseSheet';
    final lines =
        document.draft?.items
            .where(
              (line) =>
                  line.kind == 'purchase' &&
                  line.groupKey == item.groupKey &&
                  !line.skipped,
            )
            .toList() ??
        <DraftItem>[];
    final title =
        purchase
            ? '${_shown(item.fields['supplier'], empty: '供应商未识别')} · ${_shown(item.fields['date'])}'
            : '${_shown(head?.fields['name'], empty: '未关联患者')} · ${_shown(item.fields[appointment ? 'date' : 'chargeDate'])}';
    final paper =
        purchase
            ? lines
                .map(
                  (line) =>
                      '${line.fields['name']} × ${line.fields['quantity']}${line.fields['unit'] ?? ''}，单价 ${line.fields['unitPrice'] ?? '未填写'}',
                )
                .join('\n')
            : appointment
            ? _appointmentDuplicateLabel(document, item)
            : _chargeSummary(item);
    final summary =
        purchase
            ? '疑似重复采购 · ${lines.length} 项明细${lines.isEmpty ? '' : '：${lines.take(2).map((line) => line.fields['name']).join('、')}${lines.length > 2 ? '等' : ''}'}'
            : appointment
            ? '疑似重复预约 · ${_shown(item.fields['item'])}'
            : '疑似重复收费 · ${_chargeSummary(item)}';
    return DuplicateNoticeCard(
      key: ValueKey('item-duplicate-${item.id}'),
      title: title,
      source: source.isEmpty ? item.label : source,
      summary: summary,
      details: '$title · $source\n本次识别：$paper\n\n库中／本批已有：\n$evidence',
      offline: controller.boundSession?.offline == true,
      actions: [
        TextButton(
          onPressed: () => _openSourceImage(item.source),
          child: const Text('对照原图'),
        ),
        if (isAppointmentBook(document.scopes))
          TextButton(
            onPressed:
                controller.busy
                    ? null
                    : () {
                      final head =
                          document.draft?.items
                              .where(
                                (head) =>
                                    head.kind == 'patient' &&
                                    head.groupKey == item.groupKey,
                              )
                              .firstOrNull;
                      if (head != null) _editAppointment(head);
                    },
            child: const Text('编辑预约'),
          ),
        TextButton(
          onPressed:
              controller.busy
                  ? null
                  : () => controller.chooseDuplicate(item.label, keep: false),
          child: Text('跳过${item.label}'),
        ),
        TextButton(
          onPressed:
              controller.busy
                  ? null
                  : () => controller.chooseDuplicate(item.label, keep: true),
          child: Text('${item.label}仍然录入'),
        ),
      ],
    );
  }

  String _appointmentDuplicateLabel(
    AiSessionDocument document,
    DraftItem item,
  ) {
    final head =
        document.draft?.items
            .where(
              (head) =>
                  head.kind == 'patient' && head.groupKey == item.groupKey,
            )
            .firstOrNull;
    return '${head?.fields['name'] ?? '未关联患者'}，病历号 ${head?.fields['recordNumber'] ?? '未识别'}，${item.fields['date']}，${item.fields['item']}，牙位 ${toothCrossText(item.fields['tooth']) ?? '未填写'}，${paperRowsLabel(item.source, [for (final image in document.images) image.id])}';
  }

  void _openSourceImage(String source) {
    final ref = sourceRowRefs(source).firstOrNull;
    if (ref == null) return;
    final split = ref.lastIndexOf('#');
    if (split < 0) return;
    _openFullImage(
      ref.substring(0, split),
      rowIndex: int.tryParse(ref.substring(split + 1)),
    );
  }

  Widget _appointmentDraft(AiSessionDocument document, EntryDraft draft) {
    final heads = draft.items.where((item) => item.kind == 'patient').toList();
    final pendingGroups = {
      for (final item in draft.items)
        if (!item.skipped && hasUnconfirmedDuplicate(item)) item.groupKey,
    };
    final remaining =
        heads
            .where(
              (head) => !head.skipped && !pendingGroups.contains(head.groupKey),
            )
            .toList();
    final handled = heads.where((head) => head.skipped).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _draftHead(
          '预约本清单',
          '待核对 ${remaining.length} 条，疑似重复 ${pendingGroups.length} 条；只新增预约',
        ),
        for (final head in remaining) _appointmentCard(document, draft, head),
        if (remaining.isEmpty)
          const AssistantNotice('当前没有其余待录入预约，请核对上方疑似重复提示或查看已处理记录。'),
        if (handled.isNotEmpty)
          ExpansionTile(
            title: Text('已跳过或已录入 · ${handled.length} 条'),
            children: [
              for (final head in handled)
                _appointmentCard(document, draft, head),
            ],
          ),
        if (_hasOpenRecords(document))
          _confirmBox(
            '核对剩余预约后再录入。疑似重复先选择跳过或仍然录入；也可以只提交可录入项，疑似重复继续保留待确认。',
            '全部录入',
          ),
      ],
    );
  }

  Widget _appointmentCard(
    AiSessionDocument document,
    EntryDraft draft,
    DraftItem head, {
    bool readOnly = false,
  }) {
    final group = recordItems(draft, head.groupKey ?? head.id);
    final appointment =
        group.where((item) => item.kind == 'appointment').firstOrNull;
    final receipt = submittedFor(document.submittedRecords, head);
    final submitted = receipt != null || isSubmittedItem(head);
    final labels = group.map((item) => item.label).toSet();
    final receiptLines = latestResultLines([
      ...?receipt?.lines,
      ...document.results.where(
        (line) => parseResultLine(line).labels.any(labels.contains),
      ),
    ]);
    final locked =
        readOnly ||
        controller.busy ||
        submitted ||
        controller.isRecordLocked(head);
    final editLocked = locked || controller.appointmentRowEditLocked(head);
    final patientId = head.fields['patientId'];
    final db = head.fields['db'];
    final row =
        appointment == null
            ? null
            : controller.toothRowsOf(appointment).firstOrNull;
    return AssistantCard(
      key: _cardKey(recordKeyOf(head)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${appointment?.label ?? '预约'} · ${head.fields['name']}',
                  style: AssistantVisual.detailTitle,
                ),
              ),
              AssistantTag(
                submitted
                    ? '已录入'
                    : head.skipped
                    ? '本次跳过'
                    : patientId == null
                    ? '待关联患者'
                    : '待核对',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                paperRowsLabel(head.source, [
                  for (final image in document.images) image.id,
                ]),
                style: const TextStyle(
                  fontSize: 11,
                  color: AssistantVisual.muted,
                ),
              ),
              TextButton(
                onPressed: () => _openSourceImage(head.source),
                child: const Text('对照原图'),
              ),
            ],
          ),
          AppointmentPatientLink(
            recognizedName: row?.name,
            patientId: patientId is int ? patientId : null,
            patient:
                patientId is int && db is Map
                    ? {
                      for (final entry in db.entries)
                        entry.key.toString(): entry.value,
                    }
                    : null,
            onSelect:
                editLocked || head.skipped
                    ? null
                    : () => _selectAppointmentPatient(head),
            onView:
                patientId is int
                    ? () => _showAppointmentPatient(patientId)
                    : null,
          ),
          const SizedBox(height: 14),
          const Text('本次预约 · 纸面识别', style: AssistantVisual.detailTitle),
          const SizedBox(height: 8),
          Text(
            '识别姓名：${_shown(row?.name)}',
            style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
          ),
          Text(
            '识别病历号：${_shown(row?.recordNumber ?? head.fields['recordNumber'])}',
            style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
          ),
          Text(
            '预约日期：${appointment?.fields['date'] ?? appointment?.fields['paperDate'] ?? '未识别'}',
            style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
          ),
          Text(
            '预约项目：${appointment?.fields['item'] ?? '未识别'}',
            style: const TextStyle(fontSize: 13, color: AssistantVisual.ink),
          ),
          if (appointment != null)
            _toothCheckCard(
              appointment,
              date: appointment.fields['date']?.toString(),
              needsConfirmation:
                  appointment.fields['appointmentToothUncertain'] == true,
              checkReason:
                  appointment.fields['appointmentToothReviewed'] == true
                      ? '已确认本次预约牙位'
                      : appointment.fields['appointmentToothUncertain'] == true
                      ? row?.tooth?.checkReason ?? '预约牙位识别待核对，请对照原图确认'
                      : toothCrossText(appointment.fields['tooth']) != null
                      ? '本次预约牙位'
                      : '纸上未填写牙位',
              onOpenCross:
                  editLocked ||
                          head.skipped ||
                          appointment.fields['appointmentToothReviewed'] == true
                      ? null
                      : () => _openToothAdjust(
                        appointment,
                        patientTitle: appointment.label,
                        name: head.fields['name']?.toString(),
                      ),
              onAdjust:
                  editLocked ||
                          head.skipped ||
                          appointment.fields['appointmentToothReviewed'] == true
                      ? null
                      : () => _openToothAdjust(
                        appointment,
                        patientTitle: appointment.label,
                        name: head.fields['name']?.toString(),
                      ),
              onConfirm:
                  editLocked ||
                          head.skipped ||
                          appointment.fields['appointmentToothReviewed'] == true
                      ? null
                      : () => _confirmTooth(appointment),
            ),
          if (!head.skipped &&
              head.blocksSubmit &&
              (strikeRowsOf(head).isEmpty || patientId == null))
            AssistantNotice(
              head.blockReason ?? '请选择关联患者',
              tone: AssistantNoticeTone.amber,
            ),
          if (!head.skipped)
            for (final check in pendingChecks(
              head,
            ).where((check) => check.startsWith('strikeRow:')))
              if (editLocked)
                AssistantNotice(
                  checkMessage(head, check),
                  tone: AssistantNoticeTone.amber,
                )
              else
                _checkButton(head, check, checkMessage(head, check)),
          if (appointment != null && !appointment.skipped)
            for (final check in pendingChecks(
              appointment,
            ).where((check) => check != 'appointmentTeeth'))
              AssistantNotice(
                checkMessage(appointment, check),
                tone: AssistantNoticeTone.amber,
              ),
          if (editLocked && !submitted && !controller.busy)
            if (!readOnly) const AssistantNotice('预约已发起保存，内容和关联已锁定；请核对原操作回执。'),
          if (receiptLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('录入回执', style: AssistantVisual.detailTitle),
            SubmitReceiptList(lines: receiptLines, items: group),
          ],
          const SizedBox(height: 12),
          if (!submitted && !readOnly)
            LayoutBuilder(
              builder: (context, constraints) {
                final style = TextButton.styleFrom(
                  foregroundColor: AssistantVisual.primary,
                  backgroundColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: AssistantVisual.recordActionText,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AssistantVisual.radius),
                  ),
                );
                final actions = <Widget>[
                  TextButton(
                    key: ValueKey('appointment-action-edit-${head.id}'),
                    style: style,
                    onPressed:
                        editLocked || head.skipped
                            ? null
                            : () => _editAppointment(head),
                    child: const Text('编辑预约'),
                  ),
                  TextButton(
                    key: ValueKey('appointment-action-skip-${head.id}'),
                    style: style,
                    onPressed:
                        editLocked
                            ? null
                            : () => controller.toggleAppointmentSkip(
                              head.groupKey ?? head.id,
                            ),
                    child: Text(head.skipped ? '撤销跳过' : '跳过本行'),
                  ),
                  FilledButton(
                    key: ValueKey('appointment-action-submit-${head.id}'),
                    style: style.copyWith(
                      backgroundColor: WidgetStateProperty.resolveWith(
                        (states) =>
                            states.contains(WidgetState.disabled)
                                ? AssistantVisual.soft
                                : AssistantVisual.primary,
                      ),
                      foregroundColor: WidgetStateProperty.resolveWith(
                        (states) =>
                            states.contains(WidgetState.disabled)
                                ? AssistantVisual.quiet
                                : AssistantVisual.surface,
                      ),
                    ),
                    onPressed:
                        locked || head.skipped || recordHasIssues(group)
                            ? null
                            : () => _submitRecord(head),
                    child: const Text('录入预约'),
                  ),
                ];
                final vertical =
                    constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(220);
                Widget sized(Widget action) => SizedBox(
                  height: AssistantVisual.recordActionHeight,
                  width: double.infinity,
                  child: action,
                );
                return Container(
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(
                    border: Border(
                      top: BorderSide(color: AssistantVisual.line),
                    ),
                  ),
                  child:
                      vertical
                          ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) const SizedBox(height: 8),
                                sized(actions[i]),
                              ],
                            ],
                          )
                          : Row(
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(child: sized(actions[i])),
                              ],
                            ],
                          ),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _selectAppointmentPatient(DraftItem head) async {
    await DraftPatientSearchSheet.show(
      context,
      onSearch: controller.searchDraftPatients,
      helpText: '选择后仅关联本次新增预约，不修改患者基本资料和历史牙位。',
      initialQuery:
          head.fields['recordNumber']?.toString() ??
          head.fields['name']?.toString() ??
          '',
      onConfirm: (patient) async {
        final id = patient.id;
        if (id == null) return false;
        final result = await controller.bindDraftPatient(
          head.groupKey ?? head.id,
          id,
        );
        return result != null;
      },
    );
  }

  Future<void> _editAppointment(DraftItem head) async {
    final document = controller.document;
    if (document == null) return;
    final ref = head.fields['selectionKey']?.toString();
    final row =
        document.rows
            .where((row) => '${row.imageId}#${row.rowIndex}' == ref)
            .firstOrNull;
    if (row == null || ref == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => FractionallySizedBox(
            heightFactor: .94,
            child: AppointmentBookEditor(
              row: row,
              patientId:
                  head.fields['patientId'] is int
                      ? head.fields['patientId'] as int
                      : null,
              patientName: head.fields['name']?.toString(),
              patientFields:
                  head.fields['db'] is Map
                      ? {
                        for (final entry in (head.fields['db'] as Map).entries)
                          entry.key.toString(): entry.value,
                      }
                      : null,
              onViewPatient: _showAppointmentPatient,
              onSearch: controller.searchDraftPatients,
              onOpenImage: () => _openSourceImage(head.source),
              onSave:
                  (edited, patientId) => controller.saveAppointmentRow(
                    ref,
                    edited,
                    patientId: patientId,
                  ),
            ),
          ),
    );
  }

  Future<void> _showAppointmentPatient(int patientId) async {
    try {
      final details = await controller.appointmentPatientDetails(patientId);
      if (!mounted) return;
      await showAssistantSheet<void>(
        context: context,
        title: '患者资料（只读）',
        body:
            (_) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${details['name']} · 病历号 ${details['medicalRecordNumber']}',
                  style: AssistantVisual.detailTitle,
                ),
                Text('${details['gender']}，${details['age']} 岁'),
                Text('电话：${patientPhoneDisplay(details['phone']?.toString())}'),
                Text('地址：${details['address']}'),
                Text('初诊日期：${_shown(details['firstVisitDate'])}'),
                Text('最近就诊：${_shown(details['lastVisitDate'])}'),
                const SizedBox(height: 16),
                const Text('历史牙位／治疗（只读）'),
                const SizedBox(height: 8),
                CompactDentalChart(
                  dentalConditionJson:
                      details['dentalCondition']?.toString() ?? '{}',
                ),
              ],
            ),
      );
    } catch (_) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '患者详情读取失败，请重试');
      }
    }
  }

  Widget _patientDraft(EntryDraft draft) {
    final groups = _grouped(
      draft.items.where((item) => item.kind == 'patient'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _draftHead('患者相关清单', '草稿 v${draft.version} · 提交前可继续修改'),
        for (final group in _patientGroups(draft.items)) _patientCard(group),
        for (final item in _looseOrphans(draft.items)) _orphanCard(item),
        if (groups.isEmpty)
          const Text(
            '这一版草稿里没有患者卡片。',
            style: TextStyle(fontSize: 12, color: AssistantVisual.muted),
          ),
        if (_hasOpenRecords(controller.document!))
          _confirmBox(
            '全部录入会提交所有还没录入、且没有待处理问题的记录；已录入的记录不会重复提交。'
                '还有黄色提示没处理时会先拦下，可以选“只提交可录入项”，待处理的记录留着，处理后再单独录入。',
            '全部录入',
          )
        else if (controller.document!.submittedRecords.isNotEmpty)
          const AssistantNotice(
            '可录入项目已处理；如有已移除的患者，可撤销移除后继续处理。',
            tone: AssistantNoticeTone.green,
            icon: Icons.verified_user_outlined,
          ),
      ],
    );
  }

  Widget _patientCard(List<DraftItem> group) {
    final head = group.firstWhere((item) => item.kind == 'patient');
    final document = controller.document!;
    if (head.blockReason == '已从本次草稿移除') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          title: Text('${head.fields['name'] ?? head.label} · 本次已跳过'),
          subtitle: const Text('本次不录入此条患者及关联项目'),
          trailing: TextButton(
            onPressed:
                controller.busy ? null : () => _setPatientSkipped(head, false),
            child: const Text('撤销跳过'),
          ),
        ),
      );
    }
    final recordKey = recordKeyOf(head);
    final submitted = submittedFor(document.submittedRecords, head);
    final isSubmitted = submitted != null || isSubmittedItem(head);
    final collapsed = recordCollapsed(
      key: recordKey,
      submitted: isSubmitted,
      expanded: document.expandedRecords,
      collapsed: document.collapsedRecords,
    );
    void toggle() => controller.toggleRecord(recordKey, submitted: isSubmitted);
    if (collapsed) {
      return KeyedSubtree(
        key: _cardKey(recordKey),
        child: _collapsedRecord(head, group, submitted, isSubmitted, toggle),
      );
    }
    final charges = group.where(
      (item) => item.kind == 'charge' && !item.skipped,
    );
    final appointments = group.where(
      (item) => item.kind == 'appointment' && !item.skipped,
    );
    final teeth = group.where((item) => item.kind == 'tooth' && !item.skipped);
    final checks = [
      for (final item in group)
        for (final check in pendingChecks(item)) (item, check),
    ];
    final correction = controller.correctionStatus[recordKey];
    return KeyedSubtree(
      key: _cardKey(recordKey),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AssistantVisual.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 13, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _orderBadge(recordKey, head),
                      const Spacer(),
                      if (isSubmitted)
                        const AssistantTag('已录入', tone: AssistantTagTone.green)
                      else
                        AssistantTag(_actionLabel(head), tone: _tone(head)),
                      _collapseArrow(expanded: true, onTap: toggle),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Text(
                        patientFieldWillWriteShown(
                          head,
                          'name',
                          format: _shown,
                        ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AssistantVisual.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${patientFieldWillWriteShown(head, 'gender', format: (v) => _shown(v, empty: '未填'), empty: '未填')} · ${patientDraftAge(head)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AssistantVisual.muted,
                        ),
                      ),
                    ],
                  ),
                  if (!isSubmitted && head.action == DraftAction.choose)
                    _choosePatientButton(head),
                  if (!isSubmitted &&
                      head.action != DraftAction.choose &&
                      head.fields['patientId'] != null)
                    _chosenPatient(head),
                  if (!isSubmitted && _warn(head) != null)
                    _warnBox(_warn(head)!),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                children: [
                  _sectionTitle('患者', first: true),
                  _patientFields(head),
                  for (final tooth in teeth)
                    _toothChart(
                      tooth,
                      patientTitle:
                          controller.paperNumbers()[recordKey] == null
                              ? head.label
                              : '患者 ${controller.paperNumbers()[recordKey]}',
                      patientName: head.fields['name']?.toString(),
                      readOnly: isSubmitted,
                    ),
                  if (charges.isNotEmpty) _sectionTitle('收费'),
                  for (final (i, charge) in charges.indexed)
                    _infoLine(
                      subItemLabel(i, charges.length),
                      _chargeSummary(charge),
                    ),
                  if (appointments.isNotEmpty) _sectionTitle('预约'),
                  for (final (i, appointment) in appointments.indexed)
                    _appointmentLine(
                      subItemLabel(i, appointments.length),
                      appointment,
                    ),
                  if (submitted != null) ...[
                    _sectionTitle('录入回执'),
                    SubmitReceiptList(lines: submitted.lines, items: group),
                  ],
                  if (!isSubmitted)
                    for (final (item, check) in checks)
                      _checkButton(
                        item,
                        check,
                        _rows('${item.label}：${checkMessage(item, check)}'),
                      ),
                ],
              ),
            ),
            if (correction != null)
              RecordCorrectionBar(
                key: ValueKey('record-correction-$recordKey'),
                status: correction,
                onRetry:
                    controller.busy
                        ? null
                        : () => _anchored(
                          recordKey,
                          () => controller.retryCorrection(
                            recordKey,
                            refresh: _refreshClinic,
                          ),
                        ),
                onDismiss: () => controller.dismissCorrectionStatus(recordKey),
              ),
            if (!isSubmitted &&
                correction?.state != RecordCorrectionState.running &&
                _corrections.containsKey(head.groupKey ?? head.id))
              _correctionBox(head),
            _recordFooter(head, group, isSubmitted),
          ],
        ),
      ),
    );
  }

  Widget _collapseArrow({required bool expanded, required VoidCallback onTap}) {
    return IconButton(
      tooltip: expanded ? '收起' : '展开',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: onTap,
      icon: Icon(
        expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        size: 20,
        color: AssistantVisual.muted,
      ),
    );
  }

  /// 折叠后的一行摘要：姓名、状态、条数，点箭头展开回看。
  Widget _collapsedRecord(
    DraftItem head,
    List<DraftItem> group,
    SubmittedRecord? submitted,
    bool isSubmitted,
    VoidCallback toggle,
  ) {
    final charges =
        submitted?.charges ??
        group.where((i) => i.kind == 'charge' && !i.skipped).length;
    final appointments =
        submitted?.appointments ??
        group.where((i) => i.kind == 'appointment' && !i.skipped).length;
    final sheet = head.kind == 'purchaseSheet';
    final counts = [
      if (sheet)
        '明细 ${submitted?.charges ?? group.where((i) => i.kind == 'purchase' && !i.skipped).length}'
      else ...[
        if (charges > 0) '收费 $charges',
        if (appointments > 0) '预约 $appointments',
      ],
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSubmitted ? AssistantVisual.greenLight : Colors.white,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: toggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                _orderBadge(recordKeyOf(head), head, dense: true),
                const SizedBox(width: 6),
                Icon(
                  isSubmitted
                      ? Icons.check_circle
                      : sheet
                      ? Icons.receipt_long_outlined
                      : Icons.person_outline,
                  size: 16,
                  color:
                      isSubmitted
                          ? AssistantVisual.green
                          : AssistantVisual.muted,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    sheet
                        ? '${_shown(head.fields['supplier'], empty: '供应商待补充')} · ${_shown(head.fields['date'], empty: '日期待补充')}'
                        : _shown(head.fields['name']),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AssistantVisual.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isSubmitted)
                  const AssistantTag('已录入', tone: AssistantTagTone.green)
                else
                  AssistantTag(_actionLabel(head), tone: _tone(head)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    counts.join(' · '),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.muted,
                    ),
                  ),
                ),
                _collapseArrow(expanded: false, onTap: toggle),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 纸上顺序编号徽章：醒目的实底标签，便于和纸面对照。
  Widget _orderBadge(String recordKey, DraftItem head, {bool dense = false}) {
    final n = controller.paperNumbers()[recordKey];
    final rows =
        head.kind == 'purchaseSheet'
            ? ''
            : paperRowsLabel(head.source, [
              for (final image in controller.document?.images ?? const [])
                image.id,
            ]);
    final base =
        unattributedRowOf(head) != null
            ? '无法归属'
            : n == null
            ? head.label
            : head.kind == 'purchaseSheet'
            ? '采购单 $n'
            : '患者 $n';
    return Container(
      key: ValueKey('record-order-$recordKey'),
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: AssistantVisual.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        rows.isEmpty ? base : '$base · $rows',
        style: TextStyle(
          fontSize: dense ? 11 : 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _recordFooter(DraftItem head, List<DraftItem> group, bool submitted) {
    final recordKey = recordKeyOf(head);
    final saving = controller.submittingRecord == recordKey;
    final failure = submitted ? null : controller.submitFailures[recordKey];
    final footer = _recordFooterRow(head, group, submitted);
    if (!saving && failure == null) return footer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saving)
          Padding(
            key: ValueKey('record-saving-$recordKey'),
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                ),
                const SizedBox(width: 8),
                Text(
                  controller.activity ?? '正在录入并回查…',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AssistantVisual.primary,
                  ),
                ),
              ],
            ),
          ),
        if (failure != null && !saving)
          Padding(
            key: ValueKey('record-submit-error-$recordKey'),
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Text(
              '录入失败：$failure',
              style: const TextStyle(fontSize: 11, color: Color(0xFFC62828)),
            ),
          ),
        footer,
      ],
    );
  }

  Widget _recordFooterRow(
    DraftItem head,
    List<DraftItem> group,
    bool submitted,
  ) {
    final groupKey = head.groupKey ?? head.id;
    final issues = recordHasIssues(group);
    final busy = controller.busy || (controller.document?.submitting ?? false);
    final skipLocked =
        busy ||
        group.any((item) => item.operationId != null || isSubmittedItem(item));
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AssistantVisual.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            submitted
                ? '已录入，不会再次提交'
                : head.blockReason == purchaseAllLinesSkippedReason
                ? '本单明细已全部跳过，可逐行撤销'
                : issues
                ? '处理完黄色提示后才能录入'
                : '核对无误可单独录入',
            style: const TextStyle(fontSize: 10, color: AssistantVisual.muted),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => _detailGroup(group),
                child: const Text(
                  '查看明细',
                  style: TextStyle(
                    fontSize: 10,
                    color: AssistantVisual.primary,
                  ),
                ),
              ),
              if (!submitted) ...[
                if (head.kind == 'patient' && !head.skipped)
                  TextButton(
                    key: ValueKey('patient-skip-${head.id}'),
                    onPressed:
                        skipLocked
                            ? null
                            : () => _setPatientSkipped(head, true),
                    child: const Text(
                      '跳过本条',
                      style: TextStyle(
                        fontSize: 10,
                        color: AssistantVisual.primary,
                      ),
                    ),
                  ),
                if (head.kind == 'patient')
                  TextButton(
                    onPressed: busy ? null : () => _editPatient(head),
                    child: const Text(
                      '编辑',
                      style: TextStyle(
                        fontSize: 10,
                        color: AssistantVisual.primary,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed:
                        busy
                            ? null
                            : () => setState(() {
                              if (_corrections.containsKey(groupKey)) {
                                _corrections.remove(groupKey)?.dispose();
                              } else {
                                _corrections[groupKey] =
                                    TextEditingController();
                              }
                            }),
                    child: Text(
                      _corrections.containsKey(groupKey) ? '取消补充' : '补充',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AssistantVisual.primary,
                      ),
                    ),
                  ),
                const SizedBox(width: 2),
                FilledButton(
                  onPressed:
                      busy || issues || head.skipped
                          ? null
                          : () => _submitRecord(head),
                  style: FilledButton.styleFrom(
                    backgroundColor: AssistantVisual.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: const TextStyle(fontSize: 11),
                  ),
                  child: const Text('录入'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _setPatientSkipped(DraftItem head, bool skipped) async {
    final error = await controller.setPatientSkipped(
      head.groupKey ?? head.id,
      skipped: skipped,
    );
    if (mounted && error != null) {
      SuccessToastManager.showError(context, message: error);
    }
  }

  Future<void> _togglePurchaseLineSkip(DraftItem line) async {
    final error = await controller.togglePurchaseLineSkip(line.id);
    if (mounted && error != null) {
      SuccessToastManager.showError(context, message: error);
    }
  }

  /// 在表单中直接修改患者草稿，保存后重新核对。
  Future<void> _editPatient(DraftItem head) async {
    final document = controller.document;
    final draft = document?.draft;
    if (document == null || draft == null || controller.isRecordLocked(head)) {
      return;
    }
    final orderedRefs = sourceRowRefs(head.source).toList();
    final refs = orderedRefs.toSet();
    final rows =
        applyPatientEdits(
          document.rows,
          document.patientEdits,
          showRemoved: true,
          includeExtras: false,
        ).where((row) => refs.contains(patientRowRef(row))).toList();
    rows.sort(
      (a, b) => orderedRefs
          .indexOf(patientRowRef(a))
          .compareTo(orderedRefs.indexOf(patientRowRef(b))),
    );
    if (rows.isEmpty) {
      SuccessToastManager.showError(context, message: '旧草稿缺少原始识别行，请重新识别后编辑');
      return;
    }
    final editRows = inheritPatientContinuations(rows);
    final imageIds = [for (final image in document.images) image.id];
    String rowLabel(PaperRow row) {
      final position = imageIds.indexOf(row.imageId);
      final prefix =
          imageIds.length > 1 && position >= 0 ? '图${position + 1} ' : '';
      return '$prefix第${row.rowIndex}行';
    }

    final db = head.fields['db'];
    final existing = head.fields['patientId'] != null && db is Map;
    if (!existing) await controller.assignDraftMedicalRecordNumbers();
    if (!mounted) return;
    final version = draft.version;
    final previewMrn =
        existing
            ? db['medicalRecordNumber']?.toString()
            : head.fields['medicalRecordNumber']?.toString();
    final historyCounts =
        existing && head.fields['patientId'] is int
            ? await controller.patientHistoryCounts(
              head.fields['patientId'] as int,
            )
            : null;
    if (!mounted) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // 有未保存修改时由表单自己确认是否放弃，不允许下拉直接关掉。
      enableDrag: false,
      isDismissible: false,
      builder:
          (_) => PatientEditSheet(
            rows: editRows,
            patientLabel: head.label,
            rowLabel: rowLabel,
            existingPatient: existing,
            medicalRecordNumber: previewMrn,
            dbAge: existing ? db['age'] : null,
            dbFields: existing ? Map<String, Object?>.from(db) : null,
            conflicts: [
              if (head.fields['conflicts'] is List)
                for (final c in head.fields['conflicts'] as List)
                  if (c is Map) Map<String, Object?>.from(c),
            ],
            fills: [
              if (head.fields['fills'] is List)
                for (final f in head.fields['fills'] as List) f.toString(),
            ],
            historyCounts: historyCounts,
            boundPatientId:
                existing && head.fields['patientId'] is int
                    ? head.fields['patientId'] as int
                    : null,
            edits: document.patientEdits,
            locks: patientEditLocks(draft, head),
            scopes: document.scopes,
            onOpenImage: _openFullImage,
            onSearchPatients:
                existing
                    ? null
                    // 直查本地 session.cache SQLite（轻量 LIMIT），比 PatientProvider 全表 LOWER/拼音快。
                    : controller.searchDraftPatients,
            onBindExistingPatient:
                existing
                    ? null
                    : (patientId) => controller.bindDraftPatient(
                      head.groupKey ?? head.id,
                      patientId,
                    ),
            onLoadHistoryDetails: controller.patientHistoryDetails,
            onResolveFields:
                (picks) => controller.resolveItem(head.id, {'fields': picks}),
            onSave:
                (patches) => controller.savePatientEdits(
                  head.groupKey ?? head.id,
                  version,
                  patches,
                ),
          ),
    );
    if (changed == true && mounted) {
      SuccessToastManager.show(context, message: '草稿已保存，请核对后录入');
    }
  }

  /// “补充”输入：只把这条记录的问题发给助手，其他记录保持不变。
  Widget _correctionBox(DraftItem head) {
    final groupKey = head.groupKey ?? head.id;
    final input = _corrections[groupKey]!;
    final busy = controller.busy;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: AssistantVisual.soft,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: input,
              enabled: !busy,
              minLines: 1,
              maxLines: 4,
              autofocus: true,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText:
                    head.kind == 'purchaseSheet'
                        ? '说明${head.label}哪里不对，例如“第2行数量是5”'
                        : '说明 ${_shown(head.fields['name'])} 哪里不对，例如“支付方式是现金”',
                hintStyle: const TextStyle(
                  fontSize: 11,
                  color: AssistantVisual.quiet,
                ),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('correction-cancel-$groupKey'),
            tooltip: '取消补充',
            visualDensity: VisualDensity.compact,
            onPressed:
                () => setState(() => _corrections.remove(groupKey)?.dispose()),
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: AssistantVisual.muted,
            ),
          ),
          IconButton(
            tooltip: '发送补充',
            onPressed: busy ? null : () => _sendCorrection(head),
            icon: const Icon(
              Icons.send_rounded,
              size: 18,
              color: AssistantVisual.primary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendCorrection(DraftItem head) async {
    final groupKey = head.groupKey ?? head.id;
    final text = _corrections[groupKey]?.text.trim() ?? '';
    if (text.isEmpty) {
      SuccessToastManager.showError(context, message: '请先写下需要修改的内容。');
      return;
    }
    setState(() => _corrections.remove(groupKey)?.dispose());
    await _anchored(
      recordKeyOf(head),
      () => controller.send(
        text,
        refresh: _refreshClinic,
        recordGroupKey: groupKey,
      ),
    );
  }

  Future<void> _submitRecord(DraftItem head) async {
    if (!allowWriteEntry(context, onlineOnly: true)) return;
    final key = recordKeyOf(head);
    await _anchored(
      key,
      () => controller.submitRecord(
        head.groupKey ?? head.id,
        refresh: _refreshClinic,
      ),
    );
    if (!mounted) return;
    final outcome = controller.lastSubmitOutcome;
    if (outcome == null) {
      final banner = controller.banner;
      if (banner != null) {
        SuccessToastManager.showError(context, message: banner);
      }
      return;
    }
    final message = submitToastMessage(outcome);
    setState(() => _preferDraft = true);
    if (outcome.failed.isEmpty) {
      SuccessToastManager.show(context, message: message);
    } else {
      SuccessToastManager.showError(context, message: message);
    }
  }

  Future<void> _submitAll({bool partial = false}) async {
    if (!allowWriteEntry(context, onlineOnly: true)) return;
    final before = controller.document?.results.length ?? 0;
    await controller.confirm(refresh: _refreshClinic, partial: partial);
    if (!mounted) return;
    final outcome = controller.lastSubmitOutcome;
    if (outcome != null && outcome.total > 0) {
      final message = submitToastMessage(outcome);
      if (outcome.failed.isEmpty) {
        SuccessToastManager.show(context, message: message);
      } else {
        SuccessToastManager.showError(context, message: message);
      }
    }
    final after = controller.document?.results.length ?? 0;
    if (after > before) {
      setState(() => _preferDraft = false);
    }
  }

  bool _hasOpenRecords(AiSessionDocument document) =>
      document.draft?.items.any(
        (item) => isRecordHead(item) && !item.skipped,
      ) ??
      false;

  Widget _purchaseDraft(AiSessionDocument document, EntryDraft draft) {
    final heads =
        draft.items.where((item) => item.kind == 'purchaseSheet').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _draftHead('采购单清单', '草稿 v${draft.version} · 提交前可继续修改'),
        for (final head in heads)
          _sheetCard(recordItems(draft, head.groupKey ?? head.id)),
        if (heads.isEmpty)
          const Text(
            '这一版草稿里没有采购单。',
            style: TextStyle(fontSize: 12, color: AssistantVisual.muted),
          ),
        if (_hasOpenRecords(document))
          _confirmBox(
            '全部录入会提交所有还没录入、且没有待处理问题的采购单；已录入的不会重复提交。'
                '每张采购单整张录入：先关联或新增材料，再保存采购单和明细，回查一致才算录入成功。',
            '全部录入',
          )
        else if (document.submittedRecords.isNotEmpty)
          const AssistantNotice(
            '可录入采购单已处理，跳过的明细仍保留在所属采购单中。',
            tone: AssistantNoticeTone.green,
            icon: Icons.verified_user_outlined,
          ),
      ],
    );
  }

  /// 一张采购单：单头（日期、供应商、采购医生、备注）+ 明细（含材料关联）。
  Widget _sheetCard(List<DraftItem> group) {
    final head = group.firstWhere((item) => item.kind == 'purchaseSheet');
    final document = controller.document!;
    final recordKey = recordKeyOf(head);
    final submitted = submittedFor(document.submittedRecords, head);
    final isSubmitted = submitted != null || isSubmittedItem(head);
    final collapsed = recordCollapsed(
      key: recordKey,
      submitted: isSubmitted,
      expanded: document.expandedRecords,
      collapsed: document.collapsedRecords,
    );
    void toggle() => controller.toggleRecord(recordKey, submitted: isSubmitted);
    if (collapsed) {
      return KeyedSubtree(
        key: _cardKey(recordKey),
        child: _collapsedRecord(head, group, submitted, isSubmitted, toggle),
      );
    }
    final lines =
        group
            .where(
              (item) =>
                  item.kind == 'purchase' &&
                  (!item.skipped || isSubmitted && isSubmittedItem(item)),
            )
            .toList();
    final skippedLines =
        group
            .where(
              (item) =>
                  item.kind == 'purchase' &&
                  item.skipped &&
                  item.blockReason == purchaseLineSkippedReason,
            )
            .toList();
    final materials = {
      for (final item in group)
        if (item.kind == 'material') item.label: item,
    };
    final checks = [
      for (final item in group)
        for (final check in pendingChecks(item)) (item, check),
    ];
    final total = lines.fold<double>(0, (sum, item) {
      final value = item.fields['totalPrice'];
      return sum + (value is num ? value.toDouble() : 0);
    });
    final correction = controller.correctionStatus[recordKey];
    final doctor = controller.actor?.doctor;
    return KeyedSubtree(
      key: _cardKey(recordKey),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AssistantVisual.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 13, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _orderBadge(recordKey, head),
                      const Spacer(),
                      if (isSubmitted)
                        const AssistantTag('已录入', tone: AssistantTagTone.green)
                      else
                        AssistantTag(_actionLabel(head), tone: _tone(head)),
                      _collapseArrow(expanded: true, onTap: toggle),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _shown(head.fields['supplier'], empty: '供应商待补充'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AssistantVisual.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '采购日期 ${_shown(head.fields['date'], empty: '待补充')} · 共 ${lines.length} 项 · ${_yuan(total)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AssistantVisual.muted,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionTitle('单头', first: true),
                  _infoLine('日期', _shown(head.fields['date'], empty: '待补充')),
                  _infoLine(
                    '供应商',
                    _shown(head.fields['supplier'], empty: '待补充'),
                  ),
                  if ((head.fields['pages'] as int? ?? 1) > 1)
                    _infoLine('来源', '${head.fields['pages']} 张图（同日期、同供应商已合并）'),
                  _infoLine(
                    '医生',
                    doctor == null || doctor.isEmpty ? '当前账号' : doctor,
                  ),
                  _infoLine(
                    '备注',
                    _shown(head.fields['notes'], empty: '按采购日期生成'),
                  ),
                  _sectionTitle('明细'),
                  for (final (i, line) in lines.indexed)
                    _purchaseLine(
                      line,
                      i,
                      lines.length,
                      materials[line.linkId],
                      readOnly: isSubmitted,
                    ),
                  if (lines.isEmpty)
                    _infoLine(
                      '',
                      skippedLines.isEmpty ? '没有识别到明细' : '本单明细均已跳过，可撤销后录入',
                    ),
                  if (skippedLines.isNotEmpty)
                    Material(
                      color: Colors.transparent,
                      child: ExpansionTile(
                        title: Text('本次已跳过 · ${skippedLines.length} 条'),
                        children: [
                          for (final (i, line) in skippedLines.indexed)
                            _purchaseLine(
                              line,
                              i,
                              skippedLines.length,
                              materials[line.linkId],
                              readOnly: isSubmitted,
                            ),
                        ],
                      ),
                    ),
                  if (submitted != null) ...[
                    _sectionTitle('录入回执'),
                    SubmitReceiptList(lines: submitted.lines, items: group),
                  ],
                  if (!isSubmitted)
                    for (final (item, check) in checks)
                      _checkButton(
                        item,
                        check,
                        '${item.kind == 'purchaseSheet' ? '单头' : item.label}：${checkMessage(item, check)}',
                      ),
                ],
              ),
            ),
            if (correction != null)
              RecordCorrectionBar(
                key: ValueKey('record-correction-$recordKey'),
                status: correction,
                onRetry:
                    controller.busy
                        ? null
                        : () => _anchored(
                          recordKey,
                          () => controller.retryCorrection(
                            recordKey,
                            refresh: _refreshClinic,
                          ),
                        ),
                onDismiss: () => controller.dismissCorrectionStatus(recordKey),
              ),
            if (!isSubmitted &&
                correction?.state != RecordCorrectionState.running &&
                _corrections.containsKey(head.groupKey ?? head.id))
              _correctionBox(head),
            _recordFooter(head, group, isSubmitted),
          ],
        ),
      ),
    );
  }

  /// 一行采购明细：名称、数量 单位 × 单价 = 小计，下方是材料关联状态。
  Widget _purchaseLine(
    DraftItem line,
    int index,
    int count,
    DraftItem? material, {
    required bool readOnly,
  }) {
    final skipped =
        line.skipped && line.blockReason == purchaseLineSkippedReason;
    final quantity = line.fields['quantity'] ?? line.fields['quantityText'];
    final unit = line.fields['unit'];
    final price = line.fields['unitPrice'];
    final amount =
        '${_shown(quantity)} ${_shown(unit)} × ${price == null ? '单价未填' : _yuan(price)}'
        '${line.fields['totalPrice'] == null ? '' : ' = ${_yuan(line.fields['totalPrice'])}'}';
    return Container(
      key: ValueKey('purchase-line-${line.id}'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: AssistantVisual.soft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (count > 1)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    subItemLabel(index, count),
                    style: const TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.quiet,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  _shown(line.fields['name'], empty: '材料名称待补充'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AssistantVisual.ink,
                  ),
                ),
              ),
              Text(
                line.fields['page'] == null
                    ? '第${line.fields['row'] ?? '?'}行'
                    : '第${line.fields['page']}张第${line.fields['row'] ?? '?'}行',
                style: const TextStyle(
                  fontSize: 9,
                  color: AssistantVisual.quiet,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            amount,
            style: const TextStyle(fontSize: 11, color: AssistantVisual.muted),
          ),
          if (skipped)
            const Text(
              '本次已跳过，不计入本单',
              style: TextStyle(fontSize: 11, color: AssistantVisual.muted),
            )
          else if (material != null)
            _materialStatus(material, readOnly: readOnly),
          if (!readOnly || skipped)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: ValueKey('purchase-line-skip-${line.id}'),
                onPressed:
                    readOnly ||
                            controller.busy ||
                            controller.purchaseLineSkipLocked(line)
                        ? null
                        : () => _togglePurchaseLineSkip(line),
                child: Text(
                  skipped
                      ? readOnly
                          ? '本次已跳过'
                          : '撤销跳过'
                      : '跳过此行',
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 材料关联状态：关联已有 / 新增（分类可改）/ 待选择（关联或新增）。
  Widget _materialStatus(DraftItem material, {required bool readOnly}) {
    final linked = material.action == DraftAction.exists;
    final create = material.action == DraftAction.create;
    final type = material.fields['type']?.toString() ?? '其他';
    final source = material.fields['typeSource']?.toString();
    final text =
        linked
            ? '关联已有材料「${material.fields['name']}」'
            : create
            ? '新增材料 · 分类：$type${source == null ? '' : '（$source）'}'
            : '材料库有相近的材料：请选择关联已有，或新增';
    final color =
        linked
            ? AssistantVisual.blueText
            : create
            ? AssistantVisual.green
            : AssistantVisual.amber;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            linked
                ? Icons.link
                : create
                ? Icons.add_circle_outline
                : Icons.help_outline,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 10, color: color)),
          ),
          if (!readOnly && create)
            TextButton(
              key: ValueKey('material-type-${material.id}'),
              onPressed:
                  controller.busy ? null : () => _chooseMaterialType(material),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('改分类', style: TextStyle(fontSize: 10)),
            ),
          if (!readOnly &&
              (material.action == DraftAction.choose ||
                  _materialCandidates(material).isNotEmpty))
            TextButton(
              key: ValueKey('material-choose-${material.id}'),
              onPressed: controller.busy ? null : () => _materials(material),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(
                material.action == DraftAction.choose ? '选择' : '改选',
                style: const TextStyle(fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  List<Object?> _materialCandidates(DraftItem material) {
    final raw = material.fields['candidates'];
    return raw is List ? raw : const [];
  }

  Map<String, String> _forMaterialRows(
    DraftItem material,
    String kind,
    String value,
  ) {
    final refs = material.fields['rowRefs'];
    return {
      for (final ref in refs is List ? refs : const [])
        purchaseChoiceKey(kind, '$ref'): value,
    };
  }

  Future<void> _chooseMaterialType(DraftItem material) async {
    final current = material.fields['type']?.toString();
    final picked = await showAssistantSheet<String>(
      context: context,
      title: '「${material.fields['name']}」的分类',
      body:
          (sheetContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final type in materialTypes)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(type, style: const TextStyle(fontSize: 13)),
                  trailing: Icon(
                    type == current
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                    color: AssistantVisual.primary,
                    size: 18,
                  ),
                  onTap: () => Navigator.pop(sheetContext, type),
                ),
            ],
          ),
    );
    if (picked == null || picked == current || !mounted) return;
    final key = recordKeyOf(
      purchaseSheetOf(controller.document!.draft!, material) ?? material,
    );
    await _anchored(
      key,
      () =>
          controller.choosePurchase(_forMaterialRows(material, 'type', picked)),
    );
    if (!mounted) return;
    SuccessToastManager.show(context, message: '分类已改为 $picked');
  }

  /// 单头／明细补充：日期用日期选择，其余用文字输入；单价可确认留空。
  Future<void> _resolvePurchaseFix(DraftItem item, String check) async {
    final sheetFix = check.startsWith('sheetFix:');
    final field = check.substring(check.indexOf(':') + 1);
    final ref =
        sheetFix
            ? item.fields['imageId']?.toString() ?? ''
            : item.fields['rowRef']?.toString() ?? '';
    final head = purchaseSheetOf(controller.document!.draft!, item) ?? item;
    if (sheetFix && field == 'merge') {
      final options = item.fields['mergeOptions'];
      final picked = await showAssistantSheet<String>(
        context: context,
        title: '${head.label} 是否合并',
        body:
            (sheetContext) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  checkMessage(item, check),
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.8,
                    color: AssistantVisual.muted,
                  ),
                ),
                for (final o in options is List ? options : const [])
                  if (o is Map)
                    _linkButton(
                      '并入${o['label']}（${o['supplier']}）',
                      () => Navigator.pop(sheetContext, '${o['imageId']}'),
                    ),
                _linkButton(
                  '不是同一张，单独录入（再补供应商）',
                  () => Navigator.pop(sheetContext, 'separate'),
                  amber: true,
                ),
              ],
            ),
      );
      if (picked == null || !mounted) return;
      await _anchored(
        recordKeyOf(head),
        () => controller.choosePurchase({
          purchaseChoiceKey('merge', ref): picked,
        }),
      );
      return;
    }
    String? value;
    if (sheetFix && field == 'date') {
      final seen = parseDateOnly(item.fields['dateRaw']?.toString());
      final picked = await showPickerSheet<DateTime>(
        context: context,
        builder:
            (_) => ModernDatePickerDialog(
              initialDate:
                  seen ?? controller.document?.anchorDate ?? DateTime.now(),
              title: '${head.label} 采购日期',
              accentColor: PurchaseUiStyle.accent,
            ),
      );
      if (picked == null) return;
      value = _day(picked);
    } else {
      final current = switch (field) {
        'quantity' => item.fields['quantityText'],
        'unitPrice' => item.fields['unitPriceText'],
        _ => item.fields[field],
      };
      final input = TextEditingController(text: current?.toString() ?? '');
      final label = purchaseFieldLabel(field);
      value = await showAssistantSheet<String>(
        context: context,
        title: sheetFix ? '${head.label} $label' : '${item.label} $label',
        body:
            (sheetContext) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  checkMessage(item, check),
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.8,
                    color: AssistantVisual.muted,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: input,
                  autofocus: true,
                  keyboardType:
                      field == 'quantity' || field == 'unitPrice'
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: label,
                    border: const OutlineInputBorder(),
                  ),
                ),
                _linkButton(
                  '保存',
                  () => Navigator.pop(sheetContext, input.text),
                ),
                if (field == 'unitPrice')
                  _linkButton(
                    '确认留空（不写单价）',
                    () => Navigator.pop(sheetContext, ''),
                    amber: true,
                  ),
              ],
            ),
      );
      Future.delayed(const Duration(seconds: 1), input.dispose);
      if (value == null) return;
      value = value.trim();
      final invalid =
          (value.isEmpty && field != 'unitPrice') ||
          (field == 'quantity' && parsePurchaseQuantity(value) == null) ||
          (field == 'unitPrice' &&
              value.isNotEmpty &&
              parseMoney(value) == null);
      if (invalid) {
        if (!mounted) return;
        SuccessToastManager.showError(
          context,
          message:
              field == 'quantity'
                  ? '数量要写正整数'
                  : field == 'unitPrice'
                  ? '单价要写数字，或选择留空'
                  : '请填写$label',
        );
        return;
      }
    }
    if (!mounted) return;
    await _anchored(
      recordKeyOf(head),
      () => controller.choosePurchase({
        // 合并的采购单：单头改动作用到它的每一张图。
        for (final key in sheetFix ? purchaseSheetImages(head) : [ref])
          purchaseChoiceKey(field, key): value!,
      }),
    );
  }

  Widget _confirmBox(String text, String label) {
    final draft = controller.document?.draft;
    final blocked = draft?.items.any((item) => item.blocksSubmit) ?? false;
    return Container(
      margin: const EdgeInsets.only(top: 15),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AssistantVisual.surface,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: const TextStyle(
              fontSize: 10,
              height: 1.8,
              color: AssistantVisual.muted,
            ),
          ),
          const SizedBox(height: 9),
          AssistantPrimaryButton(
            label: label,
            onPressed: controller.busy ? null : () => _submitAll(),
          ),
          if (controller.submitProgress case (final done, final total)?
              when controller.submittingRecord == null)
            Padding(
              key: const ValueKey('submit-all-progress'),
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: total == 0 ? null : done / total,
                      minHeight: 3,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在录入 $done/$total',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.muted,
                    ),
                  ),
                ],
              ),
            ),
          if (blocked)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed:
                    controller.busy ? null : () => _submitAll(partial: true),
                child: const Text('只提交可录入项'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _query(AiSessionDocument document) {
    final asked = document.messages.any((line) => line.role == 'user');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 20),
      children: [
        if (!asked) ...[
          const SizedBox(height: 16),
          const Center(child: AssistantAvatarImage(size: 70)),
          const SizedBox(height: 12),
          const Text(
            '想查什么，直接问我',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w500,
              color: AssistantVisual.ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '患者、预约、收费和采购记录，\n用平常说话的方式查询。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1.9,
              color: AssistantVisual.muted,
            ),
          ),
          const SizedBox(height: 8),
          for (final prompt in const [
            '最近一次谁交了 1000 元？',
            '今天有哪些预约？',
            '这个月采购了什么？',
          ])
            _suggestion(prompt),
          const AssistantNotice(
            '查询结果遵守当前账号权限。本模式不会新增、更新或删除任何信息。',
            icon: Icons.lock_outline,
          ),
        ] else
          ..._messages(document),
        if (controller.banner != null) AssistantNotice(controller.banner!),
      ],
    );
  }

  /// 对话流：最后一条助手消息在生成中时头像显示工作状态；
  /// 用户刚发出、助手还没出第一行时补一个“正在处理”的占位。
  List<Widget> _messages(AiSessionDocument document, {bool draftView = false}) {
    final lines = document.messages;
    // 草稿页：单条补充的消息不插到卡片上方，进度和结果显示在那张卡片里。
    bool shown(int i) => !draftView || !controller.hiddenInDraft(lines[i], i);
    final busy = controller.busy && controller.document == document;
    var lastAssistant = -1;
    for (var i = 0; i < lines.length; i++) {
      final role = lines[i].role;
      if (role != 'user' && role != aiImagesRole) lastAssistant = i;
    }
    final waiting =
        busy &&
        !(draftView && controller.correctingRecord != null) &&
        lines.isNotEmpty &&
        (lines.last.role == 'user' || lines.last.role == aiImagesRole);
    return [
      for (var i = 0; i < lines.length; i++)
        if (shown(i))
          _messageLine(
            lines[i],
            document: document,
            working: busy && i == lastAssistant && !waiting,
          ),
      if (waiting) _workingPlaceholder(),
    ];
  }

  Widget _workingPlaceholder() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          const AssistantWorkingAvatar(size: 25, working: true),
          const SizedBox(width: 9),
          Text(
            controller.activity ?? '正在处理…',
            style: const TextStyle(fontSize: 11, color: AssistantVisual.muted),
          ),
        ],
      ),
    );
  }

  Widget _progressBlock(AiProgress progress, {required bool working}) {
    final live = working && controller.busy;
    final steps = progress.steps;
    final done = steps.where((s) => s.state == AiStepState.done).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AssistantWorkingAvatar(size: 32, working: live),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, step) in steps.indexed)
                    _progressStep(step, live: live, number: i + 1),
                  if (live && steps.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: done / steps.length,
                          backgroundColor: const Color(0xFFE5EAF2),
                        ),
                      ),
                    ),
                  if (progress.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        progress.error!,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: AssistantVisual.amber,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressStep(
    AiProgressStep step, {
    required bool live,
    required int number,
  }) {
    // 会话恢复时残留的“进行中”步骤（上次被打断）显示为已中断。
    final state =
        step.state == AiStepState.active && !live
            ? AiStepState.error
            : step.state;
    final (Color dot, Widget mark) = switch (state) {
      AiStepState.done => (
        AssistantVisual.green,
        const Icon(Icons.check, size: 12, color: Colors.white),
      ),
      AiStepState.active => (
        AssistantVisual.primary,
        Text(
          '$number',
          style: const TextStyle(fontSize: 10, color: Colors.white),
        ),
      ),
      AiStepState.error => (
        AssistantVisual.amber,
        const Icon(Icons.priority_high, size: 12, color: Colors.white),
      ),
    };
    final interrupted = step.state == AiStepState.active && !live;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: mark,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              interrupted ? '${step.label}（已中断）' : step.label,
              style: TextStyle(
                fontSize: 12,
                color:
                    state == AiStepState.active
                        ? AssistantVisual.ink
                        : AssistantVisual.muted,
              ),
            ),
          ),
          if (state == AiStepState.active && live) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _messageLine(
    AiChatLine line, {
    required AiSessionDocument document,
    bool working = false,
  }) {
    if (line.role == aiImagesRole) {
      return ChatImageMessage(
        images: imagesOfMessage(line),
        load: (image) => controller.store.readImage(document, image),
      );
    }
    final progress = AiProgress.of(line);
    if (progress != null) return _progressBlock(progress, working: working);
    if (line.role == aiResultRole) {
      return QueryResultView(
        raw: line.text,
        onOpen:
            (record) => showQueryRecordSheet(
              context: context,
              record: record,
              load: controller.patientDetail,
            ),
      );
    }
    if (!aiTraceRoles.contains(line.role)) {
      return AssistantBubble(
        text: line.text,
        mine: line.role == 'user',
        working: working,
      );
    }
    final split = line.text.indexOf('\n');
    final title = split < 0 ? line.text : line.text.substring(0, split);
    final detail = split < 0 ? '' : line.text.substring(split + 1);
    final thinking = line.role == aiThinkingRole;
    return Padding(
      padding: const EdgeInsets.only(left: 32, bottom: 8),
      // 用 Material 承载背景色，ExpansionTile 的水波纹才可见（避免 ListTile 断言）。
      child: Material(
        color: thinking ? AssistantVisual.soft : AssistantVisual.greenLight,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AssistantVisual.line),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              backgroundColor: Colors.transparent,
              collapsedBackgroundColor: Colors.transparent,
              dense: true,
              initiallyExpanded: false,
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              leading: Icon(
                thinking ? Icons.psychology_outlined : Icons.build_outlined,
                size: 18,
                color: AssistantVisual.quiet,
              ),
              title: Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  color: AssistantVisual.quiet,
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    detail.isEmpty ? '（无内容）' : detail,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      fontFamily: 'monospace',
                      color: Color(0xFF4A5568),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _suggestion(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AssistantVisual.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: controller.busy ? null : () => _send(text),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            child: Row(
              children: [
                const Icon(
                  Icons.search,
                  size: 16,
                  color: AssistantVisual.muted,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AssistantVisual.ink,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: AssistantVisual.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _result(AiSessionDocument document) {
    final draft = document.draft;
    final summary = ReceiptSummary(draft, document.results);
    final purchase = document.mode == AiSessionMode.purchase;
    final appointmentBook = isAppointmentBook(document.scopes);
    final receiptGroups =
        purchase
            ? [summary.lines]
            : patientReceiptGroups(
              summary.lines,
              draft?.items ?? const <DraftItem>[],
            );
    final patients = summary.count('patient');
    final appointments = summary.count('appointment');
    final charges = summary.count('charge');
    final materials = createdMaterialCount(summary.lines);
    final purchases = summary.purchaseItems;
    final pending = !summary.allSaved || summary.local > 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 19, 18, 24),
      children: [
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color:
                  pending ? AssistantVisual.soft : AssistantVisual.greenLight,
              shape: BoxShape.circle,
            ),
            child: Icon(
              pending ? Icons.info_outline : Icons.check,
              color: pending ? AssistantVisual.amber : AssistantVisual.green,
              size: 32,
            ),
          ),
        ),
        const SizedBox(height: 15),
        Text(
          summary.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w600,
            color: AssistantVisual.ink,
          ),
        ),
        const SizedBox(height: 9),
        Text(
          summary.description,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11,
            height: 1.9,
            color: AssistantVisual.muted,
          ),
        ),
        const SizedBox(height: 19),
        Row(
          children: [
            if (purchase) ...[
              _stat('${summary.purchases}', '已保存采购单'),
              _stat('$purchases', '采购明细'),
              _stat('$materials', '新增材料'),
            ] else if (appointmentBook) ...[
              _stat('$appointments', '已保存预约'),
              _stat(
                '${draft?.items.where((item) => item.kind == 'appointment' && summary.states[item.label] == '本地已保存／待同步').length ?? 0}',
                '待同步预约',
              ),
              _stat(
                '${draft?.items.where((item) => item.kind == 'appointment' && !item.skipped && !summary.saved(item)).length ?? 0}',
                '未完成预约',
              ),
            ] else ...[
              _stat('$patients', '已处理患者'),
              _stat('$appointments', '新增预约'),
              _stat('$charges', '新增收费明细'),
            ],
          ],
        ),
        if (appointmentBook)
          const Text(
            '预约按已关联患者录入，仅新增预约；可返回本次对话查看原图、关联对象和最终内容。',
            style: AssistantVisual.detailLabel,
          )
        else if (!purchase)
          Text(
            '患者：新增 ${summary.patientAction('新增患者')}，更新 ${summary.patientAction('更新资料')}，关联 ${summary.associatedPatients}。',
            style: AssistantVisual.detailLabel,
          ),
        const SizedBox(height: 19),
        const Text(
          '逐项核对结果',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AssistantVisual.ink,
          ),
        ),
        const SizedBox(height: 12),
        for (final group in receiptGroups)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AssistantVisual.line),
              borderRadius: BorderRadius.circular(AssistantVisual.radius),
            ),
            child: Column(
              children: [
                for (var index = 0; index < group.length; index++)
                  Container(
                    color:
                        !purchase && index == 0 ? AssistantVisual.soft : null,
                    padding: EdgeInsets.only(
                      left: !purchase && index > 0 ? 25 : 13,
                      right: 13,
                    ),
                    child: _receiptRow(
                      receiptEntryOf(
                        group[index],
                        draft?.items ?? const <DraftItem>[],
                      ),
                      header: !purchase && index == 0,
                      divider: index < group.length - 1,
                    ),
                  ),
              ],
            ),
          ),
        AssistantNotice(
          pending
              ? '有项目仍待回传或待核实。不要把待核实当成写入失败后重新录入。'
              : '回执已记录。离线保存不等于已经回传 MySQL。',
          tone: pending ? AssistantNoticeTone.amber : AssistantNoticeTone.green,
          icon: Icons.verified_user_outlined,
        ),
        AssistantSecondaryButton(
          label: '返回本次对话',
          expanded: true,
          onPressed:
              () => setState(() {
                _preferDraft = true;
                _viewConversation = true;
              }),
        ),
        const SizedBox(height: 10),
        AssistantPrimaryButton(label: '新建对话', onPressed: _openSetup),
      ],
    );
  }

  Widget _stat(String value, String label) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AssistantVisual.line),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: AssistantVisual.ink,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 9, color: AssistantVisual.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _receiptRow(
    ReceiptEntry entry, {
    bool header = false,
    bool divider = true,
  }) {
    const red = Color(0xFFC5221F);
    final title = entry.text;
    final detail = entry.reason ?? (entry.local ? '已保存在本机，待回传主库' : '已与主库核对');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border:
            divider
                ? const Border(bottom: BorderSide(color: AssistantVisual.line))
                : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            entry.ok ? Icons.check : Icons.close,
            size: 17,
            color: entry.ok ? AssistantVisual.green : red,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: header ? FontWeight.w600 : FontWeight.w500,
                    color: AssistantVisual.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.8,
                    color: entry.ok ? AssistantVisual.muted : red,
                  ),
                ),
              ],
            ),
          ),
          if (entry.ok)
            AssistantTag(
              entry.local ? '待回传' : '已回查',
              tone:
                  entry.local ? AssistantTagTone.amber : AssistantTagTone.green,
            ),
        ],
      ),
    );
  }

  Widget _composer(AiSessionDocument? document) {
    final query = document?.mode == AiSessionMode.query;
    return AssistantComposer(
      controller: _input,
      enabled: !controller.busy,
      hint: query ? '问一问患者、预约、收费或采购……' : '补充说明，或修改草稿',
      footnote:
          query
              ? '只读查询 · 结果遵守当前账号权限，不会新增、更新或删除数据。'
              : '确认当前已展示的最新草稿后才会写入。关闭页面不会取消或重新提交。',
      onSend: _uploadLocked ? null : () => _send(_input.text),
    );
  }

  Widget _scopeStrip(AiSessionDocument document) {
    final query = document.mode == AiSessionMode.query;
    final purchase = document.mode == AiSessionMode.purchase;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
      decoration: const BoxDecoration(
        color: AssistantVisual.surface,
        border: Border(bottom: BorderSide(color: AssistantVisual.line)),
      ),
      child: Row(
        children: [
          if (query)
            const Row(
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 14,
                  color: AssistantVisual.previewText,
                ),
                SizedBox(width: 6),
                Text(
                  '只读查询',
                  style: TextStyle(
                    fontSize: 10,
                    color: AssistantVisual.previewText,
                  ),
                ),
              ],
            )
          else if (purchase)
            const AssistantTag('采购录入')
          else
            Flexible(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final scope in document.scopes)
                    AssistantTag(_scopeName(scope)),
                ],
              ),
            ),
          const Spacer(),
          Text(
            query
                ? '没有数据修改权限'
                : purchase
                ? '按单头日期'
                : _day(document.anchorDate),
            style: const TextStyle(fontSize: 9, color: AssistantVisual.muted),
          ),
        ],
      ),
    );
  }

  Widget _draftHead(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AssistantVisual.ink,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 1.8,
                    color: AssistantVisual.muted,
                  ),
                ),
              ],
            ),
          ),
          const AssistantTag('待确认', tone: AssistantTagTone.amber),
        ],
      ),
    );
  }

  /// 预约一行：时间 · 项目，后面紧跟牙位标签（同一行，放不下时整体换行）。
  Widget _appointmentLine(String label, DraftItem appointment) {
    final tooth = appointmentToothLine(appointment);
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                height: 2.1,
                color: AssistantVisual.quiet,
              ),
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${_appointmentSummary(appointment)}  '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: _toothTag(tooth),
                  ),
                ],
              ),
              style: const TextStyle(
                fontSize: 11,
                height: 1.9,
                color: AssistantVisual.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toothTag(String? text) {
    final empty = text == null;
    return Container(
      key: const ValueKey('appointment-tooth-tag'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: empty ? AssistantVisual.soft : AssistantVisual.blueLight,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text ?? '牙位未填',
        style: TextStyle(
          fontSize: 10,
          height: 1.5,
          color: empty ? AssistantVisual.quiet : AssistantVisual.blueText,
        ),
      ),
    );
  }

  Widget _infoLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                color: AssistantVisual.quiet,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 11,
                height: 1.9,
                color: AssistantVisual.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _choosePatientButton(DraftItem item) {
    final raw = item.fields['candidates'];
    final count = raw is List ? raw.length : 0;
    return _linkButton(
      count == 0 ? '请选择对应患者' : '$count 位同名或名字相近的患者，请核实是否同一人',
      () => _patients(item),
      amber: true,
    );
  }

  Widget _sectionTitle(String title, {bool first = false}) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: first ? 2 : 14, bottom: 6),
      padding: const EdgeInsets.only(bottom: 4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AssistantVisual.line)),
      ),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AssistantVisual.ink,
        ),
      ),
    );
  }

  Widget _chosenPatient(DraftItem item) {
    final id = item.fields['patientId'];
    final raw = item.fields['candidates'];
    final candidates = raw is List ? raw : const [];
    final chosen =
        controller.document?.selectedPatients.containsKey(item.groupKey) ??
        false;
    final canReselect = candidates.isNotEmpty;
    if (id == -1) {
      return _linkButton(
        '已选择作为新患者录入${canReselect ? ' · 重新选择' : ''}',
        canReselect ? () => _patients(item) : null,
      );
    }
    Map<Object?, Object?>? picked;
    for (final candidate in candidates) {
      if (candidate is Map && candidate['id'] == id) picked = candidate;
    }
    final db = item.fields['db'];
    picked ??= db is Map ? db : null;
    final title = chosen ? '已选择患者' : '已关联患者';
    final details = <String>[
      if (picked != null)
        '${_shown(picked['name'])} · 病历号 ${_shown(picked['medicalRecordNumber'])} · 电话 ${_shown(picked['phone'])}',
      if (picked != null) '地址 ${_shown(picked['address'])}',
    ];
    return _linkButton(
      canReselect ? '$title · 重新选择' : title,
      canReselect ? () => _patients(item) : null,
      details: details,
    );
  }

  /// 待处理项：划线拿不准、无法归属的行直接在卡片里给按钮，一点就生效；
  /// 其他类型仍点开二级面板处理。
  Widget _checkButton(DraftItem item, String check, String label) {
    if (check.startsWith('strikeRow:')) {
      final ref = check.substring('strikeRow:'.length);
      return _inlineChoice(label, [
        // 拿不准时默认建议忽略（主色高亮），仍需用户点一下。
        (
          '忽略',
          true,
          () => _applyInline(
            item,
            () => controller.chooseStrike(ref, keep: false),
            '已忽略这一行',
          ),
        ),
        (
          '保留',
          false,
          () => _applyInline(
            item,
            () => controller.chooseStrike(ref, keep: true),
            '已保留这一行',
          ),
        ),
      ]);
    }
    if (check.startsWith('unattributed:')) {
      final ref = check.substring('unattributed:'.length);
      final canMerge = unattributedRowOf(item)?['canMerge'] == true;
      return _inlineChoice(label, [
        if (canMerge)
          (
            '并入上一位',
            true,
            () => _applyInline(
              item,
              () => controller.chooseRowFate(ref, merge: true),
              '已并入上一位患者',
            ),
          ),
        (
          '忽略',
          !canMerge,
          () => _applyInline(
            item,
            () => controller.chooseRowFate(ref, merge: false),
            '已忽略这一行',
          ),
        ),
      ]);
    }
    return _linkButton(label, () => _resolveCheck(item, check), amber: true);
  }

  Future<void> _applyInline(
    DraftItem item,
    Future<void> Function() run,
    String done,
  ) async {
    final before = controller.banner;
    await run();
    if (!mounted) return;
    final banner = controller.banner;
    if (banner != null && banner.isNotEmpty && banner != before) return;
    SuccessToastManager.show(context, message: done);
  }

  Widget _inlineChoice(
    String label,
    List<(String, bool, VoidCallback)> actions,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        decoration: BoxDecoration(
          color: AssistantVisual.redLight,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AssistantVisual.amberBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: AssistantVisual.amber,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final (text, primary, onTap) in actions) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 30,
                    child:
                        primary
                            ? FilledButton(
                              key: ValueKey('inline-choice-$text'),
                              onPressed: controller.busy ? null : onTap,
                              style: FilledButton.styleFrom(
                                backgroundColor: AssistantVisual.primary,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                textStyle: const TextStyle(fontSize: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(7),
                                ),
                              ),
                              child: Text(text),
                            )
                            : OutlinedButton(
                              key: ValueKey('inline-choice-$text'),
                              onPressed: controller.busy ? null : onTap,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AssistantVisual.ink,
                                backgroundColor: AssistantVisual.surface,
                                side: const BorderSide(
                                  color: AssistantVisual.line,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                textStyle: const TextStyle(fontSize: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(7),
                                ),
                              ),
                              child: Text(text),
                            ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _linkButton(
    String label,
    VoidCallback? onTap, {
    bool amber = false,
    List<String> details = const [],
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Material(
        color: amber ? AssistantVisual.redLight : AssistantVisual.blueLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color:
                amber
                    ? AssistantVisual.amberBorder
                    : AssistantVisual.selectionBorder,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              amber
                                  ? AssistantVisual.amber
                                  : AssistantVisual.blueText,
                        ),
                      ),
                      for (final line in details)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            line,
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.4,
                              color: AssistantVisual.ink,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color:
                        amber
                            ? AssistantVisual.amber
                            : AssistantVisual.blueText,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _warnBox(String text) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: AssistantVisual.amberLight,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        _rows(text),
        style: const TextStyle(
          fontSize: 10,
          height: 1.8,
          color: AssistantVisual.amber,
        ),
      ),
    );
  }

  void _pickMode(AiSessionMode mode) {
    setState(() {
      if (_picked == mode) {
        _picked = AiSessionMode.query;
        _scopes.clear();
        return;
      }
      _picked = mode;
      _scopes
        ..clear()
        ..addAll(
          mode == AiSessionMode.patient
              ? {AiScope.patient, AiScope.finance}
              : const {},
        );
    });
  }

  void _toggleScope(AiScope scope) {
    setState(() {
      final next = toggleEntryScope(_scopes, scope);
      _scopes
        ..clear()
        ..addAll(next);
      if (_scopes.isEmpty) _picked = AiSessionMode.query;
    });
  }

  Future<void> _start() async {
    final mode =
        _scopes.isEmpty && _picked == AiSessionMode.patient
            ? AiSessionMode.query
            : _picked;
    if (mode != AiSessionMode.query &&
        !allowWriteEntry(context, onlineOnly: true)) {
      return;
    }
    await controller.createSession(
      mode,
      mode == AiSessionMode.patient ? Set<AiScope>.of(_scopes) : const {},
    );
    if (!mounted) return;
    setState(() {
      _history = false;
      _preferDraft = false;
      _viewConversation = false;
    });
  }

  Future<void> _openHistory() async {
    await controller.openHistory();
    if (!mounted) return;
    setState(() => _history = true);
  }

  Future<void> _openSetup() async {
    controller.showSetup = true;
    setState(() {
      _history = false;
      _preferDraft = false;
      _viewConversation = false;
      _picked = AiSessionMode.query;
      _scopes.clear();
    });
    await controller.openHistory();
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => AssistantSettingsScreen(
              controller: controller,
              onOpenHistory: () {
                if (!mounted) return;
                _openHistory();
              },
            ),
      ),
    );
  }

  Future<void> _send(String text) async {
    final value = text.trim();
    final document = controller.document;
    final hasImages =
        document != null && controller.unsentImages(document).isNotEmpty;
    if ((value.isEmpty && !hasImages) || _uploadLocked) return;
    if (!await controller.checkEntryConnection() || !mounted) return;
    _input.clear();
    await controller.send(value, refresh: _refreshClinic);
  }

  /// 模型忙或图片还在处理时：不能再选图，也不能发送。
  bool get _uploadLocked =>
      controller.busy ||
      controller.checkingOnline ||
      controller.preparingImages;

  /// 调起系统相机拍一张；拍完加入待发送，可以再点“拍照”继续拍下一张，最后一起发送。
  Future<void> _capture() async {
    if (_uploadLocked || !await controller.checkEntryConnection() || !mounted) {
      return;
    }
    final XFile? shot;
    try {
      shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        // 相机先限到 3000、质量 95 省内存；之后统一摆正、缩到 2048、JPEG 85。
        imageQuality: 95,
        maxWidth: 3000,
        maxHeight: 3000,
      );
    } catch (e) {
      debugPrint('[AI] camera failed: $e');
      if (mounted) {
        SuccessToastManager.showError(context, message: '打开相机失败：$e');
      }
      return;
    }
    if (shot == null) return;
    final mime = imageMimeFromName(shot.name) ?? 'image/jpeg';
    final before = controller.document?.images.length ?? 0;
    final errors = await controller.addImages([
      ImageUploadSource(
        name: shot.name,
        mimeType: mime,
        read: shot.readAsBytes,
      ),
    ]);
    if (!mounted) return;
    if (errors.isNotEmpty) {
      SuccessToastManager.showError(context, message: '照片添加失败：${errors.first}');
      return;
    }
    final after = controller.document?.images.length ?? 0;
    if (after > before) {
      SuccessToastManager.show(
        context,
        message: '已添加第 $after 张。可以继续拍下一张，拍完点发送。',
      );
    }
  }

  Future<void> _pick(FileType type) async {
    if (_uploadLocked || !await controller.checkEntryConnection() || !mounted) {
      return;
    }
    // FileType.image 走系统相册/照片选择器（仅显示已被媒体库索引的图片）；
    // FileType.custom 走系统文档选择器，可浏览任意文件夹。
    final FilePickerResult? result;
    try {
      result = await FilePicker.pickFiles(
        type: type,
        allowedExtensions:
            type == FileType.custom ? const ['jpg', 'jpeg', 'png'] : null,
        allowMultiple: true,
        // 不让选择器先把所有文件读进内存（选多张大图时会卡住很久、没有任何反馈），
        // 返回后按路径逐张读取，界面上能看到每张的进度。
        withData: false,
      );
    } catch (e) {
      debugPrint('[AI] pick files failed: $e');
      if (mounted) {
        SuccessToastManager.showError(context, message: '打开选择器失败：$e');
      }
      return;
    }
    if (result == null) return;
    var rejected = 0;
    final sources = <ImageUploadSource>[];
    for (final file in result.files) {
      final name = file.name;
      final mime = imageMimeFromName(name);
      final path = file.path;
      final bytes = file.bytes;
      if (mime == null || (path == null && bytes == null)) {
        rejected++;
        continue;
      }
      sources.add(
        ImageUploadSource(
          name: name,
          mimeType: mime,
          read: () async => bytes ?? await File(path!).readAsBytes(),
        ),
      );
    }
    if (rejected > 0 && mounted) {
      SuccessToastManager.showError(
        context,
        message: '有 $rejected 个文件未添加：只接受 jpg、jpeg 或 png。',
      );
    }
    final errors = await controller.addImages(sources);
    if (errors.isNotEmpty && mounted) {
      SuccessToastManager.showError(
        context,
        message:
            errors.length == 1
                ? '图片添加失败：${errors.first}'
                : '有 ${errors.length} 张图片添加失败，见待发送区。',
      );
    }
  }

  Future<void> _previewImage(
    AiSessionDocument document,
    AiSessionImage image,
  ) async {
    final bytes = await controller.store.readImage(document, image);
    if (!mounted) return;
    await showAssistantSheet<void>(
      context: context,
      title: '图片预览',
      body:
          (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                image.id,
                style: const TextStyle(
                  fontSize: 11,
                  color: AssistantVisual.muted,
                ),
              ),
              const SizedBox(height: 12),
              Image.memory(Uint8List.fromList(bytes), fit: BoxFit.contain),
            ],
          ),
    );
  }

  Future<void> _patients(DraftItem item) async {
    final raw = item.fields['candidates'];
    if (raw is! List) return;
    final current = item.fields['patientId'];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => _PatientChoiceSheet(
            candidates: raw,
            allowNew:
                controller.document?.scopes.contains(AiScope.patient) ?? false,
            initialId: current is int ? current : null,
            onConfirm: (id) {
              final group = item.groupKey;
              if (group != null) controller.choosePatient(group, id);
            },
          ),
    );
  }

  Future<void> _materials(DraftItem item) async {
    final raw = item.fields['candidates'];
    if (raw is! List) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => _MaterialChoiceSheet(
            candidates: raw,
            paperName: item.fields['rawName']?.toString() ?? '',
            selected:
                item.action == DraftAction.exists
                    ? _intOf(item.fields['materialId'])
                    : item.action == DraftAction.create
                    ? -1
                    : null,
            onConfirm: (id) {
              final draft = controller.document?.draft;
              final head = draft == null ? null : purchaseSheetOf(draft, item);
              _anchored(
                recordKeyOf(head ?? item),
                () => controller.choosePurchase(
                  _forMaterialRows(
                    item,
                    'material',
                    id == null ? 'create' : 'link:$id',
                  ),
                ),
              );
            },
          ),
    );
  }

  Future<void> _records(DraftItem item) async {
    final raw = item.fields['financialRecordChoices'];
    if (raw is! List) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => _RecordChoiceSheet(
            ids: raw,
            onConfirm: (id) => controller.chooseFinancial(item.label, id),
          ),
    );
  }

  /// 识别出的患者资料全部列出：短字段一行三个，地址独占一行完整换行。
  Widget _patientFields(DraftItem head) {
    final f = head.fields;
    final db = f['db'] is Map ? f['db'] as Map : null;
    final conflicts = <String, Map<Object?, Object?>>{
      if (f['conflicts'] is List)
        for (final c in f['conflicts'] as List)
          if (c is Map) c['key'].toString(): c,
    };
    final fills = f['fills'] is List ? (f['fills'] as List) : const [];
    final resolution = f['resolution'];
    final chosen =
        resolution is Map && resolution['fields'] is Map
            ? resolution['fields'] as Map
            : const {};
    final isNew = f['patientId'] == null;
    Widget cell(String label, String value, {String? key}) {
      String? note;
      if (key != null && conflicts.containsKey(key)) {
        final c = conflicts[key]!;
        final pick = chosen[key];
        note =
            pick == 'paper'
                ? '改为纸上（库里 ${_shown(c['db'])}）'
                : '保留库里：${_shown(c['db'])}（纸上 ${_shown(c['paper'])}）';
      } else if (key != null && fills.contains(key)) {
        note = '库里未填写，将补上';
      }
      final tag =
          key == null || isNew ? null : patientCardFieldTagStatus(head, key);
      if (tag == 'nofill') note = '库里未填写，本次不补';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  color: AssistantVisual.quiet,
                ),
              ),
              if (tag != null) ...[
                const SizedBox(width: 4),
                FieldChoiceTag(
                  tag,
                  key: ValueKey('field-tag-${head.id}-$key'),
                  dense: true,
                ),
              ],
            ],
          ),
          Text(
            value,
            softWrap: true,
            style: const TextStyle(
              fontSize: 11,
              height: 1.5,
              color: AssistantVisual.ink,
            ),
          ),
          if (note != null)
            Text(
              note,
              softWrap: true,
              style: const TextStyle(
                fontSize: 9,
                height: 1.4,
                color: AssistantVisual.quiet,
              ),
            ),
        ],
      );
    }

    String willWrite(String key, {String empty = '未填写'}) =>
        patientFieldWillWriteShown(
          head,
          key,
          format: (v) => _shown(v, empty: empty),
          empty: empty,
        );
    final short = <Widget>[
      cell('姓名', willWrite('name'), key: 'name'),
      cell('性别', willWrite('gender'), key: 'gender'),
      cell('年龄', patientDraftAge(head), key: 'age'),
      cell('电话', willWrite('phone'), key: 'phone'),
      if (isNew) cell('初诊日期', _shown(f['visitDate'])),
      if (!isNew) cell('本次就诊', _shown(f['visitDate'])),
      if (db != null) ...[
        cell('初诊日期', _shown(db['firstVisitDate'])),
        cell(
          '病历号',
          _shown(db['medicalRecordNumber']),
          key: 'medicalRecordNumber',
        ),
        cell('最近就诊', _shown(db['lastVisitDate'])),
        cell('患者编号', _shown(f['patientId'])),
      ],
    ];
    return Padding(
      key: ValueKey('patient-fields-${head.id}'),
      padding: const EdgeInsets.only(top: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 8.0;
          final width = (constraints.maxWidth - gap * 2) / 3;
          return Wrap(
            spacing: gap,
            runSpacing: 6,
            children: [
              for (final widget in short) SizedBox(width: width, child: widget),
              SizedBox(
                width: constraints.maxWidth,
                child: cell('地址', willWrite('address'), key: 'address'),
              ),
              if (patientConflictHint(head) case final hint?)
                SizedBox(
                  width: constraints.maxWidth,
                  child: Text(
                    hint,
                    key: ValueKey('patient-conflict-hint-${head.id}'),
                    style: const TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.quiet,
                    ),
                  ),
                ),
              if (db != null) ...[
                SizedBox(
                  width: constraints.maxWidth,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: ValueKey('patient-compare-${head.id}'),
                      onPressed: () => _comparePatient(head),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      icon: const Icon(
                        Icons.compare_arrows_rounded,
                        size: 14,
                        color: AssistantVisual.primary,
                      ),
                      label: Text(
                        conflicts.isEmpty
                            ? '新旧资料对比'
                            : '新旧资料对比（${conflicts.length} 项不同）',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AssistantVisual.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth,
                  child: Text(
                    _patientAppendHint(head),
                    key: ValueKey('patient-append-hint-${head.id}'),
                    style: const TextStyle(
                      fontSize: 10,
                      height: 1.4,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// 已关联老患者：卡片上一句说明本次牙位／收费是追加，不是新建覆盖。
  String _patientAppendHint(DraftItem head) {
    final draft = controller.document?.draft;
    final tooth =
        draft?.items
            .where(
              (item) =>
                  item.kind == 'tooth' &&
                  (item.groupKey ?? item.id) == (head.groupKey ?? head.id),
            )
            .firstOrNull;
    final existing = tooth?.fields['existingJson'];
    final rows = dentalHistoryRowCount(existing is String ? existing : null);
    if (rows > 0) {
      return '库中已有 $rows 行牙位；本次就诊／收费追加到该患者后面，不覆盖旧史。';
    }
    return '库中暂无牙位记录；本次就诊／收费将写入该患者，不另建新档。';
  }

  /// 按识别出的 dental_condition JSON 画当天的十字图，本次新增的淡蓝底标出。
  Widget _toothChart(
    DraftItem tooth, {
    required String patientTitle,
    String? patientName,
    bool readOnly = false,
  }) {
    final json = tooth.fields['dentalJson'];
    final date = tooth.fields['date']?.toString();
    final editable =
        !readOnly &&
        !controller.isRecordLocked(tooth) &&
        controller.toothRowsOf(tooth).isNotEmpty;
    void adjust() =>
        _openToothAdjust(tooth, patientTitle: patientTitle, name: patientName);
    if (json is! String) {
      return _toothCheckCard(
        tooth,
        date: date,
        onOpenCross: editable ? adjust : null,
        onConfirm: editable ? () => _confirmTooth(tooth) : null,
        onAdjust: editable ? adjust : null,
      );
    }
    final highlight = <String>{
      if (tooth.fields['newSlots'] is List)
        for (final slot in tooth.fields['newSlots'] as List) slot.toString(),
    };
    final resolution = tooth.fields['resolution'];
    if (resolution is Map && resolution['overflow'] is Map) {
      for (final value in (resolution['overflow'] as Map).values) {
        if (value != null && value != 'skip') highlight.add(value.toString());
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '牙位（淡蓝底为本次新增）',
            style: TextStyle(fontSize: 10, color: AssistantVisual.quiet),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            key: ValueKey('tooth-chart-${tooth.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: editable ? adjust : null,
            child: CompactDentalChart(
              dentalConditionJson: _dayOnly(json, date),
              highlight: highlight,
            ),
          ),
          if (editable)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text(
                '点十字可调整牙位',
                style: TextStyle(fontSize: 9, color: AssistantVisual.quiet),
              ),
            ),
          if (tooth.fields['patientId'] != null ||
              tooth.fields['existingJson'] is String)
            _toothSafety(tooth, json, date, highlight),
        ],
      ),
    );
  }

  /// 牙位待确认：提示原因，【确认无误】一键放行，【调整】打开调整页。
  Widget _toothCheckCard(
    DraftItem tooth, {
    required String? date,
    VoidCallback? onConfirm,
    VoidCallback? onAdjust,
    VoidCallback? onOpenCross,
    String? checkReason,
    bool needsConfirmation = true,
  }) {
    final rows = controller.toothRowsOf(tooth);
    return Container(
      key: ValueKey('tooth-check-${tooth.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 6),
      decoration: BoxDecoration(
        color:
            needsConfirmation
                ? AssistantVisual.amberLight
                : AssistantVisual.blueLight,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '牙位 ${_shown(date)} · ${_shown(checkReason ?? tooth.blockReason)}',
            style: TextStyle(
              fontSize: 10,
              height: 1.6,
              color:
                  needsConfirmation
                      ? AssistantVisual.amber
                      : AssistantVisual.primary,
            ),
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final row in rows) _toothCheckRow(row, onOpenCross),
              ],
            ),
          ],
          if (onConfirm != null || onAdjust != null || rows.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (rows.isNotEmpty)
                  TextButton(
                    key: ValueKey('tooth-open-image-${tooth.id}'),
                    onPressed:
                        () => _openFullImage(
                          rows.first.imageId,
                          rowIndex: rows.first.rowIndex,
                        ),
                    child: const Text('查看原图', style: TextStyle(fontSize: 12)),
                  ),
                if (tooth.fields['appointmentToothReviewed'] == true)
                  AssistantTag(
                    '已确认',
                    key: ValueKey('tooth-reviewed-${tooth.id}'),
                    tone: AssistantTagTone.green,
                  )
                else if (onConfirm != null)
                  TextButton(
                    key: ValueKey('tooth-confirm-${tooth.id}'),
                    onPressed: onConfirm,
                    child: const Text('确认无误', style: TextStyle(fontSize: 12)),
                  ),
                if (onAdjust != null)
                  FilledButton.tonal(
                    key: ValueKey('tooth-adjust-${tooth.id}'),
                    onPressed: onAdjust,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('调整', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// 待确认卡片里的一个十字（点开调整页）。
  Widget _toothCheckRow(PaperRow row, VoidCallback? onOpenCross) {
    final tooth = row.tooth ?? const ToothCross();
    return GestureDetector(
      key: ValueKey('tooth-check-cross-${row.imageId}#${row.rowIndex}'),
      behavior: HitTestBehavior.opaque,
      onTap: onOpenCross,
      child: Container(
        width: 116,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: AssistantVisual.surface,
          borderRadius: BorderRadius.circular(6),
        ),
        child: CompactToothCross(
          cross: DentalCross(
            tooth.topLeft,
            tooth.topRight,
            tooth.bottomLeft,
            tooth.bottomRight,
            blankToNull(
                  isAppointmentBook(controller.document?.scopes ?? {})
                      ? row.appointmentItem
                      : row.visitItem,
                ) ??
                tooth.note,
          ),
        ),
      ),
    );
  }

  Future<void> _confirmTooth(DraftItem tooth) async {
    final done = await controller.confirmTooth(tooth);
    if (!mounted || !done) return;
    SuccessToastManager.show(context, message: '已确认牙位');
  }

  Future<void> _openToothAdjust(
    DraftItem tooth, {
    required String patientTitle,
    String? name,
  }) async {
    final rows = controller.toothRowsOf(tooth);
    if (rows.isEmpty) return;
    final imageIds = [
      for (final image in controller.document?.images ?? const []) image.id,
    ];
    String rowLabel(PaperRow row) {
      final position = imageIds.indexOf(row.imageId);
      final prefix =
          imageIds.length > 1 && position >= 0 ? '图${position + 1} ' : '';
      return '$prefix第${row.rowIndex}行';
    }

    final crosses = <ToothAdjustCross>[
      for (final row in rows)
        ToothAdjustCross(
          ref: '${row.imageId}#${row.rowIndex}',
          rowLabel: rowLabel(row),
          note:
              tooth.kind == 'tooth'
                  ? (blankToNull(row.visitItem) ?? row.tooth?.note ?? '')
                  : null,
          teeth: {
            DentalQuadrant.topLeft: row.tooth?.topLeft ?? '',
            DentalQuadrant.topRight: row.tooth?.topRight ?? '',
            DentalQuadrant.bottomLeft: row.tooth?.bottomLeft ?? '',
            DentalQuadrant.bottomRight: row.tooth?.bottomRight ?? '',
          },
          needsCheck: row.tooth?.needsCheck == true,
        ),
    ];
    if (!mounted) return;
    final first = rows.first;
    final title = [
      patientTitle,
      rows.length > 1
          ? rowLabel(first).replaceFirst('行', '–${rows.last.rowIndex}行')
          : rowLabel(first),
    ].join(' · ');
    final result = await ToothAdjustSheet.show(
      context,
      title: '$title${name == null || name.isEmpty ? '' : '  $name'}',
      draft: ToothAdjustDraft(crosses),
      onOpenImage: (ref) {
        final row =
            rows
                .where((row) => '${row.imageId}#${row.rowIndex}' == ref)
                .firstOrNull;
        if (row != null) _openFullImage(row.imageId, rowIndex: row.rowIndex);
      },
    );
    if (result == null || !mounted) return;
    final done = await controller.saveToothEdits(tooth, result);
    if (!mounted || !done) return;
    SuccessToastManager.show(context, message: '已保存');
  }

  void _openFullImage(String imageId, {int? rowIndex}) {
    final document = controller.document;
    if (document == null) return;
    final images = document.images;
    final index = images.indexWhere((image) => image.id == imageId);
    if (index < 0) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder:
            (_) => ChatImageViewer(
              images: images,
              initial: index,
              sourceLabel: rowIndex == null ? null : '纸表第 $rowIndex 行',
              load: (image) => controller.store.readImage(document, image),
            ),
      ),
    );
  }

  /// 无新旧可选时：仍标明确认后库中会留下什么（避免姓名两端相同却看不出保留哪边）。
  Widget _compareWriteSame({
    required String name,
    required String old,
    required String paper,
  }) {
    const green = Color(0xFF2E7D32);
    const blue = Color(0xFF1565C0);
    const muted = Color(0xFF8A8F98);
    final (String text, Color color) = switch (name) {
      '病历号' || '初诊日期' => ('保留', green),
      '本次就诊' => ('写入', blue),
      _ when old == paper || paper == '—' || paper == '不修改' || old == '—' => (
        '保留',
        green,
      ),
      _ => ('—', muted),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        key: ValueKey('compare-write-same-$name'),
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  /// 已关联的老患者：逐项并排对比库里和纸上的资料，不同的字段逐项选旧或新。
  Future<void> _comparePatient(DraftItem item) async {
    // 已录入：只能查看，不能再切换新旧选择。
    final readOnly = controller.isRecordLocked(item);
    final f = item.fields;
    final db = f['db'] is Map ? f['db'] as Map : const {};
    final conflicts = <String, Map<Object?, Object?>>{
      if (f['conflicts'] is List)
        for (final c in f['conflicts'] as List)
          if (c is Map) c['key'].toString(): c,
    };
    final fills = f['fills'] is List ? (f['fills'] as List) : const [];
    final resolution = f['resolution'];
    final picks = <String, String>{
      if (resolution is Map && resolution['fields'] is Map)
        for (final e in (resolution['fields'] as Map).entries)
          e.key.toString(): e.value.toString(),
    };
    String paperShown(String key, Object? fieldValue) {
      final c = conflicts[key];
      if (c != null) return _shown(c['paper']);
      return _shown(fieldValue);
    }

    String dbShown(String key, Object? fieldValue) {
      final c = conflicts[key];
      if (c != null) return _shown(c['db']);
      return _shown(fieldValue);
    }

    // 姓名也进可选冲突：默认保留库中，可改用纸上；写入列始终标明将写入哪一侧。
    final rows = <(String, String?, String, String)>[
      (
        '姓名',
        'name',
        dbShown('name', db['name']),
        paperShown('name', f['name']),
      ),
      (
        '性别',
        'gender',
        dbShown('gender', db['gender']),
        paperShown('gender', f['gender']),
      ),
      (
        '年龄',
        'age',
        conflicts.containsKey('age')
            ? _shown(conflicts['age']?['db'])
            : formatDraftAge(db['age']),
        conflicts.containsKey('age')
            ? _shown(conflicts['age']?['paper'])
            : formatDraftAge(f['age']),
      ),
      (
        '电话',
        'phone',
        dbShown('phone', db['phone']),
        paperShown('phone', f['phone']),
      ),
      (
        '地址',
        'address',
        dbShown('address', db['address']),
        paperShown('address', f['address']),
      ),
      ('病历号', 'medicalRecordNumber', _shown(db['medicalRecordNumber']), '—'),
      ('初诊日期', null, _shown(db['firstVisitDate']), '不修改'),
      ('本次就诊', null, '—', _shown(f['visitDate'])),
    ];
    const label = TextStyle(fontSize: 10, color: AssistantVisual.quiet);
    const value = TextStyle(
      fontSize: 11,
      height: 1.5,
      color: AssistantVisual.ink,
    );
    final result = await showAssistantSheet<Map<String, String>>(
      context: context,
      title: '${item.label} 新旧资料对比',
      body:
          (sheetContext) => StatefulBuilder(
            builder: (context, setSheet) {
              String statusOf(String? key) {
                if (key == null) return 'same';
                // 绑定后病历号永远保留库中号码。
                if (key == 'medicalRecordNumber') return 'keep';
                final pick = picks[key];
                if (conflicts.containsKey(key)) {
                  return pick == 'paper' ? 'update' : 'keep';
                }
                if (fills.contains(key)) {
                  return pick == 'db' ? 'nofill' : 'fill';
                }
                return 'same';
              }

              Future<void> applyPicksLive() async {
                if (readOnly) return;
                final payload = <String, String>{
                  for (final key in [
                    ...conflicts.keys,
                    for (final f in fills) f.toString(),
                  ])
                    key:
                        picks[key] ??
                        (conflicts.containsKey(key) ? 'db' : 'paper'),
                };
                await controller.resolveItem(item.id, {'fields': payload});
              }

              Widget side(
                String? key,
                String text,
                String status, {
                required bool old,
              }) {
                final choosable =
                    key != null &&
                    key != 'medicalRecordNumber' &&
                    (conflicts.containsKey(key) || fills.contains(key));
                final (Color? tint, String? tag) = switch (status) {
                  'keep' when old => (fieldChoiceTint('keep'), 'keep'),
                  'nofill' when old => (fieldChoiceTint('nofill'), 'nofill'),
                  'update' when !old => (fieldChoiceTint('update'), 'update'),
                  'fill' when !old => (fieldChoiceTint('fill'), 'fill'),
                  // 两端相同也标出「保留库中」，避免姓名改对后再对比看不出写哪边。
                  'same'
                      when old &&
                          key != null &&
                          text.isNotEmpty &&
                          text != '未填写' =>
                    (fieldChoiceTint('keep'), 'keep'),
                  _ => (null, null),
                };
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Material(
                      key: ValueKey(
                        'compare-cell-$key-${old ? 'db' : 'paper'}',
                      ),
                      color: tint ?? Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap:
                            choosable && !readOnly
                                ? () {
                                  setSheet(
                                    () => picks[key] = old ? 'db' : 'paper',
                                  );
                                  applyPicksLive();
                                }
                                : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(text, softWrap: true, style: value),
                              if (tag != null)
                                FieldChoiceTag(
                                  tag,
                                  key: ValueKey(
                                    'compare-tag-$key-${old ? 'db' : 'paper'}',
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

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FieldChoiceTag('keep'),
                      Text('保留库里', style: label),
                      FieldChoiceTag('update'),
                      Text('改用纸上', style: label),
                      FieldChoiceTag('fill'),
                      Text('库里为空，用纸上补', style: label),
                      FieldChoiceTag('nofill'),
                      Text('库里为空，不补', style: label),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _patientAppendHint(item),
                    key: const ValueKey('compare-append-hint'),
                    style: const TextStyle(
                      fontSize: 10,
                      height: 1.4,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    readOnly
                        ? '已录入，仅可查看；彩色标记为当时写入库中的选择'
                        : '点左右两侧或右侧按钮选择将写入库中的值（绿=保留库中，蓝=改用纸上，橙=补上）',
                    key: const ValueKey('compare-hint'),
                    style: label,
                  ),
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      SizedBox(width: 44, child: Text('字段', style: label)),
                      Expanded(child: Text('库中（旧）', style: label)),
                      Expanded(child: Text('纸上（新）', style: label)),
                      SizedBox(width: 56, child: Text('将写入', style: label)),
                    ],
                  ),
                  const Divider(height: 10, color: AssistantVisual.line),
                  for (final (name, key, old, paper) in rows) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 44, child: Text(name, style: label)),
                        side(key, old, statusOf(key), old: true),
                        side(key, paper, statusOf(key), old: false),
                        SizedBox(
                          width: 56,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child:
                                key != null &&
                                        key != 'medicalRecordNumber' &&
                                        (conflicts.containsKey(key) ||
                                            fills.contains(key))
                                    ? FieldChoiceSwitch(
                                      key: ValueKey('compare-switch-$key'),
                                      conflict: conflicts.containsKey(key),
                                      usePaper:
                                          (picks[key] ??
                                              (conflicts.containsKey(key)
                                                  ? 'db'
                                                  : 'paper')) ==
                                          'paper',
                                      primary: AssistantVisual.primary,
                                      onToggle:
                                          readOnly
                                              ? null
                                              : () {
                                                setSheet(() {
                                                  final cur =
                                                      picks[key] ??
                                                      (conflicts.containsKey(
                                                            key,
                                                          )
                                                          ? 'db'
                                                          : 'paper');
                                                  picks[key] =
                                                      cur == 'paper'
                                                          ? 'db'
                                                          : 'paper';
                                                });
                                                applyPicksLive();
                                              },
                                    )
                                    : _compareWriteSame(
                                      name: name,
                                      old: old,
                                      paper: paper,
                                    ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 12, color: AssistantVisual.line),
                  ],
                  const Text(
                    '初诊日期以库里为准，本次就诊日期只作为就诊／收费日期，不会改初诊日期。',
                    style: label,
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed:
                        readOnly || (conflicts.isEmpty && fills.isEmpty)
                            ? () => Navigator.pop(sheetContext)
                            : () => Navigator.pop(sheetContext, {
                              for (final key in [
                                ...conflicts.keys,
                                for (final f in fills) f.toString(),
                              ])
                                key:
                                    picks[key] ??
                                    (conflicts.containsKey(key)
                                        ? 'db'
                                        : 'paper'),
                            }),
                    style: FilledButton.styleFrom(
                      backgroundColor: AssistantVisual.primary,
                    ),
                    child: Text(
                      readOnly || (conflicts.isEmpty && fills.isEmpty)
                          ? '知道了'
                          : '确定',
                    ),
                  ),
                ],
              );
            },
          ),
    );
    if (readOnly || result == null || result.isEmpty || !mounted) return;
    await controller.resolveItem(item.id, {'fields': result});
  }

  /// 已有患者：说明本次写到哪一行、第几个十字，点开看全部已有牙位行。
  Widget _toothSafety(
    DraftItem tooth,
    String json,
    String? date,
    Set<String> highlight,
  ) {
    final existing = tooth.fields['existingJson'];
    final notice = toothSafetyNotice(
      existingJson: existing is String ? existing : null,
      date: date ?? '',
      newSlots: [
        if (tooth.fields['newSlots'] is List)
          for (final slot in tooth.fields['newSlots'] as List) slot.toString(),
      ],
    );
    final open = _expandedTeeth.contains(tooth.id);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        key: ValueKey('tooth-safety-panel-${tooth.id}'),
        color: AssistantVisual.surface,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AssistantVisual.line),
          borderRadius: BorderRadius.circular(8),
        ),
        child: InkWell(
          key: ValueKey('tooth-safety-${tooth.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap:
              () => setState(() {
                if (!_expandedTeeth.remove(tooth.id)) {
                  _expandedTeeth.add(tooth.id);
                }
              }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.shield_outlined,
                      size: 14,
                      color: AssistantVisual.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        notice,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 10,
                          height: 1.5,
                          color: AssistantVisual.ink,
                        ),
                      ),
                    ),
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                      color: AssistantVisual.muted,
                    ),
                  ],
                ),
                if (open) ...[
                  const SizedBox(height: 6),
                  const Text(
                    '其他日期的已有牙位（本次日期那一行见上方）',
                    style: TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.quiet,
                    ),
                  ),
                  const SizedBox(height: 4),
                  CompactDentalChart(
                    dentalConditionJson: _dayOnly(json, date, exclude: true),
                    highlight: highlight,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _chargeSummary(DraftItem item) {
    final receivable =
        item.fields['receivableBlank'] == true
            ? '未写（按 0）'
            : _yuan(item.fields['itemPrice']);
    final received =
        item.fields['receivedBlank'] == true
            ? '未写（按 0）'
            : _yuan(item.fields['totalPrice']);
    final method = item.fields['paymentMethod'];
    final payment =
        method != null
            ? method.toString()
            : item.fields['paymentConfirmedEmpty'] == true
            ? '已确认留空'
            : '未写';
    return '${_shown(item.fields['itemName'])} · 应收 $receivable · 实收 $received · $payment';
  }

  String _appointmentSummary(DraftItem item) {
    final date = item.fields['date'];
    final when = date == null ? '日期待补' : '$date ${_shown(item.fields['time'])}';
    return '$when · ${_shown(item.fields['item'])}';
  }

  /// 没有挂在患者卡片里的孤立收费项目行（范围内第一行、或上一行缺日期）。
  Iterable<DraftItem> _looseOrphans(List<DraftItem> items) {
    final patientGroups = {
      for (final item in items)
        if (item.kind == 'patient') item.groupKey ?? item.id,
    };
    return items.where(
      (item) =>
          item.kind == 'orphan' &&
          !item.skipped &&
          !patientGroups.contains(item.groupKey ?? item.id),
    );
  }

  Widget _orphanCard(DraftItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _rows('${item.label} · ${item.source}'),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AssistantVisual.ink,
            ),
          ),
          for (final check in pendingChecks(item))
            _checkButton(item, check, _rows(checkMessage(item, check))),
        ],
      ),
    );
  }

  Future<void> _resolveOrphanLine(DraftItem item, String check) async {
    final ref = check.substring('orphanLine:'.length);
    final line =
        orphanLinesOf(item).where((entry) => entry['ref'] == ref).firstOrNull;
    if (line == null) return;
    final canMerge = line['canMerge'] == true;
    final picked = await showAssistantSheet<String>(
      context: context,
      title: _rows('第 ${line['row']} 行收费项目'),
      body:
          (sheetContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                canMerge
                    ? '这一行只识别出收费项目「${line['text']}」，没有金额。'
                        '如果是上一行收费项目写不下换到这一行，选“并入上一条收费项目”，会原样接在后面；否则选“忽略”。'
                    : '这一行只识别出收费项目「${line['text']}」，没有金额，前面也没有可并入的收费。'
                        '可以选“忽略”，或在下方对话框说明这一行应该怎么录。',
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: AssistantVisual.muted,
                ),
              ),
              if (canMerge)
                _linkButton(
                  '并入上一条收费项目',
                  () => Navigator.pop(sheetContext, 'merge'),
                ),
              _linkButton(
                '忽略',
                () => Navigator.pop(sheetContext, 'ignore'),
                amber: true,
              ),
            ],
          ),
    );
    if (picked == null || !mounted) return;
    await controller.resolveItem(item.id, {
      'orphan': {ref: picked},
    });
    if (!mounted) return;
    SuccessToastManager.show(
      context,
      message:
          picked == 'merge'
              ? '已并入：${item.fields['itemName']}'
              : _rows('已忽略第 ${line['row']} 行收费项目'),
    );
  }

  Future<void> _resolveCheck(DraftItem item, String check) async {
    if (check.startsWith('strikeRow:')) {
      await _resolveStrike(item, check.substring('strikeRow:'.length));
      return;
    }
    if (check.startsWith('orphanLine:')) {
      await _resolveOrphanLine(item, check);
      return;
    }
    if (check.startsWith('sheetFix:') || check.startsWith('lineFix:')) {
      await _resolvePurchaseFix(item, check);
      return;
    }
    switch (check) {
      case 'chargeItem':
        await _resolveChargeItem(item);
      case 'payment':
        await _resolvePayment(item);
      case 'appointmentDate':
        await _resolveAppointmentDate(item);
      case 'toothOverflow':
        await _resolveOverflow(item);
    }
  }

  /// 划线拿不准：保留这一行（按纸面导入）或忽略（当作整行作废）。
  Future<void> _resolveStrike(DraftItem item, String ref) async {
    final strike =
        strikeRowsOf(item).where((entry) => entry['ref'] == ref).firstOrNull;
    if (strike == null) return;
    final note = strike['note']?.toString();
    final text = strike['text']?.toString() ?? '';
    final keep = await showAssistantSheet<bool>(
      context: context,
      title: '第${strike['row']}行有划线',
      body:
          (sheetContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  '拿不准这一行是整行作废，还是只改了某一格。请对照原图选择。',
                  if (note != null && note.isNotEmpty) '识别说明：$note',
                  if (text.isNotEmpty) '纸面内容：$text',
                ].join('\n'),
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: AssistantVisual.muted,
                ),
              ),
              const SizedBox(height: 8),
              _linkButton(
                '保留这一行（按识别结果导入）',
                () => Navigator.pop(sheetContext, true),
              ),
              _linkButton(
                '忽略这一行（整行作废，不导入）',
                () => Navigator.pop(sheetContext, false),
                amber: true,
              ),
            ],
          ),
    );
    if (keep == null || !mounted) return;
    await controller.chooseStrike(ref, keep: keep);
  }

  Future<void> _resolveChargeItem(DraftItem item) async {
    final current = item.fields['itemName']?.toString() ?? '';
    final input = TextEditingController(text: current);
    final picked = await showAssistantSheet<String>(
      context: context,
      title: '${item.label} 收费项目',
      body:
          (sheetContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_chargeSummary(item)}\n收费项目看不清，或换行合并后拿不准。请对照原图确认，或修改后保存。',
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: AssistantVisual.muted,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: input,
                maxLines: null,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '收费项目',
                  border: OutlineInputBorder(),
                ),
              ),
              _linkButton(
                '按识别结果确认：$current',
                () => Navigator.pop(sheetContext, current),
              ),
              _linkButton(
                '保存修改',
                () => Navigator.pop(sheetContext, input.text),
                amber: true,
              ),
            ],
          ),
    );
    Future.delayed(const Duration(seconds: 1), input.dispose);
    if (picked == null || !mounted) return;
    // 清空文字视为取消，保持待确认。
    if (picked.trim().isEmpty) return;
    await controller.resolveItem(item.id, {'chargeItem': picked});
    if (!mounted) return;
    SuccessToastManager.show(
      context,
      message: '${item.label}收费项目：${item.fields['itemName']}',
    );
  }

  Future<void> _resolvePayment(DraftItem item) async {
    final picked = await showAssistantSheet<String>(
      context: context,
      title: '${item.label} 支付方式',
      body:
          (sheetContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_chargeSummary(item)}\n纸上没写或看不清支付方式。可以选择一种，或确认留空后录入。',
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.8,
                  color: AssistantVisual.muted,
                ),
              ),
              for (final method in paymentMethodChoices)
                _linkButton(method, () => Navigator.pop(sheetContext, method)),
              _linkButton(
                '确认留空（不写支付方式）',
                () => Navigator.pop(sheetContext, ''),
                amber: true,
              ),
            ],
          ),
    );
    if (picked == null || !mounted) return;
    await controller.resolveItem(item.id, {'payment': picked});
    if (!mounted) return;
    SuccessToastManager.show(
      context,
      message:
          picked.isEmpty
              ? '已确认${item.label}支付方式留空'
              : '${item.label}支付方式：$picked',
    );
  }

  Future<void> _resolveAppointmentDate(DraftItem item) async {
    final picked = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            initialDate: controller.document?.anchorDate ?? DateTime.now(),
            title: '${item.label} 预约日期',
            accentColor: AppTheme.pageAppointment,
          ),
    );
    if (picked == null || !mounted) return;
    await controller.resolveItem(item.id, {'date': _day(picked)});
    if (!mounted) return;
    SuccessToastManager.show(
      context,
      message: '${item.label}：${_day(picked)} $appointmentDefaultTime',
    );
  }

  Future<void> _resolveOverflow(DraftItem item) async {
    final overflow = item.fields['overflow'];
    if (overflow is! List) return;
    final choices = <String, Object?>{};
    for (var i = 0; i < overflow.length; i++) {
      final cross = overflow[i];
      final note = cross is Map ? _shown(cross['note']) : '未填写';
      final quadrants =
          cross is Map
              ? [
                cross['topLeft'],
                cross['topRight'],
                cross['bottomLeft'],
                cross['bottomRight'],
              ].map((q) => '${q ?? ''}'.isEmpty ? '-' : '$q').join(' | ')
              : '';
      if (!mounted) return;
      final picked = await showAssistantSheet<String>(
        context: context,
        title: '${item.label}：当天已有 3 个十字',
        body:
            (sheetContext) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '新的一行放不下：$quadrants · $note\n已有牙位必须保留，本次只能不录入这一行。修改旧记录请进入患者管理。',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.8,
                    color: AssistantVisual.muted,
                  ),
                ),
                _linkButton(
                  '不录入这一行',
                  () => Navigator.pop(sheetContext, 'skip'),
                  amber: true,
                ),
              ],
            ),
      );
      if (picked == null) return;
      choices['$i'] = picked;
    }
    await controller.resolveItem(item.id, {'overflow': choices});
    if (!mounted) return;
    SuccessToastManager.show(context, message: '已处理${item.label}');
  }

  void _detailGroup(List<DraftItem> items) {
    final head = items.firstWhere(
      (item) => item.kind == 'patient',
      orElse: () => items.first,
    );
    showAssistantSheet<void>(
      context: context,
      title:
          '${_shown(head.fields['name']) == '未填写' ? head.label : _shown(head.fields['name'])} · 明细',
      body:
          (_) => DraftDetailView(
            items: items,
            rowOffsets: _rowOffsets,
            onChooseRecord: _records,
          ),
      foot:
          (sheetContext) => AssistantSecondaryButton(
            label: '返回核对',
            expanded: true,
            onPressed: () => Navigator.pop(sheetContext),
          ),
    );
  }

  Map<String, int> get _rowOffsets =>
      rowDisplayOffsets(controller.document?.rows ?? const []);

  /// 纸面行号统一按从 1 开始显示，卡片、明细和提示一致。
  String _rows(String text) => displayRowText(text, _rowOffsets);
}

class _PatientChoiceSheet extends StatefulWidget {
  const _PatientChoiceSheet({
    required this.candidates,
    required this.allowNew,
    required this.initialId,
    required this.onConfirm,
  });

  final List<Object?> candidates;
  final bool allowNew;
  final int? initialId;
  final ValueChanged<int> onConfirm;

  @override
  State<_PatientChoiceSheet> createState() => _PatientChoiceSheetState();
}

class _PatientChoiceSheetState extends State<_PatientChoiceSheet> {
  late int? _selected = widget.initialId;

  @override
  Widget build(BuildContext context) {
    return AssistantSheet(
      title: '选择对应患者',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '请按电话、地址和病历号判断。选择后，本次归并的记录会关联同一个人。',
            style: TextStyle(
              fontSize: 11,
              height: 1.8,
              color: AssistantVisual.muted,
            ),
          ),
          for (final candidate in widget.candidates)
            if (candidate is Map) _tile(Map<Object?, Object?>.from(candidate)),
          if (widget.allowNew)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _selected = -1),
                child: Text(_selected == -1 ? '已选择：都不是，新增患者' : '都不是，作为新患者录入'),
              ),
            ),
        ],
      ),
      foot: AssistantPrimaryButton(
        label: '使用选中的患者',
        onPressed:
            _selected == null
                ? null
                : () {
                  widget.onConfirm(_selected!);
                  Navigator.pop(context);
                },
      ),
    );
  }

  Widget _tile(Map<Object?, Object?> candidate) {
    final id = candidate['id'];
    final on = id is int && id == _selected;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: on ? AssistantVisual.bg : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(
            color: on ? AssistantVisual.primary : AssistantVisual.line,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: id is int ? () => setState(() => _selected = id) : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_shown(candidate['name'])}  ${_shown(candidate['gender'])} · ${_shown(candidate['age'])} 岁',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AssistantVisual.ink,
                        ),
                      ),
                    ),
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            on ? AssistantVisual.primary : Colors.transparent,
                        border: Border.all(
                          color:
                              on
                                  ? AssistantVisual.primary
                                  : AssistantVisual.previewLine,
                        ),
                      ),
                      child:
                          on
                              ? const Icon(
                                Icons.check,
                                size: 12,
                                color: Colors.white,
                              )
                              : null,
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                _pair('病历号', candidate['medicalRecordNumber']),
                _pair('电话', candidate['phone']),
                _pair('地址', candidate['address']),
                if (candidate['similar'] == true)
                  _pair(
                    '提示',
                    candidate['similarKind'] == 'ocr'
                        ? '姓名不完全一致，疑似识别偏差'
                        : '名字相近（可能是医生加了编号区分）',
                  ),
                _pair('最近就诊', candidate['lastVisitDate']),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MaterialChoiceSheet extends StatefulWidget {
  const _MaterialChoiceSheet({
    required this.candidates,
    required this.paperName,
    required this.onConfirm,
    this.selected,
  });

  final List<Object?> candidates;
  final String paperName;

  /// 当前选择：材料编号；-1 表示新增。
  final int? selected;

  /// 选中的材料编号；null 表示新增为新材料。
  final ValueChanged<int?> onConfirm;

  @override
  State<_MaterialChoiceSheet> createState() => _MaterialChoiceSheetState();
}

class _MaterialChoiceSheetState extends State<_MaterialChoiceSheet> {
  static const _create = -1;
  late int? _selected = widget.selected;

  Widget _tile(String title, String subtitle, int id) => ListTile(
    key: ValueKey('material-option-$id'),
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: Icon(
      _selected == id ? Icons.check_circle : Icons.circle_outlined,
      color: AssistantVisual.primary,
    ),
    onTap: () => setState(() => _selected = id),
  );

  @override
  Widget build(BuildContext context) {
    return AssistantSheet(
      title: '选择材料',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '纸上写的是「${widget.paperName}」，材料库里有名称相近的材料。请选择关联其中一条，或新增为新材料。',
            style: const TextStyle(
              fontSize: 11,
              height: 1.8,
              color: AssistantVisual.muted,
            ),
          ),
          for (final candidate in widget.candidates)
            if (candidate is Map &&
                candidate['id'] is int &&
                candidate['name'] is String)
              _tile(
                '关联：${candidate['name']}',
                '${candidate['type'] ?? '其他'} · ${candidate['unit'] ?? '未填写单位'}'
                    '${candidate['specification'] == null ? '' : ' · ${candidate['specification']}'}',
                candidate['id'] as int,
              ),
          _tile('新增为新材料：${widget.paperName}', '只写名称、单位和分类', _create),
        ],
      ),
      foot: AssistantPrimaryButton(
        label: _selected == _create ? '新增这个材料' : '关联选中的材料',
        onPressed:
            _selected == null
                ? null
                : () {
                  widget.onConfirm(_selected == _create ? null : _selected);
                  Navigator.pop(context);
                },
      ),
    );
  }
}

class _RecordChoiceSheet extends StatefulWidget {
  const _RecordChoiceSheet({required this.ids, required this.onConfirm});

  final List<Object?> ids;
  final ValueChanged<int> onConfirm;

  @override
  State<_RecordChoiceSheet> createState() => _RecordChoiceSheetState();
}

class _RecordChoiceSheetState extends State<_RecordChoiceSheet> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    return AssistantSheet(
      title: '选择财务主记录',
      body: Column(
        children: [
          for (final recordId in widget.ids)
            if (recordId is int)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('财务主记录 $recordId'),
                trailing: Icon(
                  _selected == recordId
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  color: AssistantVisual.primary,
                ),
                onTap: () => setState(() => _selected = recordId),
              ),
        ],
      ),
      foot: AssistantPrimaryButton(
        label: '使用选中的记录',
        onPressed:
            _selected == null
                ? null
                : () {
                  widget.onConfirm(_selected!);
                  Navigator.pop(context);
                },
      ),
    );
  }
}

Widget _pair(String label, Object? value) {
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              height: 1.8,
              color: AssistantVisual.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            _shown(value),
            style: const TextStyle(
              fontSize: 11,
              height: 1.8,
              color: AssistantVisual.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

class _PaperThumb extends StatefulWidget {
  const _PaperThumb({
    required this.controller,
    required this.document,
    required this.image,
    required this.index,
    required this.onOpen,
    required this.onRemove,
    required this.onMoveEarlier,
  });

  final AiAssistantController controller;
  final AiSessionDocument document;
  final AiSessionImage image;
  final int index;
  final VoidCallback onOpen;
  final VoidCallback onRemove;
  final VoidCallback? onMoveEarlier;

  @override
  State<_PaperThumb> createState() => _PaperThumbState();
}

class _PaperThumbState extends State<_PaperThumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_PaperThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.id != widget.image.id ||
        oldWidget.document.sessionId != widget.document.sessionId) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.controller.store.readImage(
        widget.document,
        widget.image,
      );
      if (!mounted) return;
      setState(() => _bytes = Uint8List.fromList(bytes));
    } catch (_) {
      if (!mounted) return;
      setState(() => _bytes = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return SizedBox(
      width: 86,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: AssistantVisual.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: widget.onOpen,
                  child: SizedBox(
                    width: 86,
                    height: 79,
                    child:
                        bytes == null
                            ? const Icon(
                              Icons.image_outlined,
                              color: AssistantVisual.muted,
                            )
                            : Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                            ),
                  ),
                ),
              ),
              Positioned(
                right: -4,
                top: -4,
                child: Material(
                  color: AssistantVisual.toastBg,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: widget.onRemove,
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 20,
                      height: 20,
                      child: Icon(Icons.close, size: 12, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '图片 ${widget.index + 1}',
            style: const TextStyle(fontSize: 9, color: AssistantVisual.muted),
          ),
          if (widget.onMoveEarlier != null)
            GestureDetector(
              onTap: widget.onMoveEarlier,
              child: const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  '移到前一张',
                  style: TextStyle(fontSize: 9, color: AssistantVisual.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _Pane { setup, history, upload, review, query, result }

List<List<DraftItem>> _patientGroups(List<DraftItem> items) {
  final order = <String>[];
  final grouped = <String, List<DraftItem>>{};
  for (final item in items) {
    final key = item.groupKey ?? item.id;
    grouped
        .putIfAbsent(key, () {
          order.add(key);
          return [];
        })
        .add(item);
  }
  return [
    for (final key in order)
      if (grouped[key]!.any((item) => item.kind == 'patient')) grouped[key]!,
  ];
}

List<DraftItem> _grouped(Iterable<DraftItem> items) => items.toList();

String? _warn(DraftItem item) {
  final reason = item.blockReason;
  if (reason == null || reason.isEmpty || reason == '待选择') return null;
  return reason;
}

/// 只保留与 date 同一天的分组，供确认页画当天的十字。
String _dayOnly(String json, String? date, {bool exclude = false}) =>
    dentalDayOnly(json, date, exclude: exclude);

String _shown(Object? value, {String empty = '未填写'}) {
  if (value == null) return empty;
  final text = value.toString().trim();
  return text.isEmpty ? empty : text;
}

String _yuan(Object? value) {
  if (value is! num) return '未填写';
  final fixed = value.toStringAsFixed(2);
  final trimmed =
      fixed.contains('.')
          ? fixed
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '')
          : fixed;
  return '¥$trimmed';
}

String _day(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String _actionLabel(DraftItem item) {
  switch (item.action) {
    case DraftAction.create:
      if (item.kind == 'purchaseSheet') return '新增采购单';
      if (item.kind == 'purchase') return '新增采购';
      if (item.kind == 'material') return '新增材料';
      if (item.kind == 'patient') return '新增患者';
      return '新增';
    case DraftAction.update:
      return item.kind == 'patient' ? '更新患者' : '更新';
    case DraftAction.append:
      return '追加';
    case DraftAction.exists:
      if (item.kind == 'material') return '关联已有';
      if (item.kind == 'patient') return '已关联';
      if (item.kind == 'charge' || item.kind == 'appointment') return '疑似已录入';
      return '已存在';
    case DraftAction.choose:
      return '待选择';
    case DraftAction.incomplete:
      return '待补充';
    case DraftAction.skip:
      return '不录入';
  }
}

AssistantTagTone _tone(DraftItem item) {
  switch (item.action) {
    case DraftAction.create:
      return AssistantTagTone.green;
    case DraftAction.update:
    case DraftAction.append:
    case DraftAction.exists:
      return AssistantTagTone.blue;
    case DraftAction.choose:
    case DraftAction.incomplete:
      return AssistantTagTone.amber;
    case DraftAction.skip:
      return AssistantTagTone.gray;
  }
}

String _scopeName(AiScope scope) {
  switch (scope) {
    case AiScope.patient:
      return '患者';
    case AiScope.appointment:
      return '预约';
    case AiScope.finance:
      return '财务';
  }
}

int? _intOf(Object? value) => value is int ? value : null;

enum AiSessionStatus {
  running,
  failed,
  readOnly,
  partial,
  written,
  waitingUpload,
  waitingReview,
}

/// 历史会话状态。
/// 进行中：本次正在识别／生成／查询，或正在保存（submitting）。
/// 失败：最近一次进度以出错结束，或上次被中断（进行中步骤残留），且没有草稿、没有写入任何记录。
/// 已有写入的会话按“部分录入／已录入”显示，不算失败。
AiSessionStatus sessionStatusOf(
  AiSessionDocument item, {
  bool running = false,
}) {
  if (running || item.submitting) return AiSessionStatus.running;
  AiProgress? last;
  for (final line in item.messages.reversed) {
    last = AiProgress.of(line);
    if (last != null) break;
  }
  final failed =
      last != null &&
      (last.error != null ||
          last.steps.any((s) => s.state != AiStepState.done));
  // 已有草稿时，后续修改／补充出错不算失败，仍可继续核对。
  if (item.results.isEmpty && failed && item.draft == null) {
    return AiSessionStatus.failed;
  }
  if (item.mode == AiSessionMode.query) return AiSessionStatus.readOnly;
  if (item.results.isNotEmpty) {
    final open =
        item.draft?.items.any((i) => isRecordHead(i) && !i.skipped) ?? false;
    return open ? AiSessionStatus.partial : AiSessionStatus.written;
  }
  if (item.draft == null) return AiSessionStatus.waitingUpload;
  return AiSessionStatus.waitingReview;
}

/// 是否已配置可用的 AI 服务（有 Key）。
bool aiConnectionOnline(AiProviderConfig? config) =>
    config != null && (config.apiKey?.trim() ?? '').isNotEmpty;

/// 标题栏副标题：配置了 Key 显示“在线 · 模型”，否则“未配置”。
String aiConnectionLabel(AiProviderConfig? config) {
  if (!aiConnectionOnline(config)) return '未配置';
  return '在线 · ${config!.modelId}';
}

/// 还没有提问的对话按模式和日期命名，如“10-20 登记表”。
String sessionFallbackName(AiSessionMode mode, DateTime date) {
  final day =
      '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  return switch (mode) {
    AiSessionMode.query => '$day 查询',
    AiSessionMode.purchase => '$day 采购单',
    _ => '$day 登记表',
  };
}

/// 处理中的图片占位：转圈 + 阶段文字；失败显示原因，可关掉。
class _UploadTile extends StatelessWidget {
  const _UploadTile({super.key, required this.upload, required this.onDismiss});

  final ImageUpload upload;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final failed = upload.error != null;
    return SizedBox(
      width: 86,
      height: 79,
      child: Stack(
        children: [
          Container(
            width: 86,
            height: 79,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: failed ? const Color(0xFFFFF0F0) : AssistantVisual.soft,
              border: Border.all(
                color: failed ? const Color(0xFFF5B5B5) : AssistantVisual.line,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (failed)
                  const Icon(
                    Icons.error_outline,
                    size: 18,
                    color: Color(0xFFD93025),
                  )
                else
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AssistantVisual.primary,
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  failed ? upload.error! : upload.stage,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9,
                    height: 1.3,
                    color:
                        failed
                            ? const Color(0xFFD93025)
                            : AssistantVisual.muted,
                  ),
                ),
                Text(
                  upload.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 8,
                    color: AssistantVisual.quiet,
                  ),
                ),
              ],
            ),
          ),
          if (failed)
            Positioned(
              right: 0,
              top: 0,
              child: InkWell(
                key: ValueKey('upload-dismiss-${upload.id}'),
                onTap: onDismiss,
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: AssistantVisual.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
