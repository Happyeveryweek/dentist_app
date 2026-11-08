import 'dart:io';
import 'package:dentist_app_windows/services/data_sync/backup_bundle.dart';
import 'package:dentist_app_windows/services/data_sync/backup_file_name.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late String archive;
  late List<File> files;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('backup-bundle-');
    archive = p.join(root.path, 'source.sqlite');
    files = [
      File(archive),
      File('$archive.manifest.json'),
      File('$archive.meta.json')
    ];
    for (var i = 0; i < files.length; i++) {
      await files[i].writeAsString('synthetic-$i');
    }
  });
  tearDown(() async => root.delete(recursive: true));
  const name = 'replica_20261107_164500.sqlite';
  test('两目录发布同名完整备份组，字节一致且没有散落文件', () async {
    for (final folder in ['first', 'second']) {
      final directory = p.join(root.path, folder);
      final result = await publishBackupBundle(
          archive: archive,
          companions: files,
          directory: directory,
          outputName: name);
      expect(p.relative(result, from: directory),
          p.join('replica_20261107_164500', name));
      expect(await Directory(directory).list().length, 1);
      final bundle = Directory(p.dirname(result));
      expect(await bundle.list().length, 3);
      for (var i = 0; i < files.length; i++) {
        final suffix = files[i].path.substring(archive.length);
        expect(await File('$result$suffix').readAsBytes(),
            await files[i].readAsBytes());
      }
    }
  });
  test('旧平铺备份保留，新备份遇同秒文件夹递增', () async {
    final directory = p.join(root.path, 'output');
    await Directory(directory).create();
    final old = File(p.join(directory, 'replica_old.sqlite'));
    await old.writeAsString('old');
    await publishBackupBundle(
        archive: archive,
        companions: files,
        directory: directory,
        outputName: name);
    final next = await nextBackupFilePath(
        directory, 'replica', DateTime(2026, 11, 7, 16, 45));
    expect(p.basename(next), 'replica_20261107_164500_01.sqlite');
    expect(await old.readAsString(), 'old');
  });
  test('拒绝覆盖已有完整组', () async {
    final directory = p.join(root.path, 'output');
    await publishBackupBundle(
        archive: archive,
        companions: files,
        directory: directory,
        outputName: name);
    await expectLater(
        publishBackupBundle(
            archive: archive,
            companions: files,
            directory: directory,
            outputName: name),
        throwsStateError);
  });
  test('缺配套文件不发布半份备份，只清理本次临时目录', () async {
    final directory = p.join(root.path, 'output');
    await expectLater(
        publishBackupBundle(
            archive: archive,
            companions: [...files, File('$archive.missing')],
            directory: directory,
            outputName: name),
        throwsA(isA<FileSystemException>()));
    expect(await Directory(directory).list().toList(), isEmpty);
    expect(await File(archive).exists(), isTrue);
  });
}
