import 'dart:async';

import 'package:dentist_app/features/patients/widgets/patient_form_sheet.dart';
import 'package:dentist_app/features/patients/widgets/patient_selection_dialog.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/patients_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final outcome in ['success', 'missing', 'failure']) {
    testWidgets('列表编辑先读取完整患者资料：$outcome', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final lightweight = Patient(
        id: 7,
        name: '隔离编辑患者',
        age: 30,
        gender: '男',
        phone: '',
      );
      final full = Patient.fromMap({
        ...lightweight.toMap(),
        'dental_condition':
            '{"date-3":"2024/3/5 19:29:06.434","chart1-top-left-3":"6","chart1-note-3":"旧治疗"}',
      });
      final pending = Completer<Patient?>();
      final provider =
          _Patients(() async => 99)
            ..list = [lightweight]
            ..fullPatient = pending;
      await _showPatients(tester, provider, _Routes());
      await tester.tap(find.byTooltip('编辑'));
      await tester.pump();
      expect(provider.detailReads, 1);
      expect(find.byType(PatientFormSheet), findsNothing);
      // 等待期间再次点击不能重复读取或打开第二份表单。
      await tester.tap(find.byTooltip('编辑'));
      await tester.pump();
      expect(provider.detailReads, 1);
      if (outcome == 'failure') {
        pending.completeError(StateError('隔离读取失败'));
      } else {
        pending.complete(outcome == 'success' ? full : null);
      }
      await tester.pumpAndSettle();
      if (outcome == 'success') {
        final form = tester.widget<PatientFormSheet>(
          find.byType(PatientFormSheet),
        );
        expect(form.patient?.dentalCondition, full.dentalCondition);
        await tester.tap(find.text('牙齿状况 1'));
        await tester.pumpAndSettle();
        expect(find.text('旧治疗'), findsOneWidget);
      } else {
        expect(find.byType(PatientFormSheet), findsNothing);
        expect(tester.takeException(), isNull);
        provider.fullPatient = Completer<Patient?>()..complete(full);
        await tester.tap(find.byTooltip('编辑'));
        await tester.pumpAndSettle();
        expect(provider.detailReads, 2);
        expect(find.byType(PatientFormSheet), findsOneWidget);
      }
    });
  }
  testWidgets('预约选人加载失败结束转圈，重试后显示患者', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientSelectionDialog(
            patients: const [],
            onLoadPatients: () async {
              if (++calls == 1) throw StateError('隔离测试读取失败');
              return [
                Patient(id: 1, name: '测试患者', age: 30, gender: '男', phone: ''),
              ];
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('加载患者失败'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('测试患者'), findsOneWidget);
    expect(find.text('加载患者失败'), findsNothing);
  });

  testWidgets('预约选人搜索失败后重试当前条件，空结果不转圈', (tester) async {
    var searches = 0;
    final queries = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientSelectionDialog(
            patients: const [],
            onLoadPatients: () async => [],
            onSearchPatients: (query) async {
              queries.add(query);
              if (++searches == 1) throw StateError('隔离测试搜索失败');
              return [];
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无患者数据'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.enterText(find.byType(TextField), '测试');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('搜索患者失败'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(queries, ['测试', '测试']);
    expect(find.text('未找到匹配的患者'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('新增患者等待病历号时两个入口防重，返回后可再次打开', (tester) async {
    final number = Completer<int>();
    final provider = _Patients(() => number.future);
    final observer = _Routes();
    await _showPatients(tester, provider, observer);
    await tester.tap(find.byTooltip('添加新患者'));
    await tester.pump();
    expect(provider.numberReads, 1);
    expect(find.byTooltip('正在打开患者表单'), findsOneWidget);
    await tester.tap(find.byTooltip('新增患者'));
    await tester.pump();
    expect(provider.numberReads, 1);
    expect(observer.pushes, 1);
    number.complete(99);
    await tester.pumpAndSettle();
    expect(find.byType(PatientFormSheet), findsOneWidget);
    expect(observer.pushes, 2);
    Navigator.of(tester.element(find.byType(PatientFormSheet))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加新患者'));
    await tester.pumpAndSettle();
    expect(provider.numberReads, 2);
    expect(observer.pushes, 3);
  });

  testWidgets('患者列表读取失败结束转圈并允许重试', (tester) async {
    final provider = _Patients(() async => 99)..failListOnce = true;
    await _showPatients(tester, provider, _Routes());
    expect(find.text('加载患者失败，请重试'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(provider.countReads, 2);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

Future<void> _showPatients(
  WidgetTester tester,
  _Patients patients,
  NavigatorObserver observer,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PatientProvider>.value(value: patients),
        ChangeNotifierProvider(create: (_) => DatabaseProvider()),
        ChangeNotifierProvider(
          create:
              (_) => UserProvider(
                currentUser: User(
                  id: 1,
                  username: '测试医生',
                  password: '',
                  role: 'admin',
                ),
              ),
        ),
      ],
      child: MaterialApp(
        navigatorObservers: [observer],
        home: const PatientsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Patients extends PatientProvider {
  _Patients(this.number) {
    initialized = true;
  }
  final Future<int> Function() number;
  int numberReads = 0;
  int countReads = 0;
  bool failListOnce = false;
  List<Patient> list = [];
  Completer<Patient?>? fullPatient;
  int detailReads = 0;

  @override
  Future<Patient?> getPatientById(int id) async {
    detailReads++;
    return fullPatient?.future;
  }

  @override
  void setUserProvider(UserProvider userProvider) {}
  @override
  Future<int> getMaxMedicalRecordNumber() {
    numberReads++;
    return number();
  }

  @override
  Future<int> getPatientCount() async {
    countReads++;
    if (failListOnce) {
      failListOnce = false;
      throw StateError('隔离测试列表读取失败');
    }
    return list.length;
  }

  @override
  Future<List<Patient>> getPatientsPage(
    int page,
    int pageSize, {
    String? sortField,
    bool? ascending,
  }) async => list;
}

class _Routes extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}
