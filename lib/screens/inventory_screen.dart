<<<<<<< HEAD
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/category_filter.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/gradient_widgets.dart';
import '../widgets/item_card.dart';
import '../widgets/item_form_sheet.dart';
import '../widgets/search_bar.dart';
import '../widgets/natural_language.dart';
import '../widgets/item_detail.dart';
import '../widgets/scan_receipt_sheet.dart';

/// Inventory — Household Inventory Management.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  bool _isFabExpanded = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final items = provider.filteredItems;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _buildSpeedDialFab(context),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // header + tombol cepat natural language logging
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const GradientText(text: 'Inventory'),
                        const SizedBox(height: 4),
                        Text(
                          '${provider.totalItems} kinds of items in your home',
                          style: TextStyle(color: AppColors.text.withAlpha(
                              170)),
                        ),
                      ],
                    ),
                    // tombol pemicu natural language logging
                    InkWell(
                      onTap: () => showNaturalLanguageSheet(context),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withAlpha(24),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.primary.withAlpha(80),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Quick Log',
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
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: ItemSearchBar(),
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: CategoryFilter(),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: provider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : items.isEmpty
                    ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          provider.items.isEmpty
                              ? Icons.inventory_2_outlined
                              : Icons.search_off_rounded,
                          size: 56,
                          color: AppColors.accent,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          provider.items.isEmpty
                              ? 'No items yet.\nTap "+ Add" to start.'
                              : 'No items match your search.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
                    : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                  const SizedBox(height: 12),
                  itemBuilder: (_, i) =>
                      FadeSlideIn(
                        key: ValueKey(items[i].id),
                        index: i,
                        child: GestureDetector(
                          onTap: () =>
                              showItemDetailSheet(context, items[i]),
                          child: ItemCard(item: items[i]),
                        ),
                      ),
                ),
              ),
            ],
          ),

          // backdrop gelap tipis saat Speed-Dial FAB dibuka
          if (_isFabExpanded)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _isFabExpanded = false),
                child: Container(color: Colors.black.withAlpha(60)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSpeedDialFab(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_isFabExpanded) ...[
          _MiniFabAction(
            icon: Icons.auto_awesome_rounded,
            label: 'AI Quick Log',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showNaturalLanguageSheet(context);
            },
          ),
          const SizedBox(height: 10),
          _MiniFabAction(
            icon: Icons.document_scanner_rounded,
            label: 'Scan Receipt',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showScanReceiptSheet(context);
            },
          ),
          const SizedBox(height: 10),
          _MiniFabAction(
            icon: Icons.edit_note_rounded,
            label: 'Manual Input',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showItemFormSheet(context);
            },
          ),
          const SizedBox(height: 12),
        ],
        FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => setState(() => _isFabExpanded = !_isFabExpanded),
          icon: Icon(_isFabExpanded ? Icons.close_rounded : Icons.add_rounded),
          label: Text(_isFabExpanded ? 'Closed' : 'Add'),
        ),
      ],
    );
  }
}

class _MiniFabAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MiniFabAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      elevation: 4,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}



//KODE LAMA, DISESUAIIN AJA
// class InventoryScreen extends StatelessWidget {
//   const InventoryScreen({super.key});
//
//   @override
//   Widget build(BuildContext context) {
//     final provider = context.watch<InventoryProvider>();
//     final items = provider.filteredItems;
//
//     return Scaffold(
//       backgroundColor: Colors.transparent,
//       floatingActionButton: FloatingActionButton.extended(heroTag: null,
//         onPressed: () => showItemFormSheet(context),
//         icon: const Icon(Icons.add_rounded),
//         label: const Text('Add Item'),
//       ),
//       body: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Padding(
//             padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 const GradientText(text: 'Inventory'),
//                 const SizedBox(height: 4),
//                 Text(
//                   '${provider.totalItems} kinds of items in your home',
//                   style: TextStyle(color: AppColors.text.withAlpha(170)),
//                 ),
//               ],
//             ),
//           ),
//           const Padding(
//             padding: EdgeInsets.symmetric(horizontal: 20),
//             child: ItemSearchBar(),
//           ),
//           const SizedBox(height: 12),
//           const Padding(
//             padding: EdgeInsets.symmetric(horizontal: 20),
//             child: CategoryFilter(),
//           ),
//           const SizedBox(height: 12),
//           Expanded(
//             child: provider.isLoading
//                 ? const Center(child: CircularProgressIndicator())
//                 : items.isEmpty
//                     ? Center(
//                         child: Padding(
//                           padding: const EdgeInsets.all(32),
//                           child: Column(
//                             mainAxisSize: MainAxisSize.min,
//                             children: [
//                               Icon(
//                                 provider.items.isEmpty
//                                     ? Icons.inventory_2_outlined
//                                     : Icons.search_off_rounded,
//                                 size: 56,
//                                 color: AppColors.accent,
//                               ),
//                               const SizedBox(height: 12),
//                               Text(
//                                 provider.items.isEmpty
//                                     ? 'No items yet.\nTap "Add Item" to start.'
//                                     : 'No items match your search.',
//                                 textAlign: TextAlign.center,
//                               ),
//                             ],
//                           ),
//                         ),
//                       )
//                     : ListView.separated(
//                         padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
//                         itemCount: items.length,
//                         separatorBuilder: (_, __) => const SizedBox(height: 12),
//                         itemBuilder: (_, i) => FadeSlideIn(
//                           key: ValueKey(items[i].id),
//                           index: i,
//                           child: ItemCard(item: items[i]),
//                         ),
//                       ),
//           ),
//         ],
//       ),
//     );
//   }
// }
=======
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/category_filter.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/gradient_widgets.dart';
import '../widgets/item_card.dart';
import '../widgets/item_form_sheet.dart';
import '../widgets/search_bar.dart';
import '../widgets/natural_language.dart';
import '../widgets/item_detail.dart';
import '../widgets/scan_receipt_sheet.dart';

/// Inventory — Household Inventory Management.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  bool _isFabExpanded = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final items = provider.filteredItems;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _buildSpeedDialFab(context),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // header + tombol cepat natural language logging
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const GradientText(text: 'Inventory'),
                        const SizedBox(height: 4),
                        Text(
                          '${provider.totalItems} kinds of items in your home',
                          style: TextStyle(color: AppColors.text.withAlpha(
                              170)),
                        ),
                      ],
                    ),
                    // tombol pemicu natural language logging
                    InkWell(
                      onTap: () => showNaturalLanguageSheet(context),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withAlpha(24),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.primary.withAlpha(80),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Quick Log',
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
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: ItemSearchBar(),
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: CategoryFilter(),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: provider.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : items.isEmpty
                    ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          provider.items.isEmpty
                              ? Icons.inventory_2_outlined
                              : Icons.search_off_rounded,
                          size: 56,
                          color: AppColors.accent,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          provider.items.isEmpty
                              ? 'No items yet.\nTap "+ Add" to start.'
                              : 'No items match your search.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
                    : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                  const SizedBox(height: 12),
                  itemBuilder: (_, i) =>
                      FadeSlideIn(
                        key: ValueKey(items[i].id),
                        index: i,
                        child: GestureDetector(
                          onTap: () =>
                              showItemDetailSheet(context, items[i]),
                          child: ItemCard(item: items[i]),
                        ),
                      ),
                ),
              ),
            ],
          ),

          // backdrop gelap tipis saat Speed-Dial FAB dibuka
          if (_isFabExpanded)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _isFabExpanded = false),
                child: Container(color: Colors.black.withAlpha(60)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSpeedDialFab(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_isFabExpanded) ...[
          _MiniFabAction(
            icon: Icons.auto_awesome_rounded,
            label: 'AI Quick Log',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showNaturalLanguageSheet(context);
            },
          ),
          const SizedBox(height: 10),
          _MiniFabAction(
            icon: Icons.document_scanner_rounded,
            label: 'Scan Receipt',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showScanReceiptSheet(context);
            },
          ),
          const SizedBox(height: 10),
          _MiniFabAction(
            icon: Icons.edit_note_rounded,
            label: 'Manual Input',
            onTap: () {
              setState(() => _isFabExpanded = false);
              showItemFormSheet(context);
            },
          ),
          const SizedBox(height: 12),
        ],
        FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => setState(() => _isFabExpanded = !_isFabExpanded),
          icon: Icon(_isFabExpanded ? Icons.close_rounded : Icons.add_rounded),
          label: Text(_isFabExpanded ? 'Closed' : 'Add'),
        ),
      ],
    );
  }
}

class _MiniFabAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MiniFabAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      elevation: 4,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
>>>>>>> 315117f8b5d8edfa99e119e6ce0941fa3e2c1bf6
