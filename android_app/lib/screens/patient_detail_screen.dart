import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'package:dentist_app/features/patients/widgets/patient_images_card.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:convert';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/providers/financial_provider.dart';

import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/widgets/management_ui.dart';
import 'package:dentist_app/features/financial/widgets/financial_record_dialog.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/features/patients/widgets/patient_detail_info_card.dart';
import 'package:dentist_app/features/patients/widgets/patient_dental_condition_display.dart';
import 'package:dentist_app/features/patients/widgets/patient_medical_records_section.dart';
import 'package:dentist_app/screens/financial_detail_screen.dart';

import 'package:dentist_app/utils/toast_util.dart';
import 'package:dentist_app/features/patients/widgets/patient_form_sheet.dart';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:dentist_app/utils/permission_utils.dart';
import '../utils/app_logger.dart';

class PatientDetailScreen extends StatefulWidget {
  final Patient patient;

  const PatientDetailScreen({super.key, required this.patient});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  String _dentalRecordCount(String raw) {
    try {
      final count =
          parseDentalCondition(
            raw,
          ).where((v) => v.nonEmptyCharts.isNotEmpty).length;
      return '$count 次记录';
    } on FormatException {
      return '历史格式异常';
    }
  }

  /// 下拉刷新后递增，让患者图片卡片重新读库。
  int _imagesRefreshToken = 0;
  List<String> _phoneNumbers = [];
  Patient? _freshPatient;
  double? _totalCollectedAmount;
  bool _loadingCharges = true;
  bool _chargeFailed = false;
  bool _openingFinancial = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    // 使用 addPostFrameCallback 避免在构建过程中调用状态更新
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadPatientData();
    });
  }

  Future<void> _loadPatientData() async {
    final token = ++_loadToken;
    final patientId = _currentPatient.id;
    final patients = context.read<PatientProvider>();
    final financial = context.read<FinancialProvider>();
    setState(() {
      _loadingCharges = true;
      _chargeFailed = false;
    });
    try {
      if (patientId != null) {
        final fresh = await patients.getPatientById(patientId);
        if (!mounted || token != _loadToken) return;
        if (fresh != null) setState(() => _freshPatient = fresh);
      }
    } catch (e) {
      AppLogger.info('获取最新患者数据失败，保留当前资料: $e');
    }
    if (!mounted || token != _loadToken) return;
    _initPhoneNumbers(_currentPatient);
    try {
      if (patientId == null) throw StateError('患者尚未保存');
      final amount = await _loadTotalCollectedAmount(financial, patientId);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _totalCollectedAmount = amount;
        _loadingCharges = false;
      });
    } catch (e) {
      AppLogger.info('加载患者已收费总金额失败: $e');
      if (!mounted || token != _loadToken) return;
      setState(() {
        _chargeFailed = true;
        _loadingCharges = false;
      });
    }
  }

  Future<double> _loadTotalCollectedAmount(
    FinancialProvider financial,
    int patientId,
  ) async {
    final records = await financial.getFinancialRecordsByPatientId(patientId);
    double total = 0;
    for (final record in records) {
      final id = record.id;
      if (id == null) throw StateError('收费记录缺少 ID');
      final items = await financial.getFinancialItemsByRecordId(id);
      for (final item in items) {
        total += item.totalPrice;
      }
    }
    return total;
  }

  Future<void> _openPatientFinancialDetail() async {
    if (_openingFinancial || _loadingCharges) return;
    final patient = _currentPatient;
    final patientId = patient.id;
    if (patientId == null) {
      SuccessToastManager.showError(context, message: '当前患者缺少 ID，无法打开收费页面');
      return;
    }
    final financial = context.read<FinancialProvider>();
    _openingFinancial = true;
    setState(() {
      _loadingCharges = true;
      _chargeFailed = false;
    });
    try {
      final amount = await _loadTotalCollectedAmount(financial, patientId);
      if (!mounted) return;
      setState(() {
        _totalCollectedAmount = amount;
        _loadingCharges = false;
      });
      if (amount == 0) {
        final allowed = await PermissionUtils.canCreate(context, 'financial');
        if (!mounted) return;
        if (!allowed) {
          PermissionUtils.showPermissionDeniedMessage(context);
          return;
        }
        await FinancialRecordDialog.openAddPage(context, patient: patient);
      } else {
        final records = await financial.getFinancialRecordsByPatientId(
          patientId,
        );
        if (!mounted) return;
        if (records.isEmpty) throw StateError('收费记录已变化，请刷新后重试');
        records.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FinancialDetailScreen(record: records.first),
          ),
        );
      }
      if (mounted) await _loadPatientData();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCharges = false;
        _chargeFailed = true;
      });
      SuccessToastManager.showError(context, message: '打开收费页面失败，请重试：$e');
    } finally {
      _openingFinancial = false;
    }
  }

  void _initPhoneNumbers(Patient patient) {
    try {
      _phoneNumbers = [];
      AppLogger.info('初始化电话号码: ${patient.phone}');

      // 先检查是否为空
      if (patient.phone.isEmpty) {
        _phoneNumbers = ['未设置'];
        return;
      }

      String phoneData = patient.phone.trim();

      // 判断是否为JSON数组格式
      if (phoneData.startsWith('[') && phoneData.endsWith(']')) {
        try {
          // 尝试解析JSON格式的电话号码
          final parsedPhones = jsonDecode(phoneData) as List<dynamic>;
          if (parsedPhones.isNotEmpty) {
            _phoneNumbers = parsedPhones.map((p) => p.toString()).toList();
            AppLogger.info('JSON解析成功，电话号码列表: $_phoneNumbers');
          } else {
            _phoneNumbers = ['未设置'];
          }
        } catch (jsonError) {
          AppLogger.info('JSON解析失败: $jsonError，尝试其他方式解析');

          // 去除方括号并处理内容
          String content = phoneData.substring(1, phoneData.length - 1);

          // 尝试匹配引号中的内容
          final RegExp regex = RegExp(r'"([^"]*)"');
          final matches = regex.allMatches(content);
          List<String> phones = [];

          if (matches.isNotEmpty) {
            for (final match in matches) {
              final group = match.group(1);
              if (group != null && group.isNotEmpty) {
                phones.add(group);
              }
            }
          }

          if (phones.isEmpty) {
            // 如果没有找到引号包围的内容，尝试直接按逗号分割
            phones = content.split(',').map((p) => p.trim()).toList();

            // 处理可能的引号
            phones =
                phones.map((p) {
                  if ((p.startsWith('"') && p.endsWith('"')) ||
                      (p.startsWith("'") && p.endsWith("'"))) {
                    return p.substring(1, p.length - 1);
                  }
                  return p;
                }).toList();
          }

          _phoneNumbers = phones.where((p) => p.isNotEmpty).toList();

          if (_phoneNumbers.isEmpty) {
            _phoneNumbers = ['未设置'];
          }
        }
      } else if (phoneData.contains(',')) {
        // 逗号分隔的电话号码
        _phoneNumbers =
            phoneData
                .split(',')
                .map((p) => p.trim())
                .where((p) => p.isNotEmpty)
                .toList();
        AppLogger.info('逗号分隔电话号码: $_phoneNumbers');

        if (_phoneNumbers.isEmpty) {
          _phoneNumbers = ['未设置'];
        }
      } else {
        // 单个电话号码
        _phoneNumbers = [phoneData];
        AppLogger.info('单个电话号码: $phoneData');
      }

      AppLogger.info('最终电话号码列表: $_phoneNumbers');
    } catch (e) {
      AppLogger.info('电话号码初始化错误: $e');
      _phoneNumbers = ['未设置'];
    }
  }

  Patient get _currentPatient => _freshPatient ?? widget.patient;

  @override
  Widget build(BuildContext context) {
    try {
      // 打印患者数据以进行调试
      try {
        AppLogger.info('显示患者详细信息: ${_currentPatient.toMap()}');
        AppLogger.info('患者数据来源: ${_freshPatient != null ? "最新查询" : "缓存"}');
      } catch (e) {
        // 捕获任何打印异常，避免界面闪红
        AppLogger.info('打印患者数据时发生错误: $e');
      }

      // 确保_phoneNumbers被初始化
      if (_phoneNumbers.isEmpty) {
        _initPhoneNumbers(_currentPatient);
      }

      final currentPatient = _currentPatient;
      final dentalCondition = currentPatient.dentalCondition;

      return Theme(
        data: AppTheme.patientTheme(Theme.of(context)),
        child: Scaffold(
          backgroundColor: AppTheme.managementBackground,
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.of(context).pop(),
            ),
            centerTitle: true,
            title: const Text(
              '患者详情',
              style: TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.bold,
              ),
            ),
            backgroundColor: AppTheme.cardBackground,
            elevation: 0,
            actionsPadding: const EdgeInsets.only(right: 12),
            actions: [
              PermissionWrapper(
                module: 'patients',
                action: 'edit',
                recordDoctor: _currentPatient.doctor,
                onPermissionDenied: () {
                  PermissionUtils.showPermissionDeniedMessage(
                    context,
                    customMessage: '您只能编辑自己负责的患者',
                  );
                },
                child: IconButton.outlined(
                  tooltip: '编辑患者',
                  style: IconButton.styleFrom(
                    side: const BorderSide(color: AppTheme.managementBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: AppTheme.pagePatient,
                  ),
                  onPressed: () async {
                    // 确保使用包含原始电话号码格式的患者对象
                    final id = _currentPatient.id;
                    if (id == null) return;
                    final Patient? patientToEdit;
                    try {
                      patientToEdit = await context
                          .read<PatientProvider>()
                          .getPatientById(id);
                    } catch (error) {
                      if (context.mounted) {
                        SuccessToastManager.showError(
                          context,
                          message: '患者完整资料读取失败，请重试',
                        );
                      }
                      return;
                    }
                    if (!context.mounted) return;
                    if (patientToEdit == null) {
                      SuccessToastManager.showError(
                        context,
                        message: '患者不存在或无法读取，请刷新后重试',
                      );
                      return;
                    }
                    // 打印详细日志用于诊断
                    AppLogger.info('传递给编辑表单的患者数据: ${patientToEdit.toMap()}');
                    AppLogger.info('传递的电话号码格式: ${patientToEdit.phone}');
                    AppLogger.info(
                      '电话号码格式类型: ${patientToEdit.phone.runtimeType}',
                    );
                    patientToEdit.debugPhoneFormat();
                    AppLogger.info(
                      '电话号码是否包含逗号: ${patientToEdit.phone.contains(',')}',
                    );
                    AppLogger.info('解析后的电话号码列表: $_phoneNumbers');

                    // 创建一个确保电话号码为JSON格式的患者对象
                    final Patient patientForEdit =
                        patientToEdit.withPhoneAsJson();

                    // 如果电话号码包含逗号但不是JSON格式，强制转换为JSON格式
                    if (patientForEdit.phone.contains(',') &&
                        !patientForEdit.phone.startsWith('[')) {
                      // 手动创建新的患者对象并设置JSON格式的电话号码
                      List<String> phones =
                          patientForEdit.phone
                              .split(',')
                              .map((p) => p.trim())
                              .where((p) => p.isNotEmpty)
                              .toList();

                      if (phones.length > 1) {
                        String jsonPhones = jsonEncode(phones);
                        AppLogger.info('手动强制转换为JSON格式电话: $jsonPhones');

                        final forcedJsonPatient = patientForEdit.copyWithPhone(
                          jsonPhones,
                        );
                        patientForEdit.debugPhoneFormat();
                        AppLogger.info('转换后的电话格式: ${forcedJsonPatient.phone}');

                        // 使用新患者对象
                        final result = await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (context) => PatientFormSheet(
                                  patient: forcedJsonPatient,
                                  initialMedicalRecordNumber:
                                      forcedJsonPatient.medicalRecordNumber,
                                  onSaved: (isSuccess, message) {
                                    if (isSuccess) {
                                      _loadPatientData();
                                      if (mounted) {
                                        // 使用公共组件的成功提示
                                        SuccessToastManager.show(
                                          context,
                                          message: "患者信息已更新",
                                        );
                                      }
                                    }
                                  },
                                ),
                          ),
                        );

                        // 处理结果
                        if (result == true && mounted) {
                          setState(() {
                            _freshPatient = null;
                          });
                          await _loadPatientData();
                        }
                        return; // 提前返回，避免执行下面的代码
                      }
                    }

                    // 如果不需要特殊处理，使用原始逻辑
                    AppLogger.info('使用标准流程处理电话: ${patientForEdit.phone}');
                    patientForEdit.debugPhoneFormat();

                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder:
                            (context) => PatientFormSheet(
                              patient: patientForEdit,
                              initialMedicalRecordNumber:
                                  patientForEdit.medicalRecordNumber,
                              onSaved: (isSuccess, message) {
                                if (isSuccess) {
                                  _loadPatientData();
                                  if (mounted) {
                                    // 使用公共组件的成功提示
                                    SuccessToastManager.show(
                                      context,
                                      message: "患者信息已更新",
                                    );
                                  }
                                }
                              },
                            ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh:
                () => refreshWithSync(context, () async {
                  setState(() => _imagesRefreshToken++);
                  await _loadPatientData();
                }),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppTheme.padding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PatientDetailInfoCard(
                    patient: _currentPatient,
                    onPhoneCall: _callPhoneNumber,
                    totalCollected: _totalCollectedAmount,
                    loadingCharges: _loadingCharges,
                    chargeFailed: _chargeFailed,
                    onChargeTap: _openPatientFinancialDetail,
                  ),
                  const SizedBox(height: 16),

                  // 牙齿状况显示
                  if (dentalCondition != null &&
                      dentalCondition.isNotEmpty) ...[
                    ManagementCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ManagementSectionTitle(
                            icon: Icons.medical_services_outlined,
                            title: '牙齿状况',
                            color: AppTheme.pagePatient,
                            trailing: Text(
                              _dentalRecordCount(dentalCondition),
                              style: AppTheme.captionStyle,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(12),
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: AppTheme.patientSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              '从医生视角记录患者实际牙位',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.pagePatient,
                              ),
                            ),
                          ),
                          PatientDentalConditionDisplay(
                            dentalConditionJson: dentalCondition,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  PatientImagesCard(
                    patient: _currentPatient,
                    refreshToken: _imagesRefreshToken,
                  ),

                  const SizedBox(height: 16),

                  // 病历记录查看器
                  PatientMedicalRecordsSection(patient: _currentPatient),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      // 出现任何异常时，显示错误回退页面
      AppLogger.info('患者详情页面构建错误: $e');
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.black87),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text('患者详情'),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              const Text('加载患者数据出错'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loadPatientData();
                  });
                },
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
  }

  // 拨打电话功能
  void _callPhoneNumber(String phoneNumber) async {
    if (phoneNumber == '未设置' || phoneNumber.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无效的电话号码')));
      return;
    }

    // 检查并请求拨打电话权限
    PermissionStatus status = await Permission.phone.status;
    if (!status.isGranted) {
      status = await Permission.phone.request();
    }

    // 构建拨打电话的URL
    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);

    try {
      // 使用不同方法尝试启动拨号，提高兼容性
      bool launched = false;

      // 首先尝试使用url_launcher
      try {
        launched = await launchUrl(
          launchUri,
          mode: LaunchMode.externalApplication,
        );
      } catch (e) {
        AppLogger.info('url_launcher方式失败: $e');
        launched = false;
      }

      if (!launched && mounted) {
        ToastUtil.showInfo(context, '正在尝试拨打电话: $phoneNumber');
      }
    } catch (e) {
      AppLogger.info('拨打电话错误: $e');
      if (mounted) {
        // 在模拟器上显示电话号码，因为模拟器通常无法拨打电话
        ToastUtil.showInfo(context, '模拟器无法拨打电话，实际号码: $phoneNumber');
      }
    }
  }
}
