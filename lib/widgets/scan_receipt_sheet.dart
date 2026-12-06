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
  // status UI: 'idle' (pilih sumber foto), 'scanning' (loading AI), 'result' (hasil ekstrak)
  String _step = 'idle';

  // dummy hasil ekstrak, biar muncul aja di UI, nanti apus aja kalo udah sinkron database
  final _detectedItems = [
  {'name': 'Beras Pandan Wangi', 'qty': 5.0, 'unit': 'kg', 'category': 'Grains & Staples', 'selected': true},
  {'name': 'Minyak Goreng 2L', 'qty': 1.0, 'unit': 'pouch', 'category': 'Cooking Essentials', 'selected': true},
  {'name': 'Sabun Cuci Piring', 'qty': 2.0, 'unit': 'pouch', 'category': 'Cleaning Supplies', 'selected': true},
  {'name': 'Telur Ayam Negeri', 'qty': 1.0, 'unit': 'tray', 'category': 'Protein & Eggs', 'selected': true},
  ];

  Future<void> _simulateScan() async {
    setState(() => _step = 'scanning');
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _step = 'result');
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
            // Drag Handle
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
                  child: const Icon(
                    Icons.document_scanner_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan Receipt',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'AI automatically reads the shopping list',
                        style: TextStyle(fontSize: 13, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            if (_step == 'idle') ...[
              Row(
                children: [
                  Expanded(
                    child: _SourceOptionCard(
                      icon: Icons.camera_alt_rounded,
                      title: 'Take a Photo',
                      subtitle: 'Camera',
                      onTap: _simulateScan,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SourceOptionCard(
                      icon: Icons.photo_library_rounded,
                      title: 'Choose from Gallery',
                      subtitle: 'Receipt photo saved',
                      onTap: _simulateScan,
                    ),
                  ),
                ],
              ),
            ] else if (_step == 'scanning') ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 14),
                      Text(
                        'Reading & Grouping Receipt Items...',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_detectedItems.length} items detected',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _step = 'idle'),
                    child: const Text('rescan'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _detectedItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _detectedItems[index];
                    return Container(
                      decoration: AppTheme.cardDecoration(),
                      child: CheckboxListTile(
                        value: item['selected'] as bool,
                        onChanged: (val) =>
                            setState(() => item['selected'] = val ?? false),
                        title: Text(
                          item['name'] as String,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${item['qty']} ${item['unit']} • ${item['category']}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: 'Add to stock',
                  icon: Icons.check_rounded,
                  onPressed: () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Item added!'),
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