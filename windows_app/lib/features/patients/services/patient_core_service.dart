import '../../../models/patient.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/pinyin_util.dart';
import '../../../data_sources/patient_data_source.dart';
import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/sync_protocol.dart';
import '../../../services/data_sync/sync_runtime.dart';

/// 患者核心业务服务
/// 负责处理增删改业务逻辑、数据同步以及二进制格式转换
class PatientCoreService {
  final PatientDataSource? Function() getCurrentDataSource;
  PatientCoreService({required this.getCurrentDataSource});

  PatientSyncSession? get _boundPatientSession {
    final current = SyncRuntime.instance.session;
    if (current is! PatientSyncSession) return null;
    return current;
  }

  Map<String, Object?> _protocolFields(Patient patient) {
    return {
      'name': patient.name,
      'gender': patient.gender,
      'age': patient.age,
      'phone': patient.phone,
      'doctor': patient.doctor,
      'address': patient.address,
      'address_pinyin': patient.addressPinyin,
      'medical_record_number': patient.medicalRecordNumber,
      'identification_number': patient.identificationNumber,
      'dental_condition': patient.dentalCondition,
      'treatment_items': patient.treatmentItems,
      'medical_history': patient.medicalHistory,
      'name_pinyin': patient.namePinyin ?? PinyinUtil.toPinyin(patient.name),
      'name_initials':
          patient.nameInitials ?? PinyinUtil.getInitials(patient.name),
      'first_visit_date': DateTimeFormatter.toDbString(patient.firstVisitDate),
      'created_at': DateTimeFormatter.toDbString(patient.createdAt),
      'updated_at': DateTimeFormatter.toDbString(patient.updatedAt),
      'total_cost': patient.totalCost.toString(),
    };
  }

  Future<int> addPatientWithAppointments(
    Patient patient,
    List<Map<String, Object?>> appointments,
  ) async {
    final bound = _boundPatientSession;
    if (bound == null) {
      return addPatient(patient);
    }
    return bound.createPatientWithAppointments(
      _protocolFields(patient),
      appointments,
    );
  }

  Future<void> updatePatientWithAppointments(
      Patient patient, List<Map<String, Object?>> appointments,
      {Map<String, Object?>? changedFields}) async {
    final bound = _boundPatientSession;
    final id = patient.id;
    if (bound == null || id == null) throw StateError('聚合更新需要已绑定会话和患者 ID');
    await bound.updatePatientWithAppointments(
        id, changedFields ?? _protocolFields(patient), appointments,
        expectedRevision: patient.syncRevision);
  }

  /// 添加患者
  Future<int> addPatient(Patient patient) async {
    final bound = _boundPatientSession;
    if (bound != null) {
      return bound.createPatient(_protocolFields(patient));
    }
    final runtime = SyncRuntime.instance;
    if (runtime.ownsWrites) {
      final current = runtime.session;
      if (current == null) {
        throw SyncProtocolException('not_ready', '同步会话丢失');
      }
      return current.savePatient(_protocolFields(patient));
    }
    final dataSource = getCurrentDataSource();
    if (dataSource == null) throw Exception('数据源未初始化');

    final Map<String, dynamic> patientMap = patient.toMap();
    final nowStr = DateTimeFormatter.toDbString(DateTime.now());
    patientMap['created_at'] = nowStr;
    patientMap['updated_at'] = nowStr;
    patientMap['name_pinyin'] = PinyinUtil.toPinyin(patient.name);
    patientMap['name_initials'] = PinyinUtil.getInitials(patient.name);
    final address = patient.address;
    if (address != null) {
      patientMap['address_pinyin'] = PinyinUtil.toPinyin(address);
    }

    final id = await dataSource.createPatient(Patient.fromMap(patientMap));

    return id;
  }

  /// 更新患者
  Future<bool> updatePatient(Patient patient) async {
    final bound = _boundPatientSession;
    if (bound != null) {
      final patientId = patient.id;
      if (patientId == null) {
        throw SyncProtocolException('validation', '更新患者必须提供 ID');
      }
      await bound.updatePatient(patientId, _protocolFields(patient),
          expectedRevision: patient.syncRevision);
      return true;
    }
    final dataSource = getCurrentDataSource();
    if (dataSource == null) throw Exception('数据源未初始化');
    if (patient.id == null) throw Exception('更新患者必须提供ID');

    final Map<String, dynamic> patientMap = patient.toMap();
    patientMap['updated_at'] = DateTimeFormatter.toDbString(DateTime.now());
    patientMap['name_pinyin'] = PinyinUtil.toPinyin(patient.name);
    patientMap['name_initials'] = PinyinUtil.getInitials(patient.name);
    final address = patient.address;
    if (address != null) {
      patientMap['address_pinyin'] = PinyinUtil.toPinyin(address);
    }

    final success = await dataSource.updatePatient(Patient.fromMap(patientMap));

    return success;
  }

  /// 删除患者
  Future<bool> deletePatient(int patientId) async {
    final bound = _boundPatientSession;
    if (bound != null) {
      await bound.deletePatient(patientId);
      return true;
    }
    final dataSource = getCurrentDataSource();
    if (dataSource == null) throw Exception('数据源未初始化');

    return dataSource.deletePatient(patientId);
  }

  /// 检查病历号是否存在
  Future<bool> checkMedicalRecordExists(int medicalRecordNumber,
      [int? excludePatientId]) async {
    final bound = _boundPatientSession;
    if (bound != null) {
      final rows = await bound.listPatients();
      return rows.any((row) {
        if (row['medical_record_number'] != medicalRecordNumber) return false;
        return excludePatientId == null || row['id'] != excludePatientId;
      });
    }
    final dataSource = getCurrentDataSource();
    if (dataSource == null) throw Exception('数据源未初始化');
    return await dataSource.checkMedicalRecordExists(
        medicalRecordNumber, excludePatientId);
  }

  /// 检查姓名是否存在
  Future<bool> checkPatientNameExists(String name,
      [int? excludePatientId]) async {
    final bound = _boundPatientSession;
    if (bound != null) {
      final rows = await bound.listPatients();
      return rows.any((row) {
        if (row['name'] != name) return false;
        return excludePatientId == null || row['id'] != excludePatientId;
      });
    }
    final dataSource = getCurrentDataSource();
    if (dataSource == null) throw Exception('数据源未初始化');
    return await dataSource.checkPatientNameExists(name, excludePatientId);
  }

  // ==================== 牙齿状况数据格式处理 ====================

  String processDentalConditionFormat(String sqlContent) {
    final regex = RegExp(r'INSERT INTO `(\w+)`.*VALUES.*', multiLine: true);
    return sqlContent.replaceAllMapped(regex, (match) {
      String statement = match.group(0) ?? '';
      String tableName = match.group(1) ?? '';
      if (tableName == 'patients') {
        statement = _processBinaryField(statement, 'dental_condition');
        statement = _processBinaryField(statement, 'treatment_items');
        statement = _processBinaryField(statement, 'total_cost');
      }
      statement = _processAnyBinaryField(statement);
      return statement;
    });
  }

  String _processAnyBinaryField(String sqlStatement) {
    RegExp binaryRegex = RegExp(r"', X'([0-9A-Fa-f]+)'");
    return sqlStatement.replaceAllMapped(binaryRegex, (match) {
      String hexData = match.group(1) ?? '';
      List<int> bytes = [];
      for (int i = 0; i < hexData.length; i += 2) {
        if (i + 1 < hexData.length) {
          bytes.add(int.parse(hexData.substring(i, i + 2), radix: 16));
        }
      }
      return "', '${String.fromCharCodes(bytes)}'";
    });
  }

  String _processBinaryField(String sqlStatement, String fieldName) {
    RegExp regex = RegExp("$fieldName', X'([0-9A-Fa-f]+)'");
    return sqlStatement.replaceAllMapped(regex, (match) {
      String hexData = match.group(1) ?? '';
      List<int> bytes = [];
      for (int i = 0; i < hexData.length; i += 2) {
        if (i + 1 < hexData.length) {
          bytes.add(int.parse(hexData.substring(i, i + 2), radix: 16));
        }
      }
      return "$fieldName', '${String.fromCharCodes(bytes)}'";
    });
  }
}
