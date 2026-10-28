import 'package:flutter/material.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/utils/pinyin_util.dart';
import 'dart:async';
import '../../../utils/app_logger.dart';
import 'patient_picker_dialog.dart';

class PatientSelectionDialog extends StatefulWidget {
  final List<Patient> patients;
  final int? selectedPatientId;
  final VoidCallback? onPatientAdded;
  final Future<List<Patient>> Function()? onLoadPatients;
  final Future<List<Patient>> Function(String query)? onSearchPatients;

  const PatientSelectionDialog({
    super.key,
    required this.patients,
    this.selectedPatientId,
    this.onPatientAdded,
    this.onLoadPatients,
    this.onSearchPatients,
  });

  @override
  State<PatientSelectionDialog> createState() => PatientSelectionDialogState();
}

class PatientSelectionDialogState extends State<PatientSelectionDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<Patient> _filteredPatients = [];
  bool _isLoading = false;
  String? _errorMessage;
  Timer? _searchDebounce;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    if (widget.onLoadPatients != null) {
      _loadPatients();
    } else {
      _filteredPatients = List.from(widget.patients);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPatients() async {
    final loader = widget.onLoadPatients;
    if (loader == null) return;

    final currentRequest = ++_requestId;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final patients = await loader();
      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _filteredPatients = patients;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || currentRequest != _requestId) return;
      setState(() {
        _filteredPatients = [];
        _isLoading = false;
        _errorMessage = '加载患者失败';
      });
      AppLogger.info('加载患者列表失败: $e');
    }
  }

  void _filterPatients(String query) {
    final searcher = widget.onSearchPatients;
    if (searcher != null) {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
        final trimmed = query.trim();
        if (trimmed.isEmpty) {
          await _loadPatients();
          return;
        }

        final currentRequest = ++_requestId;
        setState(() {
          _isLoading = true;
          _errorMessage = null;
        });

        try {
          final patients = await searcher(trimmed);
          if (!mounted || currentRequest != _requestId) return;
          setState(() {
            _filteredPatients = patients;
            _isLoading = false;
          });
        } catch (e) {
          if (!mounted || currentRequest != _requestId) return;
          setState(() {
            _filteredPatients = [];
            _isLoading = false;
            _errorMessage = '搜索患者失败';
          });
          AppLogger.info('搜索患者失败: $e');
        }
      });
      return;
    }

    setState(() {
      if (query.isEmpty) {
        _filteredPatients = List.from(widget.patients);
      } else {
        _filteredPatients =
            widget.patients.where((patient) {
              final queryLower = query.toLowerCase();

              final nameMatch = patient.name.toLowerCase().contains(queryLower);
              final phoneMatch = patient.phone.toLowerCase().contains(
                queryLower,
              );

              bool pinyinMatch = false;
              bool initialsMatch = false;

              if (patient.name.isNotEmpty) {
                try {
                  final pinyin =
                      PinyinUtil.toPinyin(
                        patient.name,
                        separator: '',
                      ).toLowerCase();
                  final initials =
                      PinyinUtil.getInitials(patient.name).toLowerCase();

                  pinyinMatch = pinyin.contains(queryLower);
                  initialsMatch = initials.contains(queryLower);
                } catch (e) {
                  AppLogger.info('拼音搜索错误: $e');
                }
              }

              return nameMatch || phoneMatch || pinyinMatch || initialsMatch;
            }).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) => PatientPickerDialog(
    description: '为预约选择就诊患者',
    searchController: _searchController,
    onSearch: _filterPatients,
    patients: _filteredPatients,
    isLoading: _isLoading,
    errorMessage: _errorMessage,
    selectedPatientId: widget.selectedPatientId,
    onRetry: () {
      final query = _searchController.text.trim();
      if (query.isNotEmpty && widget.onSearchPatients != null) {
        _filterPatients(query);
      } else {
        _loadPatients();
      }
    },
  );
}
