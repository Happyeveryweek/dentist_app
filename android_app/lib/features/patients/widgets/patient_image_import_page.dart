import '../../../providers/database_provider.dart';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../models/database_models.dart';
import '../../../models/patient_material.dart';
import '../../../providers/patient_image_provider.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../utils/permission_utils.dart';
import '../services/patient_image_import_service.dart';

class PatientImageImportPage extends StatefulWidget {
  const PatientImageImportPage({super.key, required this.patient});
  final Patient patient;
  @override
  State<PatientImageImportPage> createState() => _PatientImageImportPageState();
}

class _PatientImageImportPageState extends State<PatientImageImportPage> {
  final _description = TextEditingController();
  List<PatientMaterial> _groups = [];
  int? _group;
  bool _busy = false;
  String _message = '每张图片独立保存；GIF 仅导入首帧。取消选择不会创建材料组。';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.patient.id;
    if (id == null) return;
    try {
      final groups = await context
          .read<PatientImageProvider>()
          .getPatientMaterials(id);
      if (mounted) setState(() => _groups = groups);
    } catch (_) {
      if (mounted) setState(() => _message = '材料组加载失败，请返回重试');
    }
  }

  Future<void> _pick() async {
    if (_busy) return;
    final allowed = await PermissionUtils.canEdit(context, 'patients');
    if (!mounted) return;
    final doctorAllowed = await PermissionUtils.canEditDoctor(
      context,
      widget.patient.doctor,
    );
    if (!mounted) return;
    if (!allowed || !doctorAllowed) {
      PermissionUtils.showPermissionDeniedMessage(context);
      return;
    }
    final session = boundReplicaSession;
    final patientId = widget.patient.id;
    final database = context.read<DatabaseProvider>();
    if (patientId == null || (session == null && database.dbType != 'sqlite')) {
      setState(() => _message = '请先完成全局数据源配置');
      return;
    }
    setState(() => _busy = true);
    var saved = 0;
    var failed = 0;
    final errors = <String>[];
    var animated = 0;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'],
        allowMultiple: true,
        withData: false,
        withReadStream: true,
      );
      if (result == null) return;
      final PatientImageImportService service;
      if (session != null) {
        service = PatientImageImportService(session);
      } else {
        final sqlite = await database.sqliteDatabase;
        if (sqlite == null) throw StateError('独立 SQLite 未就绪');
        service = PatientImageImportService.standalone(sqlite);
      }
      for (var i = 0; i < result.files.length; i++) {
        final file = result.files[i];
        if (mounted) {
          setState(
            () =>
                _message = '正在处理 ${i + 1}/${result.files.length}：${file.name}',
          );
        }
        try {
          if (file.size > patientImageMaxBytes) {
            throw const FormatException('超过 20 MiB');
          }
          final builder = BytesBuilder(copy: false);
          final stream = file.readStream;
          if (stream != null) {
            await for (final chunk in stream) {
              if (builder.length + chunk.length > patientImageMaxBytes) {
                throw const FormatException('超过 20 MiB');
              }
              builder.add(chunk);
            }
          } else if (file.bytes != null) {
            builder.add(file.bytes as Uint8List);
          } else {
            throw const FormatException('选择器没有返回可读取内容');
          }
          if (await service.importImage(
            patientId: patientId,
            name: file.name,
            bytes: builder.takeBytes(),
            description: _description.text,
            groupId: _group,
          )) {
            animated++;
          }
          saved++;
        } catch (error) {
          failed++;
          errors.add('${file.name}：$error');
          if (mounted) setState(() => _message = '${file.name} 导入失败：$error');
        }
      }
      if (mounted) {
        context.read<PatientImageProvider>().clearAllCache();
        setState(
          () =>
              _message =
                  '已确认保存 $saved 张，未确认 $failed 张，$animated 张动画只保留首帧。离线任务会自动回传。\n${errors.join("\n")}\n如写入阶段未确认，请先同步并检查已有图片，勿直接重复导入。',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = '选择或读取失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('导入患者图片')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          Text(_message),
          DropdownButtonFormField<int>(
            initialValue: _group,
            decoration: const InputDecoration(labelText: '材料组'),
            items: [
              const DropdownMenuItem<int>(
                value: null,
                child: Text('每张图片新建材料组'),
              ),
              for (final group in _groups)
                DropdownMenuItem(
                  value: group.id,
                  child: Text(
                    group.description.isEmpty
                        ? '材料组 ${group.id}'
                        : group.description,
                  ),
                ),
            ],
            onChanged: _busy ? null : (value) => setState(() => _group = value),
          ),
          if (_group == null)
            TextField(
              controller: _description,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: '材料说明'),
            ),
          FilledButton(
            onPressed: _busy ? null : _pick,
            child: const Text('选择并导入图片'),
          ),
        ],
      ),
    ),
  );
}
