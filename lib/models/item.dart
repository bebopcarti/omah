<<<<<<< HEAD
import '../services/stock_service.dart';

/// Kategori barang (tabel `categories`).
class ItemCategory {
  final int id;
  final String name;

  const ItemCategory({required this.id, required this.name});

  factory ItemCategory.fromMap(Map<String, dynamic> map) =>
      ItemCategory(id: map['id'] as int, name: map['name'] as String);
}

/// Barang rumah tangga (tabel `items`).
class Item {
  final int? id;
  final String name;
  final int? categoryId;

  /// Nama kategori (hasil join dengan tabel `categories`).
  final String category;

  /// Total stok hasil agregasi `SUM(stock_batches.quantity_remaining)`.
  final double quantity;
  final String unit;
  final double minimumStock;
  final DateTime? createdAt;

  /// Tanggal kedaluwarsa terdekat dari batch aktif (hasil agregasi `MIN(expiry_date)`).
  final DateTime? nearestExpiryDate;

  Item({
    this.id,
    required this.name,
    this.categoryId,
    required this.category,
    required this.quantity,
    required this.unit,
    required this.minimumStock,
    this.createdAt,
    this.nearestExpiryDate,
  });

  /// Status stok dihitung otomatis (Smart Low Stock Detection).
  String get status => StockService.getStockStatus(quantity, minimumStock);

  Item copyWith({
    int? id,
    String? name,
    int? categoryId,
    String? category,
    double? quantity,
    String? unit,
    double? minimumStock,
    DateTime? createdAt,
    DateTime? nearestExpiryDate,
  }) {
    return Item(
      id: id ?? this.id,
      name: name ?? this.name,
      categoryId: categoryId ?? this.categoryId,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      minimumStock: minimumStock ?? this.minimumStock,
      createdAt: createdAt ?? this.createdAt,
      nearestExpiryDate: nearestExpiryDate ?? this.nearestExpiryDate,
    );
  }

  /// Tabel `items` v2 tidak lagi menyimpan kolom `quantity`.
  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'category_id': categoryId,
        'name': name,
        'unit': unit,
        'minimum_stock': minimumStock,
        'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      };

  factory Item.fromMap(Map<String, dynamic> map) => Item(
        id: map['id'] as int?,
        name: map['name'] as String,
        categoryId: map['category_id'] as int?,
        category: (map['category_name'] as String?) ?? 'Uncategorized',
        quantity:
            ((map['total_quantity'] ?? map['quantity'] ?? 0) as num).toDouble(),
        unit: map['unit'] as String,
        minimumStock: (map['minimum_stock'] as num).toDouble(),
        createdAt: map['created_at'] != null
            ? DateTime.tryParse(map['created_at'] as String)
            : null,
        nearestExpiryDate: map['nearest_expiry_date'] != null
            ? DateTime.tryParse(map['nearest_expiry_date'] as String)
            : null,
      );
}
=======
import '../services/stock_service.dart';

/// Kategori barang (tabel `categories`).
class ItemCategory {
  final int id;
  final String name;

  const ItemCategory({required this.id, required this.name});

  factory ItemCategory.fromMap(Map<String, dynamic> map) =>
      ItemCategory(id: map['id'] as int, name: map['name'] as String);
}

/// Barang rumah tangga (tabel `items`).
class Item {
  final int? id;
  final String name;
  final int? categoryId;

  /// Nama kategori (hasil join dengan tabel `categories`).
  final String category;

  /// Total stok hasil agregasi `SUM(stock_batches.quantity_remaining)`.
  final double quantity;
  final String unit;
  final double minimumStock;
  final DateTime? createdAt;

  /// Tanggal kedaluwarsa terdekat dari batch aktif (hasil agregasi `MIN(expiry_date)`).
  final DateTime? nearestExpiryDate;

  Item({
    this.id,
    required this.name,
    this.categoryId,
    required this.category,
    required this.quantity,
    required this.unit,
    required this.minimumStock,
    this.createdAt,
    this.nearestExpiryDate,
  });

  /// Status stok dihitung otomatis (Smart Low Stock Detection).
  String get status => StockService.getStockStatus(quantity, minimumStock);

  Item copyWith({
    int? id,
    String? name,
    int? categoryId,
    String? category,
    double? quantity,
    String? unit,
    double? minimumStock,
    DateTime? createdAt,
    DateTime? nearestExpiryDate,
  }) {
    return Item(
      id: id ?? this.id,
      name: name ?? this.name,
      categoryId: categoryId ?? this.categoryId,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      minimumStock: minimumStock ?? this.minimumStock,
      createdAt: createdAt ?? this.createdAt,
      nearestExpiryDate: nearestExpiryDate ?? this.nearestExpiryDate,
    );
  }

  /// Tabel `items` v2 tidak lagi menyimpan kolom `quantity`.
  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'category_id': categoryId,
        'name': name,
        'unit': unit,
        'minimum_stock': minimumStock,
        'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      };

  factory Item.fromMap(Map<String, dynamic> map) => Item(
        id: map['id'] as int?,
        name: map['name'] as String,
        categoryId: map['category_id'] as int?,
        category: (map['category_name'] as String?) ?? 'Uncategorized',
        quantity:
            ((map['total_quantity'] ?? map['quantity'] ?? 0) as num).toDouble(),
        unit: map['unit'] as String,
        minimumStock: (map['minimum_stock'] as num).toDouble(),
        createdAt: map['created_at'] != null
            ? DateTime.tryParse(map['created_at'] as String)
            : null,
        nearestExpiryDate: map['nearest_expiry_date'] != null
            ? DateTime.tryParse(map['nearest_expiry_date'] as String)
            : null,
      );
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
