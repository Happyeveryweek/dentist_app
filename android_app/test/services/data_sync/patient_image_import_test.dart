import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:dentist_app/features/patients/services/patient_image_import_service.dart';

void main() {
  test('真实 PNG 内容转 JPEG，缩略图与图片不放大小图', () {
    final source = image.Image(width: 40, height: 20);
    final result = preparePatientImage(
      Uint8List.fromList(image.encodePng(source)),
    );
    final full = image.decodeJpg(result.jpeg);
    final thumbnail = image.decodeJpg(result.thumbnail);
    expect(full?.width, 40);
    expect(full?.height, 20);
    expect(thumbnail?.width, 40);
    expect(result.firstFrameOnly, isFalse);
  });
  test('拒绝伪图片、超限字节及超限像素头，不尝试分配巨型图片', () {
    expect(
      () => preparePatientImage(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
    expect(
      () => preparePatientImage(Uint8List(patientImageMaxBytes + 1)),
      throwsFormatException,
    );
    final png = Uint8List.fromList(
      image.encodePng(image.Image(width: 2, height: 2)),
    );
    ByteData.sublistView(png).setUint32(16, 6001);
    ByteData.sublistView(png).setUint32(20, 4000);
    // Repair IHDR checksum so this tests the pixel limit, not a corrupt header.
    var crc = 0xffffffff;
    for (final byte in png.sublist(12, 29)) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
      }
    }
    ByteData.sublistView(png).setUint32(29, crc ^ 0xffffffff);
    expect(() => preparePatientImage(png), throwsFormatException);
  });
  test('长图按比例压缩，缩略图从结果生成', () {
    final result = preparePatientImage(
      Uint8List.fromList(
        image.encodePng(image.Image(width: 3000, height: 1500)),
      ),
    );
    final full = image.decodeJpg(result.jpeg);
    final thumbnail = image.decodeJpg(result.thumbnail);
    expect([full?.width, full?.height], [2048, 1024]);
    expect([thumbnail?.width, thumbnail?.height], [400, 200]);
  });
}
