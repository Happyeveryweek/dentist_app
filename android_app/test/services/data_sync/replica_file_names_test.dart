import 'dart:io';

import 'package:dentist_app/services/data_sync/mysql_replica_path.dart';
import 'package:dentist_app/services/data_sync/backup_file_name.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('replica-names-'),
  );
  tearDown(() async => root.delete(recursive: true));
  Future<String> resolve([String? name = 'clinic']) => resolveMysqlReplicaPath(
    dataDirectory: root.path,
    databaseUuid: uuid,
    databaseName: name,
  );
  Future<void> create(String file) async {
    await File(file).parent.create(recursive: true);
    await File(file).writeAsString('synthetic');
  }

  test('新 MySQL 副本目录和文件包含数据库名称，定位不创建文件', () async {
    final file = await resolve();
    expect(p.basename(file), 'mysql_clinic_replica.sqlite');
    expect(p.basename(p.dirname(file)), 'mysql_clinic__$uuid');
    expect(await File(file).exists(), isFalse);
  });
  test('已有旧副本原位使用，内容不改', () async {
    final old = p.join(root.path, 'mysql_cache', uuid, 'cache_v1.sqlite');
    await create(old);
    expect(await resolve(), old);
    expect(await File(old).readAsString(), 'synthetic');
  });
  test('配置读取和改库名后仍找到同身份副本', () async {
    final file = await resolve();
    await create(file);
    expect(await resolve(null), file);
    expect(await resolve('renamed_clinic'), file);
  });
  test('多个同身份副本拒绝猜测', () async {
    await create(await resolve());
    await create(p.join(root.path, 'mysql_cache', uuid, 'cache_v1.sqlite'));
    await expectLater(resolve(), throwsA(isA<Exception>()));
  });
  test('非法路径字符不产生子目录，空名和设备保留名也安全', () {
    final label = mysqlReplicaLabel('../clinic:ab\\\\cd?');
    expect(label, isNot(contains('/')));
    expect(label, isNot(contains('\\\\')));
    expect(mysqlReplicaLabel('CON'), 'mysql_CON');
    expect(mysqlReplicaLabel('  '), 'mysql_mysql');
  });
  test('同名主库按完整身份隔离', () async {
    final other = await resolveMysqlReplicaPath(
      dataDirectory: root.path,
      databaseUuid: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      databaseName: 'clinic',
    );
    expect(p.dirname(other), isNot(p.dirname(await resolve())));
  });
  test('备份使用安卓日期格式并保留配套文件名', () async {
    final file = await nextBackupFilePath(
      root.path,
      'replica',
      DateTime(2026, 11, 7, 16, 45),
    );
    expect(p.basename(file), 'replica_20261107_164500.sqlite');
    await create('$file.manifest.json');
    final second = await nextBackupFilePath(
      root.path,
      'replica',
      DateTime(2026, 11, 7, 16, 45),
    );
    expect(p.basename(second), 'replica_20261107_164500_01.sqlite');
    expect(await File('$file.manifest.json').readAsString(), 'synthetic');
  });
  test('预留其他目录配套文件的名字也递增', () async {
    final file = await nextBackupFilePath(
      root.path,
      'replica',
      DateTime(2026, 11, 7, 16, 45),
      reservedNames: {'replica_20261107_164500.sqlite.meta.json'},
    );
    expect(p.basename(file), 'replica_20261107_164500_01.sqlite');
  });
}
