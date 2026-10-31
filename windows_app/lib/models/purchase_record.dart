import 'package:intl/intl.dart';
import '../utils/datetime_formatter.dart';

// 采购记录模型
class PurchaseRecord {
  final int? id;
  final DateTime purchaseDate;
  final int totalQuantity;
  final int itemCount;
  final double totalAmount;
  final String? supplier;
  final String? doctor;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  PurchaseRecord({
    this.id,
    required this.purchaseDate,
    required this.totalQuantity,
    this.itemCount = 0,
    required this.totalAmount,
    this.supplier,
    this.doctor,
    this.notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  // 从Map构造PurchaseRecord对象
  factory PurchaseRecord.fromMap(Map<String, dynamic> map) {
    final created = DateTimeFormatter.fromStored(map['created_at']);
    final updated = DateTimeFormatter.fromStored(map['updated_at']);
    final purchaseDate = DateTimeFormatter.fromStored(map['purchase_date']);

    return PurchaseRecord(
      id: _parseIntOrNull(map['id']),
      purchaseDate: purchaseDate,
      totalQuantity: _parseInt(map['total_quantity']),
      itemCount: _parseInt(map['item_count']),
      totalAmount: _parseDouble(map['total_amount']),
      supplier: _parseStringOrNull(map['supplier']),
      doctor: _parseStringOrNull(map['doctor']),
      notes: _parseStringOrNull(map['notes']),
      createdAt: created,
      updatedAt: updated,
    );
  }

  static int _parseInt(dynamic value, {int defaultValue = 0}) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is BigInt) return value.toInt();
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? defaultValue;
  }

  static int? _parseIntOrNull(dynamic value) {
    if (value == null) return null;
    return _parseInt(value);
  }

  static double _parseDouble(dynamic value, {double defaultValue = 0.0}) {
    if (value == null) return defaultValue;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is BigInt) return value.toDouble();
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? defaultValue;
  }

  static String? _parseStringOrNull(dynamic value) {
    if (value == null) return null;
    final text = value.toString();
    return text.isEmpty ? null : text;
  }

  // 将PurchaseRecord对象转换为Map
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'purchase_date': DateTimeFormatter.toDbString(purchaseDate),
      'total_quantity': totalQuantity,
      'total_amount': totalAmount,
      'supplier': supplier,
      'doctor': doctor,
      'notes': notes,
      'created_at': DateTimeFormatter.toDbString(createdAt),
      'updated_at': DateTimeFormatter.toDbString(updatedAt),
    };
  }

  // 创建副本
  PurchaseRecord copyWith({
    int? id,
    DateTime? purchaseDate,
    int? totalQuantity,
    int? itemCount,
    double? totalAmount,
    String? supplier,
    String? doctor,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PurchaseRecord(
      id: id ?? this.id,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      totalQuantity: totalQuantity ?? this.totalQuantity,
      itemCount: itemCount ?? this.itemCount,
      totalAmount: totalAmount ?? this.totalAmount,
      supplier: supplier ?? this.supplier,
      doctor: doctor ?? this.doctor,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // 格式化日期显示
  String get formattedPurchaseDate {
    return DateFormat('yyyy-MM-dd').format(purchaseDate);
  }

  String get formattedCreatedAt {
    return DateFormat('yyyy-MM-dd HH:mm').format(createdAt);
  }

  String get formattedUpdatedAt {
    return DateFormat('yyyy-MM-dd HH:mm').format(updatedAt);
  }

  // 格式化金额显示
  String get formattedTotalAmount {
    return '¥${totalAmount.toStringAsFixed(2)}';
  }

  @override
  String toString() {
    return 'PurchaseRecord(id: $id, purchaseDate: $purchaseDate, totalQuantity: $totalQuantity, totalAmount: $totalAmount)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PurchaseRecord && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
