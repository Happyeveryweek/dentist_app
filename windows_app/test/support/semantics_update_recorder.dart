import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// 检查提交给引擎的遍历树，不能只检查渲染树中的 SemanticsNode。
class SemanticsRecordingBinding extends AutomatedTestWidgetsFlutterBinding {
  final _nodes = <int, ({String label, List<int> children})>{};
  final failures = <String>[];

  void resetRecording() {
    _nodes.clear();
    failures.clear();
  }

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _RecordingBuilder(this);

  void _record(Map<int, ({String label, List<int> children})> updates) {
    final candidate = {..._nodes, ...updates};
    final reachable = <int>{};
    void visit(int id) {
      if (!reachable.add(id)) return;
      for (final child in candidate[id]?.children ?? <int>[]) {
        visit(child);
      }
    }

    visit(0);
    final orphans =
        updates.keys.where((id) => !reachable.contains(id)).toList();
    final missing =
        reachable.where((id) => !candidate.containsKey(id)).toList();
    if (orphans.isNotEmpty || missing.isNotEmpty) {
      failures.add(
          '孤立更新：${orphans.map((id) => '$id:${updates[id]?.label}').join(', ')}；'
          '缺少子节点：$missing');
      return;
    }
    _nodes
      ..clear()
      ..addEntries(
          candidate.entries.where((entry) => reachable.contains(entry.key)));
  }
}

class _RecordingBuilder extends Fake implements ui.SemanticsUpdateBuilder {
  _RecordingBuilder(this.binding);
  final SemanticsRecordingBinding binding;
  final _delegate = ui.SemanticsUpdateBuilder();
  final _updates = <int, ({String label, List<int> children})>{};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #updateNode) {
      final arguments = invocation.namedArguments;
      _updates[arguments[#id] as int] = (
        label: arguments[#label] as String,
        children:
            List<int>.from(arguments[#childrenInTraversalOrder] as Iterable),
      );
      return Function.apply(_delegate.updateNode, [], arguments);
    }
    if (invocation.memberName == #updateCustomAction) {
      return Function.apply(
          _delegate.updateCustomAction, [], invocation.namedArguments);
    }
    return super.noSuchMethod(invocation);
  }

  @override
  ui.SemanticsUpdate build() {
    binding._record(_updates);
    return _delegate.build();
  }
}
