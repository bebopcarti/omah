import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'camera_and_backend.dart';
import 'gradient_widgets.dart';

void showScanReceiptSheet(
  BuildContext context, {
  bool autoLaunchCamera = false,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ScanReceiptSheet(autoLaunchCamera: autoLaunchCamera),
  );
}

class _ScanReceiptSheet extends StatefulWidget {
  final bool autoLaunchCamera;

  const _ScanReceiptSheet({this.autoLaunchCamera = false});

  @override
  State<_ScanReceiptSheet> createState() => _ScanReceiptSheetState();
}

class _ScanReceiptSheetState extends State<_ScanReceiptSheet> {
  final ImagePicker _picker = ImagePicker();
  final NumberFormat _idrFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  // 'idle' | 'scanning' | 'confirm' | 'error'
  String _step = 'idle';
  bool _isSaving = false;
  bool _aiEnriched = false;
  DateTime? _purchaseDate;
  String? _errorMessage;
  List<ScannedReceiptItemDraft> _detectedItems = [];

  @override
  void initState() {
    super.initState();
    if (widget.autoLaunchCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _captureWithConfiguredCamera();
      });
    }
  }

  Future<void> _scanBytes(Uint8List bytes, String fileName) async {
    setState(() {
      _step = 'scanning';
      _errorMessage = null;
    });

    try {
      final provider = context.read<InventoryProvider>();
      final result = await provider.scanReceiptImage(
        bytes,
        fileName: fileName.trim().isNotEmpty ? fileName.trim() : 'receipt.jpg',
      );
      if (!mounted) return;
      setState(() {
        _purchaseDate = result.purchaseDate;
        _aiEnriched = result.aiEnriched;
        _detectedItems = result.items;
        _step = 'confirm';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _step = 'error';
      });
    }
  }

  Future<void> _captureWithConfiguredCamera() async {
    final provider = context.read<InventoryProvider>();
    if (provider.cameras.isEmpty) {
      await provider.refreshCameras();
    }
    if (!mounted) return;

    final selectedCam = provider.selectedCamera;
    if (selectedCam == null) {
      // Fallback to system ImagePicker if camera plugin found no device
      await _pickFromGalleryOrFallback(ImageSource.camera);
      return;
    }

    final photo = await Navigator.of(context).push<CapturedPhoto>(
      MaterialPageRoute(
        builder: (_) => TakePictureScreen(
          camera: selectedCam,
          allCameras: provider.cameras,
        ),
      ),
    );
    if (photo == null || !mounted) return;
    await _scanBytes(photo.bytes, photo.fileName);
  }

  Future<void> _pickFromGalleryOrFallback(ImageSource source) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1800,
    );
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    await _scanBytes(
      bytes,
      picked.name.isNotEmpty ? picked.name : 'receipt.jpg',
    );
  }

  Future<void> _pickExpiryDate(ScannedReceiptItemDraft item) async {
    final now = DateTime.now();
    final initial = item.expiryDate != null && item.expiryDate!.isAfter(now)
        ? item.expiryDate!
        : now.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 5)),
    );
    if (picked != null && mounted) {
      setState(() => item.expiryDate = picked);
    }
  }

  Future<void> _confirmAndSave() async {
    final selected = _detectedItems.where((e) => e.selected).toList();
    if (selected.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final provider = context.read<InventoryProvider>();
      await provider.confirmScannedReceipt(
        purchaseDate: _purchaseDate,
        selectedItems: selected,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${selected.length} receipt item(s) & batches saved to inventory!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save receipt: $e')),
      );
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
                        _step == 'confirm' ? 'Confirm Receipt' : 'Scan Receipt',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _step == 'confirm'
                            ? (_aiEnriched
                                ? 'AI normalized items & estimated expiry'
                                : 'OCR extracted items (check details)')
                            : 'RapidOCR + Gemini extracts your shopping items',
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

            // STEP 1: CHOOSE CAMERA / GALLERY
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
                      'Supports supermarket & grocery receipts',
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
                      subtitle: 'Live camera',
                      onTap: _captureWithConfiguredCamera,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SourceOptionCard(
                      icon: Icons.photo_library_rounded,
                      title: 'Choose from gallery',
                      subtitle: 'Saved photo',
                      onTap: () =>
                          _pickFromGalleryOrFallback(ImageSource.gallery),
                    ),
                  ),
                ],
              ),
            ]

            // STEP 2: SCANNING
            else if (_step == 'scanning') ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text(
                        'Reading & Grouping Items...',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Running RapidOCR & Gemini shelf-life estimation',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ]

            // STEP ERROR
            else if (_step == 'error') ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.outOfStock.withAlpha(24),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.outOfStock.withAlpha(90),
                  ),
                ),
                child: Text(
                  _errorMessage ?? 'Receipt scan failed.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.outOfStock,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        showBackendSettingsSheet(context);
                      },
                      icon: const Icon(Icons.dns_rounded, size: 18),
                      label: const Text('Server URL'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: 'Try Again',
                      icon: Icons.refresh_rounded,
                      onPressed: () => setState(() => _step = 'idle'),
                    ),
                  ),
                ],
              ),
            ]

            // STEP 3: CONFIRMATION
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$selectedCount of ${_detectedItems.length} items selected',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        if (_purchaseDate != null)
                          Text(
                            'Purchase date: ${DateFormat('dd MMM yyyy').format(_purchaseDate!)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.text.withAlpha(150),
                            ),
                          ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed:
                        _isSaving ? null : () => setState(() => _step = 'idle'),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Rescan'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_detectedItems.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.cardDecoration(),
                  child: const Text(
                    'No receipt items were detected. Please try a clearer photo.',
                    style: TextStyle(fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _detectedItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = _detectedItems[index];
                      final showDetectedSub = item.detectedName.isNotEmpty &&
                          item.detectedName.toLowerCase() !=
                              item.name.toLowerCase();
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
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: (item.itemId != null
                                                    ? AppColors.available
                                                    : AppColors.primary)
                                                .withAlpha(24),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            item.itemId != null
                                                ? 'Matched'
                                                : 'New',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: item.itemId != null
                                                  ? AppColors.available
                                                  : AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (showDetectedSub) ...[
                                      const SizedBox(height: 1),
                                      Text(
                                        'OCR: ${item.detectedName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AppColors.text.withAlpha(130),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 2),
                                    Text(
                                      item.price != null
                                          ? '${item.category} • ${_idrFormat.format(item.price)}'
                                          : item.category,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.text.withAlpha(150),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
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
                                                  if (item.quantity > 1) {
                                                    setState(
                                                      () => item.quantity -= 1,
                                                    );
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
                                                  '${StockService.formatQuantity(item.quantity)} ${item.unit}',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                              InkWell(
                                                onTap: () => setState(
                                                  () => item.quantity += 1,
                                                ),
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
                                        InkWell(
                                          onTap: () => _pickExpiryDate(item),
                                          borderRadius:
                                              BorderRadius.circular(10),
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
                  label: _isSaving
                      ? 'Saving...'
                      : 'Confirm & Save ($selectedCount Item)',
                  icon: Icons.check_circle_outline_rounded,
                  onPressed:
                      selectedCount == 0 || _isSaving ? null : _confirmAndSave,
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
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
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
