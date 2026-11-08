import 'package:flutter/material.dart';

import 'patient_sync_session.dart';
import 'replica_data_sources.dart';
import 'write_entry_guard.dart';

/// Each dialog keeps its own edit baseline across background pulls.
mixin ReplicaFormMixin<T extends StatefulWidget> on State<T> {
  Future<AggregateEditSnapshot?>? _editSnapshot;
  Object? _editError;
  bool _waitingForSave = false;

  void initializeReplicaEdit({
    Map<String, Map<String, Object?>> displayedRows = const {},
    Set<String> childTables = const {},
  }) {
    _editError = null;
    final session = boundReplicaSession;
    if (session == null) return;
    _editSnapshot = AggregateEditSnapshot.capture(
      session,
      displayedRows: displayedRows,
      childTables: childTables,
    ).then<AggregateEditSnapshot?>(
      (value) => value,
      onError: (Object error) {
        _editError = error;
        return null;
      },
    );
  }

  Future<void> runReplicaEdit(Future<void> Function() action) async {
    if (_waitingForSave) return;
    if (!allowWriteEntry(context)) return;
    _waitingForSave = true;
    try {
      final snapshot = await _editSnapshot;
      if (!mounted) return;
      if (!allowWriteEntry(context)) return;
      if (_editError != null) throw StateError('编辑基准读取失败，请重新打开表单');
      if (snapshot == null) {
        await action();
      } else {
        await snapshot.run(action);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败：$error')));
      }
    } finally {
      _waitingForSave = false;
    }
  }
}
