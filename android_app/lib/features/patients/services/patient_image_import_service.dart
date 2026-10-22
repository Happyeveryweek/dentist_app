import 'package:sqflite/sqflite.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;
import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/sync_protocol.dart';

const patientImageMaxBytes = 20 * 1024 * 1024;
const patientImageMaxPixels = 24000000;

/// 原图长边 / JPEG 质量：2048/q85 保证病历、处方等小字可辨认（与 Windows 一致）。
const patientImageMaxSide = 2048;
const patientImageQuality = 85;

/// 缩略图长边 / 质量（从压缩后的原图生成，不放大）。
const patientThumbnailMaxSide = 400;
const patientThumbnailQuality = 85;

class PreparedPatientImage {
  const PreparedPatientImage(this.jpeg, this.thumbnail, this.firstFrameOnly);
  final Uint8List jpeg;
  final Uint8List thumbnail;
  final bool firstFrameOnly;
}

/// Inspect dimensions before allocating decoded pixels; never trust the suffix.
PreparedPatientImage preparePatientImage(Uint8List bytes) {
  try {
    return _preparePatientImage(bytes);
  } on RangeError {
    throw const FormatException('图片内容损坏或不完整');
  } on image.ImageException {
    throw const FormatException('图片内容损坏或不完整');
  }
}

PreparedPatientImage _preparePatientImage(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > patientImageMaxBytes) {
    throw const FormatException('图片为空或超过 20 MiB');
  }
  final decoder = image.findDecoderForData(bytes);
  if (decoder == null ||
      !const {
        image.ImageFormat.jpg,
        image.ImageFormat.png,
        image.ImageFormat.gif,
        image.ImageFormat.bmp,
        image.ImageFormat.webp,
      }.contains(decoder.format)) {
    throw const FormatException('不支持的图片内容');
  }
  final info = decoder.startDecode(bytes);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > patientImageMaxPixels) {
    throw const FormatException('图片无效或超过 2400 万像素');
  }
  final frame = decoder.decodeFrame(0);
  if (frame == null) throw const FormatException('图片解码失败');
  final oriented = image.bakeOrientation(frame);
  image.Image fit(image.Image value, int side) {
    if (value.width <= side && value.height <= side) return value;
    return value.width >= value.height
        ? image.copyResize(value, width: side)
        : image.copyResize(value, height: side);
  }

  final full = fit(oriented, patientImageMaxSide);
  return PreparedPatientImage(
    Uint8List.fromList(image.encodeJpg(full, quality: patientImageQuality)),
    Uint8List.fromList(
      image.encodeJpg(
        fit(full, patientThumbnailMaxSide),
        quality: patientThumbnailQuality,
      ),
    ),
    decoder.numFrames() > 1,
  );
}

class PatientImageImportService {
  PatientImageImportService(this.session) : _standalone = null;
  PatientImageImportService.standalone(Database database)
    : session = null,
      _standalone = database;
  final PatientSyncSession? session;
  final Database? _standalone;

  Future<bool> importImage({
    required int patientId,
    required String name,
    required Uint8List bytes,
    required String description,
    int? groupId,
  }) async {
    final prepared = await compute(preparePatientImage, bytes);
    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceFirst('T', ' ');
    final primary = session;
    if (primary == null) {
      final db = _standalone;
      if (db == null) throw StateError('独立 SQLite 未就绪');
      if ((await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='app_local_outbox'",
      )).isNotEmpty) {
        throw StateError('同步副本必须通过协议保存图片');
      }
      await db.transaction((txn) async {
        int materialId;
        if (groupId == null) {
          materialId = await txn.insert('patient_materials', {
            'patient_id': patientId,
            'description': description,
            'created_at': stamp,
            'updated_at': stamp,
          });
        } else {
          final groups = await txn.query(
            'patient_materials',
            where: 'id = ? AND patient_id = ?',
            whereArgs: [groupId, patientId],
          );
          if (groups.length != 1) throw StateError('材料组不属于当前患者');
          materialId = groupId;
        }
        await txn.insert('material_images', {
          'material_id': materialId,
          'image_data': prepared.jpeg,
          'thumbnail_data': prepared.thumbnail,
          'image_type': 'jpg',
          'file_size': prepared.jpeg.length,
          'thumbnail_size': prepared.thumbnail.length,
          'original_name': name,
          'created_at': stamp,
        });
      });
      return prepared.firstFrameOnly;
    }
    await primary.saveAggregate(
      type: CommandType.patientMaterialSave,
      id: groupId,
      fields:
          groupId == null
              ? {
                'patient_id': patientId,
                'description': description,
                'created_at': stamp,
                'updated_at': stamp,
              }
              : {},
      children: [
        AggregateChildInput(
          table: 'material_images',
          fields: {
            'image_data': prepared.jpeg,
            'thumbnail_data': prepared.thumbnail,
            'image_type': 'jpg',
            'file_size': prepared.jpeg.length,
            'thumbnail_size': prepared.thumbnail.length,
            'original_name': name,
            'created_at': stamp,
          },
        ),
      ],
    );
    return prepared.firstFrameOnly;
  }
}
