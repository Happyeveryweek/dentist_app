import 'package:flutter/material.dart';
import 'database_targets.dart';
import 'standalone_structure_repair.dart';
import 'replica_structure_rebuild.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'structure_report.dart';
import 'structure_report_panel.dart';

class StructureResultPage extends StatefulWidget {
  const StructureResultPage(
      {super.key, required this.info, required this.result});
  final DatabaseTargetInfo info;
  final Map<String, dynamic> result;
  @override
  State<StructureResultPage> createState() => _StructureResultPageState();
}

class _StructureResultPageState extends State<StructureResultPage> {
  bool _busy = false;
  bool _restart = false;
  String? _message;
  Future<bool> _confirm(String title, String detail) async =>
      await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                      width: 640,
                      child:
                          SingleChildScrollView(child: SelectableText(detail))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('确认执行以上变更'))
                  ])) ==
      true;
  Future<void> _repair() async {
    setState(() => _busy = true);
    try {
      if (widget.info.target == BackupTarget.sqliteStandalone) {
        final service = StandaloneStructureRepair();
        final plan = await service.preview(widget.info.location);
        final protection =
            '${plan.path}.before_structure_${newSyncHexId()}.sqlite';
        if (!mounted) return;
        final approved = await _confirm(
            '独立 SQLite 补齐预览',
            '目标：${plan.path}\n先生成一致性保护副本：$protection\n只新增缺表和兼容列，不转换已有列、不改变原 ID。\n\n'
                '${plan.statements.isEmpty ? '没有可自动执行的变更' : plan.statements.join(';\n')}\n\n需另行迁移：\n${plan.manual.join('\n')}\n旧 JSON 模板保持原来源，不自动导入。');
        if (approved && plan.statements.isNotEmpty) {
          await service.apply(plan, protection);
          _message = '补齐完成，请重新检测并完整重启。保护副本：$protection';
        }
      } else if (widget.info.target == BackupTarget.mysqlReplica) {
        final service = ReplicaStructureRebuild();
        await service.preflight(widget.info);
        if (!mounted) return;
        if (await _confirm('重建 MySQL 专属 SQLite 副本',
            '目标：${widget.info.location}\n将从当前配置主库重新下载完整副本；原文件另名保留。\n只有身份正确、队列可读且无待处理任务和恢复草稿时允许。下载失败不替换原副本。独立 SQLite 不受影响。成功后必须完整重启。')) {
          final preserved = await service.rebuild(widget.info);
          _restart = true;
          _message = '专属副本重建完成，请完整重启。原副本保留：$preserved';
        }
      }
    } catch (error) {
      _restart = SyncRuntime.instance.configurationRequiresRestart;
      _message = '未执行完成：$error';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final report = StructureReport.readResult(
        widget.result, StructureTarget.values.byName(widget.info.target.name));
    final rawErrors = widget.result['errors'];
    final issues = report?.issues.map((item) => item.description).toList() ??
        (rawErrors is List && rawErrors.every((item) => item is String)
            ? rawErrors.cast<String>()
            : ['历史报告内容无法读取，请重新运行只读检测']);
    final missing = report?.issues
            .where((item) =>
                item.kind == StructureIssueKind.missingTable ||
                item.kind == StructureIssueKind.missingColumn)
            .map((item) => item.description)
            .toList() ??
        <String>[];
    return PopScope(
        canPop: !_restart,
        child: Scaffold(
            appBar: AppBar(
                automaticallyImplyLeading: !_restart,
                title: const Text('数据库结构检测结果')),
            body: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child:
                        ListView(padding: const EdgeInsets.all(24), children: [
                      if (_busy) const LinearProgressIndicator(),
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(widget.info.target.label,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    SelectableText(widget.info.location),
                                    Text(
                                        '检测时间：${widget.result['detectionTime']}'),
                                    if (report != null)
                                      StructureReportPanel(report: report)
                                    else ...[
                                      const Text('历史检测结果未分级，请重新检测获取当前状态。'),
                                      for (final item in issues)
                                        SelectableText(item),
                                    ],
                                  ]))),
                      if (_message != null) SelectableText(_message ?? ''),
                      if (widget.info.target == BackupTarget.mysqlPrimary) ...[
                        if (missing.isNotEmpty)
                          ExpansionTile(
                              title: const Text('MySQL 缺项修复计划（仅预览）'),
                              children: [
                                for (final item in missing)
                                  ListTile(
                                      title: SelectableText(item),
                                      subtitle: const Text(
                                          '按现有协议定义补齐此缺项，须另行审核并确认 SQL；不重跑初始化版本、不改变现有业务数据和 ID。类型转换不包含在补齐计划中。'))
                              ]),
                        const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                                'MySQL 结构变更须单独审核迁移 SQL。此页不自动补表、不重跑 P8，也不转换历史字段类型。')),
                      ] else if (report != null &&
                          report.completed &&
                          (missing.isNotEmpty ||
                              widget.info.target == BackupTarget.mysqlReplica &&
                                  report.hasUnavailable))
                        Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton(
                                onPressed: _busy || _restart ? null : _repair,
                                child: Text(widget.info.target ==
                                        BackupTarget.mysqlReplica
                                    ? '预检并预览重建专属副本'
                                    : '预览可安全补齐的结构'))),
                    ])))));
  }
}
