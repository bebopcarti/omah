import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'gradient_widgets.dart';
import 'item_card.dart';

void showLogUsageSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _LogUsageSheet(),
  );
}

class _LogUsageSheet extends StatefulWidget {
  const _LogUsageSheet();

  @override
  State<_LogUsageSheet> createState() => _LogUsageSheetState();
}

class _LogUsageSheetState extends State<_LogUsageSheet> {
  // 0 = pilih barang cepat, 1 = AI Quick Text
  int _selectedMode = 0;

  // state buat mode 0 (pilih barang cepat)
  final Map<int, double> _usageAmounts = {};

  // state buat mode 1 (AI Quick Text)
  final _textController = TextEditingController();
  bool _isParsing = false;
  List<_UsagePreviewItem> _aiParsedItems = [];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _simulateAiParse() async {
    if (_textController.text.trim().isEmpty) return;
    setState(() => _isParsing = true);
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) {
      setState(() {
        _isParsing = false;
        _aiParsedItems = [
          _UsagePreviewItem(name: 'Telur Ayam Negeri', usedQty: 3, unit: 'item'),
          _UsagePreviewItem(name: 'Minyak Goreng 2L', usedQty: 0.2, unit: 'liter'),
        ];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<InventoryProvider>().items;

    // dummy list kalo inventory di database masih kosong pas preview UI
    final displayItems = items.isNotEmpty
        ? items
        : [
      _DummyStockItem(id: 101, name: 'Beras Pandan Wangi', category: 'Grains & Staples', qty: 5, unit: 'kg'),
      _DummyStockItem(id: 102, name: 'Telur Ayam Negeri', category: 'Protein & Eggs', qty: 15, unit: 'item'),
      _DummyStockItem(id: 103, name: 'Susu UHT Full Cream', category: 'Dairy & Beverages', qty: 3, unit: 'carton'),
      _DummyStockItem(id: 104, name: 'Sabun Cuci Piring', category: 'Cleaning Supplies', qty: 2, unit: 'pouch'),
    ];

    final totalSelectedManual =
        _usageAmounts.values.where((v) => v > 0).length;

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

            // header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.lowStock.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.remove_circle_outline_rounded,
                    color: AppColors.lowStock,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Usage Log',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Enter the materials used or consumed',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // segmented switcher (pilih manual vs AI quick text)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Choose Item',
                      icon: Icons.checklist_rounded,
                      selected: _selectedMode == 0,
                      onTap: () => setState(() => _selectedMode = 0),
                    ),
                  ),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'AI Quick Text',
                      icon: Icons.auto_awesome_rounded,
                      selected: _selectedMode == 1,
                      onTap: () => setState(() => _selectedMode = 1),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // MODE 0: PILIH ITEM CEPAT
            if (_selectedMode == 0) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: displayItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final dynamic item = displayItems[index];
                    final int id = item.id ?? index;
                    final String name = item.name;
                    final String category = item.category;
                    final double currentQty =
                    item is _DummyStockItem ? item.qty : item.quantity;
                    final String unit = item.unit;

                    final used = _usageAmounts[id] ?? 0.0;

                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: AppTheme.cardDecoration(),
                      child: Row(
                        children: [
                          CategoryAvatar(category: category, size: 38),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  'Available: ${StockService.formatQuantity(currentQty)} $unit',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.text.withAlpha(150),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // stepper pemakaian
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: used > 0
                                    ? () => setState(() {
                                  _usageAmounts[id] =
                                      (used - 1).clamp(0, currentQty);
                                })
                                    : null,
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: used > 0
                                        ? AppColors.outOfStock.withAlpha(25)
                                        : Colors.black.withAlpha(10),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.remove_rounded,
                                    size: 16,
                                    color: used > 0
                                        ? AppColors.outOfStock
                                        : Colors.black38,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 44,
                                child: Text(
                                  used > 0
                                      ? '-${StockService.formatQuantity(used)}'
                                      : '0',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: used > 0
                                        ? AppColors.outOfStock
                                        : AppColors.text.withAlpha(140),
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: used < currentQty
                                    ? () => setState(() {
                                  _usageAmounts[id] =
                                      (used + 1).clamp(0, currentQty);
                                })
                                    : null,
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withAlpha(25),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.add_rounded,
                                    size: 16,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: totalSelectedManual > 0
                      ? 'Enter the usage of ($totalSelectedManual item)'
                      : 'Select the amount has been used',
                  icon: Icons.check_rounded,
                  onPressed: totalSelectedManual == 0
                      ? null
                      : () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'The use of $totalSelectedManual item has been recorded!',
                        ),
                      ),
                    );
                  },
                ),
              ),
            ]

            // MODE 1: AI QUICK TEXT
            else ...[
              TextField(
                controller: _textController,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText:
                  'Example: "Finished cooking using 3 eggs and 200ml of oil"',
                  hintStyle: const TextStyle(fontSize: 13),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text(
                      'Use 3 eggs and 200ml of oil',
                      style: TextStyle(fontSize: 11),
                    ),
                    onPressed: () {
                      _textController.text =
                      'Finished cooking using 3 eggs and 200ml of oil';
                      _simulateAiParse();
                    },
                  ),
                  ActionChip(
                    label: const Text(
                      '1 pouch of dish soap used up',
                      style: TextStyle(fontSize: 11),
                    ),
                    onPressed: () {
                      _textController.text = '1 pouch of dish soap used up';
                      _simulateAiParse();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_aiParsedItems.isEmpty)
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: _isParsing ? 'Analyzing...' : 'Usage Detection',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: _isParsing ? null : _simulateAiParse,
                  ),
                )
              else ...[
                const Text(
                  'Stock to be reduced:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ..._aiParsedItems.map(
                      (u) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: AppTheme.cardDecoration(),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.outOfStock.withAlpha(25),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '- USE',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.outOfStock,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            u.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '-${u.usedQty} ${u.unit}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.outOfStock,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: 'Confirm',
                    icon: Icons.check_rounded,
                    onPressed: () {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Usage log saved!'),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: selected
              ? [
            BoxShadow(
              color: Colors.black.withAlpha(15),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? AppColors.primary : AppColors.text.withAlpha(150),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected
                    ? AppColors.primary
                    : AppColors.text.withAlpha(150),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DummyStockItem {
  final int id;
  final String name;
  final String category;
  final double qty;
  final String unit;

  _DummyStockItem({
    required this.id,
    required this.name,
    required this.category,
    required this.qty,
    required this.unit,
  });
}

class _UsagePreviewItem {
  final String name;
  final double usedQty;
  final String unit;

  _UsagePreviewItem({
    required this.name,
    required this.usedQty,
    required this.unit,
  });
}