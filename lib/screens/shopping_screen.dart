import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

<<<<<<< HEAD
import '../models/ai_models.dart';
=======
import '../models/item.dart';
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
import '../models/shopping_item.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_widgets.dart';

<<<<<<< HEAD
/// Shopping — Shopping List + AI Suggested Restock.
class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});

  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  @override
=======
/// Shopping — Shopping List.
class ShoppingScreen extends StatelessWidget {
  const ShoppingScreen({super.key});

  @override
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final pending = provider.pendingShopping;
    final purchased = provider.purchasedShopping;
    final suggestions = provider.restockSuggestions;

    // Ambil rekomendasi restock dari item Needs Attention yang belum masuk Shopping List
    final suggestions = provider.needsAttention
        .where((item) => !provider.isInShoppingList(item.id))
        .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _showAddDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await provider.refreshRestockSuggestions();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
          children: [
            const GradientText(text: 'Shopping List'),
            const SizedBox(height: 4),
            Text(
              'Plan what to buy next.',
              style: TextStyle(color: AppColors.text.withAlpha(170)),
            ),
            const SizedBox(height: 20),

<<<<<<< HEAD
            // AI Suggested Restock
=======
          // Bagian Suggested Restock (langsung dari database via InventoryProvider)
          if (suggestions.isNotEmpty) ...[
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                const SectionTitle('Suggested Restock'),
                const Spacer(),
<<<<<<< HEAD
                if (provider.isLoadingSuggestions)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else ...[
                  Text(
                    '${suggestions.length} items',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text.withAlpha(140),
                    ),
=======
                Text(
                  '${suggestions.length} items',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text.withAlpha(140),
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                  ),
                  IconButton(
                    tooltip: 'Refresh AI suggestions',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    onPressed: provider.refreshRestockSuggestions,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
<<<<<<< HEAD
            if (suggestions.isNotEmpty) ...[
              SizedBox(
                height: 122,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: suggestions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final suggestion = suggestions[index];
                    return _SuggestedRestockCard(
                      suggestion: suggestion,
                      onAdd: () async {
                        final added =
                            await provider.acceptRestockSuggestion(suggestion);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                added
                                    ? '${suggestion.name} added to To Buy'
                                    : '${suggestion.name} is already in To Buy',
                              ),
                            ),
                          );
                        }
                      },
                    );
                  },
=======
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: suggestions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = suggestions[index];
                  return _SuggestedRestockCard(
                    item: item,
                    onAdd: () async {
                      final added = await provider.addToShoppingList(item);
                      if (context.mounted && added) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${item.name} added to To Buy'),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 22),
          ],

          // Bagian To Buy
          const Align(
            alignment: Alignment.centerLeft,
            child: SectionTitle('To Buy'),
          ),
          const SizedBox(height: 10),
          if (pending.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: AppTheme.cardDecoration(),
              child: const Text(
                'Nothing to buy. Add items from Inventory or tap "Add".',
              ),
            )
          else
            for (final s in pending)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ShoppingTile(item: s),
              ),

          // Bagian Purchased
          if (purchased.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Purchased',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                ),
              ),
              const SizedBox(height: 22),
            ] else if (!provider.isLoadingSuggestions) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: AppTheme.cardDecoration(),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppColors.available,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        provider.items.isEmpty
                            ? 'Add items to Inventory to get AI restock suggestions.'
                            : 'Everything looks well-stocked right now.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.text.withAlpha(170),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
            ],

            // To Buy
            const Align(
              alignment: Alignment.centerLeft,
              child: SectionTitle('To Buy'),
            ),
            const SizedBox(height: 10),
            if (pending.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: AppTheme.cardDecoration(),
                child: const Text(
                  'Nothing to buy. Add items from Inventory or tap "Add".',
                ),
              )
            else
              for (final s in pending)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ShoppingTile(item: s),
                ),

            // Purchased
            if (purchased.isNotEmpty) ...[
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Purchased',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  TextButton(
                    onPressed: provider.clearPurchased,
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final s in purchased)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ShoppingTile(item: s),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final provider = context.read<InventoryProvider>();
    final name = TextEditingController();
    final qty = TextEditingController(text: '1');
    final unit = TextEditingController(text: 'pcs');
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add to Shopping List'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: AppTheme.inputDecoration('Item Name'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: qty,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: AppTheme.inputDecoration('Qty'),
                      validator: (v) {
                        final p = StockService.parseQuantity(v ?? '');
                        return (p == null || p <= 0) ? 'Invalid' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: unit,
                      decoration: AppTheme.inputDecoration('Unit'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (ok == true) {
      await provider.addCustomShoppingItem(
        name: name.text,
        quantity: StockService.parseQuantity(qty.text)!,
        unit: unit.text,
      );
    }
    name.dispose();
    qty.dispose();
    unit.dispose();
  }
}

class _SuggestedRestockCard extends StatelessWidget {
<<<<<<< HEAD
  final RestockSuggestion suggestion;
=======
  final Item item;
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
  final VoidCallback onAdd;

  const _SuggestedRestockCard({
    required this.item,
    required this.onAdd,
  });

  String _buildReason() {
    if (item.status == StockService.outOfStock) {
      return 'Out of stock';
    }
    if (item.status == StockService.lowStock) {
      return 'Low stock • ${StockService.formatQuantity(item.quantity)} ${item.unit} left';
    }
    return 'Expiring soon • restock fresh';
  }

  double _suggestedQuantity() {
    final diff = item.minimumStock - item.quantity;
    return diff > 0 ? diff : 1.0;
  }

  @override
  Widget build(BuildContext context) {
<<<<<<< HEAD
    final reasonColor = suggestion.priority == 'high'
        ? AppColors.outOfStock
        : AppColors.lowStock;
=======
    final isOut = item.status == StockService.outOfStock;
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6

    return Container(
      width: 220,
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 3),
              Text(
<<<<<<< HEAD
                suggestion.reason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: reasonColor,
=======
                _buildReason(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: isOut ? AppColors.outOfStock : AppColors.lowStock,
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
<<<<<<< HEAD
                '${StockService.formatQuantity(suggestion.suggestedQuantity)} ${suggestion.unit}',
=======
                '${StockService.formatQuantity(_suggestedQuantity())} ${item.unit}',
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text.withAlpha(180),
                ),
              ),
              InkWell(
                onTap: onAdd,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 2),
                      Text(
                        'Add',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

<<<<<<< HEAD
typedef _PurchaseResult = ({
  double quantity,
  DateTime? expiryDate,
  bool syncToInventory,
});
=======
class _PurchaseResult {
  final double qty;
  final DateTime? expiryDate;
  final bool syncToInventory;

  const _PurchaseResult({
    required this.qty,
    required this.expiryDate,
    required this.syncToInventory,
  });
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6

class _ShoppingTile extends StatelessWidget {
  final ShoppingItem item;

  const _ShoppingTile({required this.item});

<<<<<<< HEAD
=======
  /// Buka bottom sheet purchase confirmation & sinkronkan ke Inventory + Batch
  /// Buka bottom sheet purchase confirmation & sinkronkan ke Inventory + Batch
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
  Future<void> _openPurchaseConfirmation(BuildContext context) async {
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final result = await showModalBottomSheet<_PurchaseResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PurchaseConfirmationSheet(item: item),
    );

<<<<<<< HEAD
    if (result != null) {
      await provider.purchaseShoppingItem(
        item,
        result.quantity,
        expiryDate: result.expiryDate,
        syncToInventory: result.syncToInventory,
      );
      messenger.showSnackBar(
        SnackBar(content: Text('${item.name} marked as purchased')),
      );
=======
    if (result == null) return;

    // 1. Tandai purchased di Shopping List
    await provider.purchaseShoppingItem(item, result.qty);

    // 2. Jika Sync to Home Inventory aktif, tambahkan stok + batch expiry ke SQLite
    if (result.syncToInventory) {
      Item? targetItem;
      if (item.itemId != null) {
        targetItem =
            provider.items.where((i) => i.id == item.itemId).firstOrNull;
      }
      targetItem ??= provider.items
          .where(
            (i) => i.name.trim().toLowerCase() == item.name.trim().toLowerCase(),
      )
          .firstOrNull;

      if (targetItem != null && targetItem.id != null) {
        await provider.adjustStock(
          item: targetItem,
          type: StockTransaction.typeIn,
          change: result.qty,
          expiryDate: result.expiryDate,
          source: StockTransaction.sourceShopping,
          note: 'Purchased from Shopping List',
        );
      } else {
        // Item custom yang belum ada di Inventory -> buat item baru
        final defaultCategory =
        provider.categories.isNotEmpty ? provider.categories.first : null;
        if (defaultCategory?.id != null) {
          await provider.addItem(
            name: item.name,
            categoryId: defaultCategory!.id!,
            quantity: result.qty,
            unit: item.unit,
            minimumStock: 1,
            expiryDate: result.expiryDate,
          );
        }
      }
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.syncToInventory
              ? '${item.name} purchased & added to Inventory'
              : '${item.name} marked as purchased',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<InventoryProvider>();
    final done = item.isPurchased;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? AppColors.text.withAlpha(130) : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${StockService.formatQuantity(item.quantity)} ${item.unit}',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.text.withAlpha(150),
                  ),
                ),
              ],
            ),
          ),
          if (done)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Icon(Icons.check_circle, color: AppColors.available),
            )
          else ...[
            TextButton(
              onPressed: () => _openPurchaseConfirmation(context),
              child: const Text('Purchased'),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => provider.removeShoppingItem(item),
            ),
          ],
        ],
      ),
    );
  }
}

class _PurchaseConfirmationSheet extends StatefulWidget {
  final ShoppingItem item;

  const _PurchaseConfirmationSheet({required this.item});

  @override
  State<_PurchaseConfirmationSheet> createState() =>
      _PurchaseConfirmationSheetState();
}

class _PurchaseConfirmationSheetState
    extends State<_PurchaseConfirmationSheet> {
  late final TextEditingController _qtyController;
  DateTime? _expiryDate;
  bool _addToInventory = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qtyController = TextEditingController(
      text: StockService.formatQuantity(widget.item.quantity),
    );
    _addToInventory = true;
  }

  @override
  void dispose() {
    _qtyController.dispose();
    super.dispose();
  }

  Future<void> _pickExpiryDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiryDate ?? DateTime.now().add(const Duration(days: 14)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => _expiryDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.text.withAlpha(40),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
<<<<<<< HEAD
=======

            // Konfirmasi pembelian
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.available.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.shopping_bag_rounded,
                    color: AppColors.available,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Purchase Confirmation',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        widget.item.name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text.withAlpha(170),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
<<<<<<< HEAD
=======

            // Input jumlah aktual dibeli + (- / +)
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            const Text(
              'Actual Quantity Bought',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filledTonal(
                  onPressed: () {
                    final current =
                        StockService.parseQuantity(_qtyController.text) ?? 1;
                    if (current > 1) {
                      setState(() {
                        _error = null;
                        _qtyController.text =
                            StockService.formatQuantity(current - 1);
                      });
                    }
                  },
                  icon: const Icon(Icons.remove_rounded),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _qtyController,
                    textAlign: TextAlign.center,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: AppTheme.inputDecoration('Qty').copyWith(
                      suffixText: widget.item.unit,
                      errorText: _error,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  onPressed: () {
                    final current =
                        StockService.parseQuantity(_qtyController.text) ?? 0;
                    setState(() {
                      _error = null;
                      _qtyController.text =
                          StockService.formatQuantity(current + 1);
                    });
                  },
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
<<<<<<< HEAD
=======

            // Pilihan tanggal kedaluwarsa (Batch Expiry)
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            Container(
              decoration: AppTheme.cardDecoration(),
              child: ListTile(
                onTap: _pickExpiryDate,
                leading: const Icon(
                  Icons.event_available_rounded,
                  color: AppColors.primary,
                ),
                title: const Text(
                  'Expiry Date (Optional)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _expiryDate != null
                      ? '${_expiryDate!.day}/${_expiryDate!.month}/${_expiryDate!.year}'
                      : 'Tap to set expiration date for this batch',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: _expiryDate != null
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setState(() => _expiryDate = null),
                      )
                    : const Icon(Icons.chevron_right_rounded),
              ),
            ),
            const SizedBox(height: 10),
<<<<<<< HEAD
=======

            // Switch sinkronisasi ke Inventory
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            Container(
              decoration: AppTheme.cardDecoration(),
              child: SwitchListTile(
                value: _addToInventory,
                onChanged: (val) => setState(() => _addToInventory = val),
                title: const Text(
                  'Sync to Home Inventory',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  widget.item.itemId != null
                      ? 'Automatically add stock to existing item'
                      : 'Create new item in Inventory automatically',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 20),
<<<<<<< HEAD
=======

            // Konfirmasi
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
            SizedBox(
              width: double.infinity,
              child: GradientButton(
                label: 'Confirm Purchase',
                icon: Icons.check_circle_rounded,
                onPressed: () {
                  final q = StockService.parseQuantity(_qtyController.text);
                  if (q == null || q <= 0) {
                    setState(() => _error = 'Enter a quantity greater than 0');
                    return;
                  }
<<<<<<< HEAD
                  Navigator.pop<_PurchaseResult>(context, (
                    quantity: q,
                    expiryDate: _expiryDate,
                    syncToInventory: _addToInventory,
                  ));
=======
                  Navigator.pop(
                    context,
                    _PurchaseResult(
                      qty: q,
                      expiryDate: _expiryDate,
                      syncToInventory: _addToInventory,
                    ),
                  );
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
<<<<<<< HEAD
}
=======
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
