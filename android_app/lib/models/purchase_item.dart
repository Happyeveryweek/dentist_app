import '../utils/datetime_formatter.dart';
import '../utils/map_parser.dart';

// 采购项目明细模型
class PurchaseItem {
  final int? id;
  final int purchaseRecordId;
  final int? materialId; // 可为空，支持自定义材料（关联到MaterialInfo）
  final String materialName;
  final int quantity;
  final double unitPrice;
  final double totalPrice;
  final String? unit; // 材料单位
  final DateTime createdAt;
  final DateTime updatedAt;

  PurchaseItem({
    this.id,
    required this.purchaseRecordId,
    this.materialId,
    required this.materialName,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
    this.unit, // 材料单位
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTimeFormatter.nowLocal(),
       updatedAt = updatedAt ?? DateTimeFormatter.nowLocal();

  // 从Map构造PurchaseItem对象
  factory PurchaseItem.fromMap(
    Map<String, dynamic> map, {
    String dataSource = 'sqlite',
  }) {
    final p = MapParser(map, context: 'PurchaseItem');
    return PurchaseItem(
      id: p.optional('id', (v) => v as int),
      purchaseRecordId: p.integer('purchase_record_id'),
      materialId: p.integerOptional('material_id'),
      materialName: p.string('material_name'),
      quantity: p.integer('quantity'),
      unitPrice: p.doubleValue('unit_price'),
      totalPrice: p.doubleValue('total_price'),
      unit: p.stringOptional('unit'), // 材料单位
      createdAt: _parseDateTimeFlexible(map['created_at']),
      updatedAt: _parseDateTimeFlexible(map['updated_at']),
    );
  }

  // 使用统一的时间解析方法，确保本地时间
  static DateTime _parseDateTimeFlexible(dynamic value) {
    final date = DateTimeFormatter.fromStored(value);
    return date.isUtc ? date.toLocal() : date;
  }

  // 将PurchaseItem对象转换为Map
  Map<String, dynamic> toMap({String dataSource = 'sqlite'}) {
    if (dataSource == 'mysql') {
      return {
        'id': id,
        'purchase_record_id': purchaseRecordId,
        'material_id': materialId,
        'material_name': materialName,
        'quantity': quantity,
        'unit_price': unitPrice,
        'total_price': totalPrice,
        'unit': unit, // 材料单位
        'created_at': DateTimeFormatter.toDbString(createdAt),
        'updated_at': DateTimeFormatter.toDbString(updatedAt),
      };
    } else {
      // SQLite数据源
      return {
        'id': id,
        'purchase_record_id': purchaseRecordId,
        'material_id': materialId,
        'material_name': materialName,
        'quantity': quantity,
        'unit_price': unitPrice,
        'total_price': totalPrice,
        'unit': unit, // 材料单位
        'created_at': DateTimeFormatter.toDbString(createdAt),
        'updated_at': DateTimeFormatter.toDbString(updatedAt),
      };
    }
  }

  // 创建副本
  PurchaseItem copyWith({
    int? id,
    int? purchaseRecordId,
    int? materialId,
    String? materialName,
    int? quantity,
    double? unitPrice,
    double? totalPrice,
    String? unit,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PurchaseItem(
      id: id ?? this.id,
      purchaseRecordId: purchaseRecordId ?? this.purchaseRecordId,
      materialId: materialId ?? this.materialId,
      materialName: materialName ?? this.materialName,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      totalPrice: totalPrice ?? this.totalPrice,
      unit: unit ?? this.unit,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTimeFormatter.nowLocal(),
    );
  }

  @override
  String toString() {
    return 'PurchaseItem(id: $id, materialName: $materialName, quantity: $quantity, totalPrice: $totalPrice)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PurchaseItem && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
