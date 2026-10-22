import 'dart:typed_data';

import 'package:dentist_app/features/patients/services/patient_image_import_service.dart';
import 'package:dentist_app/features/patients/services/patient_image_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Uint8List png(int w, int h) =>
    Uint8List.fromList(image.encodePng(image.Image(width: w, height: h)));

Future<Database> openImagesDb() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('''CREATE TABLE patient_materials (
    id INTEGER PRIMARY KEY AUTOINCREMENT, patient_id INTEGER NOT NULL,
    description TEXT NOT NULL, created_at TEXT, updated_at TEXT)''');
  await db.execute('''CREATE TABLE material_images (
    id INTEGER PRIMARY KEY AUTOINCREMENT, material_id INTEGER NOT NULL,
    image_data BLOB, thumbnail_data BLOB, image_type TEXT, file_size INTEGER,
    thumbnail_size INTEGER, original_name TEXT, image_path TEXT,
    created_at TEXT, has_thumbnail INTEGER)''');
  return db;
}

Future<PreparedPatientImage> syncPrepare(Uint8List b) async =>
    preparePatientImage(b);

void main() {
  late Database db;
  late PatientImageRepository repo;
  setUp(() async {
    db = await openImagesDb();
    repo = PatientImageRepository.standalone(db);
  });
  tearDown(() => db.close());

  test('一次导入为一组，说明必填，单张失败不影响其他', () async {
    expect(
      () => repo.importImages(
        patientId: 1,
        files: [PendingPatientImage('a.png', png(4, 4))],
        prepare: syncPrepare,
      ),
      throwsFormatException,
    );
    final progress = <int>[];
    final result = await repo.importImages(
      patientId: 1,
      description: ' 术前 ',
      files: [
        PendingPatientImage('a.png', png(3000, 1500)),
        PendingPatientImage('bad.jpg', Uint8List.fromList([1, 2, 3])),
        PendingPatientImage('b.png', png(10, 10)),
      ],
      onProgress: (i, _, _) => progress.add(i),
      prepare: syncPrepare,
    );
    expect(result.saved, 2);
    expect(result.failures.keys, ['bad.jpg']);
    expect(progress, [0, 1, 2, 3]);
    final groups = await repo.loadGroups(1);
    expect(groups, hasLength(1));
    expect(groups.single.description, '术前');
    expect(groups.single.images.map((i) => i.name), ['a.png', 'b.png']);
    expect(groups.single.images.first.thumbnail, isNotNull);
    final full = await repo.loadFullImage(groups.single.images.first.id);
    expect(image.decodeJpg(full!)!.width, 2048);
    expect(await repo.loadGroups(2), isEmpty);
  });

  test('全部失败不建组；可追加到已有组，不能追加到他人组', () async {
    final none = await repo.importImages(
      patientId: 1,
      description: 'x',
      files: [
        PendingPatientImage('bad', Uint8List.fromList([0])),
      ],
      prepare: syncPrepare,
    );
    expect(none.saved, 0);
    expect(await db.query('patient_materials'), isEmpty);
    final first = await repo.importImages(
      patientId: 1,
      description: '复查',
      files: [PendingPatientImage('a.png', png(4, 4))],
      prepare: syncPrepare,
    );
    await repo.importImages(
      patientId: 1,
      groupId: first.groupId,
      files: [PendingPatientImage('b.png', png(4, 4))],
      prepare: syncPrepare,
    );
    expect((await repo.loadGroups(1)).single.images, hasLength(2));
    expect(
      () => repo.importImages(
        patientId: 2,
        groupId: first.groupId,
        files: [PendingPatientImage('c.png', png(4, 4))],
        prepare: syncPrepare,
      ),
      throwsStateError,
    );
  });

  test('改说明、删图片、删分组', () async {
    final r = await repo.importImages(
      patientId: 1,
      description: '术前',
      files: [
        PendingPatientImage('a.png', png(4, 4)),
        PendingPatientImage('b.png', png(4, 4)),
      ],
      prepare: syncPrepare,
    );
    expect(
      () => repo.updateDescription(r.groupId!, '  '),
      throwsFormatException,
    );
    await repo.updateDescription(r.groupId!, '术后');
    var group = (await repo.loadGroups(1)).single;
    expect(group.description, '术后');
    await repo.deleteImage(group.images.first.id);
    group = (await repo.loadGroups(1)).single;
    expect(group.images.map((i) => i.name), ['b.png']);
    await repo.deleteGroup(group.id);
    expect(await repo.loadGroups(1), isEmpty);
    expect(await db.query('material_images'), isEmpty);
  });

  test('同步副本库拒绝独立写入', () async {
    await db.execute('CREATE TABLE app_local_outbox (id INTEGER)');
    expect(
      () => repo.importImages(
        patientId: 1,
        description: 'x',
        files: [PendingPatientImage('a.png', png(4, 4))],
        prepare: syncPrepare,
      ),
      throwsStateError,
    );
  });
}
