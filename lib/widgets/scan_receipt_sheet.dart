import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'gradient_widgets.dart';

void showScanReceiptSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ScanReceiptSheet(),
  );
}

class _ScanReceiptSheet extends StatefulWidget {
  const _ScanReceiptSheet();

  @override
  State<_ScanReceiptSheet> createState() => _ScanReceiptSheetState();
}

class _ScanReceiptSheetState extends State<_ScanReceiptSheet> {
  // status UI: 'idle' (pilih kamera/galeri), 'scanning' (loading AI), 'confirm' (konfirmasi hasil)
  String _step = 'idle';

  final List<_ScannedItem> _detectedItems = [
    _ScannedItem(
      name: 'Beras Pandan Wangi',
      qty: 5,
      unit: 'kg',
      category: 'Grains & Staples',
      expiryDate: DateTime.now().add(const Duration(days: 90)),
    ),
    _ScannedItem(
      name: 'Minyak Goreng 2L',
      qty: 1,
      unit: 'pouch',
      category: 'Cooking Essentials',
      expiryDate: DateTime.now().add(const Duration(days: 180)),
    ),
    _ScannedItem(
      name: 'Susu UHT Full Cream',
      qty: 2,
      unit: 'carton',
      category: 'Dairy & Beverages',
      expiryDate: DateTime.now().add(const Duration(days: 14)),
    ),
    _ScannedItem(
      name: 'Telur Ayam Negeri',
      qty: 1,
      unit: 'tray',
      category: 'Protein & Eggs',
      expiryDate: DateTime.now().add(const Duration(days: 10)),
    ),
  ];

  Future<void> _simulateScan() async {
    setState(() => _step = 'scanning');
    await Future.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _step = 'confirm');
  }

  Future<void> _pickExpiryDate(_ScannedItem item) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: item.expiryDate ?? DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => item.expiryDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedCount = _detectedItems.where((e) => e.selected).length;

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

            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _step == 'confirm'
                        ? Icons.fact_check_rounded
                        : Icons.document_scanner_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _step == 'confirm'
                            ? 'Confirmation recipt'
                            : 'Scan Receipt',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _step == 'confirm'
                            ? 'Check quantity & estimated expiration'
                            : 'AI automatically extracts the shopping list',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.text.withAlpha(160),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // STEP 1: RECEIPT SCANNER (pilih kamera / galeri)
            if (_step == 'idle') ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.primary.withAlpha(15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.primary.withAlpha(60),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 40,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Ensure the item name and quantity are clearly visible',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Support any type of receipt',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.text.withAlpha(150),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: _SourceOptionCard(
                      icon: Icons.camera_alt_rounded,
                      title: 'Take a photo',
                      subtitle: 'Camera',
                      onTap: _simulateScan,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SourceOptionCard(
                      icon: Icons.photo_library_rounded,
                      title: 'Choose from gallery',
                      subtitle: 'Photo saved',
                      onTap: _simulateScan,
                    ),
                  ),
                ],
              ),
            ]

            // STEP 2: LOADING AI OCR
            else if (_step == 'scanning') ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text(
                        'Reading & Grouping Item...',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Detecting units and estimating shelf life',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ]

            // STEP 3: RECEIPT CONFIRMATION
            else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$selectedCount out of ${_detectedItems.length} item selected',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => _step = 'idle'),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Rescan'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 310),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _detectedItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = _detectedItems[index];
                      return Opacity(
                        opacity: item.selected ? 1.0 : 0.5,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
                          decoration: AppTheme.cardDecoration(),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                value: item.selected,
                                onChanged: (val) => setState(
                                      () => item.selected = val ?? false,
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 6),
                                    Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.category,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.text.withAlpha(150),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    // kontrol qty & tanggal expiry
                                    Row(
                                      mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                      children: [
                                        // qty (- / +)
                                        Container(
                                          decoration: BoxDecoration(
                                            color: AppColors.background,
                                            borderRadius:
                                            BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              InkWell(
                                                onTap: () {
                                                  if (item.qty > 1) {
                                                    setState(() => item.qty -= 1);
                                                  }
                                                },
                                                child: const Padding(
                                                  padding: EdgeInsets.all(6),
                                                  child: Icon(
                                                    Icons.remove_rounded,
                                                    size: 16,
                                                  ),
                                                ),
                                              ),
                                              Padding(
                                                padding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                ),
                                                child: Text(
                                                  '${item.qty.toStringAsFixed(0)} ${item.unit}',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                              InkWell(
                                                onTap: () =>
                                                    setState(() => item.qty += 1),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(6),
                                                  child: Icon(
                                                    Icons.add_rounded,
                                                    size: 16,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // tombol pilih tanggal kadaluwarsa
                                        InkWell(
                                          onTap: () => _pickExpiryDate(item),
                                          borderRadius: BorderRadius.circular(10),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.lowStock
                                                  .withAlpha(28),
                                              borderRadius:
                                              BorderRadius.circular(10),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.event_rounded,
                                                  size: 13,
                                                  color: AppColors.lowStock,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  item.expiryDate != null
                                                      ? 'Exp ${item.expiryDate!.day}/${item.expiryDate!.month}/${item.expiryDate!.year.toString().substring(2)}'
                                                      : 'Set Exp',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.lowStock,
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
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: 'Confirm & Save ($selectedCount Item)',
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: selectedCount == 0
                        ? null
                        : () {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '$selectedCount item & batch with expiration dates added!',
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _SourceOptionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SourceOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppTheme.cardDecoration(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          child: Column(
            children: [
              Icon(icon, size: 32, color: AppColors.primary),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.text.withAlpha(150),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannedItem {
  final String name;
  double qty;
  final String unit;
  final String category;
  DateTime? expiryDate;
  bool selected;

  _ScannedItem({
    required this.name,
    required this.qty,
    required this.unit,
    required this.category,
    this.expiryDate,
    this.selected = true,
  });
}