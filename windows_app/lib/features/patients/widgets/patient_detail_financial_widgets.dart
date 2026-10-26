import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/financial_item.dart';
import '../../../models/financial_record.dart';
import '../../../models/patient.dart';
import '../../../features/financial/helpers/financial_payment_method_helper.dart';

class PatientFinancialPermissionDeniedState extends StatelessWidget {
  const PatientFinancialPermissionDeniedState({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tokens.warning.withValues(alpha: 0.16),
                  tokens.warning.withValues(alpha: 0.08),
                ],
              ),
              border: Border.all(
                color: tokens.warning.withValues(alpha: 0.22),
              ),
            ),
            child: Icon(
              Icons.lock_outline,
              size: 40,
              color: tokens.warning.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '权限不足',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.colors.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              '您只能查看自己医生的患者的财务记录',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: tokens.textMuted,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class PatientFinancialRecordsEmptyState extends StatelessWidget {
  final VoidCallback onAddFinancialRecord;

  const PatientFinancialRecordsEmptyState({
    Key? key,
    required this.onAddFinancialRecord,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BillingToolbar(
            recordCount: 0,
            onAdd: onAddFinancialRecord,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: CustomPaint(
              painter: _DashedRRectPainter(
                color: tokens.border,
                radius: 16,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                decoration: BoxDecoration(
                  color: tokens.cardBackground,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              tokens.primaryAccent.withValues(alpha: 0.14),
                              tokens.secondaryAccent.withValues(alpha: 0.10),
                            ],
                          ),
                          border: Border.all(
                            color: tokens.primaryAccent.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Icon(
                          Icons.receipt_long_outlined,
                          size: 36,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '暂无收费记录',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Text(
                          '点击右上角「添加收费记录」为该患者建立第一笔收费单',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: tokens.textMuted,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AddBillingButton(onPressed: onAddFinancialRecord),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PatientFinancialRecordsList extends StatelessWidget {
  final List<FinancialRecord> records;
  final List<FinancialItem> financialItems;
  final Patient patient;
  final double patientTotalReceivable;
  final bool canViewRecords;
  final void Function(FinancialRecord record) onViewRecord;
  final void Function(FinancialRecord record) onEditRecord;
  final void Function(FinancialRecord record) onDeleteRecord;
  final VoidCallback onPermissionDenied;
  final VoidCallback? onAddFinancialRecord;

  const PatientFinancialRecordsList({
    Key? key,
    required this.records,
    required this.financialItems,
    required this.patient,
    required this.patientTotalReceivable,
    required this.canViewRecords,
    required this.onViewRecord,
    required this.onEditRecord,
    required this.onDeleteRecord,
    required this.onPermissionDenied,
    this.onAddFinancialRecord,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          sliver: SliverToBoxAdapter(
            child: _BillingToolbar(
              recordCount: records.length,
              onAdd: onAddFinancialRecord,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final record = records[index];
                final items = financialItems
                    .where((item) => item.financialRecordId == record.id)
                    .toList();

                return PatientFinancialRecordCard(
                  record: record,
                  items: items,
                  patient: patient,
                  patientTotalReceivable: patientTotalReceivable,
                  canViewRecords: canViewRecords,
                  onView: () => onViewRecord(record),
                  onEdit: () => onEditRecord(record),
                  onDelete: () => onDeleteRecord(record),
                  onPermissionDenied: onPermissionDenied,
                );
              },
              childCount: records.length,
            ),
          ),
        ),
      ],
    );
  }
}

class PatientFinancialRecordCard extends StatelessWidget {
  final FinancialRecord record;
  final List<FinancialItem> items;
  final Patient patient;
  final double patientTotalReceivable;
  final bool canViewRecords;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onPermissionDenied;

  const PatientFinancialRecordCard({
    Key? key,
    required this.record,
    required this.items,
    required this.patient,
    required this.patientTotalReceivable,
    required this.canViewRecords,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onPermissionDenied,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    final totalReceivable = items.fold<double>(
      0,
      (sum, item) => sum + item.itemPrice,
    );
    final totalCollected = items.fold<double>(
      0,
      (sum, item) => sum + item.totalPrice,
    );
    final outstandingAmount = totalReceivable - totalCollected;
    final isSettled = outstandingAmount <= 0.0001;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onView,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FinancialRecordHeader(
                patient: patient,
                record: record,
                outstandingAmount: outstandingAmount,
                isSettled: isSettled,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FinancialItemsPreview(items: items),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final narrow = constraints.maxWidth < 640;
                        final metrics = [
                          _MetricCard(
                            icon: Icons.receipt_long_outlined,
                            iconBg:
                                tokens.primaryAccent.withValues(alpha: 0.12),
                            iconColor: tokens.primaryAccent,
                            label: '应收费',
                            value:
                                '¥${patientTotalReceivable.toStringAsFixed(2)}',
                            valueColor: tokens.primaryAccent,
                          ),
                          _MetricCard(
                            icon: Icons.credit_card_outlined,
                            iconBg: tokens.info.withValues(alpha: 0.12),
                            iconColor: tokens.info,
                            label: '当前应收费',
                            value: '¥${totalReceivable.toStringAsFixed(2)}',
                            valueColor: tokens.primaryAccent,
                          ),
                          _MetricCard(
                            icon: Icons.check_circle_outline,
                            iconBg: tokens.success.withValues(alpha: 0.12),
                            iconColor: tokens.success,
                            label: '已收费',
                            value: '¥${totalCollected.toStringAsFixed(2)}',
                            valueColor: tokens.success,
                          ),
                          _MetricCard(
                            icon: isSettled
                                ? Icons.verified_outlined
                                : Icons.warning_amber_rounded,
                            iconBg: (isSettled ? tokens.success : tokens.error)
                                .withValues(alpha: 0.12),
                            iconColor:
                                isSettled ? tokens.success : tokens.error,
                            label: '欠费',
                            value: '¥${outstandingAmount.toStringAsFixed(2)}',
                            valueColor:
                                isSettled ? tokens.success : tokens.error,
                          ),
                        ];

                        if (narrow) {
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: metrics
                                .map(
                                  (m) => SizedBox(
                                    width: (constraints.maxWidth - 10) / 2,
                                    child: m,
                                  ),
                                )
                                .toList(),
                          );
                        }

                        return Row(
                          children: [
                            for (var i = 0; i < metrics.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(child: metrics[i]),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _FinancialRecordActions(
                      canViewRecords: canViewRecords,
                      onView: onView,
                      onEdit: onEdit,
                      onDelete: onDelete,
                      onPermissionDenied: onPermissionDenied,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillingToolbar extends StatelessWidget {
  final int recordCount;
  final VoidCallback? onAdd;

  const _BillingToolbar({
    required this.recordCount,
    this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final sub =
        recordCount == 0 ? '共 0 笔收费单' : '共 $recordCount 笔收费单 · 本页展示明细与汇总';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.elevatedCardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
            ),
            child: const Icon(
              Icons.receipt_long,
              size: 16,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '收费记录',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (onAdd != null) _AddBillingButton(onPressed: onAdd!),
        ],
      ),
    );
  }
}

class _AddBillingButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _AddBillingButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        mouseCursor: SystemMouseCursors.click,
        child: Ink(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: tokens.primaryHeaderGradient,
            boxShadow: [
              BoxShadow(
                color: tokens.primaryAccent.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 15, color: Colors.white),
              SizedBox(width: 6),
              Text(
                '添加收费记录',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FinancialRecordHeader extends StatelessWidget {
  final Patient patient;
  final FinancialRecord record;
  final double outstandingAmount;
  final bool isSettled;

  const _FinancialRecordHeader({
    required this.patient,
    required this.record,
    required this.outstandingAmount,
    required this.isSettled,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.secondaryAccent.withValues(alpha: 0.04),
            tokens.cardBackground,
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
        border: Border(
          bottom: BorderSide(color: tokens.divider),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.primaryAccent.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              patient.name.isNotEmpty ? patient.name[0] : '?',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: context.colors.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.schedule,
                      size: 13,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '创建时间 ${DateFormat('yyyy-MM-dd HH:mm').format(record.createdAt)}',
                        style: TextStyle(
                          color: tokens.textMuted,
                          fontSize: 11.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _StatusPill(
            isSettled: isSettled,
            outstandingAmount: outstandingAmount,
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool isSettled;
  final double outstandingAmount;

  const _StatusPill({
    required this.isSettled,
    required this.outstandingAmount,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = isSettled ? tokens.success : tokens.error;
    final label =
        isSettled ? '已结清' : '欠费 ¥${outstandingAmount.toStringAsFixed(2)}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isSettled
                ? Icons.check_circle_outline
                : Icons.warning_amber_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _FinancialItemsPreview extends StatelessWidget {
  final List<FinancialItem> items;

  const _FinancialItemsPreview({
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      decoration: BoxDecoration(
        color: tokens.inputBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: tokens.primaryAccent.withValues(alpha: 0.08),
            child: Row(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  size: 16,
                  color: tokens.primaryAccent,
                ),
                const SizedBox(width: 6),
                Text(
                  '收费明细',
                  style: TextStyle(
                    color: tokens.primaryAccent,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const _FinancialItemPreviewHeader(),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Text(
                '暂无收费明细',
                style: TextStyle(
                  fontSize: 12.5,
                  color: tokens.textMuted,
                ),
              ),
            )
          else ...[
            ...items
                .take(5)
                .map((item) => _FinancialItemPreviewRow(item: item)),
            if (items.length > 5)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Text(
                  '+${items.length - 5} 更多记录',
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textMuted,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FinancialItemPreviewHeader extends StatelessWidget {
  const _FinancialItemPreviewHeader();

  @override
  Widget build(BuildContext context) {
    final headerStyle = TextStyle(
      fontSize: 11,
      color: context.tokens.textMuted,
      fontWeight: FontWeight.w600,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.tokens.primaryAccent.withValues(alpha: 0.03),
        border: Border(
          bottom: BorderSide(color: context.tokens.divider),
        ),
      ),
      child: Row(
        children: [
          Expanded(flex: 36, child: Text('收费项目', style: headerStyle)),
          Expanded(flex: 16, child: Text('应收费', style: headerStyle)),
          Expanded(flex: 16, child: Text('已收费', style: headerStyle)),
          Expanded(flex: 12, child: Text('日期', style: headerStyle)),
          Expanded(flex: 20, child: Text('方式', style: headerStyle)),
        ],
      ),
    );
  }
}

class _FinancialItemPreviewRow extends StatelessWidget {
  final FinancialItem item;

  const _FinancialItemPreviewRow({
    required this.item,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tokens.divider),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 36,
            child: Text(
              item.itemName,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.colors.onSurface,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 16,
            child: Text(
              '¥${item.itemPrice.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.primaryAccent,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 16,
            child: Text(
              '¥${item.totalPrice.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.success,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 12,
            child: Text(
              DateFormat('MM-dd').format(item.chargeDate),
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 20,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _PaymentChip(paymentMethod: item.paymentMethod),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentChip extends StatelessWidget {
  final String? paymentMethod;

  const _PaymentChip({required this.paymentMethod});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final label =
        FinancialPaymentMethodHelper.displayNameOrDefault(paymentMethod);
    final iconPath =
        FinancialPaymentMethodHelper.iconAssetPathOrNull(paymentMethod);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.success.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.success.withValues(alpha: 0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconPath != null) ...[
            SizedBox(
              width: 14,
              height: 14,
              child: Image.asset(iconPath, fit: BoxFit.contain),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.success,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String label;
  final String value;
  final Color valueColor;

  const _MetricCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.elevatedCardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: valueColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FinancialRecordActions extends StatelessWidget {
  final bool canViewRecords;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onPermissionDenied;

  const _FinancialRecordActions({
    required this.canViewRecords,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onPermissionDenied,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    if (!canViewRecords) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _ActionPill(
            icon: Icons.lock_outline,
            label: '权限不足',
            foreground: tokens.iconMuted,
            background: tokens.iconMuted.withValues(alpha: 0.06),
            border: tokens.border,
            onTap: onPermissionDenied,
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _ActionPill(
          icon: Icons.visibility_outlined,
          label: '查看',
          foreground: tokens.primaryAccent,
          background: tokens.primaryAccent.withValues(alpha: 0.06),
          border: tokens.primaryAccent.withValues(alpha: 0.35),
          onTap: onView,
        ),
        const SizedBox(width: 8),
        _ActionPill(
          icon: Icons.edit_outlined,
          label: '编辑',
          foreground: tokens.warning,
          background: tokens.warning.withValues(alpha: 0.08),
          border: tokens.warning.withValues(alpha: 0.35),
          onTap: onEdit,
        ),
        const SizedBox(width: 8),
        _ActionPill(
          icon: Icons.delete_outline,
          label: '删除',
          foreground: tokens.error,
          background: tokens.error.withValues(alpha: 0.06),
          border: tokens.error.withValues(alpha: 0.30),
          onTap: onDelete,
        ),
      ],
    );
  }
}

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;
  final Color border;
  final VoidCallback onTap;

  const _ActionPill({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        mouseCursor: SystemMouseCursors.click,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      const dash = 5.0;
      const gap = 4.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
