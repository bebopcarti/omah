import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/activity_history.dart';
import '../widgets/camera_and_backend.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/gradient_widgets.dart';
import '../widgets/hero_header.dart';
import '../widgets/item_form_sheet.dart';
import '../widgets/log_usage.dart';
import '../widgets/low_stock_section.dart';
import '../widgets/scan_receipt_sheet.dart';
import '../widgets/stock_summary_card.dart';


/// Home — Dashboard.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'GOOD MORNING';
    if (hour < 18) return 'GOOD AFTERNOON';
    return 'GOOD EVENING';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();

    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: provider.load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          FadeSlideIn(
            index: 0,
            child: Stack(
              children: [
                HeroHeader(
                  eyebrow: _greeting(),
                  title: 'Your OmahSaya',
                  subtitle: "Here's your household inventory overview.",
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.white.withAlpha(35),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Camera and Server Settings',
                      icon: const Icon(
                        Icons.camera_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: () => showBackendSettingsSheet(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Stock Summary
          FadeSlideIn(
            index: 1,
            child: Row(
              children: [
                Expanded(
                  child: StockSummaryCard(
                    label: 'Total',
                    value: provider.totalItems,
                    icon: Icons.inventory_2_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StockSummaryCard(
                    label: 'Available',
                    value: provider.availableCount,
                    color: AppColors.available,
                    icon: Icons.check_circle_rounded,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            index: 2,
            child: Row(
              children: [
                Expanded(
                  child: StockSummaryCard(
                    label: 'Low Stock',
                    value: provider.lowStockCount,
                    color: AppColors.lowStock,
                    icon: Icons.warning_amber_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StockSummaryCard(
                    label: 'Out of Stock',
                    value: provider.outOfStockCount,
                    color: AppColors.outOfStock,
                    icon: Icons.error_outline_rounded,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Quick Action (3 Aksi Utama: Add Item, Scan Struk, Log Usage)
          FadeSlideIn(
            index: 3,
            child: Row(
              children: [
                Expanded(
                  child: _HomeQuickActionCard(
                    icon: Icons.add_rounded,
                    label: 'Add Item',
                    isPrimary: true,
                    onTap: () => showItemFormSheet(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _HomeQuickActionCard(
                    icon: Icons.document_scanner_rounded,
                    label: 'Scan Receipt',
                    onTap: () => showScanReceiptSheet(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _HomeQuickActionCard(
                    icon: Icons.remove_circle_outline_rounded,
                    label: 'Log Usage',
                    accentColor: AppColors.lowStock,
                    onTap: () => showLogUsageSheet(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),

          const FadeSlideIn(index: 4, child: LowStockSection()),
          const SizedBox(height: 26),

          // Recent Activity
          FadeSlideIn(
            index: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SectionTitle('Recent Activity'),
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                          ChangeNotifierProvider<InventoryProvider>.value(
                            value: provider,
                            child: const ActivityHistoryPage(),
                          ),
                        ),
                      ),
                      child: const Text('View All'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const ActivityHistory(limit: 5),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeQuickActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isPrimary;
  final Color? accentColor;

  const _HomeQuickActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isPrimary = false,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? AppColors.primary;

    return Container(
      decoration: isPrimary
          ? BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withAlpha(60),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      )
          : AppTheme.cardDecoration(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isPrimary
                      ? Colors.white.withAlpha(35)
                      : color.withAlpha(25),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: isPrimary ? Colors.white : color,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isPrimary ? Colors.white : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}