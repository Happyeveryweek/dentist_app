import 'dart:convert';
import 'dart:io';

import 'patient_sync_session.dart';
import 'sync_protocol.dart';

class LegacyTemplatePreview {
  LegacyTemplatePreview._(this.databaseUuid, this.deviceId, this.operationId,
      this.sourceHashes, this.rows, this.existingCount);
  final String databaseUuid;
  final String deviceId;
  final String operationId;
  final Map<String, String> sourceHashes;
  final List<Map<String, Object?>> rows;
  final int existingCount;
  int get additions => rows.length - existingCount;
  Map<String, Object?> toReport() => {
        'database_uuid': databaseUuid,
        'device_id': deviceId,
        'operation_id': operationId,
        'source_hashes': sourceHashes,
        'additions': additions,
        'unchanged': existingCount,
        'rows': rows,
      };
}

/// Only Windows reads the legacy files. Preview never modifies them or a DB.
class LegacyTemplateImporter {
  static Future<LegacyTemplatePreview> preview(
      PatientSyncSession session, Map<String, File> sources) async {
    final rows = <Map<String, Object?>>[];
    final hashes = <String, String>{};
    final ids = <String>{};
    for (final entry in sources.entries) {
      if (!const {'treatment', 'notes'}.contains(entry.key)) {
        throw SyncProtocolException('validation', '未知旧模板类型');
      }
      final bytes = await entry.value.readAsBytes();
      hashes[entry.key] = sha256Hex(bytes);
      final parsed = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (parsed is! List) {
        throw SyncProtocolException('validation', '旧模板必须是数组');
      }
      for (final value in parsed) {
        if (value is! Map) {
          throw SyncProtocolException('validation', '模板记录不是对象');
        }
        const required = {
          'id',
          'type',
          'title',
          'content',
          'sortOrder',
          'createdAt',
          'updatedAt'
        };
        if (!required.every(value.containsKey) ||
            value.keys.any((key) => !required.contains(key))) {
          throw SyncProtocolException('validation', '旧模板字段不完整或存在未知字段');
        }
        final id = value['id'];
        final title = value['title'];
        final content = value['content'];
        final order = value['sortOrder'];
        if (id is! String ||
            id.isEmpty ||
            value['type'] != entry.key ||
            title is! String ||
            title.runes.length > 255 ||
            content is! String ||
            order is! int ||
            order < -2147483648 ||
            order > 2147483647 ||
            !ids.add('${entry.key}|$id')) {
          throw SyncProtocolException('validation', '旧模板 ID、类型、文本、排序或重复项无效');
        }
        String date(String key) {
          final raw = value[key];
          if (raw is! String ||
              !RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.0+)?$')
                  .hasMatch(raw)) {
            throw SyncProtocolException('validation', '旧模板时间含非法格式、时区或不可保留的精度');
          }
          final stamp = raw.substring(0, 19).replaceFirst('T', ' ');
          final parsed = DateTime.tryParse(raw);
          if (parsed == null ||
              parsed.toIso8601String().substring(0, 19) !=
                  raw.substring(0, 19)) {
            throw SyncProtocolException('validation', '旧模板时间非法');
          }
          return stamp;
        }

        rows.add(Map.unmodifiable({
          'template_type': entry.key,
          'title': title,
          'content': content,
          'sort_order': order,
          'legacy_source_key': sha256Text('legacy_json_v1|${entry.key}|$id'),
          'created_at': date('createdAt'),
          'updated_at': date('updatedAt')
        }));
      }
    }
    rows.sort((a, b) => (a['legacy_source_key'] as String)
        .compareTo(b['legacy_source_key'] as String));
    final remote = await session.store
        .repeatableRead((tx) => tx.listRows('clinical_text_templates'));
    var unchanged = 0;
    for (final row in rows) {
      final same = remote
          .where((r) => r['legacy_source_key'] == row['legacy_source_key'])
          .toList();
      if (same.isEmpty) continue;
      if (same.length != 1 ||
          row.entries.any((e) => same.single[e.key] != e.value)) {
        throw SyncProtocolException(
            'business_constraint', '同一来源模板已有不同内容，已停止预览');
      }
      unchanged++;
    }
    return LegacyTemplatePreview._(
        session.databaseUuid,
        session.deviceId,
        newSyncHexId(),
        Map.unmodifiable(hashes),
        List.unmodifiable(rows),
        unchanged);
  }

  static Future<void> execute(PatientSyncSession session,
      LegacyTemplatePreview preview, Map<String, File> sources,
      {required bool confirmed}) async {
    if (!confirmed ||
        preview.databaseUuid != session.databaseUuid ||
        preview.deviceId != session.deviceId) {
      throw SyncProtocolException('identity_mismatch', '导入没有确认或目标身份已变化');
    }
    if (sources.length != preview.sourceHashes.length) {
      throw SyncProtocolException('validation', '导入文件集合已变化');
    }
    for (final source in sources.entries) {
      if (sha256Hex(await source.value.readAsBytes()) !=
          preview.sourceHashes[source.key]) {
        throw SyncProtocolException('validation', '预览之后原文件已变化，请重新预览');
      }
    }
    await session.importLegacyTemplates(preview.operationId, preview.rows);
    final mirrored = await session.readRows('clinical_text_templates');
    for (final row in preview.rows) {
      final matches = mirrored
          .where((r) => r['legacy_source_key'] == row['legacy_source_key'])
          .toList();
      if (matches.length != 1 ||
          row.entries.any((e) => matches.single[e.key] != e.value)) {
        throw SyncProtocolException('not_ready', '导入回执已保留，但镜像逐字段核对尚未完成');
      }
    }
  }
}
