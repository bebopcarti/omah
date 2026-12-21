<<<<<<< HEAD
class StockBatch {
  static const String sourceManual = 'Manual';
  static const String sourceAi = 'AI';
  static const String sourceReceipt = 'Receipt';
  static const String sourceShopping = 'Shopping';

  final int? id;
  final int itemId;
  final double quantityRemaining;
  final DateTime purchaseDate;
  final DateTime? expiryDate;
  final String source;

  StockBatch({
    this.id,
    required this.itemId,
    required this.quantityRemaining,
    required this.purchaseDate,
    this.expiryDate,
    this.source = sourceManual,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'item_id': itemId,
        'quantity_remaining': quantityRemaining,
        'purchase_date': purchaseDate.toIso8601String(),
        'expiry_date': expiryDate?.toIso8601String(),
        'source': source,
      };

  factory StockBatch.fromMap(Map<String, dynamic> map) => StockBatch(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        quantityRemaining: (map['quantity_remaining'] as num).toDouble(),
        purchaseDate: DateTime.parse(map['purchase_date'] as String),
        expiryDate: map['expiry_date'] != null
            ? DateTime.parse(map['expiry_date'] as String)
            : null,
        source: (map['source'] as String?) ?? sourceManual,
      );
}
=======
class StockBatch {
  static const String sourceManual = 'Manual';
  static const String sourceReceipt = 'Receipt';
  static const String sourceShopping = 'Shopping';

  final int? id;
  final int itemId;
  final double quantityRemaining;
  final DateTime purchaseDate;
  final DateTime? expiryDate;
  final String source;

  StockBatch({
    this.id,
    required this.itemId,
    required this.quantityRemaining,
    required this.purchaseDate,
    this.expiryDate,
    this.source = sourceManual,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'item_id': itemId,
        'quantity_remaining': quantityRemaining,
        'purchase_date': purchaseDate.toIso8601String(),
        'expiry_date': expiryDate?.toIso8601String(),
        'source': source,
      };

  factory StockBatch.fromMap(Map<String, dynamic> map) => StockBatch(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        quantityRemaining: (map['quantity_remaining'] as num).toDouble(),
        purchaseDate: DateTime.parse(map['purchase_date'] as String),
        expiryDate: map['expiry_date'] != null
            ? DateTime.parse(map['expiry_date'] as String)
            : null,
        source: (map['source'] as String?) ?? sourceManual,
      );
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
