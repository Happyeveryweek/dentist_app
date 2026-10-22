import 'dart:async';

import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/image_upload_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('逐张显示阶段与 N/M，成功的占位移除，失败的保留原因', () async {
    final queue = ImageUploadQueue();
    final seen = <String>[];
    final gate = Completer<void>();
    final sources = [
      ImageUploadSource(
        name: 'a.jpg',
        mimeType: 'image/jpeg',
        read: () async {
          await gate.future;
          return [1];
        },
      ),
      ImageUploadSource(name: 'b.gif', mimeType: null, read: () async => [2]),
      ImageUploadSource(
        name: 'c.png',
        mimeType: 'image/png',
        read: () async => [3],
      ),
    ];
    final running = queue.run(
      sources,
      changed: () {
        for (final upload in queue.uploads) {
          seen.add('${upload.name}:${upload.error ?? upload.stage}');
        }
      },
      process: (source, bytes, stage, compressLabel) async {
        stage(compressLabel);
        stage('保存中');
        if (source.name == 'c.png') throw AiCallException('单张图片不能超过 20MiB。');
      },
    );
    // 选完立刻出现 3 个占位，第一张在读取中，发送应被禁用。
    await Future<void>.delayed(Duration.zero);
    expect(queue.uploads, hasLength(3));
    expect(queue.uploads.first.stage, '读取中');
    expect(queue.preparing, isTrue);
    expect(queue.total, 3);
    expect(queue.done, 0);
    gate.complete();
    final errors = await running;
    expect(seen, contains('a.jpg:压缩中 1/3'));
    expect(seen, contains('c.png:压缩中 3/3'));
    expect(errors, ['b.gif：只接受 jpg、jpeg 或 png。', 'c.png：单张图片不能超过 20MiB。']);
    expect(queue.done, 3);
    expect(queue.preparing, isFalse);
    expect([for (final u in queue.uploads) u.name], ['b.gif', 'c.png']);
    queue.dismiss(queue.uploads.first.id);
    expect(queue.uploads, hasLength(1));
  });

  test('单张显示“压缩中”；新一批开始清掉旧失败并重新计数', () async {
    final queue = ImageUploadQueue();
    await queue.run(
      [
        ImageUploadSource(
          name: 'x.jpg',
          mimeType: 'image/jpeg',
          read: () => throw StateError('坏文件'),
        ),
      ],
      changed: () {},
      process: (source, bytes, stage, label) async {},
    );
    expect(queue.uploads.single.error, contains('处理失败'));
    String? label;
    await queue.run(
      [
        ImageUploadSource(
          name: 'y.jpg',
          mimeType: 'image/jpeg',
          read: () async => [1],
        ),
      ],
      changed: () {},
      process:
          (source, bytes, stage, compressLabel) async => label = compressLabel,
    );
    expect(label, '压缩中');
    expect(queue.uploads, isEmpty);
    expect(queue.total, 1);
    expect(queue.done, 1);
  });
}
