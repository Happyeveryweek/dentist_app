import 'dart:io';
import 'package:dentist_app/features/patients/services/patient_image_repository.dart';
import 'package:dentist_app/features/patients/widgets/patient_image_gallery_screen.dart';
import 'package:dentist_app/features/patients/widgets/patient_image_group_edit_page.dart';
import 'package:dentist_app/features/patients/widgets/patient_image_import_page.dart';
import 'package:dentist_app/features/patients/widgets/patient_image_sources.dart';
import 'package:dentist_app/features/patients/widgets/patient_images_card.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'patient_image_repository_test.dart' show openImagesDb, png, syncPrepare;

Patient patient() => Patient.fromMap({
  'id': 1,
  'name': '张三',
  'first_visit_date': '2026-01-01 00:00:00',
  'created_at': '2026-01-01 00:00:00',
  'updated_at': '2026-01-01 00:00:00',
});

void main() {
  late Database db;
  late PatientImageRepository repo;
  setUp(() async {
    db = await openImagesDb();
    repo = PatientImageRepository.standalone(db);
  });
  tearDown(() => db.close());

  Future<void> seed(WidgetTester tester, int count) => tester.runAsync(
    () => repo.importImages(
      patientId: 1,
      description: '术前',
      files: [
        for (var i = 0; i < count; i++)
          PendingPatientImage('$i.png', png(8, 8)),
      ],
      prepare: syncPrepare,
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  testWidgets('卡片：空状态；无权限不显示导入；有图时显示分组缩略图', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientImagesCard(
            patient: patient(),
            repository: repo,
            canManageOverride: false,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('暂无图片'), findsOneWidget);
    expect(find.byKey(const ValueKey('patient_images_import')), findsNothing);
    expect(find.text('编辑 ›'), findsNothing);

    await seed(tester, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PatientImagesCard(
              key: const ValueKey('again'),
              patient: patient(),
              repository: repo,
              canManageOverride: true,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('患者图片 · 2 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('patient_images_import')), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('编辑 ›'), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });

  testWidgets('全屏预览：下载原图到相册成功才提示', (tester) async {
    await seed(tester, 1);
    final group = (await tester.runAsync(() => repo.loadGroups(1)))!.single;
    final imageId = group.images.single.id;
    final original =
        (await tester.runAsync(() => repo.loadFullImage(imageId)))!;
    expect(original, isNotEmpty);

    const channel = MethodChannel('dentist_app/gallery_saver');
    final messenger = tester.binding.defaultBinaryMessenger;
    Uint8List? savedBytes;
    String? savedName;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'saveImage') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        savedName = args['fileName'] as String?;
        final path = args['filePath'] as String?;
        if (path != null) {
          savedBytes = await File(path).readAsBytes();
        } else {
          savedBytes = args['bytes'] as Uint8List?;
        }
        return 'content://media/external/images/media/1';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        home: PatientImageGalleryScreen(
          group: group,
          initialIndex: 0,
          repository: repo,
          canManage: true,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('gallery_download')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);

    expect(find.text('下载成功'), findsOneWidget);
    expect(savedBytes, isNotNull);
    expect(savedBytes!.length, original.length);
    expect(savedBytes, orderedEquals(original));
    expect(savedName, isNotNull);
    expect(savedName, contains('patient_'));
  });

  testWidgets('全屏预览：原图不可用时下载失败且不假装成功', (tester) async {
    await seed(tester, 1);
    final group = (await tester.runAsync(() => repo.loadGroups(1)))!.single;
    // 清空原图列，模拟「仅缩略图」缓存
    await tester.runAsync(
      () => db.update(
        'material_images',
        {'image_data': null},
        where: 'id = ?',
        whereArgs: [group.images.single.id],
      ),
    );

    const channel = MethodChannel('dentist_app/gallery_saver');
    var saveCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      saveCalls++;
      return 'content://x';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PatientImageGalleryScreen(
          group: group,
          initialIndex: 0,
          repository: repo,
          canManage: false,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('gallery_download')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);

    expect(find.textContaining('下载失败'), findsOneWidget);
    expect(find.text('下载成功'), findsNothing);
    expect(saveCalls, 0);
  });

  testWidgets('全屏预览：组内滑动，删除需确认', (tester) async {
    await seed(tester, 2);
    final group = (await tester.runAsync(() => repo.loadGroups(1)))!.single;
    await tester.pumpWidget(
      MaterialApp(
        home: PatientImageGalleryScreen(
          group: group,
          initialIndex: 0,
          repository: repo,
          canManage: true,
        ),
      ),
    );
    await settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 1500);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('gallery_delete')));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('删除').last);
    await settle(tester);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 / 1'), findsOneWidget);
    expect(
      (await tester.runAsync(() => repo.loadGroups(1)))!.single.images,
      hasLength(1),
    );
  });

  testWidgets('导入页：新建分组说明必填，可移除待导入图片', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PatientImageImportPage(
          patient: patient(),
          initialFiles: [
            PendingPatientImage('a.png', png(8, 8)),
            PendingPatientImage('b.png', png(8, 8)),
          ],
          repository: repo,
        ),
      ),
    );
    expect(find.text('导入 2 张'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remove_pending_0')));
    await tester.pump();
    expect(find.text('导入 1 张'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import_submit')));
    await tester.pump();
    expect(find.text('请填写说明'), findsOneWidget);
    expect(await tester.runAsync(() => db.query('patient_materials')), isEmpty);
  });
  Future<void> pumpEdit(
    WidgetTester tester, {
    Future<PickedImages?> Function(BuildContext)? pick,
  }) async {
    final group = (await tester.runAsync(() => repo.loadGroups(1)))!.single;
    await tester.pumpWidget(
      MaterialApp(
        home: PatientImageGroupEditPage(
          patient: patient(),
          group: group,
          repository: repo,
          pickImages: pick,
          prepare: syncPrepare,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<List<PatientImageGroup>> groups(WidgetTester tester) async =>
      (await tester.runAsync(() => repo.loadGroups(1)))!;

  testWidgets('编辑分组：说明必填，保存后更新', (tester) async {
    await seed(tester, 2);
    await pumpEdit(tester);
    expect(find.text('删除所选 (0)'), findsOneWidget);
    expect(find.text('删除整个分组'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit_group_description')),
      ' ',
    );
    await tester.tap(find.byKey(const ValueKey('edit_group_save')));
    await tester.pump();
    expect(find.text('请填写说明'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit_group_description')),
      '术后复查',
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_save')));
    await tester.pump(const Duration(seconds: 3));
    expect((await groups(tester)).single.description, '术后复查');
  });

  testWidgets('编辑分组：删除所选只暂存，保存后才删除', (tester) async {
    await seed(tester, 2);
    await pumpEdit(tester);
    final group = (await groups(tester)).single;
    await tester.tap(find.byKey(ValueKey('edit_thumb_${group.images[0].id}')));
    await tester.pump();
    expect(find.text('删除所选 (1)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('edit_group_delete_selected')));
    await tester.pump();
    expect(find.text('待保存：移除 1'), findsOneWidget);
    expect(find.text('删除所选 (0)'), findsOneWidget);
    expect((await groups(tester)).single.images, hasLength(2));
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_save')));
    await tester.pump(const Duration(seconds: 3));
    expect((await groups(tester)).single.images, hasLength(1));
  });

  testWidgets('编辑分组：全部移除后保存需确认，并删除分组', (tester) async {
    await seed(tester, 2);
    await pumpEdit(tester);
    final group = (await groups(tester)).single;
    for (final img in group.images) {
      await tester.tap(find.byKey(ValueKey('edit_thumb_${img.id}')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('edit_group_delete_selected')));
    await tester.pump();
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_save')));
    expect(find.textContaining('也将一并删除'), findsOneWidget);
    await tapAndSettle(tester, find.text('删除分组').last);
    await tester.pump(const Duration(seconds: 3));
    expect(await groups(tester), isEmpty);
  });

  testWidgets('编辑分组：添加图片暂存，保存后写入；未保存离开需确认', (tester) async {
    await seed(tester, 1);
    await pumpEdit(
      tester,
      pick:
          (_) async =>
              PickedImages([PendingPatientImage('n.png', png(8, 8))], {}),
    );
    await tester.tap(find.byKey(const ValueKey('edit_add_images')));
    await settle(tester);
    expect(find.text('待保存：新增 1'), findsOneWidget);
    expect((await groups(tester)).single.images, hasLength(1));
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_close')));
    expect(find.text('放弃修改'), findsOneWidget);
    await tapAndSettle(tester, find.text('取消').last);
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_save')));
    await tester.pump(const Duration(seconds: 3));
    expect((await groups(tester)).single.images, hasLength(2));
  });

  testWidgets('编辑分组：删除整个分组确认后立即生效', (tester) async {
    await seed(tester, 1);
    await pumpEdit(tester);
    await tapAndSettle(tester, find.byKey(const ValueKey('edit_group_delete')));
    await tapAndSettle(tester, find.text('删除').last);
    await tester.pump(const Duration(seconds: 3));
    expect(await groups(tester), isEmpty);
  });
}
