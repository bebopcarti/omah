import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../models/stock_batch.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'item_card.dart';
import 'item_form_sheet.dart';
import 'stock_adjustment_sheet.dart';

void showItemDetailSheet(BuildContext context, Item item) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ItemDetailSheet(item: item),
  );
}

class _ItemDetailSheet extends StatefulWidget {
  final Item item;

  const _ItemDetailSheet({required this.item});

  @override
  State<_ItemDetailSheet> createState() => _ItemDetailSheetState();
}

class _ItemDetailSheetState extends State<_ItemDetailSheet> {
  Future<List<StockBatch>>? _batchesFuture;

  @override
  void initState() {
    super.initState();
    _refreshBatches();
  }

  void _refreshBatches() {
    if (widget.item.id != null) {
      setState(() {
        _batchesFuture =
            context.read<InventoryProvider>().getItemBatches(widget.item.id!);
      });
    }
  }

  /// Hitung selisih hari ke tanggal kedaluwarsa (0 = hari ini, negatif = expired)
  int? _daysUntil(DateTime? expiryDate) {
    if (expiryDate == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(expiryDate.year, expiryDate.month, expiryDate.day);
    return exp.difference(today).inDays;
  }

  Future<void> _showAddBatchDialog(
      BuildContext context, Item currentItem) async {
    final qtyController = TextEditingController(text: '1');
    DateTime? selectedExpiry;
    String? error;

    final confirmed = await showDialog<({double qty, DateTime? expiry})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Add Batch: ${currentItem.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyController,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: AppTheme.inputDecoration('Quantity').copyWith(
                  suffixText: currentItem.unit,
                  errorText: error,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading:
                    const Icon(Icons.event_rounded, color: AppColors.primary),
                title: const Text('Expiry Date (Optional)'),
                subtitle: Text(
                  selectedExpiry != null
                      ? '${selectedExpiry!.day}/${selectedExpiry!.month}/${selectedExpiry!.year}'
                      : 'Tap to pick date',
                ),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: selectedExpiry ??
                        DateTime.now().add(const Duration(days: 14)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
                  );
                  if (picked != null) {
                    setDialogState(() => selectedExpiry = picked);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final q = StockService.parseQuantity(qtyController.text);
                if (q == null || q <= 0) {
                  setDialogState(() => error = 'Enter a valid quantity');
                  return;
                }
                Navigator.pop(ctx, (qty: q, expiry: selectedExpiry));
              },
              child: const Text('Save Batch'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != null && context.mounted) {
      final err = await context.read<InventoryProvider>().adjustStock(
            item: currentItem,
            type: StockTransaction.typeIn,
            change: confirmed.qty,
            expiryDate: confirmed.expiry,
            note: 'Added batch',
          );
      if (!context.mounted) return;
      if (err != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      } else {
        _refreshBatches();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final currentItem = provider.items.firstWhere(
      (i) => i.id == widget.item.id,
      orElse: () => widget.item,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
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

            // Header item
            Row(
              children: [
                CategoryAvatar(category: currentItem.category, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentItem.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${currentItem.category} • Min. ${StockService.formatQuantity(currentItem.minimumStock)} ${currentItem.unit}',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.text.withAlpha(160),
                        ),
                      ),
                    ],
                  ),
                ),
                StatusChip(status: currentItem.status),
              ],
            ),
            const SizedBox(height: 18),

            // Kartu total stok + tombol stock adjustment
            Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.cardDecoration(),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Stock',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.text.withAlpha(150),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${StockService.formatQuantity(currentItem.quantity)} ${currentItem.unit}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          final rootContext = Navigator.of(context).context;
                          Navigator.pop(context);
                          showStockAdjustmentSheet(rootContext, currentItem);
                        },
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: const Text('Adjust'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: BorderSide(
                            color: AppColors.primary.withAlpha(120),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () {
                          final rootContext = Navigator.of(context).context;
                          Navigator.pop(context);
                          showItemFormSheet(rootContext, item: currentItem);
                        },
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Edit Item',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Bagian batch & expiry (FEFO dari SQLite)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Batches & Expiry Dates',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                TextButton.icon(
                  onPressed: () => _showAddBatchDialog(context, currentItem),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Batch'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<StockBatch>>(
              future: _batchesFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                final batches = snapshot.data ?? [];
                if (batches.isEmpty) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.cardDecoration(),
                    child: const Text(
                      'No active batch tracking recorded.',
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                  );
                }

                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: batches.length,
                    itemBuilder: (_, i) =>
                        _buildBatchTile(batches[i], i, currentItem.unit),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchTile(StockBatch batch, int index, String unit) {
    final daysLeft = _daysUntil(batch.expiryDate);
    final isExpired = daysLeft != null && daysLeft < 0;
    final isUrgent = daysLeft != null && daysLeft <= 3;
    final badgeColor = isExpired
        ? AppColors.outOfStock
        : (isUrgent ? AppColors.lowStock : AppColors.available);

    String expiryLabel;
    if (batch.expiryDate == null) {
      expiryLabel = 'No expiry date';
    } else if (isExpired) {
      expiryLabel =
          'Exp: ${batch.expiryDate!.day}/${batch.expiryDate!.month}/${batch.expiryDate!.year} (Expired)';
    } else {
      expiryLabel =
          'Exp: ${batch.expiryDate!.day}/${batch.expiryDate!.month}/${batch.expiryDate!.year} ($daysLeft days left)';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  index == 0
                      ? 'Batch #1 (Use First) • ${batch.source}'
                      : 'Batch #${index + 1} • ${batch.source}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  expiryLabel,
                  style: TextStyle(
                    fontSize: 12,
                    color: isExpired
                        ? AppColors.outOfStock
                        : AppColors.text.withAlpha(160),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor.withAlpha(30),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${StockService.formatQuantity(batch.quantityRemaining)} $unit',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: badgeColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
