import 'package:flutter/material.dart';

/// Request to open the appointments tab with optional filter / list-tab hints.
class AppointmentOpenRequest {
  final int id;
  final String? filterStatus;
  final int? listTab; // 0 = 全部, 1 = 今日

  const AppointmentOpenRequest({
    required this.id,
    this.filterStatus,
    this.listTab,
  });
}

/// Lets dashboard (and other home children) switch bottom-nav tabs without
/// pushing a full-screen route that hides the bar.
class HomeTabScope extends InheritedWidget {
  final void Function(int index) selectTab;
  final VoidCallback openPatients;
  final void Function({String? filterStatus, int? listTab}) openAppointments;

  const HomeTabScope({
    super.key,
    required this.selectTab,
    required this.openPatients,
    required this.openAppointments,
    required super.child,
  });

  static HomeTabScope? maybeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<HomeTabScope>();
  }

  static HomeTabScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'HomeTabScope not found in context');
    return scope!;
  }

  @override
  bool updateShouldNotify(covariant HomeTabScope oldWidget) => false;
}
