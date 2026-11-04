import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:invoicesnap/models/company_info.dart';
import 'package:invoicesnap/models/etims.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/providers/company_provider.dart';
import 'package:invoicesnap/providers/invoice_provider.dart';
import 'package:invoicesnap/screens/profile/etims_scan_connect_screen.dart';
import 'package:invoicesnap/services/etims_service.dart';
import 'package:invoicesnap/widgets/common/drag_drop_image_picker.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _phoneController;
  late TextEditingController _companyController;
  late TextEditingController _addressController;
  late TextEditingController _kraPinController;
  late TextEditingController _branchIdController;
  late TextEditingController _deviceSerialController;
  late TextEditingController _taxpayerNameController;
  late TextEditingController _vscuUrlController;
  bool _etimsEnabled = false;
  bool _etimsSaving = false;
  bool _etimsVerifying = false;
  String _etimsEnvironment = 'sandbox';
  String _etimsIntegrationMethod = 'OSCU';
  String _etimsTaxType = 'D';
  EtimsConfiguration? _etimsConfiguration;
  String? _logoSource;
  String? _signatureSource;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final user = Provider.of<AuthProvider>(context, listen: false).user;
    final company =
        Provider.of<CompanyProvider>(context, listen: false).companyInfo;
    _nameController = TextEditingController(text: user?.fullName);
    _phoneController = TextEditingController(text: user?.phoneNumber);
    _companyController = TextEditingController(
      text: company?.companyName ?? user?.companyName,
    );
    _addressController = TextEditingController(
      text: company?.address ?? user?.address,
    );
    _logoSource = company?.logoPath ?? user?.logoPath;
    _signatureSource = company?.signaturePath ?? user?.signaturePath;
    _kraPinController = TextEditingController(text: user?.kraPin);
    _branchIdController =
        TextEditingController(text: user?.etimsBranchId ?? "00");
    _deviceSerialController =
        TextEditingController(text: user?.etimsDeviceSn ?? '');
    _taxpayerNameController = TextEditingController();
    _vscuUrlController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadStoredCompanyInfo();
      _loadEtimsConfiguration();
    });
  }

  Future<void> _loadStoredCompanyInfo() async {
    final companyProvider =
        Provider.of<CompanyProvider>(context, listen: false);
    if (companyProvider.companyInfo == null) {
      await companyProvider.loadCompanyInfo();
    }
    final stored = companyProvider.companyInfo;
    if (!mounted || stored == null) {
      return;
    }

    if (_companyController.text.trim().isEmpty) {
      _companyController.text = stored.companyName;
    }
    if (_addressController.text.trim().isEmpty) {
      _addressController.text = stored.address;
    }
    setState(() {
      _logoSource ??= stored.logoPath;
      _signatureSource ??= stored.signaturePath;
    });
  }

  Future<void> _loadEtimsConfiguration() async {
    try {
      final config = await EtimsService().getConfiguration();
      if (!mounted) return;
      setState(() {
        _etimsConfiguration = config;
        _etimsEnabled = config.enabled;
        _etimsEnvironment = config.environment;
        _etimsIntegrationMethod = config.integrationMethod;
        _etimsTaxType = config.defaultTaxType;
        _kraPinController.text = config.kraPin ?? _kraPinController.text;
        _branchIdController.text =
            config.branchId.isEmpty ? '00' : config.branchId;
        _deviceSerialController.text = config.deviceSerial ?? '';
        _taxpayerNameController.text = config.taxpayerName ?? '';
        _vscuUrlController.text = config.apiBaseUrl ?? '';
      });
    } catch (_) {
      // Configuration is optional; profile editing must continue offline.
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _companyController.dispose();
    _addressController.dispose();
    _kraPinController.dispose();
    _branchIdController.dispose();
    _deviceSerialController.dispose();
    _taxpayerNameController.dispose();
    _vscuUrlController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSaving = true;
    });

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final companyProvider =
        Provider.of<CompanyProvider>(context, listen: false);
    final fullName = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final companyName = _companyController.text.trim();
    final address = _addressController.text.trim();

    try {
      await authProvider.updateProfile({
        'full_name': fullName,
        'phone_number': phone,
        'company_name': companyName,
        'address': address,
        'logo_path': _logoSource,
        'signature_path': _signatureSource,
      });

      final updatedUser = authProvider.user;
      try {
        await companyProvider.updateCompanyInfo(
          CompanyInfo(
            logoPath: _logoSource,
            companyName: companyName,
            address: address,
            signaturePath: _signatureSource,
            email: updatedUser?.email ?? '',
            phone: phone,
          ),
        );
      } catch (error) {
        debugPrint('Could not cache the company profile locally: $error');
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated successfully!'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update profile: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _saveEtimsConfiguration() async {
    if (_etimsSaving) return;
    setState(() => _etimsSaving = true);
    try {
      final config = await EtimsService().saveConfiguration(
        enabled: _etimsEnabled,
        kraPin: _kraPinController.text.trim(),
        branchId: _branchIdController.text.trim(),
        deviceSerial: _deviceSerialController.text.trim(),
        environment: _etimsEnvironment,
        integrationMethod: _etimsIntegrationMethod,
        taxpayerName: _taxpayerNameController.text.trim().isEmpty
            ? null
            : _taxpayerNameController.text.trim(),
        apiBaseUrl: _etimsIntegrationMethod == 'VSCU' &&
                _vscuUrlController.text.trim().isNotEmpty
            ? _vscuUrlController.text.trim()
            : null,
        defaultTaxType: _etimsTaxType,
      );
      if (!mounted) return;
      setState(() {
        _etimsConfiguration = config;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            config.ready
                ? 'eTIMS is verified. Invoices can now be queued for KRA.'
                : config.connectionState == 'CONFIGURED'
                    ? 'Settings saved. Verify the device with KRA next.'
                    : 'Settings saved. Complete the required fields.',
          ),
          backgroundColor: config.ready ? Colors.green : Colors.orange,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _etimsSaving = false);
    }
  }

  Future<void> _verifyEtims() async {
    if (_etimsVerifying) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Verify with KRA?'),
        content: Text(
          _etimsEnvironment == 'production'
              ? 'This will initialize or validate the device against KRA production. '
                  'Invoicing remains available if KRA is offline.'
              : 'This will initialize or validate the device against the KRA sandbox. '
                  'Invoicing remains available if KRA is offline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('VERIFY'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _etimsVerifying = true);
    try {
      final result = await EtimsService().verifyConfiguration();
      if (!mounted) return;
      setState(() {
        _etimsConfiguration = result.configuration;
        _etimsEnabled = result.configuration.enabled;
        _etimsIntegrationMethod = result.configuration.integrationMethod;
        _etimsEnvironment = result.configuration.environment;
        _taxpayerNameController.text =
            result.configuration.taxpayerName ?? _taxpayerNameController.text;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: result.success ? Colors.green : Colors.red,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _etimsVerifying = false);
    }
  }

  Future<void> _openScanToConnect() async {
    final result = await Navigator.push<EtimsConfiguration>(
      context,
      MaterialPageRoute(
        builder: (_) => EtimsScanConnectScreen(
          initialConfiguration: _etimsConfiguration,
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _etimsConfiguration = result;
      _etimsEnabled = result.enabled;
      _etimsIntegrationMethod = result.integrationMethod;
      _etimsEnvironment = result.environment;
      _etimsTaxType = result.defaultTaxType;
      _kraPinController.text = result.kraPin ?? _kraPinController.text;
      _branchIdController.text = result.branchId;
      _deviceSerialController.text = result.deviceSerial ?? '';
      _taxpayerNameController.text = result.taxpayerName ?? '';
      _vscuUrlController.text = result.apiBaseUrl ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
          IconButton(
            tooltip: 'Save profile',
            icon: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            onPressed: _isSaving ? null : _saveProfile,
          ),
        ],
      ),
      body: Consumer<AuthProvider>(
        builder: (context, auth, _) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Personal Details',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Full Name',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person),
                    ),
                    validator: (value) => (value == null || value.isEmpty)
                        ? 'Please enter your name'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _phoneController,
                    decoration: const InputDecoration(
                      labelText: 'Phone Number',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.phone),
                    ),
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'Company Details (Optional)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _companyController,
                    decoration: const InputDecoration(
                      labelText: 'Company Name',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.business),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _addressController,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Business Address',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.location_on),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Company Logo',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 8),
                  DragDropImagePicker(
                    label: 'Tap or drop your company logo here',
                    initialImage: _logoSource,
                    height: 120,
                    onImageSelected: (source) {
                      setState(() {
                        _logoSource = source;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Company Signature',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 8),
                  DragDropImagePicker(
                    label: 'Tap or drop your signature here',
                    initialImage: _signatureSource,
                    height: 100,
                    onImageSelected: (source) {
                      setState(() {
                        _signatureSource = source;
                      });
                    },
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'Tax Compliance (eTIMS)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Optional KRA integration for this business. InvoiceSnap '
                    'continues to create, share and print invoices when eTIMS '
                    'is disabled or unavailable.',
                    style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      onPressed: _etimsSaving || _etimsVerifying
                          ? null
                          : _openScanToConnect,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('SCAN TO CONNECT eTIMS'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scan a setup QR or upload a document, review the extracted '
                    'values, then explicitly verify the device with KRA.',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable eTIMS submissions'),
                    subtitle: const Text(
                      'Invoices remain usable offline; submissions are retried in the background.',
                    ),
                    value: _etimsEnabled,
                    onChanged: (value) => setState(() => _etimsEnabled = value),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _kraPinController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Business KRA PIN',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.tag),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: TextFormField(
                          controller: _branchIdController,
                          maxLength: 2,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Branch ID',
                            border: OutlineInputBorder(),
                            hintText: "00",
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _taxpayerNameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Registered taxpayer name (optional)',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.business_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _deviceSerialController,
                    decoration: const InputDecoration(
                      labelText: 'eTIMS device serial number',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.memory),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('etims-method-$_etimsIntegrationMethod'),
                    initialValue: _etimsIntegrationMethod,
                    decoration: const InputDecoration(
                      labelText: 'Integration method',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.hub_outlined),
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
                    onChanged: (value) => setState(() {
                      _etimsIntegrationMethod = value ?? 'OSCU';
                    }),
                  ),
                  if (_etimsIntegrationMethod == 'VSCU') ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _vscuUrlController,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Local VSCU endpoint',
                        hintText: 'http://127.0.0.1:8088',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.computer_outlined),
                        helperText:
                            'Only localhost or private/LAN addresses are allowed.',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('etims-env-$_etimsEnvironment'),
                          initialValue: _etimsEnvironment,
                          decoration: const InputDecoration(
                            labelText: 'KRA environment',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.public),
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
                          onChanged: (value) => setState(
                            () => _etimsEnvironment = value ?? 'sandbox',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('etims-tax-$_etimsTaxType'),
                          initialValue: _etimsTaxType,
                          decoration: const InputDecoration(
                            labelText: 'Zero-rate default',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'D',
                              child: Text('D - Non-VAT'),
                            ),
                            DropdownMenuItem(
                              value: 'A',
                              child: Text('A - Exempt'),
                            ),
                            DropdownMenuItem(
                              value: 'C',
                              child: Text('C - 0% VAT'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _etimsTaxType = value ?? 'D'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (_etimsConfiguration?.isVerified == true
                              ? Colors.green
                              : _etimsConfiguration?.connectionState == 'ERROR'
                                  ? Colors.red
                                  : Colors.orange)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (_etimsConfiguration?.isVerified == true
                                ? Colors.green
                                : _etimsConfiguration?.connectionState ==
                                        'ERROR'
                                    ? Colors.red
                                    : Colors.orange)
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _etimsConfiguration?.stateLabel ?? 'Setup incomplete',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _etimsConfiguration?.isVerified == true
                                ? Colors.green[800]
                                : _etimsConfiguration?.connectionState ==
                                        'ERROR'
                                    ? Colors.red[800]
                                    : Colors.orange[900],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _etimsConfiguration?.lastError ??
                              (_etimsConfiguration?.isVerified == true
                                  ? 'Device credentials are stored securely and verified with KRA.'
                                  : 'eTIMS is optional. Save the details and verify before any invoice is submitted.'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (_etimsConfiguration != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _etimsConfiguration!.hasCmcKey
                                ? 'OSCU device key: stored securely'
                                : _etimsConfiguration!.hasSignKey
                                    ? 'VSCU signing key: stored securely'
                                    : 'No device credentials stored yet',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey[800],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _etimsSaving || _etimsVerifying
                              ? null
                              : _saveEtimsConfiguration,
                          icon: _etimsSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.save_outlined),
                          label: const Text('SAVE'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _etimsSaving || _etimsVerifying
                              ? null
                              : _verifyEtims,
                          icon: _etimsVerifying
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.verified_user_outlined),
                          label: const Text('VERIFY'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 40),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveProfile,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).primaryColor,
                        foregroundColor: Colors.white,
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('SAVE PROFILE'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: () => _showLogoutConfirmation(context),
                      icon: const Icon(Icons.logout_rounded, color: Colors.red),
                      label: const Text(
                        'LOGOUT',
                        style: TextStyle(
                            color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.red, width: 1.5),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showLogoutConfirmation(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Logout'),
        content: const Text('Are you sure you want to log out of InvoiceSnap?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context); // Close dialog
              final authProvider =
                  Provider.of<AuthProvider>(context, listen: false);
              final invoiceProvider =
                  Provider.of<InvoiceProvider>(context, listen: false);
              final companyProvider =
                  Provider.of<CompanyProvider>(context, listen: false);
              await authProvider.logout();
              invoiceProvider.clear();
              companyProvider.clear();
              // AuthWrapper will automatically show LoginScreen
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('LOGOUT', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
