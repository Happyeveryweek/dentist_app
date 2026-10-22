import 'dart:async';
import 'dart:typed_data';

import 'package:dentist_app_windows/services/data_sync/command_applier.dart';
import 'package:dentist_app_windows/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_command_executor.dart';
import 'package:dentist_app_windows/services/data_sync/replica_row_codec.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SyncTableRegistry registry() => SyncTableRegistry.instance;

  setUp(() {
    expect(registry().tables, hasLength(14));
  });

  test('哈希区分 null、空串、中文、金额和二进制引用，且与键顺序无关', () {
    final first = _command(
      operationId: '11111111111111111111111111111111',
      fields: {'name': '甲', 'phone': null, 'address': ''},
    );
    final second = _command(
      operationId: '11111111111111111111111111111111',
      fields: {'address': '', 'phone': null, 'name': '甲'},
    );
    expect(first.payloadHash, second.payloadHash);
    expect(first.payloadHash, hasLength(64));

    final missing = _command(
      operationId: '11111111111111111111111111111111',
      fields: {'name': '甲', 'address': ''},
    );
    final empty = _command(
      operationId: '11111111111111111111111111111111',
      fields: {'name': '甲', 'phone': '', 'address': ''},
    );
    expect(missing.payloadHash, isNot(first.payloadHash));
    expect(empty.payloadHash, isNot(first.payloadHash));

    final blob = canonicalJson({
      'amount': '10.50',
      'blob': {
        'length': 3,
        'sha256': sha256Hex([1, 2, 3])
      },
      'name': '牙齿',
    });
    expect(sha256Text(blob), sha256Text(blob));
    expect(blob.contains('10.5') && !blob.contains('10.50'), isFalse);
  });

  test('DECIMAL(10,2) 回转一致，更高精度不可逆时阻断', () {
    for (final raw in [
      '0.00',
      '0.01',
      '-0.01',
      '99999999.99',
      '-99999999.99',
      '100.10'
    ]) {
      final parsed = ScaledDecimal.parse(raw, scale: 2)
        ..validateDecimal10Scale2();
      expect(parsed.canonical, raw);
      final again = ScaledDecimal.parse(
        ScaledDecimal(BigInt.from((parsed.toSqliteReal() * 100).round()), 2)
            .canonical,
        scale: 2,
      );
      expect(again.canonical, parsed.canonical);
    }
    final irreversible =
        ScaledDecimal(BigInt.parse('100000000000000000001'), 20);
    expect(
      irreversible.toSqliteReal,
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'irreversible_decimal',
        ),
      ),
    );
  });

  test('原始行保留 NULL、字面百分号和空格，非法日期与非法字节停止', () {
    final codec = ReplicaRowCodec(registry());
    final row = _imageRow(materialId: null, fileSize: null, hasThumbnail: null);
    row['original_name'] = ' A%20B %25 ';
    final encoded = codec.encode(tableName: 'material_images', driverRow: row);
    expect(encoded.values['material_id'], isNull);
    expect(encoded.values['file_size'], isNull);
    expect(encoded.values['has_thumbnail'], isNull);
    expect(encoded.values['original_name'], ' A%20B %25 ');
    expect(encoded.values['file_size'], isNot(0));

    final zero = _imageRow(materialId: 0, fileSize: 0, hasThumbnail: 1);
    final zeroEncoded =
        codec.encode(tableName: 'material_images', driverRow: zero);
    expect(zeroEncoded.rowHash, isNot(encoded.rowHash));

    final badDate = _patientRow();
    badDate['first_visit_date'] = 'not-a-date';
    expect(
      () => codec.encode(tableName: 'patients', driverRow: badDate),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(
      () => codec.encode(
        tableName: 'patients',
        driverRow: _patientRow()..['name'] = Uint8List.fromList([0xFF, 0xFE]),
      ),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'schema_mismatch',
        ),
      ),
    );
  });

  test('同一命令执行三次只写入一次，金额不累加，且不改患者总费用和库存', () async {
    final store = _store();
    final executor = _executor(store);
    final command = _financialCommand();
    final first = await executor.execute(command);
    final second = await executor.execute(command);
    final third = await executor.execute(command);
    expect(first.outcome, 'committed');
    expect(second.decisionRevision, first.decisionRevision);
    expect(third.payloadHash, first.payloadHash);
    final records = await _rows(store, 'financial_records');
    final items = await _rows(store, 'financial_items');
    expect(records, hasLength(1));
    expect(items, hasLength(1));
    expect(records.single['total_quantity'], 2);
    expect(items.single['item_price'], '100.00');
    expect(items.single['total_price'], '80.00');
    expect(items.single['processing_fee'], '15.00');
    final patient = await _rows(store, 'patients');
    expect(patient.single['total_cost'], '777.00');
    final material = await _rows(store, 'materials');
    expect(material.single['stock_quantity'], 5);
  });

  test('同一编号不同内容被拒绝且没有第二次写入', () async {
    final store = _store();
    final executor = _executor(store);
    await executor.execute(_financialCommand());
    final other = _financialCommand(itemName: '另一项');
    expect(
      () => executor.execute(other),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'protocol_error',
        ),
      ),
    );
    expect(await _rows(store, 'financial_items'), hasLength(1));
  });

  test('事务中途失败时主记录、明细、版本和回执一起回滚', () async {
    final store = _store();
    final executor = _executor(store);
    await expectLater(
      executor.execute(
        _financialCommand(operationId: '33333333333333333333333333333333'),
        onPhase: (phase) async {
          if (phase == 'after_apply') {
            throw SyncProtocolException('validation', '注入失败');
          }
        },
      ),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await _rows(store, 'financial_records'), isEmpty);
    expect(await _rows(store, 'financial_items'), isEmpty);
    expect(store.currentRevision, 1);
    expect(store.receipts, isEmpty);
  });

  test('取消与原写入竞争时，先提交的一方成为唯一终态', () async {
    final store = _store();
    final executor = _executor(store);
    final command = _patientCommand();
    final releaseWrite = _Gate();
    final writeEntered = _Gate();
    final write = executor.execute(
      command,
      onPhase: (phase) async {
        if (phase == 'after_lock') {
          writeEntered.open();
          await releaseWrite.future;
        }
      },
    );
    await writeEntered.future;
    final fenceFuture = executor.fence(command, auditActorId: 1);
    releaseWrite.open();
    final written = await write;
    final fenced = await fenceFuture;
    expect(written.outcome, 'committed');
    expect(fenced.outcome, 'committed');
    expect(await _rows(store, 'patients'), hasLength(2));
    expect(store.currentRevision, 2);

    final cancelFirst =
        _patientCommand(operationId: '44444444444444444444444444444444');
    final releaseFence = _Gate();
    final fenceEntered = _Gate();
    final fence = executor.fence(
      cancelFirst,
      auditActorId: 1,
      onPhase: (phase) async {
        if (phase == 'after_lock') {
          fenceEntered.open();
          await releaseFence.future;
        }
      },
    );
    await fenceEntered.future;
    final lateWrite = executor.execute(cancelFirst);
    releaseFence.open();
    expect((await fence).outcome, 'cancelled');
    expect((await lateWrite).outcome, 'cancelled');
    expect(await _rows(store, 'patients'), hasLength(2));
    expect(store.currentRevision, 2);
  });

  test('查不到回执不是取消', () {
    expect(classifyReceiptObservation(null), 'unknown');
    expect(classifyReceiptObservation('cancelled'), 'cancelled');
  });

  test('删除父分类只影响同类别已确认子项', () async {
    final store = _store();
    store.putRow('medical_record_templates', 10, {
      'category': '诊断',
      'name': '龋齿',
      'parent_name': null,
      'description': null,
      'is_active': 1,
      'sort_order': 0,
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
    });
    store.putRow('medical_record_templates', 11, {
      'category': '诊断',
      'name': '深龋',
      'parent_name': '龋齿',
      'description': null,
      'is_active': 1,
      'sort_order': 1,
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
    });
    store.putRow('medical_record_templates', 12, {
      'category': '治疗',
      'name': '龋齿',
      'parent_name': null,
      'description': '保留',
      'is_active': 1,
      'sort_order': 0,
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
    });
    final executor = _executor(store);
    await executor.execute(
      _command(
        type: CommandType.recordTemplateDelete,
        operationId: '55555555555555555555555555555555',
        rootRef: 'server:medical_record_templates:10',
        mutation: MutationKind.delete,
        fields: {},
        expectedRows: {'server:medical_record_templates:10': 1},
        expectedMembers: ['server:medical_record_templates:11'],
      ),
    );
    final left = await _rows(store, 'medical_record_templates');
    expect(left.map((row) => row['id']), [12]);
    expect(left.single['category'], '治疗');
    expect(left.single['description'], '保留');
  });

  test('采购保存不改材料库存', () async {
    final store = _store();
    final executor = _executor(store);
    await executor.execute(_purchaseCommand());
    final material = await _rows(store, 'materials');
    expect(material.single['stock_quantity'], 5);
    final record = await _rows(store, 'purchase_records');
    expect(record.single['total_quantity'], 2);
    expect(record.single['total_amount'], '6.00');
  });

  test('新缓存建表允许方案指定的 6 个 NULL 列', () {
    final sql =
        registry().createTableSql(registry().require('financial_items'));
    expect(sql, contains('quantity INTEGER'));
    expect(sql.contains('quantity INTEGER NOT NULL'), isFalse);
    final image =
        registry().createTableSql(registry().require('material_images'));
    expect(image.contains('material_id INTEGER NOT NULL'), isFalse);
    expect(image.contains('file_size INTEGER NOT NULL'), isFalse);
    expect(image.contains('has_thumbnail INTEGER NOT NULL'), isFalse);
    final purchase =
        registry().createTableSql(registry().require('purchase_items'));
    expect(purchase.contains('purchase_record_id INTEGER NOT NULL'), isFalse);
    expect(purchase.contains('quantity INTEGER NOT NULL'), isFalse);
  });
}

MemoryPrimaryStore _store() {
  final store = MemoryPrimaryStore(
    databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  );
  store.putRow('users', 1, {
    'username': 'admin',
    'email': 'admin@example.com',
    'doctor': '测试医生',
    'password': 'pbkdf2_sha256\$1\$aa\$bb',
    'role': 'admin',
    'created_at': '2026-01-01 00:00:00',
    'updated_at': '2026-01-01 00:00:00',
    'avatar': null,
    'module_permissions': null,
    'image_data': null,
  });
  store.putRow('patients', 3, _patientRow());
  store.putRow('materials', 4, {
    'material_name': '树脂',
    'material_code': null,
    'material_type': '材料',
    'specification': null,
    'unit': '个',
    'default_price': '1.00',
    'stock_quantity': 5,
    'min_stock': 0,
    'supplier': null,
    'description': null,
    'created_at': '2026-01-01 00:00:00',
    'updated_at': '2026-01-01 00:00:00',
  });
  return store;
}

MysqlCommandExecutor _executor(MemoryPrimaryStore store) {
  return MysqlCommandExecutor(
    store: store,
    applier: CommandApplier(SyncTableRegistry.instance),
    databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  );
}

Future<List<Map<String, Object?>>> _rows(
  MemoryPrimaryStore store,
  String table,
) {
  return store.readCommitted((tx) => tx.listRows(table));
}

SyncCommand _financialCommand({
  String operationId = '22222222222222222222222222222222',
  String itemName = '补牙',
}) {
  return _command(
    type: CommandType.financialSave,
    operationId: operationId,
    rootRef: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:financial_records:-1',
    mutation: MutationKind.create,
    fields: {
      'patient_id': 3,
      'notes': null,
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    },
    children: {
      'financial_items': [
        ChildMutation(
          ref: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:financial_items:-2',
          mutationKind: MutationKind.create,
          fields: {
            'item_name': itemName,
            'item_price': '100.00',
            'quantity': 2,
            'total_price': '80.00',
            'charge_date': '2026-10-18',
            'created_at': '2026-10-18 09:00:00',
            'updated_at': '2026-10-18 09:00:00',
            'processing_fee': '15.00',
            'payment_method': '现金',
          },
        ),
      ],
    },
  );
}

SyncCommand _purchaseCommand() {
  return _command(
    type: CommandType.purchaseSave,
    operationId: '66666666666666666666666666666666',
    rootRef: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:purchase_records:-1',
    mutation: MutationKind.create,
    fields: {
      'purchase_date': '2026-10-18',
      'supplier': null,
      'doctor': '测试医生',
      'notes': null,
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    },
    children: {
      'purchase_items': [
        ChildMutation(
          ref: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:purchase_items:-2',
          mutationKind: MutationKind.create,
          fields: {
            'material_id': 4,
            'material_name': '树脂',
            'quantity': 2,
            'unit_price': '3.00',
            'total_price': '6.00',
            'unit': '个',
            'created_at': '2026-10-18 09:00:00',
            'updated_at': '2026-10-18 09:00:00',
          },
        ),
      ],
    },
  );
}

SyncCommand _patientCommand({
  String operationId = '77777777777777777777777777777777',
}) {
  return _command(
    type: CommandType.patientSave,
    operationId: operationId,
    rootRef: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:patients:-1',
    mutation: MutationKind.create,
    fields: _patientRow()..remove('id'),
  );
}

SyncCommand _command({
  CommandType type = CommandType.patientSave,
  required String operationId,
  String rootRef = '',
  MutationKind mutation = MutationKind.create,
  required Map<String, Object?> fields,
  Map<String, List<ChildMutation>> children = const {},
  Map<String, int> expectedRows = const {},
  List<String> expectedMembers = const [],
}) {
  return SyncCommand(
    protocolVersion: 1,
    databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    operationId: operationId,
    actorUserId: 1,
    commandType: type,
    payload: SyncPayload(
      schemaVersion: 1,
      rootRef: rootRef,
      mutationKind: mutation,
      fields: fields,
      children: children,
      expectedRows: {
        for (final entry in expectedRows.entries)
          entry.key: ExpectedVersion.server(entry.value),
      },
      expectedMembers: expectedMembers,
      blobRefs: const [],
      dependencies: const [],
    ),
  );
}

Map<String, Object?> _patientRow() => {
      'id': 3,
      'medical_record_number': 1001,
      'name': '测试患者',
      'name_pinyin': 'ceshi',
      'name_initials': 'cs',
      'age': 30,
      'gender': '男',
      'phone': null,
      'identification_number': null,
      'doctor': '测试医生',
      'address': '  原样  ',
      'address_pinyin': null,
      'first_visit_date': '2026-10-01 09:00:00',
      'dental_condition': null,
      'treatment_items': null,
      'total_cost': '777.00',
      'created_at': '2026-10-01 09:00:00',
      'updated_at': '2026-10-01 09:00:00',
      'medical_history': null,
    };

Map<String, Object?> _imageRow({
  required Object? materialId,
  required Object? fileSize,
  required Object? hasThumbnail,
}) {
  return {
    'id': 8,
    'material_id': materialId,
    'image_data': Uint8List.fromList([1, 2, 3]),
    'thumbnail_data': null,
    'image_type': 'jpg',
    'file_size': fileSize,
    'thumbnail_size': null,
    'original_name': 'a.jpg',
    'created_at': '2026-10-01 09:00:00',
    'has_thumbnail': hasThumbnail,
    'image_path': null,
  };
}

class _Gate {
  final Completer<void> _completer = Completer<void>();

  Future<void> get future => _completer.future;

  void open() {
    if (!_completer.isCompleted) _completer.complete();
  }
}
