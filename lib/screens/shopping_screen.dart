import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/shopping_item.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_widgets.dart';

/// Shopping — Shopping List.
class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});

  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  // dummy Suggested Restock
  final List<_RestockSuggestion> _dummySuggestions = [
    _RestockSuggestion(
      name: 'Fresh Milk UHT',
      reason: 'Low stock • 1 box left',
      suggestedQty: 2,
      unit: 'box',
    ),
    _RestockSuggestion(
      name: 'Chicken Eggs',
      reason: 'Predicted to run out in 2 days',
      suggestedQty: 1,
      unit: 'tray',
    ),
    _RestockSuggestion(
      name: 'Dishwashing Liquid',
      reason: 'Out of stock',
      suggestedQty: 2,
      unit: 'pouch',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final pending = provider.pendingShopping;
    final purchased = provider.purchasedShopping;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _showAddDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
        children: [
          const GradientText(text: 'Shopping List'),
          const SizedBox(height: 4),
          Text(
            'Plan what to buy next.',
            style: TextStyle(color: AppColors.text.withAlpha(170)),
          ),
          const SizedBox(height: 20),

          // bagian Suggested Restock (rekomendasi belanja)
          if (_dummySuggestions.isNotEmpty) ...[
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
                Text(
                  '${_dummySuggestions.length} items',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text.withAlpha(140),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _dummySuggestions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final suggestion = _dummySuggestions[index];
                  return _SuggestedRestockCard(
                    suggestion: suggestion,
                    onAdd: () async {
                      await provider.addCustomShoppingItem(
                        name: suggestion.name,
                        quantity: suggestion.suggestedQty,
                        unit: suggestion.unit,
                      );
                      setState(() => _dummySuggestions.removeAt(index));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${suggestion.name} added to To Buy'),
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

          // bagian To Buy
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

          // bagian Purchased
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
  final _RestockSuggestion suggestion;
  final VoidCallback onAdd;

  const _SuggestedRestockCard({
    required this.suggestion,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 210,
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
                suggestion.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                suggestion.reason,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.lowStock,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${StockService.formatQuantity(suggestion.suggestedQty)} ${suggestion.unit}',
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

class _ShoppingTile extends StatelessWidget {
  final ShoppingItem item;

  const _ShoppingTile({required this.item});

  /// buka bottom sheet purchase confirmation
  Future<void> _openPurchaseConfirmation(BuildContext context) async {
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final confirmedQty = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PurchaseConfirmationSheet(item: item),
    );

    if (confirmedQty != null) {
      await provider.purchaseShoppingItem(item, confirmedQty);
      messenger.showSnackBar(
        SnackBar(content: Text('${item.name} marked as purchased')),
      );
    }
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
    _addToInventory = widget.item.itemId != null;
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

            // konfirmasi pembelian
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

            // input jumlah aktual dibeli + (- / +)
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

            // pilihan tanggal kedaluwarsa (Batch Expiry)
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

            // Switch Sinkronisasi ke Inventory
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

            // konfirmasi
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
                  Navigator.pop(context, q);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestockSuggestion {
  final String name;
  final String reason;
  final double suggestedQty;
  final String unit;

  _RestockSuggestion({
    required this.name,
    required this.reason,
    required this.suggestedQty,
    required this.unit,
  });
}


// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
//
// import '../models/shopping_item.dart';
// import '../providers/inventory_provider.dart';
// import '../services/stock_service.dart';
// import '../theme/app_theme.dart';
// import '../widgets/gradient_widgets.dart';
//
// /// Shopping — Shopping List.
// class ShoppingScreen extends StatelessWidget {
//   const ShoppingScreen({super.key});
//
//   @override
//   Widget build(BuildContext context) {
//     final provider = context.watch<InventoryProvider>();
//     final pending = provider.pendingShopping;
//     final purchased = provider.purchasedShopping;
//
//     return Scaffold(
//       backgroundColor: Colors.transparent,
//       floatingActionButton: FloatingActionButton.extended(heroTag: null,
//         onPressed: () => _showAddDialog(context),
//         icon: const Icon(Icons.add),
//         label: const Text('Add'),
//       ),
//       body: ListView(
//         padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
//         children: [
//           const GradientText(text: 'Shopping List'),
//           const SizedBox(height: 4),
//           Text(
//             'Plan what to buy next.',
//             style: TextStyle(color: AppColors.text.withAlpha(170)),
//           ),
//           const SizedBox(height: 20),
//           const Align(
//             alignment: Alignment.centerLeft,
//             child: SectionTitle('To Buy'),
//           ),
//           const SizedBox(height: 10),
//           if (pending.isEmpty)
//             Container(
//               width: double.infinity,
//               padding: const EdgeInsets.all(16),
//               decoration: AppTheme.cardDecoration(),
//               child: const Text(
//                 'Nothing to buy. Add items from Inventory or tap "Add".',
//               ),
//             )
//           else
//             for (final s in pending)
//               Padding(
//                 padding: const EdgeInsets.only(bottom: 8),
//                 child: _ShoppingTile(item: s),
//               ),
//           if (purchased.isNotEmpty) ...[
//             const SizedBox(height: 20),
//             Row(
//               mainAxisAlignment: MainAxisAlignment.spaceBetween,
//               children: [
//                 const Text(
//                   'Purchased',
//                   style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
//                 ),
//                 TextButton(
//                   onPressed: provider.clearPurchased,
//                   child: const Text('Clear'),
//                 ),
//               ],
//             ),
//             const SizedBox(height: 6),
//             for (final s in purchased)
//               Padding(
//                 padding: const EdgeInsets.only(bottom: 8),
//                 child: _ShoppingTile(item: s),
//               ),
//           ],
//         ],
//       ),
//     );
//   }
//
//   Future<void> _showAddDialog(BuildContext context) async {
//     final provider = context.read<InventoryProvider>();
//     final name = TextEditingController();
//     final qty = TextEditingController(text: '1');
//     final unit = TextEditingController(text: 'pcs');
//     final formKey = GlobalKey<FormState>();
//
//     final ok = await showDialog<bool>(
//       context: context,
//       builder: (ctx) => AlertDialog(
//         title: const Text('Add to Shopping List'),
//         content: Form(
//           key: formKey,
//           child: Column(
//             mainAxisSize: MainAxisSize.min,
//             children: [
//               TextFormField(
//                 controller: name,
//                 textCapitalization: TextCapitalization.words,
//                 decoration: AppTheme.inputDecoration('Item Name'),
//                 validator: (v) =>
//                     (v == null || v.trim().isEmpty) ? 'Required' : null,
//               ),
//               const SizedBox(height: 12),
//               Row(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   Expanded(
//                     child: TextFormField(
//                       controller: qty,
//                       keyboardType:
//                           const TextInputType.numberWithOptions(decimal: true),
//                       decoration: AppTheme.inputDecoration('Qty'),
//                       validator: (v) {
//                         final p = StockService.parseQuantity(v ?? '');
//                         return (p == null || p <= 0) ? 'Invalid' : null;
//                       },
//                     ),
//                   ),
//                   const SizedBox(width: 12),
//                   Expanded(
//                     child: TextFormField(
//                       controller: unit,
//                       decoration: AppTheme.inputDecoration('Unit'),
//                       validator: (v) =>
//                           (v == null || v.trim().isEmpty) ? 'Required' : null,
//                     ),
//                   ),
//                 ],
//               ),
//             ],
//           ),
//         ),
//         actions: [
//           TextButton(
//             onPressed: () => Navigator.pop(ctx, false),
//             child: const Text('Cancel'),
//           ),
//           FilledButton(
//             onPressed: () {
//               if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
//             },
//             child: const Text('Add'),
//           ),
//         ],
//       ),
//     );
//
//     if (ok == true) {
//       await provider.addCustomShoppingItem(
//         name: name.text,
//         quantity: StockService.parseQuantity(qty.text)!,
//         unit: unit.text,
//       );
//     }
//     name.dispose();
//     qty.dispose();
//     unit.dispose();
//   }
// }
//
// class _ShoppingTile extends StatelessWidget {
//   final ShoppingItem item;
//
//   const _ShoppingTile({required this.item});
//
//   Future<void> _purchase(BuildContext context) async {
//     final provider = context.read<InventoryProvider>();
//     final messenger = ScaffoldMessenger.of(context);
//     final controller =
//         TextEditingController(text: StockService.formatQuantity(item.quantity));
//     String? error;
//
//     final confirmed = await showDialog<double>(
//       context: context,
//       builder: (ctx) => StatefulBuilder(
//         builder: (ctx, setState) => AlertDialog(
//           title: Text('Purchased: ${item.name}'),
//           content: Column(
//             mainAxisSize: MainAxisSize.min,
//             crossAxisAlignment: CrossAxisAlignment.start,
//             children: [
//               TextField(
//                 controller: controller,
//                 autofocus: true,
//                 keyboardType:
//                     const TextInputType.numberWithOptions(decimal: true),
//                 decoration: AppTheme.inputDecoration('Purchased quantity')
//                     .copyWith(suffixText: item.unit, errorText: error),
//               ),
//               const SizedBox(height: 10),
//               Text(
//                 item.itemId != null
//                     ? 'Inventory stock will be updated automatically.'
//                     : 'This item is not in Inventory, so only the list is updated.',
//                 style: TextStyle(
//                   fontSize: 12,
//                   color: AppColors.text.withAlpha(170),
//                 ),
//               ),
//             ],
//           ),
//           actions: [
//             TextButton(
//               onPressed: () => Navigator.pop(ctx),
//               child: const Text('Cancel'),
//             ),
//             FilledButton(
//               onPressed: () {
//                 final q = StockService.parseQuantity(controller.text);
//                 if (q == null || q <= 0) {
//                   setState(() => error = 'Enter a quantity greater than zero');
//                   return;
//                 }
//                 Navigator.pop(ctx, q);
//               },
//               child: const Text('Confirm'),
//             ),
//           ],
//         ),
//       ),
//     );
//     controller.dispose();
//
//     if (confirmed != null) {
//       await provider.purchaseShoppingItem(item, confirmed);
//       messenger.showSnackBar(
//         SnackBar(content: Text('${item.name} marked as purchased')),
//       );
//     }
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final provider = context.read<InventoryProvider>();
//     final done = item.isPurchased;
//
//     return Container(
//       padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
//       decoration: AppTheme.cardDecoration(),
//       child: Row(
//         children: [
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   item.name,
//                   style: TextStyle(
//                     fontWeight: FontWeight.w700,
//                     fontSize: 15,
//                     decoration: done ? TextDecoration.lineThrough : null,
//                     color: done ? AppColors.text.withAlpha(130) : null,
//                   ),
//                 ),
//                 const SizedBox(height: 2),
//                 Text(
//                   '${StockService.formatQuantity(item.quantity)} ${item.unit}',
//                   style: TextStyle(
//                     fontSize: 13,
//                     color: AppColors.text.withAlpha(150),
//                   ),
//                 ),
//               ],
//             ),
//           ),
//           if (done)
//             const Padding(
//               padding: EdgeInsets.only(right: 12),
//               child: Icon(Icons.check_circle, color: AppColors.available),
//             )
//           else ...[
//             TextButton(
//               onPressed: () => _purchase(context),
//               child: const Text('Purchased'),
//             ),
//             IconButton(
//               tooltip: 'Remove',
//               icon: const Icon(Icons.delete_outline),
//               onPressed: () => provider.removeShoppingItem(item),
//             ),
//           ],
//         ],
//       ),
//     );
//   }
// }
