<<<<<<< HEAD
import 'dart:math' as math;

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/item.dart';
import '../models/receipt.dart';
import '../models/receipt_line.dart';
import '../models/shopping_item.dart';
import '../models/stock_batch.dart';
import '../models/stock_transaction.dart';

/// Seluruh operasi SQLite OmahSaya (Skema v2).
///
/// Catatan desain:
/// - Barang tidak dihapus permanen, melainkan diarsipkan (`is_archived = 1`)
///   agar riwayat transaksi tetap utuh.
/// - `stock_batches` adalah single source of truth untuk jumlah stok.
/// - Perubahan stok + pencatatan transaksi selalu dalam satu transaksi database.
/// - Stock Out menggunakan prinsip FEFO (First Expired, First Out).
class DatabaseHelper {
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  Database? _database;

  static const List<String> defaultCategories = [
    'Kitchen',
    'Cleaning',
    'Bathroom',
    'Essentials',
    'Food & Beverages',
  ];

  Future<Database> get database async => _database ??= await _initDatabase();

  // ------------------------------------------------------------------ Step 3.1
  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    return openDatabase(
      join(dbPath, 'omahsaya.db'),
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS app_settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
  }

  // ------------------------------------------------------------------ Step 3.2
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE
      )
    ''');
    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id INTEGER,
        name TEXT NOT NULL,
        unit TEXT NOT NULL,
        minimum_stock REAL NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (category_id) REFERENCES categories (id)
      )
    ''');
    await db.execute('''
      CREATE TABLE stock_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        quantity_remaining REAL NOT NULL,
        purchase_date TEXT NOT NULL,
        expiry_date TEXT,
        source TEXT NOT NULL DEFAULT 'Manual',
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        batch_id INTEGER,
        type TEXT NOT NULL,
        quantity REAL NOT NULL,
        source TEXT NOT NULL DEFAULT 'Manual',
        note TEXT,
        date TEXT NOT NULL,
        FOREIGN KEY (item_id) REFERENCES items (id),
        FOREIGN KEY (batch_id) REFERENCES stock_batches (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE shopping_list (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER,
        name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit TEXT NOT NULL,
        is_purchased INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE receipts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_date TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE receipt_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receipt_id INTEGER NOT NULL,
        item_id INTEGER,
        detected_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit TEXT NOT NULL,
        price REAL,
        FOREIGN KEY (receipt_id) REFERENCES receipts (id) ON DELETE CASCADE,
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
      )
    ''');

    await _createIndexes(db);

    for (final name in defaultCategories) {
      await db.insert('categories', {'name': name});
    }
  }

  // ------------------------------------------------------------------ Step 3.3
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final nowIso = DateTime.now().toIso8601String();

      await db.execute('''
        CREATE TABLE IF NOT EXISTS stock_batches (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          item_id INTEGER NOT NULL,
          quantity_remaining REAL NOT NULL,
          purchase_date TEXT NOT NULL,
          expiry_date TEXT,
          source TEXT NOT NULL DEFAULT 'Manual',
          FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS receipts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          purchase_date TEXT,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS receipt_lines (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receipt_id INTEGER NOT NULL,
          item_id INTEGER,
          detected_name TEXT NOT NULL,
          quantity REAL NOT NULL,
          unit TEXT NOT NULL,
          price REAL,
          FOREIGN KEY (receipt_id) REFERENCES receipts (id) ON DELETE CASCADE,
          FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
        )
      ''');

      // Migrasi stok lama dari items.quantity ke stock_batches.
      final oldItems = await db.query(
        'items',
        columns: ['id', 'quantity'],
        where: 'quantity > 0',
      );
      for (final row in oldItems) {
        await db.insert('stock_batches', {
          'item_id': row['id'],
          'quantity_remaining': row['quantity'],
          'purchase_date': nowIso,
          'expiry_date': null,
          'source': StockBatch.sourceManual,
        });
      }

      // Rebuild tabel items tanpa kolom quantity dan dengan created_at.
      await db.execute('''
        CREATE TABLE items_new (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          category_id INTEGER,
          name TEXT NOT NULL,
          unit TEXT NOT NULL,
          minimum_stock REAL NOT NULL DEFAULT 0,
          is_archived INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          FOREIGN KEY (category_id) REFERENCES categories (id)
        )
      ''');
      await db.execute('''
        INSERT INTO items_new (
          id, category_id, name, unit, minimum_stock, is_archived, created_at
        )
        SELECT id, category_id, name, unit, minimum_stock, is_archived, ?
        FROM items
      ''', [nowIso]);
      await db.execute('DROP TABLE items');
      await db.execute('ALTER TABLE items_new RENAME TO items');

      // Tambah kolom baru pada tabel transactions.
      await db.execute(
        'ALTER TABLE transactions ADD COLUMN batch_id INTEGER REFERENCES stock_batches(id) ON DELETE SET NULL',
      );
      await db.execute(
        "ALTER TABLE transactions ADD COLUMN source TEXT NOT NULL DEFAULT 'Manual'",
      );
      await db.execute(
        'ALTER TABLE transactions ADD COLUMN note TEXT',
      );

      await _createIndexes(db);
    }
  }

  Future<void> _createIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_items_category ON items(category_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_items_archived ON items(is_archived)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_batches_item ON stock_batches(item_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_batches_expiry ON stock_batches(expiry_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_item ON transactions(item_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_date ON transactions(date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_receipt_lines_receipt ON receipt_lines(receipt_id)',
    );
  }

  double _roundQty(double value) => double.parse(value.toStringAsFixed(3));

  // ---------------------------------------------------------------- Categories

  Future<List<ItemCategory>> getCategories() async {
    final db = await database;
    final rows = await db.query('categories', orderBy: 'id ASC');
    return rows.map(ItemCategory.fromMap).toList();
  }

  // --------------------------------------------------------------------- Items

  Future<List<Item>> getItems() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        i.*,
        c.name AS category_name,
        COALESCE(
          SUM(CASE WHEN sb.quantity_remaining > 0 THEN sb.quantity_remaining ELSE 0 END),
          0
        ) AS total_quantity,
        MIN(CASE WHEN sb.quantity_remaining > 0 THEN sb.expiry_date ELSE NULL END)
          AS nearest_expiry_date
      FROM items i
      LEFT JOIN categories c ON c.id = i.category_id
      LEFT JOIN stock_batches sb ON sb.item_id = i.id
      WHERE i.is_archived = 0
      GROUP BY i.id
      ORDER BY i.name COLLATE NOCASE ASC
    ''');
    return rows.map(Item.fromMap).toList();
  }

  // ------------------------------------------------------------------ Settings

  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  String _mapBatchSource(String transactionSource) {
    switch (transactionSource) {
      case StockTransaction.sourceReceipt:
        return StockBatch.sourceReceipt;
      case StockTransaction.sourceShopping:
        return StockBatch.sourceShopping;
      case StockTransaction.sourceAi:
        return StockBatch.sourceAi;
      default:
        return StockBatch.sourceManual;
    }
  }

  /// Menambah barang. Jika stok awal > 0, otomatis membuat batch awal + Stock In.
  Future<int> insertItem(
    Item item, {
    DateTime? expiryDate,
    String source = StockTransaction.sourceManual,
    String? note,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = DateTime.now();
      final itemId = await txn.insert('items', item.toMap());
      if (item.quantity > 0) {
        final batchId = await txn.insert(
          'stock_batches',
          StockBatch(
            itemId: itemId,
            quantityRemaining: _roundQty(item.quantity),
            purchaseDate: now,
            expiryDate: expiryDate,
            source: _mapBatchSource(source),
          ).toMap(),
        );
        await txn.insert(
          'transactions',
          StockTransaction(
            itemId: itemId,
            batchId: batchId,
            type: StockTransaction.typeIn,
            quantity: _roundQty(item.quantity),
            source: source,
            note: note,
            date: now,
          ).toMap(),
        );
      }
      return itemId;
    });
  }

  /// Mengubah info barang (nama, kategori, satuan, minimum stok).
  Future<void> updateItem(Item item) async {
    final db = await database;
    await db.update(
      'items',
      {
        'category_id': item.categoryId,
        'name': item.name,
        'unit': item.unit,
        'minimum_stock': item.minimumStock,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  /// "Hapus" barang = arsipkan, riwayat transaksi tetap terjaga.
  Future<void> archiveItem(int id) async {
    final db = await database;
    await db.update(
      'items',
      {'is_archived': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    await db.delete(
      'shopping_list',
      where: 'item_id = ? AND is_purchased = 0',
      whereArgs: [id],
    );
  }

  // --------------------------------------------------------- Batches & FEFO

  Future<List<StockBatch>> getBatchesByItem(
    int itemId, {
    bool onlyActive = true,
  }) async {
    final db = await database;
    final rows = await db.query(
      'stock_batches',
      where:
          onlyActive ? 'item_id = ? AND quantity_remaining > 0' : 'item_id = ?',
      whereArgs: [itemId],
      orderBy: '''
        CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END ASC,
        expiry_date ASC,
        purchase_date ASC,
        id ASC
      ''',
    );
    return rows.map(StockBatch.fromMap).toList();
  }

  Future<List<StockBatch>> getExpiringBatches({int withinDays = 7}) async {
    final db = await database;
    final limitDate =
        DateTime.now().add(Duration(days: withinDays)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT sb.*
      FROM stock_batches sb
      JOIN items i ON i.id = sb.item_id
      WHERE i.is_archived = 0
        AND sb.quantity_remaining > 0
        AND sb.expiry_date IS NOT NULL
        AND sb.expiry_date <= ?
      ORDER BY sb.expiry_date ASC
    ''', [limitDate]);
    return rows.map(StockBatch.fromMap).toList();
  }

  // -------------------------------------------------------------- Transactions

  /// Update stok (batch) + simpan transaksi secara atomik dengan prinsip FEFO.
  Future<void> adjustStock({
    required int itemId,
    required String type,
    required double change,
    DateTime? expiryDate,
    String source = StockTransaction.sourceManual,
    String? note,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now();

      if (type == StockTransaction.typeIn) {
        final batchSource = _mapBatchSource(source);

        final batchId = await txn.insert(
          'stock_batches',
          StockBatch(
            itemId: itemId,
            quantityRemaining: _roundQty(change),
            purchaseDate: now,
            expiryDate: expiryDate,
            source: batchSource,
          ).toMap(),
        );
        await txn.insert(
          'transactions',
          StockTransaction(
            itemId: itemId,
            batchId: batchId,
            type: StockTransaction.typeIn,
            quantity: _roundQty(change),
            source: source,
            note: note,
            date: now,
          ).toMap(),
        );
        return;
      }

      if (type == StockTransaction.typeOut) {
        final batches = await txn.query(
          'stock_batches',
          where: 'item_id = ? AND quantity_remaining > 0',
          whereArgs: [itemId],
          orderBy: '''
            CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END ASC,
            expiry_date ASC,
            purchase_date ASC,
            id ASC
          ''',
        );

        final totalAvailable = batches.fold<double>(
          0,
          (sum, row) => sum + (row['quantity_remaining'] as num).toDouble(),
        );
        if (_roundQty(totalAvailable) < _roundQty(change)) {
          throw StateError('Stock Out cannot exceed available stock');
        }

        var remainingToDeduct = _roundQty(change);
        for (final row in batches) {
          if (remainingToDeduct <= 0) break;
          final batchId = row['id'] as int;
          final batchQty = (row['quantity_remaining'] as num).toDouble();
          final deduct = _roundQty(math.min(batchQty, remainingToDeduct));
          final newBatchQty = _roundQty(batchQty - deduct);

          await txn.update(
            'stock_batches',
            {'quantity_remaining': newBatchQty},
            where: 'id = ?',
            whereArgs: [batchId],
          );
          await txn.insert(
            'transactions',
            StockTransaction(
              itemId: itemId,
              batchId: batchId,
              type: StockTransaction.typeOut,
              quantity: deduct,
              source: source,
              note: note,
              date: now,
            ).toMap(),
          );

          remainingToDeduct = _roundQty(remainingToDeduct - deduct);
        }
        return;
      }

      // Fallback untuk typeAdjustment jika dipanggil langsung.
      await txn.insert(
        'transactions',
        StockTransaction(
          itemId: itemId,
          type: type,
          quantity: _roundQty(change),
          source: source,
          note: note,
          date: now,
        ).toMap(),
      );
    });
  }

  Future<List<StockTransaction>> getTransactions({int? limit}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.*, i.name AS item_name, i.unit AS item_unit
      FROM transactions t
      JOIN items i ON i.id = t.item_id
      ORDER BY t.date DESC, t.id DESC
      ${limit != null ? 'LIMIT $limit' : ''}
    ''');
    return rows.map(StockTransaction.fromMap).toList();
  }

  /// Riwayat Stock Out per barang untuk perhitungan Radar Stok.
  Future<List<StockTransaction>> getOutTransactionsByItem(
    int itemId, {
    int days = 30,
  }) async {
    final db = await database;
    final since =
        DateTime.now().subtract(Duration(days: days)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT t.*, i.name AS item_name, i.unit AS item_unit
      FROM transactions t
      JOIN items i ON i.id = t.item_id
      WHERE t.item_id = ?
        AND t.type = ?
        AND t.date >= ?
      ORDER BY t.date DESC
    ''', [itemId, StockTransaction.typeOut, since]);
    return rows.map(StockTransaction.fromMap).toList();
  }

  /// Ringkasan pemakaian (OUT) per item dalam N hari terakhir untuk prediksi restock.
  Future<Map<int, ({double totalUsed, int daysObserved})>> getUsageStats({
    int days = 30,
  }) async {
    final db = await database;
    final now = DateTime.now();
    final since = now.subtract(Duration(days: days)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT
        item_id,
        SUM(quantity) AS total_used,
        MIN(date) AS first_date
      FROM transactions
      WHERE type = ? AND date >= ?
      GROUP BY item_id
    ''', [StockTransaction.typeOut, since]);

    final stats = <int, ({double totalUsed, int daysObserved})>{};
    for (final row in rows) {
      final itemId = row['item_id'] as int;
      final totalUsed = ((row['total_used'] as num?) ?? 0).toDouble();
      final firstDateRaw = row['first_date'] as String?;
      final firstDate =
          firstDateRaw != null ? DateTime.tryParse(firstDateRaw) : null;
      final observed = firstDate != null
          ? now.difference(firstDate).inDays.clamp(1, days)
          : days;
      stats[itemId] = (totalUsed: totalUsed, daysObserved: observed);
    }
    return stats;
  }

  // ------------------------------------------------------------- Shopping list

  Future<List<ShoppingItem>> getShoppingItems() async {
    final db = await database;
    final rows = await db.query(
      'shopping_list',
      orderBy: 'is_purchased ASC, id DESC',
    );
    return rows.map(ShoppingItem.fromMap).toList();
  }

  Future<int> insertShoppingItem(ShoppingItem item) async {
    final db = await database;
    return db.insert('shopping_list', item.toMap());
  }

  Future<void> updateShoppingQuantity(int id, double quantity) async {
    final db = await database;
    await db.update(
      'shopping_list',
      {'quantity': quantity},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteShoppingItem(int id) async {
    final db = await database;
    await db.delete('shopping_list', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearPurchasedShoppingItems() async {
    final db = await database;
    await db.delete('shopping_list', where: 'is_purchased = 1');
  }

  /// Menandai barang sebagai dibeli. Jika `syncToInventory` aktif, membuat
  /// batch baru + transaksi Stock In dengan source 'Shopping' secara atomik.
  Future<void> purchaseShoppingItem(
    ShoppingItem shoppingItem,
    double purchasedQuantity, {
    DateTime? expiryDate,
    bool syncToInventory = true,
    int? defaultCategoryId,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now();
      int? resolvedItemId = shoppingItem.itemId;

      if (syncToInventory) {
        if (resolvedItemId != null) {
          final rows = await txn.query(
            'items',
            columns: ['id'],
            where: 'id = ? AND is_archived = 0',
            whereArgs: [resolvedItemId],
          );
          if (rows.isEmpty) resolvedItemId = null;
        }

        if (resolvedItemId == null) {
          final byName = await txn.query(
            'items',
            columns: ['id'],
            where: 'LOWER(name) = ? AND is_archived = 0',
            whereArgs: [shoppingItem.name.trim().toLowerCase()],
            limit: 1,
          );
          if (byName.isNotEmpty) {
            resolvedItemId = byName.first['id'] as int;
          } else {
            resolvedItemId = await txn.insert(
              'items',
              Item(
                name: shoppingItem.name.trim(),
                categoryId: defaultCategoryId,
                category: 'Essentials',
                quantity: 0,
                unit: shoppingItem.unit.trim().isEmpty
                    ? 'pcs'
                    : shoppingItem.unit.trim(),
                minimumStock: 1,
                createdAt: now,
              ).toMap(),
            );
          }
        }

        final qty = _roundQty(purchasedQuantity);
        final batchId = await txn.insert(
          'stock_batches',
          StockBatch(
            itemId: resolvedItemId,
            quantityRemaining: qty,
            purchaseDate: now,
            expiryDate: expiryDate,
            source: StockBatch.sourceShopping,
          ).toMap(),
        );
        await txn.insert(
          'transactions',
          StockTransaction(
            itemId: resolvedItemId,
            batchId: batchId,
            type: StockTransaction.typeIn,
            quantity: qty,
            source: StockTransaction.sourceShopping,
            date: now,
          ).toMap(),
        );
      }

      await txn.update(
        'shopping_list',
        {
          'item_id': resolvedItemId,
          'is_purchased': 1,
          'quantity': _roundQty(purchasedQuantity),
        },
        where: 'id = ?',
        whereArgs: [shoppingItem.id],
      );
    });
  }

  // ------------------------------------------------------------------ Receipts

  /// Menyimpan struk beserta item hasil ekstraksi, sekaligus menambah batch & transaksi.
  Future<int> saveReceiptWithLines({
    required Receipt receipt,
    required List<ReceiptLine> lines,
    List<DateTime?>? expiryDates,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = DateTime.now();
      final receiptId = await txn.insert('receipts', receipt.toMap());

      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final lineMap = line.toMap()..['receipt_id'] = receiptId;
        await txn.insert('receipt_lines', lineMap);

        if (line.itemId != null && line.quantity > 0) {
          final expiryDate = (expiryDates != null && i < expiryDates.length)
              ? expiryDates[i]
              : null;
          final qty = _roundQty(line.quantity);
          final batchId = await txn.insert(
            'stock_batches',
            StockBatch(
              itemId: line.itemId!,
              quantityRemaining: qty,
              purchaseDate: receipt.purchaseDate ?? now,
              expiryDate: expiryDate,
              source: StockBatch.sourceReceipt,
            ).toMap(),
          );
          await txn.insert(
            'transactions',
            StockTransaction(
              itemId: line.itemId!,
              batchId: batchId,
              type: StockTransaction.typeIn,
              quantity: qty,
              source: StockTransaction.sourceReceipt,
              date: now,
            ).toMap(),
          );
        }
      }

      return receiptId;
    });
  }

  Future<List<Receipt>> getReceipts() async {
    final db = await database;
    final rows =
        await db.query('receipts', orderBy: 'created_at DESC, id DESC');
    return rows.map(Receipt.fromMap).toList();
  }

  Future<List<ReceiptLine>> getReceiptLines(int receiptId) async {
    final db = await database;
    final rows = await db.query(
      'receipt_lines',
      where: 'receipt_id = ?',
      whereArgs: [receiptId],
      orderBy: 'id ASC',
    );
    return rows.map(ReceiptLine.fromMap).toList();
  }
}
=======
import 'dart:math' as math;

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/item.dart';
import '../models/receipt.dart';
import '../models/receipt_line.dart';
import '../models/shopping_item.dart';
import '../models/stock_batch.dart';
import '../models/stock_transaction.dart';

/// Seluruh operasi SQLite OmahSaya (Skema v2).
///
/// Catatan desain:
/// - Barang tidak dihapus permanen, melainkan diarsipkan (`is_archived = 1`)
///   agar riwayat transaksi tetap utuh.
/// - `stock_batches` adalah single source of truth untuk jumlah stok.
/// - Perubahan stok + pencatatan transaksi selalu dalam satu transaksi database.
/// - Stock Out menggunakan prinsip FEFO (First Expired, First Out).
class DatabaseHelper {
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  Database? _database;

  static const List<String> defaultCategories = [
    'Kitchen',
    'Cleaning',
    'Bathroom',
    'Essentials',
    'Food & Beverages',
  ];

  Future<Database> get database async => _database ??= await _initDatabase();

  // ------------------------------------------------------------------ Step 3.1
  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    return openDatabase(
      join(dbPath, 'omahsaya.db'),
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
  }

  // ------------------------------------------------------------------ Step 3.2
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE
      )
    ''');
    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id INTEGER,
        name TEXT NOT NULL,
        unit TEXT NOT NULL,
        minimum_stock REAL NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (category_id) REFERENCES categories (id)
      )
    ''');
    await db.execute('''
      CREATE TABLE stock_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        quantity_remaining REAL NOT NULL,
        purchase_date TEXT NOT NULL,
        expiry_date TEXT,
        source TEXT NOT NULL DEFAULT 'Manual',
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL,
        batch_id INTEGER,
        type TEXT NOT NULL,
        quantity REAL NOT NULL,
        source TEXT NOT NULL DEFAULT 'Manual',
        note TEXT,
        date TEXT NOT NULL,
        FOREIGN KEY (item_id) REFERENCES items (id),
        FOREIGN KEY (batch_id) REFERENCES stock_batches (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE shopping_list (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER,
        name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit TEXT NOT NULL,
        is_purchased INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE receipts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_date TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE receipt_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        receipt_id INTEGER NOT NULL,
        item_id INTEGER,
        detected_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit TEXT NOT NULL,
        price REAL,
        FOREIGN KEY (receipt_id) REFERENCES receipts (id) ON DELETE CASCADE,
        FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
      )
    ''');

    await _createIndexes(db);

    for (final name in defaultCategories) {
      await db.insert('categories', {'name': name});
    }
  }

  // ------------------------------------------------------------------ Step 3.3
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final nowIso = DateTime.now().toIso8601String();

      await db.execute('''
        CREATE TABLE IF NOT EXISTS stock_batches (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          item_id INTEGER NOT NULL,
          quantity_remaining REAL NOT NULL,
          purchase_date TEXT NOT NULL,
          expiry_date TEXT,
          source TEXT NOT NULL DEFAULT 'Manual',
          FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS receipts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          purchase_date TEXT,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS receipt_lines (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receipt_id INTEGER NOT NULL,
          item_id INTEGER,
          detected_name TEXT NOT NULL,
          quantity REAL NOT NULL,
          unit TEXT NOT NULL,
          price REAL,
          FOREIGN KEY (receipt_id) REFERENCES receipts (id) ON DELETE CASCADE,
          FOREIGN KEY (item_id) REFERENCES items (id) ON DELETE SET NULL
        )
      ''');

      // Migrasi stok lama dari items.quantity ke stock_batches.
      final oldItems = await db.query(
        'items',
        columns: ['id', 'quantity'],
        where: 'quantity > 0',
      );
      for (final row in oldItems) {
        await db.insert('stock_batches', {
          'item_id': row['id'],
          'quantity_remaining': row['quantity'],
          'purchase_date': nowIso,
          'expiry_date': null,
          'source': StockBatch.sourceManual,
        });
      }

      // Rebuild tabel items tanpa kolom quantity dan dengan created_at.
      await db.execute('''
        CREATE TABLE items_new (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          category_id INTEGER,
          name TEXT NOT NULL,
          unit TEXT NOT NULL,
          minimum_stock REAL NOT NULL DEFAULT 0,
          is_archived INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          FOREIGN KEY (category_id) REFERENCES categories (id)
        )
      ''');
      await db.execute('''
        INSERT INTO items_new (
          id, category_id, name, unit, minimum_stock, is_archived, created_at
        )
        SELECT id, category_id, name, unit, minimum_stock, is_archived, ?
        FROM items
      ''', [nowIso]);
      await db.execute('DROP TABLE items');
      await db.execute('ALTER TABLE items_new RENAME TO items');

      // Tambah kolom baru pada tabel transactions.
      await db.execute(
        'ALTER TABLE transactions ADD COLUMN batch_id INTEGER REFERENCES stock_batches(id) ON DELETE SET NULL',
      );
      await db.execute(
        "ALTER TABLE transactions ADD COLUMN source TEXT NOT NULL DEFAULT 'Manual'",
      );
      await db.execute(
        'ALTER TABLE transactions ADD COLUMN note TEXT',
      );

      await _createIndexes(db);
    }
  }

  Future<void> _createIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_items_category ON items(category_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_items_archived ON items(is_archived)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_batches_item ON stock_batches(item_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_batches_expiry ON stock_batches(expiry_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_item ON transactions(item_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_date ON transactions(date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_receipt_lines_receipt ON receipt_lines(receipt_id)',
    );
  }

  double _roundQty(double value) => double.parse(value.toStringAsFixed(3));

  // ---------------------------------------------------------------- Categories

  Future<List<ItemCategory>> getCategories() async {
    final db = await database;
    final rows = await db.query('categories', orderBy: 'id ASC');
    return rows.map(ItemCategory.fromMap).toList();
  }

  // --------------------------------------------------------------------- Items

  Future<List<Item>> getItems() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        i.*,
        c.name AS category_name,
        COALESCE(
          SUM(CASE WHEN sb.quantity_remaining > 0 THEN sb.quantity_remaining ELSE 0 END),
          0
        ) AS total_quantity,
        MIN(CASE WHEN sb.quantity_remaining > 0 THEN sb.expiry_date ELSE NULL END)
          AS nearest_expiry_date
      FROM items i
      LEFT JOIN categories c ON c.id = i.category_id
      LEFT JOIN stock_batches sb ON sb.item_id = i.id
      WHERE i.is_archived = 0
      GROUP BY i.id
      ORDER BY i.name COLLATE NOCASE ASC
    ''');
    return rows.map(Item.fromMap).toList();
  }

  /// Menambah barang. Jika stok awal > 0, otomatis membuat batch awal + Stock In.
  Future<int> insertItem(Item item, {DateTime? expiryDate}) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = DateTime.now();
      final itemId = await txn.insert('items', item.toMap());
      if (item.quantity > 0) {
        final batchId = await txn.insert(
          'stock_batches',
          StockBatch(
            itemId: itemId,
            quantityRemaining: _roundQty(item.quantity),
            purchaseDate: now,
            expiryDate: expiryDate,
            source: StockBatch.sourceManual,
          ).toMap(),
        );
        await txn.insert(
          'transactions',
          StockTransaction(
            itemId: itemId,
            batchId: batchId,
            type: StockTransaction.typeIn,
            quantity: _roundQty(item.quantity),
            source: StockTransaction.sourceManual,
            date: now,
          ).toMap(),
        );
      }
      return itemId;
    });
  }

  /// Mengubah info barang (nama, kategori, satuan, minimum stok).
  Future<void> updateItem(Item item) async {
    final db = await database;
    await db.update(
      'items',
      {
        'category_id': item.categoryId,
        'name': item.name,
        'unit': item.unit,
        'minimum_stock': item.minimumStock,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  /// "Hapus" barang = arsipkan, riwayat transaksi tetap terjaga.
  Future<void> archiveItem(int id) async {
    final db = await database;
    await db.update(
      'items',
      {'is_archived': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
    await db.delete(
      'shopping_list',
      where: 'item_id = ? AND is_purchased = 0',
      whereArgs: [id],
    );
  }

  // --------------------------------------------------------- Batches & FEFO

  Future<List<StockBatch>> getBatchesByItem(
    int itemId, {
    bool onlyActive = true,
  }) async {
    final db = await database;
    final rows = await db.query(
      'stock_batches',
      where:
          onlyActive ? 'item_id = ? AND quantity_remaining > 0' : 'item_id = ?',
      whereArgs: [itemId],
      orderBy: '''
        CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END ASC,
        expiry_date ASC,
        purchase_date ASC,
        id ASC
      ''',
    );
    return rows.map(StockBatch.fromMap).toList();
  }

  Future<List<StockBatch>> getExpiringBatches({int withinDays = 7}) async {
    final db = await database;
    final limitDate =
        DateTime.now().add(Duration(days: withinDays)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT sb.*
      FROM stock_batches sb
      JOIN items i ON i.id = sb.item_id
      WHERE i.is_archived = 0
        AND sb.quantity_remaining > 0
        AND sb.expiry_date IS NOT NULL
        AND sb.expiry_date <= ?
      ORDER BY sb.expiry_date ASC
    ''', [limitDate]);
    return rows.map(StockBatch.fromMap).toList();
  }

  // -------------------------------------------------------------- Transactions

  /// Update stok (batch) + simpan transaksi secara atomik dengan prinsip FEFO.
  Future<void> adjustStock({
    required int itemId,
    required String type,
    required double change,
    DateTime? expiryDate,
    String source = StockTransaction.sourceManual,
    String? note,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now();

      if (type == StockTransaction.typeIn) {
        final batchSource = source == StockTransaction.sourceReceipt
            ? StockBatch.sourceReceipt
            : source == StockTransaction.sourceShopping
                ? StockBatch.sourceShopping
                : StockBatch.sourceManual;

        final batchId = await txn.insert(
          'stock_batches',
          StockBatch(
            itemId: itemId,
            quantityRemaining: _roundQty(change),
            purchaseDate: now,
            expiryDate: expiryDate,
            source: batchSource,
          ).toMap(),
        );
        await txn.insert(
          'transactions',
          StockTransaction(
            itemId: itemId,
            batchId: batchId,
            type: StockTransaction.typeIn,
            quantity: _roundQty(change),
            source: source,
            note: note,
            date: now,
          ).toMap(),
        );
        return;
      }

      if (type == StockTransaction.typeOut) {
        final batches = await txn.query(
          'stock_batches',
          where: 'item_id = ? AND quantity_remaining > 0',
          whereArgs: [itemId],
          orderBy: '''
            CASE WHEN expiry_date IS NULL THEN 1 ELSE 0 END ASC,
            expiry_date ASC,
            purchase_date ASC,
            id ASC
          ''',
        );

        final totalAvailable = batches.fold<double>(
          0,
          (sum, row) => sum + (row['quantity_remaining'] as num).toDouble(),
        );
        if (_roundQty(totalAvailable) < _roundQty(change)) {
          throw StateError('Stock Out cannot exceed available stock');
        }

        var remainingToDeduct = _roundQty(change);
        for (final row in batches) {
          if (remainingToDeduct <= 0) break;
          final batchId = row['id'] as int;
          final batchQty = (row['quantity_remaining'] as num).toDouble();
          final deduct = _roundQty(math.min(batchQty, remainingToDeduct));
          final newBatchQty = _roundQty(batchQty - deduct);

          await txn.update(
            'stock_batches',
            {'quantity_remaining': newBatchQty},
            where: 'id = ?',
            whereArgs: [batchId],
          );
          await txn.insert(
            'transactions',
            StockTransaction(
              itemId: itemId,
              batchId: batchId,
              type: StockTransaction.typeOut,
              quantity: deduct,
              source: source,
              note: note,
              date: now,
            ).toMap(),
          );

          remainingToDeduct = _roundQty(remainingToDeduct - deduct);
        }
        return;
      }

      // Fallback untuk typeAdjustment jika dipanggil langsung.
      await txn.insert(
        'transactions',
        StockTransaction(
          itemId: itemId,
          type: type,
          quantity: _roundQty(change),
          source: source,
          note: note,
          date: now,
        ).toMap(),
      );
    });
  }

  Future<List<StockTransaction>> getTransactions({int? limit}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.*, i.name AS item_name, i.unit AS item_unit
      FROM transactions t
      JOIN items i ON i.id = t.item_id
      ORDER BY t.date DESC, t.id DESC
      ${limit != null ? 'LIMIT $limit' : ''}
    ''');
    return rows.map(StockTransaction.fromMap).toList();
  }

  /// Riwayat Stock Out per barang untuk perhitungan Radar Stok.
  Future<List<StockTransaction>> getOutTransactionsByItem(
    int itemId, {
    int days = 30,
  }) async {
    final db = await database;
    final since =
        DateTime.now().subtract(Duration(days: days)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT t.*, i.name AS item_name, i.unit AS item_unit
      FROM transactions t
      JOIN items i ON i.id = t.item_id
      WHERE t.item_id = ?
        AND t.type = ?
        AND t.date >= ?
      ORDER BY t.date DESC
    ''', [itemId, StockTransaction.typeOut, since]);
    return rows.map(StockTransaction.fromMap).toList();
  }

  // ------------------------------------------------------------- Shopping list

  Future<List<ShoppingItem>> getShoppingItems() async {
    final db = await database;
    final rows = await db.query(
      'shopping_list',
      orderBy: 'is_purchased ASC, id DESC',
    );
    return rows.map(ShoppingItem.fromMap).toList();
  }

  Future<int> insertShoppingItem(ShoppingItem item) async {
    final db = await database;
    return db.insert('shopping_list', item.toMap());
  }

  Future<void> updateShoppingQuantity(int id, double quantity) async {
    final db = await database;
    await db.update(
      'shopping_list',
      {'quantity': quantity},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteShoppingItem(int id) async {
    final db = await database;
    await db.delete('shopping_list', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearPurchasedShoppingItems() async {
    final db = await database;
    await db.delete('shopping_list', where: 'is_purchased = 1');
  }

  /// Menandai barang sebagai dibeli. Jika terhubung ke Inventory, membuat
  /// batch baru + transaksi Stock In dengan source 'Shopping' secara atomik.
  Future<void> purchaseShoppingItem(
    ShoppingItem shoppingItem,
    double purchasedQuantity, {
    DateTime? expiryDate,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now();
      final itemId = shoppingItem.itemId;

      if (itemId != null) {
        final rows = await txn.query(
          'items',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [itemId],
        );
        if (rows.isNotEmpty) {
          final qty = _roundQty(purchasedQuantity);
          final batchId = await txn.insert(
            'stock_batches',
            StockBatch(
              itemId: itemId,
              quantityRemaining: qty,
              purchaseDate: now,
              expiryDate: expiryDate,
              source: StockBatch.sourceShopping,
            ).toMap(),
          );
          await txn.insert(
            'transactions',
            StockTransaction(
              itemId: itemId,
              batchId: batchId,
              type: StockTransaction.typeIn,
              quantity: qty,
              source: StockTransaction.sourceShopping,
              date: now,
            ).toMap(),
          );
        }
      }

      await txn.update(
        'shopping_list',
        {'is_purchased': 1, 'quantity': _roundQty(purchasedQuantity)},
        where: 'id = ?',
        whereArgs: [shoppingItem.id],
      );
    });
  }

  // ------------------------------------------------------------------ Receipts

  /// Menyimpan struk beserta item hasil ekstraksi, sekaligus menambah batch & transaksi.
  Future<int> saveReceiptWithLines({
    required Receipt receipt,
    required List<ReceiptLine> lines,
    List<DateTime?>? expiryDates,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final now = DateTime.now();
      final receiptId = await txn.insert('receipts', receipt.toMap());

      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final lineMap = line.toMap()..['receipt_id'] = receiptId;
        await txn.insert('receipt_lines', lineMap);

        if (line.itemId != null && line.quantity > 0) {
          final expiryDate = (expiryDates != null && i < expiryDates.length)
              ? expiryDates[i]
              : null;
          final qty = _roundQty(line.quantity);
          final batchId = await txn.insert(
            'stock_batches',
            StockBatch(
              itemId: line.itemId!,
              quantityRemaining: qty,
              purchaseDate: receipt.purchaseDate ?? now,
              expiryDate: expiryDate,
              source: StockBatch.sourceReceipt,
            ).toMap(),
          );
          await txn.insert(
            'transactions',
            StockTransaction(
              itemId: line.itemId!,
              batchId: batchId,
              type: StockTransaction.typeIn,
              quantity: qty,
              source: StockTransaction.sourceReceipt,
              date: now,
            ).toMap(),
          );
        }
      }

      return receiptId;
    });
  }

  Future<List<Receipt>> getReceipts() async {
    final db = await database;
    final rows =
        await db.query('receipts', orderBy: 'created_at DESC, id DESC');
    return rows.map(Receipt.fromMap).toList();
  }

  Future<List<ReceiptLine>> getReceiptLines(int receiptId) async {
    final db = await database;
    final rows = await db.query(
      'receipt_lines',
      where: 'receipt_id = ?',
      whereArgs: [receiptId],
      orderBy: 'id ASC',
    );
    return rows.map(ReceiptLine.fromMap).toList();
  }
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
