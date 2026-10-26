import 'package:flutter/material.dart';
import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../providers/appointment_provider.dart';
import '../../../utils/pinyin_util.dart';

enum AppointmentView { pending, history, all }

enum AppointmentDatePreset { all, today, nextSevenDays, custom }

class AppointmentStateService extends ChangeNotifier {
  final AppointmentProvider appointmentProvider;
  final DateTime Function() _now;

  AppointmentStateService(
      {required this.appointmentProvider, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  DateTime selectedDate = DateTime.now();
  DateTime? endDate;
  List<Appointment> appointments = [];
  List<Appointment> filteredAppointments = [];
  bool isLoading = false;
  AppointmentView view = AppointmentView.pending;
  AppointmentDatePreset datePreset = AppointmentDatePreset.all;
  AppointmentStatus? statusFilter;
  bool overdueOnly = false;
  bool sortAscending = true;
  bool isFiltering = false;
  bool isDateRangeFiltering = false;
  String searchQuery = '';
  int currentPage = 1;
  int pageSize = 10;

  void setPageSize(int size) {
    if (size <= 0 || size == pageSize) return;
    pageSize = size;
    currentPage = 1;
    notifyListeners();
  }

  List<Appointment> get paginatedAppointments {
    final totalPages = (filteredAppointments.length / pageSize).ceil();
    final effectivePage = currentPage.clamp(1, totalPages > 0 ? totalPages : 1);
    final startIndex = (effectivePage - 1) * pageSize;
    final endIndex = startIndex + pageSize;
    if (startIndex >= filteredAppointments.length) return [];
    return filteredAppointments.sublist(
      startIndex,
      endIndex > filteredAppointments.length
          ? filteredAppointments.length
          : endIndex,
    );
  }

  void setPage(int page) {
    final totalPages = (filteredAppointments.length / pageSize).ceil();
    final effectiveTotalPages = totalPages > 0 ? totalPages : 1;
    final target = page.clamp(1, effectiveTotalPages);
    if (target != currentPage) {
      currentPage = target;
      notifyListeners();
    }
  }

  void _resetPage() {
    if (currentPage != 1) {
      currentPage = 1;
    }
  }

  DateTime get today {
    final now = _now();
    return DateTime(now.year, now.month, now.day);
  }

  int get overdueCount => appointments
      .where((a) =>
          a.appointmentDate.isBefore(today) &&
          AppointmentStatus.tryParse(a.status) == AppointmentStatus.scheduled)
      .length;

  void selectView(AppointmentView value) {
    view = value;
    sortAscending = value == AppointmentView.pending;
    statusFilter = null;
    overdueOnly = false;
    selectDatePreset(AppointmentDatePreset.all);
  }

  void showOverdue() {
    view = AppointmentView.history;
    sortAscending = false;
    overdueOnly = true;
    statusFilter = AppointmentStatus.scheduled;
    selectDatePreset(AppointmentDatePreset.all);
  }

  void selectStatus(AppointmentStatus? value) {
    statusFilter = value;
    overdueOnly = false;
    _filterAppointmentsByDate();
  }

  void toggleSort() {
    sortAscending = !sortAscending;
    _filterAppointmentsByDate();
  }

  void selectDatePreset(AppointmentDatePreset value) {
    datePreset = value;
    isFiltering = value != AppointmentDatePreset.all;
    isDateRangeFiltering = value == AppointmentDatePreset.nextSevenDays;
    selectedDate = today;
    endDate = isDateRangeFiltering
        ? DateTime(today.year, today.month, today.day + 6)
        : null;
    _filterAppointmentsByDate();
  }

  void _syncFilteredAppointments() {
    _filterAppointmentsByDate(resetPage: false);
  }

  void setAppointments(List<Appointment> loadedAppointments) {
    appointments = List.from(loadedAppointments);
    _syncFilteredAppointments();
  }

  void replaceAppointment(Appointment updatedAppointment) {
    final index = appointments
        .indexWhere((appointment) => appointment.id == updatedAppointment.id);
    if (index >= 0) {
      appointments[index] = updatedAppointment;
    } else {
      appointments.add(updatedAppointment);
    }
    _syncFilteredAppointments();
  }

  void removeAppointmentById(int appointmentId) {
    appointments.removeWhere((appointment) => appointment.id == appointmentId);
    _syncFilteredAppointments();
  }

  Future<void> loadAppointments({bool forceRefresh = false}) async {
    final previousPage = currentPage;
    isLoading = true;
    notifyListeners();

    try {
      final currentUser = await appointmentProvider.getCurrentUser();
      final isAdmin = currentUser?.role == 'admin';
      final doctorName = currentUser?.doctor;
      List<Appointment> loaded = [];

      if (!isAdmin && doctorName != null && doctorName.isNotEmpty) {
        loaded = await appointmentProvider.getAppointmentsByDoctor(doctorName);
      } else {
        loaded = await appointmentProvider.getAllAppointments(
            forceRefresh: forceRefresh);
      }

      setAppointments(loaded);
      final pages = (filteredAppointments.length / pageSize).ceil();
      currentPage = previousPage.clamp(1, pages > 0 ? pages : 1);
    } catch (e) {
      appointments = [];
      filteredAppointments = [];
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void _filterAppointmentsByDate({bool resetPage = true}) {
    List<Appointment> base;
    if (!isFiltering) {
      base = List.from(appointments);
    } else if (isDateRangeFiltering) {
      final rangeEnd = endDate;
      if (rangeEnd == null) {
        base = List.from(appointments);
      } else {
        base = appointments.where((appointment) {
          final d = appointment.appointmentDate;
          final startDateTime =
              DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
          final endDateTime =
              DateTime(rangeEnd.year, rangeEnd.month, rangeEnd.day + 1);
          return !d.isBefore(startDateTime) && d.isBefore(endDateTime);
        }).toList();
      }
    } else {
      base = appointments.where((appointment) {
        final d = appointment.appointmentDate;
        return d.year == selectedDate.year &&
            d.month == selectedDate.month &&
            d.day == selectedDate.day;
      }).toList();
    }

    if (searchQuery.isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      base = base.where((a) {
        return _appointmentMatchesSearch(a, q);
      }).toList();
    }

    final startOfToday = today;
    base = base.where((a) {
      final status = AppointmentStatus.tryParse(a.status);
      if (view == AppointmentView.pending &&
          (a.appointmentDate.isBefore(startOfToday) ||
              status != AppointmentStatus.scheduled)) {
        return false;
      }
      if (view == AppointmentView.history &&
          !a.appointmentDate.isBefore(startOfToday)) {
        return false;
      }
      if (statusFilter != null && status != statusFilter) return false;
      return true;
    }).toList();
    base.sort((a, b) {
      final time = a.appointmentDate.compareTo(b.appointmentDate);
      if (time != 0) return sortAscending ? time : -time;
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });
    filteredAppointments = base;
    if (resetPage) {
      _resetPage();
    } else {
      final pages = (filteredAppointments.length / pageSize).ceil();
      currentPage = currentPage.clamp(1, pages > 0 ? pages : 1);
    }
    notifyListeners();
  }

  void selectDate(DateTime date) {
    datePreset = AppointmentDatePreset.custom;
    selectedDate = date;
    endDate = null;
    isFiltering = true;
    isDateRangeFiltering = false;
    _filterAppointmentsByDate();
  }

  void selectDateRange(DateTime start, DateTime end) {
    datePreset = AppointmentDatePreset.custom;
    selectedDate = start;
    endDate = end;
    isFiltering = true;
    isDateRangeFiltering = true;
    _filterAppointmentsByDate();
  }

  void toggleFiltering() {
    isFiltering = !isFiltering;
    if (!isFiltering) {
      isDateRangeFiltering = false;
      endDate = null;
      datePreset = AppointmentDatePreset.all;
    }
    _filterAppointmentsByDate();
  }

  void setSearchQuery(String q) {
    searchQuery = q;
    _filterAppointmentsByDate();
  }

  bool _appointmentMatchesSearch(Appointment appointment, String query) {
    if (query.isEmpty) return true;

    final patient = appointment.patient;
    final date = appointment.appointmentDate;
    final dateText =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final slashDateText = dateText.replaceAll('-', '/');
    final monthDayText =
        '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final timeText =
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

    final values = <String?>[
      appointment.id?.toString(),
      appointment.patientId?.toString(),
      appointment.status,
      appointment.statusDisplay,
      appointment.treatmentType,
      appointment.notes,
      appointment.cost?.toString(),
      appointment.appointmentTime,
      dateText,
      slashDateText,
      monthDayText,
      timeText,
      patient?.name,
      patient?.namePinyin,
      if (patient != null) PinyinUtil.toPinyin(patient.name),
      if (patient != null)
        PinyinUtil.toPinyin(patient.name).replaceAll(' ', ''),
      patient?.nameInitials,
      if (patient != null) PinyinUtil.getInitials(patient.name),
      if (patient != null) PinyinUtil.getFirstLetters(patient.name),
      patient?.mainPhone,
      patient?.backupPhone,
      patient?.medicalRecordNumber?.toString(),
      patient?.doctor,
    ];

    return values
        .any((value) => value != null && value.toLowerCase().contains(query));
  }
}
