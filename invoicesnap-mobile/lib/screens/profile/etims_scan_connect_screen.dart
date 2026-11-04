import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:invoicesnap/models/etims.dart';
import 'package:invoicesnap/services/etims_ocr_service.dart';
import 'package:invoicesnap/services/etims_service.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class EtimsScanConnectScreen extends StatefulWidget {
  final EtimsConfiguration? initialConfiguration;

  const EtimsScanConnectScreen({
    super.key,
    this.initialConfiguration,
  });

  @override
  State<EtimsScanConnectScreen> createState() => _EtimsScanConnectScreenState();
}

class _EtimsScanConnectScreenState extends State<EtimsScanConnectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scannerController = MobileScannerController();
  final _service = EtimsService();

  late final TextEditingController _pinController;
  late final TextEditingController _nameController;
  late final TextEditingController _branchController;
  late final TextEditingController _serialController;
  late final TextEditingController _vscuUrlController;

  late String _environment;
  late String _integrationMethod;
  late String _taxType;
  late EtimsConfiguration? _configuration;

  bool _scannerRunning = false;
  bool _scanning = false;
  bool _busy = false;
  bool _confirmed = false;
  bool _productionConfirmed = false;
  List<String> _warnings = const [];
  Map<String, String> _extraFields = const {};
  String? _scanSource;

  @override
  void initState() {
    super.initState();
    final config = widget.initialConfiguration;
    _configuration = config;
    _pinController = TextEditingController(text: config?.kraPin ?? '');
    _nameController = TextEditingController(text: config?.taxpayerName ?? '');
    _branchController = TextEditingController(text: config?.branchId ?? '00');
    _serialController = TextEditingController(text: config?.deviceSerial ?? '');
    _vscuUrlController = TextEditingController(text: config?.apiBaseUrl ?? '');
    _environment = config?.environment ?? 'sandbox';
    _integrationMethod = config?.integrationMethod ?? 'OSCU';
    _taxType = config?.defaultTaxType ?? 'D';
  }

  @override
  void dispose() {
    _scannerController.dispose();
    _pinController.dispose();
    _nameController.dispose();
    _branchController.dispose();
    _serialController.dispose();
    _vscuUrlController.dispose();
    super.dispose();
  }

  Future<void> _toggleScanner() async {
    if (_scannerRunning) {
      await _scannerController.stop();
      if (mounted) setState(() => _scannerRunning = false);
      return;
    }
    setState(() => _scannerRunning = true);
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_scanning || capture.barcodes.isEmpty) return;
    final value = capture.barcodes.first.rawValue;
    if (value == null || value.trim().isEmpty) return;
    setState(() => _scanning = true);
    if (_scannerRunning) {
      await _scannerController.stop();
      if (mounted) setState(() => _scannerRunning = false);
    }
    await _applyScanText(value, source: 'QR/barcode');
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _applyScanText(String text, {required String source}) async {
    setState(() => _busy = true);
    try {
      final result = await _service.extractScanText(text, source: source);
      if (!mounted) return;
      _applyResult(result, source: source);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyResult(EtimsScanResult result, {required String source}) {
    final fields = result.fields;
    setState(() {
      _scanSource = source;
      _warnings = result.warnings;
      _extraFields = {
        if (fields['device_id'] != null) 'Device ID': fields['device_id']!,
        if (fields['sdc_id'] != null) 'SDC ID': fields['sdc_id']!,
        if (fields['mrc_no'] != null) 'MRC number': fields['mrc_no']!,
      };
      if (fields['kra_pin']?.isNotEmpty == true) {
        _pinController.text = fields['kra_pin']!;
      }
      if (fields['taxpayer_name']?.isNotEmpty == true) {
        _nameController.text = fields['taxpayer_name']!;
      }
      if (fields['branch_id']?.isNotEmpty == true) {
        _branchController.text = fields['branch_id']!;
      }
      if (fields['device_serial']?.isNotEmpty == true) {
        _serialController.text = fields['device_serial']!;
      }
      _confirmed = false;
    });
    final message = result.invoiceQrDetected
        ? 'This is an invoice verification QR, not an eTIMS device registration.'
        : 'Scan extracted. Review every value before connecting.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            result.invoiceQrDetected ? Colors.orange : Colors.green,
      ),
    );
  }

  Future<void> _uploadFile() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose an image'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Choose a document (PDF/TXT/JSON)'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    try {
      if (source == 'gallery') {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          imageQuality: 92,
          maxWidth: 2200,
        );
        if (picked == null) return;
        await _extractImage(picked);
      } else {
        final file = await file_selector.openFile(
          acceptedTypeGroups: const [
            file_selector.XTypeGroup(
              label: 'eTIMS documents',
              extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'txt', 'json'],
            ),
          ],
        );
        if (file == null) return;
        final lower = file.name.toLowerCase();
        if (lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp')) {
          await _extractImage(file);
        } else {
          await _extractDocument(file, source: 'document');
        }
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _extractImage(XFile file) async {
    setState(() => _busy = true);
    try {
      String text = '';
      try {
        text = await EtimsOcrService.extractText(file.path);
      } on UnsupportedError {
        text = '';
      }
      if (text.trim().isNotEmpty) {
        await _applyScanText(text, source: 'image OCR');
      } else {
        await _extractDocument(file, source: 'image OCR');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _extractDocument(XFile file, {required String source}) async {
    setState(() => _busy = true);
    try {
      final Uint8List bytes = await file.readAsBytes();
      final result = await _service.extractScanDocument(
        filename: file.name,
        bytes: bytes,
      );
      if (!mounted) return;
      _applyResult(result, source: source);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    if (!_confirmed) {
      _showMessage(
        'Confirm that these details belong to this business before connecting.',
        isError: true,
      );
      return;
    }
    if (_environment == 'production' && !_productionConfirmed) {
      _showMessage(
        'Confirm that you intend to verify this device against KRA production.',
        isError: true,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      var config = await _service.saveConfiguration(
        enabled: true,
        kraPin: _pinController.text.trim().toUpperCase(),
        branchId: _branchController.text.trim(),
        deviceSerial: _serialController.text.trim(),
        environment: _environment,
        integrationMethod: _integrationMethod,
        taxpayerName: _nameController.text.trim().isEmpty
            ? null
            : _nameController.text.trim(),
        apiBaseUrl: _integrationMethod == 'VSCU' &&
                _vscuUrlController.text.trim().isNotEmpty
            ? _vscuUrlController.text.trim()
            : null,
        defaultTaxType: _taxType,
      );
      final verification = await _service.verifyConfiguration();
      config = verification.configuration;
      if (!mounted) return;
      setState(() => _configuration = config);
      if (verification.success && config.isVerified) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('eTIMS device connected and verified with KRA.'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, config);
      } else {
        _showMessage(verification.message, isError: true);
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(Object error) {
    _showMessage(
      error.toString().replaceFirst('Exception: ', ''),
      isError: true,
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  String? _validatePin(String? value) {
    final pin = (value ?? '').trim().toUpperCase();
    if (pin.isEmpty) return 'Enter the business KRA PIN';
    if (!RegExp(r'^[A-Z][0-9]{9}[A-Z]$').hasMatch(pin)) {
      return 'Use the format A123456789Z';
    }
    return null;
  }

  String? _validateSerial(String? value) {
    final serial = (value ?? '').trim();
    if (serial.isEmpty) return 'Enter the eTIMS device serial number';
    if (serial.length < 2 || serial.length > 100) {
      return 'Serial must be 2-100 characters';
    }
    if (!RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(serial)) {
      return 'Use letters, digits, dots, colons, underscores or hyphens';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isProduction = _environment == 'production';
    return Scaffold(
      appBar: AppBar(title: const Text('Scan to Connect eTIMS')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _stepHeader(theme),
              const SizedBox(height: 16),
              if (_scannerRunning)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 280,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(onDetect: _onDetect),
                        IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 210,
                              height: 210,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.5,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_scannerRunning) const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _toggleScanner,
                      icon: Icon(
                        _scannerRunning
                            ? Icons.stop_circle_outlined
                            : Icons.qr_code_scanner,
                      ),
                      label: Text(
                        _scannerRunning ? 'STOP CAMERA' : 'SCAN QR / BARCODE',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _uploadFile,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('UPLOAD'),
                    ),
                  ),
                ],
              ),
              if (_scanning || _busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 20),
              if (_warnings.isNotEmpty) _warningCard(),
              if (_extraFields.isNotEmpty) _extraDetailsCard(),
              const SizedBox(height: 16),
              Text(
                'Review before connecting',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Missing values must be entered manually. InvoiceSnap never '
                'invents device details from a scan.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _pinController,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: const InputDecoration(
                  labelText: 'Business KRA PIN',
                  hintText: 'A123456789Z',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: _validatePin,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Business name (optional, confirmed by KRA)',
                  prefixIcon: Icon(Icons.business_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _branchController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Branch ID',
                        hintText: '00',
                        prefixIcon: Icon(Icons.account_tree_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          RegExp(r'^[0-9]{2}$').hasMatch((value ?? '').trim())
                              ? null
                              : 'Use two digits',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _serialController,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[A-Za-z0-9._:-]'),
                        ),
                        LengthLimitingTextInputFormatter(100),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Device serial number',
                        prefixIcon: Icon(Icons.memory_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: _validateSerial,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _integrationMethod,
                decoration: const InputDecoration(
                  labelText: 'Integration method',
                  prefixIcon: Icon(Icons.hub_outlined),
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'OSCU',
                    child: Text('OSCU - KRA hosted API'),
                  ),
                  DropdownMenuItem(
                    value: 'VSCU',
                    child: Text('VSCU - local KRA application'),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(
                          () => _integrationMethod = value ?? 'OSCU',
                        ),
              ),
              if (_integrationMethod == 'VSCU') ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _vscuUrlController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Local VSCU endpoint',
                    hintText: 'http://127.0.0.1:8088',
                    prefixIcon: Icon(Icons.computer_outlined),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = (value ?? '').trim();
                    if (text.isEmpty) return 'Enter the local VSCU endpoint';
                    if (!text.startsWith('http://') &&
                        !text.startsWith('https://')) {
                      return 'Use an http:// or https:// local URL';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _environment,
                      decoration: const InputDecoration(
                        labelText: 'KRA environment',
                        prefixIcon: Icon(Icons.public_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'sandbox',
                          child: Text('Sandbox'),
                        ),
                        DropdownMenuItem(
                          value: 'production',
                          child: Text('Production'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                                _environment = value ?? 'sandbox';
                                _productionConfirmed = false;
                              }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _taxType,
                      decoration: const InputDecoration(
                        labelText: 'Zero-rate default',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'D', child: Text('D - Non-VAT')),
                        DropdownMenuItem(value: 'A', child: Text('A - Exempt')),
                        DropdownMenuItem(value: 'C', child: Text('C - 0%')),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _taxType = value ?? 'D'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.blue.shade100),
                ),
                child: CheckboxListTile(
                  value: _confirmed,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _confirmed = value == true),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'I confirm these details belong to this business and I '
                    'want InvoiceSnap to verify the device with KRA.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ),
              if (isProduction) ...[
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: CheckboxListTile(
                    value: _productionConfirmed,
                    onChanged: _busy
                        ? null
                        : (value) => setState(
                              () => _productionConfirmed = value == true,
                            ),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'I understand this verifies against KRA production. '
                      'Scanning does not activate production by itself.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _connect,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.verified_user_outlined),
                  label: Text(
                    _busy
                        ? 'VERIFYING WITH KRA...'
                        : isProduction
                            ? 'CONNECT PRODUCTION DEVICE'
                            : 'VERIFY & CONNECT DEVICE',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              if (_configuration != null) ...[
                const SizedBox(height: 8),
                Text(
                  _configuration!.stateLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _configuration!.isVerified
                        ? Colors.green.shade800
                        : Colors.grey.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepHeader(ThemeData theme) {
    const steps = [
      'Scan',
      'Extract',
      'Review',
      'Confirm',
      'Verify',
      'Connected'
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.colorScheme.primary, theme.colorScheme.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Scan your eTIMS setup',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 19,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Use a supported setup QR, or upload a document/image. A KRA '
            'invoice QR is not device authorization.',
            style: TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final step in steps)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    step,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
            ],
          ),
          if (_scanSource != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white, size: 16),
                const SizedBox(width: 6),
                Text(
                  'Source: $_scanSource',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _warningCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, color: Colors.orange.shade800),
              const SizedBox(width: 8),
              const Text(
                'Review notes',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final warning in _warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $warning', style: const TextStyle(fontSize: 12.5)),
            ),
        ],
      ),
    );
  }

  Widget _extraDetailsCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Device information found (confirmed during KRA verification)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          for (final entry in _extraFields.entries)
            Text(
              '${entry.key}: ${entry.value}',
              style: const TextStyle(fontSize: 12.5),
            ),
        ],
      ),
    );
  }
}
