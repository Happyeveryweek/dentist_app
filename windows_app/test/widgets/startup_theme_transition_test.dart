import 'dart:async';
import 'dart:io';
import 'package:dentist_app_windows/main.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/app_startup.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app_windows/screens/login_screen.dart';
import 'package:dentist_app_windows/features/settings/services/config_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late bool previousDiagnostic;
  late bool previousRequired;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    previousDiagnostic = SyncSessionFactory.diagnosticRequired;
    previousRequired = SyncRuntime.instance.requiresConfiguredSession;
    root = await Directory.systemTemp.createTemp('theme-transition-');
    final store =
        MemoryPrimaryStore(databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    final cache = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
        store: store,
        cache: cache,
        databaseUuid: store.databaseUuid,
        deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        actorUserId: 1,
        registry: SyncTableRegistry.instance,
        reconnectSeconds: 30);
    SyncRuntime.instance.requiresConfiguredSession = true;
    SyncRuntime.instance.bindSession(session);
    await session.publishInitialSnapshot();
    SyncSessionFactory.diagnosticRequired = false;
  });
  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    SyncSessionFactory.diagnosticRequired = previousDiagnostic;
    SyncRuntime.instance.requiresConfiguredSession = previousRequired;
    await root.delete(recursive: true);
  });
  for (final variant in WindowsThemeVariant.values) {
    testWidgets('启动与真实登录页整个过程保持 ${variant.name} 主题', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'windowsThemeVariant': variant.storageValue});
      final saved = await ConfigStorageService.readStartupTheme();
      final application = Completer<Widget>();
      await tester.pumpWidget(AppStartup(
          themeVariant: saved, initialize: (_) => application.future));
      final colors = <Color>[];
      void capture() {
        final theme =
            tester.widget<MaterialApp>(find.byType(MaterialApp)).theme;
        if (theme == null) throw StateError('应用主题未设置');
        colors.add(theme.colorScheme.primary);
      }

      capture();
      application.complete(DentistApp(initialTheme: saved));
      await tester.pump();
      capture();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        capture();
      }
      expect(find.byType(LoginScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(colors, everyElement(AppTheme.resolve(saved).colorScheme.primary));
      expect(tester.takeException(), isNull);
    });
  }
}
