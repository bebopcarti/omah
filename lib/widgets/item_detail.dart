import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../models/stock_batch.dart';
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
    if (widget.item.id != null) {
      _batchesFuture =
          context.read<InventoryProvider>().getItemBatches(widget.item.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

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

            Row(
              children: [
                CategoryAvatar(category: item.category, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.category} • Min. ${StockService.formatQuantity(item.minimumStock)} ${item.unit}',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.text.withAlpha(160),
                        ),
                      ),
                    ],
                  ),
                ),
                StatusChip(status: item.status),
              ],
            ),
            const SizedBox(height: 18),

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
                        '${StockService.formatQuantity(item.quantity)} ${item.unit}',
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
                          Navigator.pop(context);
                          showStockAdjustmentSheet(context, item);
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
                          Navigator.pop(context);
                          showItemFormSheet(context, item: item);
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

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Batches & Expiry Dates (FEFO)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    showStockAdjustmentSheet(context, item);
                  },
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
                final batches = snapshot.data ?? const [];
                if (batches.isEmpty) {
                  return const Text(
                    'No active batch tracking recorded.',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  );
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: batches.length,
                    itemBuilder: (context, idx) {
                      final batch = batches[idx];
                      final exp = batch.expiryDate;
                      final daysLeft =
                          exp?.difference(DateTime.now()).inDays;
                      final isExpired = daysLeft != null && daysLeft < 0;
                      final isUrgent = daysLeft != null && daysLeft <= 3;
                      final badgeColor = isExpired
                          ? AppColors.outOfStock
                          : isUrgent
                              ? AppColors.lowStock
                              : AppColors.available;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: AppTheme.cardDecoration(),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    idx == 0
                                        ? 'Batch #1 (Use First) • ${batch.source}'
                                        : 'Batch #${idx + 1} • ${batch.source}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    exp != null
                                        ? 'Exp: ${exp.day}/${exp.month}/${exp.year} (${isExpired ? "Expired" : "$daysLeft days left"})'
                                        : 'No expiry date',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: (isExpired || isUrgent)
                                          ? AppColors.outOfStock
                                          : AppColors.text.withAlpha(160),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withAlpha(30),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${StockService.formatQuantity(batch.quantityRemaining)} ${item.unit}',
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
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
