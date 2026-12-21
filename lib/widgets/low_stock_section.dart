import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../models/stock_batch.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'fade_slide_in.dart';
import 'gradient_widgets.dart';
import 'item_card.dart';
import 'stock_adjustment_sheet.dart';

<<<<<<< HEAD
/// Bagian "Needs Attention": barang Low Stock, Out of Stock, dan hampir kedaluwarsa.
=======
/// Bagian "Needs Attention": barang Low Stock, Out of Stock, dan Expiring/Expired.
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
class LowStockSection extends StatelessWidget {
  const LowStockSection({super.key});

  @override
  Widget build(BuildContext context) {
<<<<<<< HEAD
    final allItems = context.watch<InventoryProvider>().items;
    final now = DateTime.now();

    final attentionItems = allItems.where((item) {
      final isStockAlert = item.status != StockService.available;
      final daysLeft = item.nearestExpiryDate?.difference(now).inDays;
      final isExpiryAlert = daysLeft != null && daysLeft <= 3;
      return isStockAlert || isExpiryAlert;
    }).toList();

    attentionItems.sort((a, b) {
      final aOut = a.status == StockService.outOfStock ? 0 : 1;
      final bOut = b.status == StockService.outOfStock ? 0 : 1;
      if (aOut != bOut) return aOut.compareTo(bOut);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Needs Attention'),
        const SizedBox(height: 12),
        if (attentionItems.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.cardDecoration(),
            child: const Row(
              children: [
                Icon(Icons.celebration_rounded, color: AppColors.available),
                SizedBox(width: 12),
                Expanded(
                  child: Text('All stocked up. Nothing needs attention.'),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < attentionItems.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FadeSlideIn(
                index: i,
                child: _LowStockRow(
                  item: attentionItems[i],
                  expiryDate: attentionItems[i].nearestExpiryDate,
=======
    final provider = context.watch<InventoryProvider>();
    final stockAlertItems = provider.needsAttention;

    return FutureBuilder<List<StockBatch>>(
      future: provider.getExpiringBatches(withinDays: 3),
      builder: (context, snapshot) {
        final expiringBatches = snapshot.data ?? [];

        // Petakan tanggal expired paling awal (FEFO) per itemId
        final Map<int, DateTime> earliestExpiryByItem = {};
        for (final batch in expiringBatches) {
          final exp = batch.expiryDate;
          if (exp == null) continue;
          final existing = earliestExpiryByItem[batch.itemId];
          if (existing == null || exp.isBefore(existing)) {
            earliestExpiryByItem[batch.itemId] = exp;
          }
        }

        // Gabungkan item dengan alert stok + item yang punya batch expiring/expired
        final Map<int, ({Item item, DateTime? expiryDate})> combined = {};

        for (final item in stockAlertItems) {
          if (item.id == null) continue;
          combined[item.id!] = (
          item: item,
          expiryDate: earliestExpiryByItem[item.id!],
          );
        }

        for (final entry in earliestExpiryByItem.entries) {
          if (combined.containsKey(entry.key)) continue;
          final itemMatch =
              provider.items.where((i) => i.id == entry.key).firstOrNull;
          if (itemMatch != null) {
            combined[entry.key] = (
            item: itemMatch,
            expiryDate: entry.value,
            );
          }
        }

        final attentionList = combined.values.toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Needs Attention'),
            const SizedBox(height: 12),
            if (attentionList.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: AppTheme.cardDecoration(),
                child: const Row(
                  children: [
                    Icon(Icons.celebration_rounded, color: AppColors.available),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('All stocked up. Nothing needs attention.'),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < attentionList.length; i++)
                FadeSlideIn(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _AttentionTile(
                      item: attentionList[i].item,
                      expiryDate: attentionList[i].expiryDate,
                    ),
                  ),
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
                ),
          ],
        );
      },
    );
  }
}

class _LowStockRow extends StatelessWidget {
  final Item item;
  final DateTime? expiryDate;

<<<<<<< HEAD
  const _LowStockRow({
    required this.item,
    this.expiryDate,
  });
=======
  const _AttentionTile({required this.item, this.expiryDate});

  int? _daysUntilExpiry() {
    if (expiryDate == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(expiryDate!.year, expiryDate!.month, expiryDate!.day);
    return exp.difference(today).inDays;
  }
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final daysLeft = expiryDate?.difference(now).inDays;
    final isExpired = daysLeft != null && daysLeft < 0;
    final isExpiringSoon = daysLeft != null && daysLeft >= 0 && daysLeft <= 3;
    final hasExpiryAlert = isExpired || isExpiringSoon;
    final isStockAlert = item.status != StockService.available;

    final Color highlightColor;
    if (isExpired || item.status == StockService.outOfStock) {
      highlightColor = AppColors.outOfStock;
    } else if (isExpiringSoon || item.status == StockService.lowStock) {
      highlightColor = AppColors.lowStock;
    } else {
      highlightColor = AppColors.available;
    }

    final stockText =
        '${StockService.formatQuantity(item.quantity)} ${item.unit} remaining';
    final String? expiryText;
    if (isExpired) {
      expiryText = 'Expired ${daysLeft.abs()}d ago';
    } else if (daysLeft == 0) {
      expiryText = 'Expires today';
    } else if (isExpiringSoon) {
      expiryText = 'Expires in ${daysLeft}d';
    } else {
      expiryText = null;
    }

    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => showStockAdjustmentSheet(context, item),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  highlightColor.withAlpha(34),
                  highlightColor.withAlpha(0),
                ],
              ),
            ),
            child: Row(
              children: [
                CategoryAvatar(category: item.category, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        expiryText != null
                            ? '$stockText • $expiryText'
                            : stockText,
                        style: TextStyle(
                          fontSize: 13,
                          color: isExpired
                              ? AppColors.outOfStock
                              : AppColors.text.withAlpha(170),
                          fontWeight:
                              isExpired ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasExpiryAlert)
                      _ExpiryBadge(
                        label: isExpired
                            ? 'Expired'
                            : (daysLeft == 0
                                ? 'Exp Today'
                                : 'Exp ${daysLeft}d'),
                        color: isExpired
                            ? AppColors.outOfStock
                            : AppColors.lowStock,
                      ),
                    if (hasExpiryAlert && isStockAlert)
                      const SizedBox(height: 4),
                    if (isStockAlert || !hasExpiryAlert)
                      StatusChip(status: item.status),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpiryBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _ExpiryBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(32),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(90), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
