<<<<<<< HEAD
class Receipt {
  final int? id;
  final DateTime? purchaseDate;
  final DateTime createdAt;

  Receipt({
    this.id,
    this.purchaseDate,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'purchase_date': purchaseDate?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
      };

  factory Receipt.fromMap(Map<String, dynamic> map) => Receipt(
        id: map['id'] as int?,
        purchaseDate: map['purchase_date'] != null
            ? DateTime.parse(map['purchase_date'] as String)
            : null,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}
=======
class Receipt {
  final int? id;
  final DateTime? purchaseDate;
  final DateTime createdAt;

  Receipt({
    this.id,
    this.purchaseDate,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'purchase_date': purchaseDate?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
      };

  factory Receipt.fromMap(Map<String, dynamic> map) => Receipt(
        id: map['id'] as int?,
        purchaseDate: map['purchase_date'] != null
            ? DateTime.parse(map['purchase_date'] as String)
            : null,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
