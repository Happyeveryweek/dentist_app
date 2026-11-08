import 'package:dentist_app/services/data_sync/replica_form_mixin.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'emergency_offline_panel_test.dart' show TestSession;

class _Form extends StatefulWidget {
  const _Form(this.save);
  final Future<void> Function() save;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> with ReplicaFormMixin<_Form> {
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const TextField(),
        TextButton(
          onPressed: () => runReplicaEdit(widget.save),
          child: const Text('保存'),
        ),
        TextButton(
          onPressed: () {
            if (allowWriteEntry(context, onlineOnly: true)) widget.save();
          },
          child: const Text('仅在线保存'),
        ),
      ],
    ),
  );
}

void main() {
  late TestSession session;
  var saves = 0;
  setUp(() {
    saves = 0;
    session = TestSession();
    SyncRuntime.instance.session = session;
    SyncRuntime.instance.configurationRequiresRestart = false;
  });
  tearDown(() => SyncRuntime.instance.session = null);
  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: _Form(() async {
        saves++;
      }),
    ),
  );
  testWidgets('已知离线立即提示，不启动保存或连接检查，保留表单', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), '保留的预约内容');
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(saves, 0);
    expect(session.checks, 0);
    expect(find.textContaining('手动开启应急离线录入'), findsOneWidget);
    expect(find.text('保留的预约内容'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
  testWidgets('在线与明确应急授权允许普通保存，在线专用操作不使用应急', (tester) async {
    session.online = true;
    await show(tester);
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(saves, 1);
    session.online = false;
    session.active = true;
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(saves, 2);
    await tester.tap(find.text('仅在线保存'));
    await tester.pump();
    expect(saves, 2);
    expect(find.textContaining('此操作必须联网'), findsOneWidget);
  });
  testWidgets('切库后阻止旧表单提交', (tester) async {
    session.online = true;
    SyncRuntime.instance.configurationRequiresRestart = true;
    await show(tester);
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(saves, 0);
    expect(find.textContaining('完整重启'), findsOneWidget);
    SyncRuntime.instance.configurationRequiresRestart = false;
  });
}
