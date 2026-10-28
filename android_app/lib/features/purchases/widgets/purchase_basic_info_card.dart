import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/purchase_record.dart';
import 'purchase_ui_style.dart';

/// 采购记录身份信息卡（详情）
class PurchaseBasicInfoCard extends StatelessWidget {
  final PurchaseRecord record;

  const PurchaseBasicInfoCard({super.key, required this.record});

  @override
  Widget build(BuildContext context) {
    final notes = (record.notes ?? '').trim();
    final created = DateFormat('yyyy-MM-dd HH:mm').format(record.createdAt);
    final updated = DateFormat('MM-dd HH:mm').format(record.updatedAt);
    final showUpdated = record.updatedAt != record.createdAt;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: PurchaseUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: PurchaseUiStyle.accentGradient,
                ),
                child: const Icon(
                  Icons.shopping_cart_outlined,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '采购记录 #${record.id}',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      showUpdated ? '创建 $created · 更新 $updated' : '创建 $created',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[600],
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip(
                Icons.calendar_today_outlined,
                DateFormat('yyyy-MM-dd').format(record.purchaseDate),
                soft: true,
              ),
              _chip(
                Icons.business_outlined,
                (record.supplier ?? '').trim().isEmpty
                    ? '未指定供应商'
                    : record.supplier!.trim(),
                soft: false,
              ),
              _chip(
                Icons.person_outline,
                (record.doctor ?? '').trim().isEmpty
                    ? '未指定医生'
                    : record.doctor!.trim(),
                soft: false,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 11),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: Color(0xFFE8ECF2),
                  style: BorderStyle.solid,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '备注',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.grey[400],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    notes.isEmpty ? '暂无备注' : notes,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text, {required bool soft}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: soft ? PurchaseUiStyle.accentSoft : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 12,
            color: soft ? PurchaseUiStyle.accentDeep : const Color(0xFF64748B),
          ),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color:
                  soft ? PurchaseUiStyle.accentDeep : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
