import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../ai_rules.dart';

/// 原型 `styles.css` 的颜色 token。与全局主题相同的值直接复用。
class AssistantVisual {
  static const patientEntry = AppTheme.pagePatient;
  static const financeEntry = green;
  static const combinedEntry = Color(0xFF876C7F);
  static const appointmentEntry = AppTheme.pageAppointment;
  static const purchaseEntry = Color(0xFFD9822B);
  static const queryEntry = muted;

  static Color entryColor(AiSessionMode mode, Set<AiScope> scopes) {
    if (mode == AiSessionMode.query) return queryEntry;
    if (mode == AiSessionMode.purchase) return purchaseEntry;
    if (isAppointmentBook(scopes)) return appointmentEntry;
    if (scopes.contains(AiScope.patient) && scopes.contains(AiScope.finance)) {
      return combinedEntry;
    }
    return scopes.contains(AiScope.finance) ? financeEntry : patientEntry;
  }

  static const primary = AppTheme.primaryColor;
  static const primaryDark = Color(0xFF155BB8);
  static const blueLight = Color(0xFFEDF4FF);
  static const ink = AppTheme.primaryText;
  static const muted = Color(0xFF697381);
  static const line = Color(0xFFE7EAEF);
  static const bg = AppTheme.backgroundColor;
  static const surface = Colors.white;
  static const green = Color(0xFF258343);
  static const greenLight = Color(0xFFEDF7EF);
  static const amber = Color(0xFF9B6200);
  static const amberLight = Color(0xFFFFF7E6);
  static const quiet = Color(0xFF929AA5);
  static const soft = Color(0xFFF4F6F9);
  static const blueText = Color(0xFF52729F);
  static const borderStrong = Color(0xFFCBD3DD);
  static const toastBg = Color(0xFF29394A);
  static const previewLine = Color(0xFFDFE5EE);
  static const previewSurface = Color(0xFFE9EEF5);
  static const previewText = Color(0xFF708095);
  static const amberBorder = Color(0xFFEAD6AD);
  static const redLight = Color(0xFFFFF0EE);
  static const selectionBorder = Color(0xFF92B7F4);

  static const radius = 12.0;
  static const headerHeight = 60.0;
  static const recordActionHeight = 36.0;
  static const recordActionText = TextStyle(fontSize: 11);
  static const detailTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
  );
  static const detailBody = TextStyle(fontSize: 14, height: 1.6);
  static const detailLabel = TextStyle(fontSize: 14, height: 1.6, color: muted);
}
