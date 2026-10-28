import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../providers/database_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../services/patient_image_import_service.dart';
import '../services/patient_image_repository.dart';

const kImgPrimary = AppTheme.pagePatient;
const kImgText = Color(0xFF202124);
const kImgSub = Color(0xFF5F6368);
const kImgHint = Color(0xFF9AA0A6);
const kImgBg = Color(0xFFF8F9FA);

/// 按当前数据源构造图片仓库；未配置时抛出可读错误。
Future<PatientImageRepository> resolvePatientImageRepository(
  BuildContext context,
) async {
  final session = boundReplicaSession;
  if (session != null) return PatientImageRepository.session(session);
  final database = context.read<DatabaseProvider>();
  if (database.dbType != 'sqlite') throw StateError('请先完成全局数据源配置');
  final sqlite = await database.sqliteDatabase;
  if (sqlite == null) throw StateError('独立 SQLite 未就绪');
  return PatientImageRepository.standalone(sqlite);
}

enum PatientImageSource { gallery, file }

/// 来源选择：相册（系统照片选择器，多选）/ 文件。不提供拍照。
Future<PatientImageSource?> showPatientImageSourceSheet(BuildContext context) {
  Widget tile(PatientImageSource s, IconData icon, String title, String sub) =>
      ListTile(
        key: ValueKey('image_source_${s.name}'),
        leading: CircleAvatar(
          backgroundColor: AppTheme.patientSoft,
          child: Icon(icon, color: kImgPrimary),
        ),
        title: Text(title, style: const TextStyle(color: kImgText)),
        subtitle: Text(sub, style: const TextStyle(color: kImgSub)),
        onTap: () => Navigator.of(context).pop(s),
      );
  return showModalBottomSheet<PatientImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder:
        (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  '导入图片',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: kImgText,
                  ),
                ),
              ),
              tile(
                PatientImageSource.gallery,
                Icons.photo_library_outlined,
                '从相册选择',
                '可多选',
              ),
              tile(
                PatientImageSource.file,
                Icons.folder_open_outlined,
                '从文件选择',
                'JPG / PNG / GIF / BMP / WEBP',
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
  );
}

/// 读取所选图片；超过 20MB 的直接记为失败，不读入内存。
class PickedImages {
  PickedImages(this.files, this.rejected);
  final List<PendingPatientImage> files;
  final Map<String, String> rejected;
}

Future<PickedImages?> pickPatientImages(PatientImageSource source) async {
  final files = <PendingPatientImage>[];
  final rejected = <String, String>{};
  if (source == PatientImageSource.gallery) {
    final picked = await ImagePicker().pickMultiImage(
      requestFullMetadata: false,
    );
    if (picked.isEmpty) return null;
    for (final x in picked) {
      if (await x.length() > patientImageMaxBytes) {
        rejected[x.name] = '超过 20MB';
        continue;
      }
      files.add(PendingPatientImage(x.name, await x.readAsBytes()));
    }
    return PickedImages(files, rejected);
  }
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'],
    allowMultiple: true,
    withData: false,
    withReadStream: true,
  );
  if (result == null || result.files.isEmpty) return null;
  for (final file in result.files) {
    try {
      if (file.size > patientImageMaxBytes) {
        throw const FormatException('超过 20MB');
      }
      final builder = BytesBuilder(copy: false);
      final stream = file.readStream;
      if (stream != null) {
        await for (final chunk in stream) {
          if (builder.length + chunk.length > patientImageMaxBytes) {
            throw const FormatException('超过 20MB');
          }
          builder.add(chunk);
        }
      } else if (file.bytes != null) {
        builder.add(file.bytes!);
      } else {
        throw const FormatException('无法读取文件');
      }
      files.add(PendingPatientImage(file.name, builder.takeBytes()));
    } catch (e) {
      rejected[file.name] = e is FormatException ? e.message : '$e';
    }
  }
  return PickedImages(files, rejected);
}

/// 编辑分组说明的对话框；返回新说明或 null。
Future<String?> showEditImageDescriptionDialog(
  BuildContext context,
  String initial,
) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) {
      String? error;
      return StatefulBuilder(
        builder:
            (context, setState) => AlertDialog(
              title: const Text('修改说明'),
              content: TextField(
                key: const ValueKey('edit_description_field'),
                controller: controller,
                autofocus: true,
                maxLength: 50,
                decoration: InputDecoration(
                  hintText: '如：术前全景片',
                  errorText: error,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final text = controller.text.trim();
                    if (text.isEmpty) {
                      setState(() => error = '说明不能为空');
                      return;
                    }
                    Navigator.of(context).pop(text);
                  },
                  child: const Text('保存'),
                ),
              ],
            ),
      );
    },
  );
}
