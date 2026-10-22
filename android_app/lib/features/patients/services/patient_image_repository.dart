import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../services/data_sync/sync_protocol.dart';
import 'patient_image_import_service.dart';

/// 网格/预览用的图片元信息：只带缩略图，不带原图（原图按需读取）。
class PatientImageItem {
  const PatientImageItem({
    required this.id,
    required this.groupId,
    required this.thumbnail,
    required this.name,
    required this.fileSize,
    required this.createdAt,
  });

  final int id;
  final int groupId;
  final Uint8List? thumbnail;
  final String name;
  final int fileSize;
  final String createdAt;
}

/// 一组图片（patient_materials 一行 + material_images 多行）。
class PatientImageGroup {
  const PatientImageGroup({
    required this.id,
    required this.description,
    required this.createdAt,
    required this.images,
  });

  final int id;
  final String description;
  final String createdAt;
  final List<PatientImageItem> images;
}

/// 待导入的一张图片（原始字节）。
class PendingPatientImage {
  const PendingPatientImage(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class PatientImageImportResult {
  const PatientImageImportResult({
    required this.saved,
    required this.failures,
    required this.firstFrameOnly,
    this.groupId,
  });

  final int saved;
  final Map<String, String> failures;
  final int firstFrameOnly;
  final int? groupId;
}

String _stamp() =>
    DateTime.now().toIso8601String().split('.').first.replaceFirst('T', ' ');

Uint8List? _bytes(Object? v) {
  if (v is Uint8List) return v.isEmpty ? null : v;
  if (v is List<int>) return v.isEmpty ? null : Uint8List.fromList(v);
  return null;
}

/// 患者图片读写：协议会话（本机缓存库 + 同步）或独立 SQLite。
/// 与 Windows 一致：一次导入 = 一组；说明必填；原图长边 2048/q85，缩略图 400/q85，单张 ≤ 20MB。
class PatientImageRepository {
  PatientImageRepository.session(PatientSyncSession this.session)
    : _standalone = null;
  PatientImageRepository.standalone(Database database)
    : session = null,
      _standalone = database;

  final PatientSyncSession? session;
  final Database? _standalone;

  Database get _db => session?.cache ?? _standalone!;

  Future<int> _patient(int id) async =>
      session == null ? id : session!.resolvePatientId(id);

  Future<int> _row(String table, int id) async =>
      session == null ? id : session!.resolveRowId(table, id);

  /// 读取患者全部图片组（新组在前），网格只带缩略图。
  /// 先把（可能为离线负数的）患者 ID 换成本机实际 ID 再查，避免查不到。
  Future<List<PatientImageGroup>> loadGroups(int patientId) async {
    final id = await _patient(patientId);
    final groups = await _db.query(
      'patient_materials',
      where: 'patient_id = ?',
      whereArgs: [id],
      orderBy: 'created_at DESC, id DESC',
    );
    if (groups.isEmpty) return const [];
    final ids = [for (final g in groups) g['id'] as int];
    final images = await _db.query(
      'material_images',
      columns: [
        'id',
        'material_id',
        'thumbnail_data',
        'original_name',
        'file_size',
        'created_at',
      ],
      where: 'material_id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
      orderBy: 'id ASC',
    );
    final byGroup = <int, List<PatientImageItem>>{};
    for (final row in images) {
      final groupId = row['material_id'] as int;
      byGroup
          .putIfAbsent(groupId, () => [])
          .add(
            PatientImageItem(
              id: row['id'] as int,
              groupId: groupId,
              thumbnail: _bytes(row['thumbnail_data']),
              name: row['original_name']?.toString() ?? '',
              fileSize: (row['file_size'] as num?)?.toInt() ?? 0,
              createdAt: row['created_at']?.toString() ?? '',
            ),
          );
    }
    return [
      for (final g in groups)
        PatientImageGroup(
          id: g['id'] as int,
          description: g['description']?.toString() ?? '',
          createdAt: g['created_at']?.toString() ?? '',
          images: byGroup[g['id'] as int] ?? const [],
        ),
    ];
  }

  /// 预览时才读原图。缓存只有缩略图（完整快照超出预算）时，在线从主库按需取回
  /// 并写回缓存同一列；离线返回 null，界面显示缩略图 +「原图需联网查看」。
  Future<Uint8List?> loadFullImage(int imageId) async {
    final id = await _row('material_images', imageId);
    final rows = await _db.query(
      'material_images',
      columns: ['image_data'],
      where: 'id = ?',
      whereArgs: [id],
    );
    final local = rows.isEmpty ? null : _bytes(rows.single['image_data']);
    if (local != null && local.isNotEmpty) return local;
    final primary = session;
    if (rows.isEmpty || primary == null) return local;
    return primary.fetchOriginalImage(id);
  }

  /// 一次导入 = 一组。[groupId] 为空时新建组（说明必填），否则追加到已有组。
  /// 单张失败不影响其他张；全部失败时不建组。
  Future<PatientImageImportResult> importImages({
    required int patientId,
    required List<PendingPatientImage> files,
    String description = '',
    int? groupId,
    void Function(int index, int total, String name)? onProgress,
    Future<PreparedPatientImage> Function(Uint8List bytes)? prepare,
  }) async {
    final text = description.trim();
    if (groupId == null && text.isEmpty) {
      throw const FormatException('请填写分组说明');
    }
    if (files.isEmpty) throw const FormatException('请先选择图片');
    final prep = prepare ?? (bytes) => compute(preparePatientImage, bytes);
    final failures = <String, String>{};
    final children = <Map<String, Object?>>[];
    var animated = 0;
    final stamp = _stamp();
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      onProgress?.call(i, files.length, file.name);
      try {
        if (file.bytes.length > patientImageMaxBytes) {
          throw const FormatException('超过 20MB');
        }
        final prepared = await prep(file.bytes);
        if (prepared.firstFrameOnly) animated++;
        children.add({
          'image_data': prepared.jpeg,
          'thumbnail_data': prepared.thumbnail,
          'image_type': 'jpg',
          'file_size': prepared.jpeg.length,
          'thumbnail_size': prepared.thumbnail.length,
          'original_name': file.name,
          'created_at': stamp,
          'has_thumbnail': 1,
        });
      } catch (e) {
        failures[file.name] = e is FormatException ? e.message : '$e';
      }
    }
    onProgress?.call(files.length, files.length, '');
    if (children.isEmpty) {
      return PatientImageImportResult(
        saved: 0,
        failures: failures,
        firstFrameOnly: animated,
        groupId: groupId,
      );
    }
    final patient = await _patient(patientId);
    int savedGroup;
    final primary = session;
    if (primary != null) {
      final target =
          groupId == null ? null : await _row('patient_materials', groupId);
      savedGroup = await primary.saveAggregate(
        type: CommandType.patientMaterialSave,
        id: target,
        fields:
            target == null
                ? {
                  'patient_id': patient,
                  'description': text,
                  'created_at': stamp,
                  'updated_at': stamp,
                }
                : const {},
        children: [
          for (final child in children)
            AggregateChildInput(
              table: 'material_images',
              fields: replicaFields(primary, 'material_images', child),
            ),
        ],
      );
    } else {
      final db = _standalone!;
      if ((await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='app_local_outbox'",
      )).isNotEmpty) {
        throw StateError('同步副本必须通过协议保存图片');
      }
      savedGroup = await db.transaction((txn) async {
        int id;
        if (groupId == null) {
          id = await txn.insert('patient_materials', {
            'patient_id': patient,
            'description': text,
            'created_at': stamp,
            'updated_at': stamp,
          });
        } else {
          final owned = await txn.query(
            'patient_materials',
            where: 'id = ? AND patient_id = ?',
            whereArgs: [groupId, patient],
          );
          if (owned.length != 1) throw StateError('分组不属于当前患者');
          id = groupId;
        }
        for (final child in children) {
          await txn.insert('material_images', {...child, 'material_id': id});
        }
        return id;
      });
    }
    return PatientImageImportResult(
      saved: children.length,
      failures: failures,
      firstFrameOnly: animated,
      groupId: savedGroup,
    );
  }

  /// 修改分组说明（不能为空）。
  Future<void> updateDescription(int groupId, String description) async {
    final text = description.trim();
    if (text.isEmpty) throw const FormatException('说明不能为空');
    final id = await _row('patient_materials', groupId);
    final primary = session;
    if (primary == null) {
      await _db.update(
        'patient_materials',
        {'description': text, 'updated_at': _stamp()},
        where: 'id = ?',
        whereArgs: [id],
      );
      return;
    }
    final rows = await _db.query(
      'patient_materials',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw StateError('分组已不存在');
    await primary.saveAggregate(
      type: CommandType.patientMaterialSave,
      id: id,
      fields: replicaFields(primary, 'patient_materials', {
        ...rows.single,
        'description': text,
        'updated_at': _stamp(),
      }),
    );
  }

  /// 删除一张图片；不连带删除分组。
  Future<void> deleteImage(int imageId) async {
    final id = await _row('material_images', imageId);
    final rows = await _db.query(
      'material_images',
      columns: ['material_id'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return;
    final primary = session;
    if (primary == null) {
      await _db.delete('material_images', where: 'id = ?', whereArgs: [id]);
      return;
    }
    await primary.saveAggregate(
      type: CommandType.patientMaterialSave,
      id: rows.single['material_id'] as int,
      fields: const {},
      children: [
        AggregateChildInput(
          table: 'material_images',
          id: id,
          mutation: MutationKind.delete,
        ),
      ],
    );
  }

  /// 删除整组（连同组内全部图片）。
  Future<void> deleteGroup(int groupId) async {
    final id = await _row('patient_materials', groupId);
    final primary = session;
    if (primary == null) {
      await _db.transaction((txn) async {
        await txn.delete(
          'material_images',
          where: 'material_id = ?',
          whereArgs: [id],
        );
        await txn.delete('patient_materials', where: 'id = ?', whereArgs: [id]);
      });
      return;
    }
    await primary.saveAggregate(
      type: CommandType.patientMaterialDelete,
      id: id,
      fields: const {},
      mutation: MutationKind.delete,
    );
  }
}
