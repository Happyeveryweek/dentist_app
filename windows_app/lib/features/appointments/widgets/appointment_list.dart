import 'package:flutter/material.dart';
import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../theme/theme_context_extensions.dart';
import 'appointment_card.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';

class AppointmentList extends StatelessWidget {
  final List<Appointment> appointments;
  final bool isLoading;
  final VoidCallback onRefresh;
  final Function(Appointment) onView;
  final Function(Appointment) onEdit;
  final Function(Appointment) onDelete;
  final Function(Appointment, String) onStatusChanged;

  const AppointmentList({
    Key? key,
    required this.appointments,
    required this.isLoading,
    required this.onRefresh,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onStatusChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (appointments.isEmpty) {
      return Center(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_note, size: 64, color: context.tokens.iconMuted),
          const SizedBox(height: 12),
          const Text('暂无预约记录',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ));
    }

    return RefreshIndicator(
      onRefresh: () => refreshWithSync(context, onRefresh),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        itemCount: appointments.length,
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final ap = appointments[index];
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final date = DateTime(ap.appointmentDate.year,
              ap.appointmentDate.month, ap.appointmentDate.day);
          final previous =
              index == 0 ? null : appointments[index - 1].appointmentDate;
          final showDate = previous == null ||
              previous.year != date.year ||
              previous.month != date.month ||
              previous.day != date.day;
          final label = date == today
              ? '今天'
              : date == DateTime(today.year, today.month, today.day + 1)
                  ? '明天'
                  : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showDate)
                  Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 8, horizontal: 4),
                      child: Text(label,
                          style: Theme.of(context).textTheme.titleSmall)),
                if (date.isBefore(today) &&
                    AppointmentStatus.tryParse(ap.status) ==
                        AppointmentStatus.scheduled)
                  Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 4),
                      child: Text('逾期未处理',
                          style: TextStyle(color: context.tokens.warning))),
                AppointmentCard(
                  appointment: ap,
                  onView: () => onView(ap),
                  onEdit: () => onEdit(ap),
                  onDelete: () => onDelete(ap),
                  onStatusChanged: (status) => onStatusChanged(ap, status),
                ),
              ]);
        },
      ),
    );
  }
}
