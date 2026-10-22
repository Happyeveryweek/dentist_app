import 'ai_responses.dart';

/// 一张待处理图片的来源：读取延后到处理时进行，便于显示“读取中”。
class ImageUploadSource {
  const ImageUploadSource({
    required this.name,
    required this.mimeType,
    required this.read,
  });

  final String name;
  final String? mimeType;
  final Future<List<int>> Function() read;
}

/// 处理中的图片占位。
class ImageUpload {
  ImageUpload({required this.id, required this.name, required this.stage});

  final int id;
  final String name;
  String stage;
  String? error;
}

/// 选图后逐张“读取 → 压缩 → 保存”的进度：占位、阶段文字、N/M 计数、失败原因。
class ImageUploadQueue {
  List<ImageUpload> uploads = const [];
  int total = 0;
  int done = 0;
  int _seq = 0;

  bool get preparing => uploads.any((upload) => upload.error == null);

  void dismiss(int id) {
    uploads = [
      for (final upload in uploads)
        if (upload.id != id) upload,
    ];
  }

  /// 去掉失败占位（新一批开始或单张调用改用横幅时）。
  void clearFailed() {
    uploads = [
      for (final upload in uploads)
        if (upload.error == null) upload,
    ];
  }

  /// 依次处理；[process] 负责压缩和保存（可用 stage 更新文字，抛
  /// [AiCallException] 表示可读的失败原因）。返回失败说明（“文件名：原因”）。
  Future<List<String>> run(
    List<ImageUploadSource> sources, {
    required Future<void> Function(
      ImageUploadSource source,
      List<int> bytes,
      void Function(String text) stage,
      String compressLabel,
    )
    process,
    required void Function() changed,
  }) async {
    if (sources.isEmpty) return const [];
    final batch = [
      for (final source in sources)
        ImageUpload(id: ++_seq, name: source.name, stage: '等待中'),
    ];
    clearFailed();
    if (uploads.isEmpty) {
      total = 0;
      done = 0;
    }
    uploads = [...uploads, ...batch];
    total += batch.length;
    changed();
    final errors = <String>[];
    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];
      final upload = batch[i];
      void stage(String text) {
        upload.stage = text;
        changed();
      }

      try {
        stage('读取中');
        final bytes = await source.read();
        final mime = source.mimeType;
        if (mime != 'image/jpeg' && mime != 'image/png') {
          throw AiCallException('只接受 jpg、jpeg 或 png。');
        }
        await process(
          source,
          bytes,
          stage,
          sources.length > 1 ? '压缩中 ${i + 1}/${sources.length}' : '压缩中',
        );
        uploads = [
          for (final other in uploads)
            if (other.id != upload.id) other,
        ];
      } catch (e) {
        final reason = e is AiCallException ? e.message : '处理失败：$e';
        upload.error = reason;
        errors.add('${source.name}：$reason');
      }
      done++;
      changed();
    }
    return errors;
  }
}
