<<<<<<< HEAD
class ReceiptLine {
  final int? id;
  final int receiptId;
  final int? itemId;
  final String detectedName;
  final double quantity;
  final String unit;
  final double? price;

  ReceiptLine({
    this.id,
    required this.receiptId,
    this.itemId,
    required this.detectedName,
    required this.quantity,
    required this.unit,
    this.price,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'receipt_id': receiptId,
        'item_id': itemId,
        'detected_name': detectedName,
        'quantity': quantity,
        'unit': unit,
        'price': price,
      };

  factory ReceiptLine.fromMap(Map<String, dynamic> map) => ReceiptLine(
        id: map['id'] as int?,
        receiptId: map['receipt_id'] as int,
        itemId: map['item_id'] as int?,
        detectedName: map['detected_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        unit: map['unit'] as String,
        price: (map['price'] as num?)?.toDouble(),
      );
}
=======
class ReceiptLine {
  final int? id;
  final int receiptId;
  final int? itemId;
  final String detectedName;
  final double quantity;
  final String unit;
  final double? price;

  ReceiptLine({
    this.id,
    required this.receiptId,
    this.itemId,
    required this.detectedName,
    required this.quantity,
    required this.unit,
    this.price,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'receipt_id': receiptId,
        'item_id': itemId,
        'detected_name': detectedName,
        'quantity': quantity,
        'unit': unit,
        'price': price,
      };

  factory ReceiptLine.fromMap(Map<String, dynamic> map) => ReceiptLine(
        id: map['id'] as int?,
        receiptId: map['receipt_id'] as int,
        itemId: map['item_id'] as int?,
        detectedName: map['detected_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        unit: map['unit'] as String,
        price: (map['price'] as num?)?.toDouble(),
      );
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
