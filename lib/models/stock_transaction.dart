<<<<<<< HEAD
/// Catatan perubahan stok (tabel `transactions`).
class StockTransaction {
  static const String typeIn = 'IN';
  static const String typeOut = 'OUT';
  static const String typeAdjustment = 'ADJUSTMENT';

  static const String sourceManual = 'Manual';
  static const String sourceAi = 'AI';
  static const String sourceReceipt = 'Receipt';
  static const String sourceShopping = 'Shopping';

  final int? id;
  final int itemId;
  final int? batchId;
  final String type;
  final double quantity;
  final String source;
  final String? note;
  final DateTime date;

  /// Hasil join dengan tabel `items`, hanya untuk tampilan riwayat.
  final String? itemName;
  final String? unit;

  StockTransaction({
    this.id,
    required this.itemId,
    this.batchId,
    required this.type,
    required this.quantity,
    this.source = sourceManual,
    this.note,
    required this.date,
    this.itemName,
    this.unit,
  });

  bool get isIn => type == typeIn;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'item_id': itemId,
        'batch_id': batchId,
        'type': type,
        'quantity': quantity,
        'source': source,
        'note': note,
        'date': date.toIso8601String(),
      };

  factory StockTransaction.fromMap(Map<String, dynamic> map) =>
      StockTransaction(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        batchId: map['batch_id'] as int?,
        type: map['type'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        source: (map['source'] as String?) ?? sourceManual,
        note: map['note'] as String?,
        date: DateTime.parse(map['date'] as String),
        itemName: map['item_name'] as String?,
        unit: map['item_unit'] as String?,
      );
}
=======
/// Catatan perubahan stok (tabel `transactions`).
class StockTransaction {
  static const String typeIn = 'IN';
  static const String typeOut = 'OUT';
  static const String typeAdjustment = 'ADJUSTMENT';

  static const String sourceManual = 'Manual';
  static const String sourceAi = 'AI';
  static const String sourceReceipt = 'Receipt';
  static const String sourceShopping = 'Shopping';

  final int? id;
  final int itemId;
  final int? batchId;
  final String type;
  final double quantity;
  final String source;
  final String? note;
  final DateTime date;

  /// Hasil join dengan tabel `items`, hanya untuk tampilan riwayat.
  final String? itemName;
  final String? unit;

  StockTransaction({
    this.id,
    required this.itemId,
    this.batchId,
    required this.type,
    required this.quantity,
    this.source = sourceManual,
    this.note,
    required this.date,
    this.itemName,
    this.unit,
  });

  bool get isIn => type == typeIn;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'item_id': itemId,
        'batch_id': batchId,
        'type': type,
        'quantity': quantity,
        'source': source,
        'note': note,
        'date': date.toIso8601String(),
      };

  factory StockTransaction.fromMap(Map<String, dynamic> map) =>
      StockTransaction(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        batchId: map['batch_id'] as int?,
        type: map['type'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        source: (map['source'] as String?) ?? sourceManual,
        note: map['note'] as String?,
        date: DateTime.parse(map['date'] as String),
        itemName: map['item_name'] as String?,
        unit: map['item_unit'] as String?,
      );
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
