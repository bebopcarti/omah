import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'fade_slide_in.dart';
import 'gradient_widgets.dart';
import 'item_card.dart';
import 'stock_adjustment_sheet.dart';

/// Bagian "Needs Attention": barang Low Stock dan Out of Stock.
class LowStockSection extends StatelessWidget {
  const LowStockSection({super.key});

  @override
  Widget build(BuildContext context) {
    final providerItems = context.watch<InventoryProvider>().needsAttention;

    // DUMMY DATA
    // HAPUS AJA KALO UDH DISAMBUNG KE DATABASE
    final now = DateTime.now();
    final previewItems = <({Item item, DateTime? expiryDate})>[
      (
      item: Item(
        name: 'Susu UHT Full Cream',
        categoryId: 1,
        category: 'Dairy & Beverages',
        quantity: 1,
        unit: 'carton',
        minimumStock: 2,
      ),
      expiryDate: now.add(const Duration(days: 2)), // H-2 (Expiring Soon)
      ),
      (
      item: Item(
        name: 'Roti Tawar Gandum',
        categoryId: 1,
        category: 'Food & Pantry',
        quantity: 1,
        unit: 'pack',
        minimumStock: 1,
      ),
      expiryDate: now.subtract(const Duration(days: 1)), // Lewat 1 hari (Expired)
      ),
      ...providerItems.map((i) => (item: i, expiryDate: null)),
    ];
    // ----------------------------------------------------

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Needs Attention'),
        const SizedBox(height: 12),
        if (previewItems.isEmpty)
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
          for (var i = 0; i < previewItems.length; i++)
            FadeSlideIn(
              index: i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _AttentionTile(
                  item: previewItems[i].item,
                  expiryDate: previewItems[i].expiryDate,
                ),
              ),
            ),
      ],
    );
  }
// INI YANG UDAH KESAMBUNG DATABASE, NANTI BAGIAN DUMMY APUS AJA
// Widget build(BuildContext context) {
//   final items = context.watch<InventoryProvider>().needsAttention;
//
//   return Column(
//     crossAxisAlignment: CrossAxisAlignment.start,
//     children: [
//       const SectionTitle('Needs Attention'),
//       const SizedBox(height: 12),
//       if (items.isEmpty)
//         Container(
//           width: double.infinity,
//           padding: const EdgeInsets.all(16),
//           decoration: AppTheme.cardDecoration(),
//           child: const Row(
//             children: [
//               Icon(Icons.celebration_rounded, color: AppColors.available),
//               SizedBox(width: 12),
//               Expanded(
//                 child: Text('All stocked up. Nothing needs attention.'),
//               ),
//             ],
//           ),
//         )
//       else
//         for (var i = 0; i < items.length; i++)
//           FadeSlideIn(
//             index: i,
//             child: Padding(
//               padding: const EdgeInsets.only(bottom: 10),
//               child: _AttentionTile(item: items[i]),
//             ),
//           ),
//     ],
//   );
// }
}

class _AttentionTile extends StatelessWidget {
  final Item item;
  final DateTime? expiryDate;

  const _AttentionTile({required this.item, this.expiryDate});

  int? _daysUntilExpiry() {
    if (expiryDate == null) {
      return null;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(expiryDate!.year, expiryDate!.month, expiryDate!.day);
    return exp
        .difference(today)
        .inDays;
  }

  @override
  //UPDATE
  Widget build(BuildContext context) {
    final daysLeft = _daysUntilExpiry();
    final isExpired = daysLeft != null && daysLeft < 0;
    final isExpiringSoon = daysLeft != null && daysLeft >= 0 && daysLeft <= 3;
    final hasExpiryAlert = isExpired || isExpiringSoon;

    final isStockAlert = item.status == StockService.lowStock ||
        item.status == StockService.outOfStock;

    final Color primaryColor;
    if (isExpired) {
      primaryColor = AppColors.outOfStock;
    } else if (isExpiringSoon) {
      primaryColor = AppColors.lowStock;
    } else {
      primaryColor = AppColors.forStatus(item.status);
    }

    final stockText =
        '${StockService.formatQuantity(item.quantity)} ${item.unit} remaining';
    String? expiryText;
    if (isExpired) {
      final overdueDays = daysLeft.abs();
      expiryText = overdueDays == 1
          ? 'Expired yesterday'
          : 'Expired $overdueDays days ago';
    } else if (isExpiringSoon) {
      expiryText = daysLeft == 0
          ? 'Expires today'
          : (daysLeft == 1 ? 'Expires tomorrow' : 'Expires in $daysLeft days');
    }
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (item.id != null) {
              showStockAdjustmentSheet(context, item);
            }
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  primaryColor.withAlpha(34),
                  primaryColor.withAlpha(0),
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
  //INI KODE LAMA
  // Widget build(BuildContext context) {
  //   final color = AppColors.forStatus(item.status);
  //   return Container(
  //     decoration: AppTheme.cardDecoration(),
  //     clipBehavior: Clip.antiAlias,
  //     child: Material(
  //       color: Colors.transparent,
  //       child: InkWell(
  //         onTap: () => showStockAdjustmentSheet(context, item),
  //         child: Container(
  //           padding: const EdgeInsets.all(12),
  //           decoration: BoxDecoration(
  //             gradient: LinearGradient(
  //               begin: Alignment.centerLeft,
  //               end: Alignment.centerRight,
  //               colors: [color.withAlpha(34), color.withAlpha(0)],
  //             ),
  //           ),
  //           child: Row(
  //             children: [
  //               CategoryAvatar(category: item.category, size: 42),
  //               const SizedBox(width: 12),
  //               Expanded(
  //                 child: Column(
  //                   crossAxisAlignment: CrossAxisAlignment.start,
  //                   children: [
  //                     Text(
  //                       item.name,
  //                       style: const TextStyle(
  //                         fontWeight: FontWeight.w700,
  //                         fontSize: 15,
  //                       ),
  //                     ),
  //                     const SizedBox(height: 2),
  //                     Text(
  //                       '${StockService.formatQuantity(item.quantity)} ${item.unit} remaining',
  //                       style: TextStyle(
  //                         fontSize: 13,
  //                         color: AppColors.text.withAlpha(170),
  //                       ),
  //                     ),
  //                   ],
  //                 ),
  //               ),
  //               StatusChip(status: item.status),
  //             ],
  //           ),
  //         ),
  //       ),
  //     ),
  //   );
  // }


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