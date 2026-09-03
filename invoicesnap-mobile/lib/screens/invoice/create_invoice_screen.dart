import 'dart:async';
import 'dart:io'; // Added for File class
import 'package:flutter/material.dart';
import 'package:invoicesnap/core/app_colors.dart';
import 'package:invoicesnap/core/api_config.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:invoicesnap/models/currency.dart';
import 'package:invoicesnap/models/invoice.dart';
import 'package:invoicesnap/models/invoice_item.dart';
import 'package:invoicesnap/models/invoice_status.dart';
import 'package:invoicesnap/providers/invoice_provider.dart';
import 'package:invoicesnap/providers/auth_provider.dart';
import 'package:invoicesnap/services/currency_service.dart';
import 'package:invoicesnap/services/etims_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart'; // Added
import 'package:invoicesnap/services/notification_service.dart';
import 'package:invoicesnap/services/invoice_sharing_service.dart';
import 'package:invoicesnap/services/offline_queue_service.dart';
import 'package:invoicesnap/utils/currency_converter.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoicesnap/widgets/common/custom_button.dart';
import 'package:invoicesnap/widgets/invoice/invoice_item_form.dart';
import 'package:invoicesnap/widgets/common/drag_drop_image_picker.dart';
import 'package:invoicesnap/services/search_history_service.dart';

class CreateInvoiceScreen extends StatefulWidget {
  final Invoice? editingInvoice;
  const CreateInvoiceScreen({super.key, this.editingInvoice});

  @override
  CreateInvoiceScreenState createState() => CreateInvoiceScreenState();
}

class CreateInvoiceScreenState extends State<CreateInvoiceScreen> {
  final _formKey = GlobalKey<FormBuilderState>();
  final _clientNameController = TextEditingController();
  final _clientEmailController = TextEditingController();
  final _clientPhoneController = TextEditingController();
  final _clientAddressController = TextEditingController();
  final _notesController = TextEditingController();
  final _dueDateController = TextEditingController();

  // Company information controllers
  final _businessNameController = TextEditingController();
  final _businessEmailController = TextEditingController();
  final _businessPhoneController = TextEditingController();
  final _businessAddressController = TextEditingController();

  Currency _selectedCurrency = CurrencyService.currencies.first;
  final List<InvoiceItem> _items = [
    InvoiceItem(description: '', quantity: 1, price: 0.0)
  ];
  double _subtotal = 0.0;
  double _taxRate = 0.0;
  double _taxAmount = 0.0;
  double _total = 0.0;
  bool _isLoading = false;
  DateTime? _dueDate;

  // Company logo and signature
  File? _businessLogo;
  File? _businessSignature;
  File? _businessAddressImage;

  @override
  void initState() {
    super.initState();
    // Pre-fill company information from user profile if available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.editingInvoice != null) {
        _prefillForEditing();
      } else {
        final user = Provider.of<AuthProvider>(context, listen: false).user;
        if (user != null) {
          _businessNameController.text = user.companyName ?? user.fullName;
          _businessEmailController.text = user.email;
          _businessPhoneController.text = user.phoneNumber;
          _businessAddressController.text = user.address ?? '';
        }
      }
    });
  }

  void _prefillForEditing() {
    final inv = widget.editingInvoice!;
    _clientNameController.text = inv.clientName;
    _clientEmailController.text = inv.clientEmail;
    _clientPhoneController.text = inv.clientPhone;
    _clientAddressController.text = inv.clientAddress;
    _notesController.text = inv.notes;
    _dueDate = inv.dueDate;
    _dueDateController.text = DateFormat('dd/MM/yyyy').format(inv.dueDate);

    _businessNameController.text = inv.businessName;
    _businessEmailController.text = inv.businessEmail;
    _businessPhoneController.text = inv.businessPhone;
    _businessAddressController.text = inv.businessAddress;

    if (inv.businessLogoUrl != null &&
        !inv.businessLogoUrl!.startsWith('http')) {
      _businessLogo = File(inv.businessLogoUrl!);
    }
    if (inv.businessSignatureUrl != null &&
        !inv.businessSignatureUrl!.startsWith('http')) {
      _businessSignature = File(inv.businessSignatureUrl!);
    }
    if (inv.businessAddressImageUrl != null) {
      _businessAddressImage = File(inv.businessAddressImageUrl!);
    }

    _selectedCurrency = CurrencyService.currencies.firstWhere(
      (c) => c.code == inv.currency,
      orElse: () => CurrencyService.currencies.first,
    );

    _items.clear();
    _items.addAll(inv.items);
    _taxRate = inv.taxRate;
    _calculateTotal();
  }

  @override
  void dispose() {
    _clientNameController.dispose();
    _clientEmailController.dispose();
    _clientPhoneController.dispose();
    _clientAddressController.dispose();
    _notesController.dispose();
    _dueDateController.dispose();
    _businessNameController.dispose();
    _businessEmailController.dispose();
    _businessPhoneController.dispose();
    _businessAddressController.dispose();
    super.dispose();
  }

  void _calculateTotal() {
    _subtotal =
        _items.fold(0.0, (sum, item) => sum + (item.quantity * item.price));
    _taxAmount = _subtotal * (_taxRate / 100);
    _total = _subtotal + _taxAmount;
    setState(() {});
  }

  void _addItem() {
    setState(() {
      _items.add(InvoiceItem(description: '', quantity: 1, price: 0.0));
    });
  }

  void _removeItem(int index) {
    if (_items.length > 1) {
      setState(() {
        _items.removeAt(index);
        _calculateTotal();
      });
    }
  }

  void _updateItem(int index, InvoiceItem item) {
    setState(() {
      _items[index] = item;
      _calculateTotal();
    });
  }

  Future<void> _selectDueDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      setState(() {
        _dueDate = picked;
        _dueDateController.text = DateFormat('dd/MM/yyyy').format(picked);
      });
    }
  }

  Future<void> _saveInvoice() async {
    if (!_formKey.currentState!.validate()) return;

    // Capture providers before async gaps
    final invoiceProvider =
        Provider.of<InvoiceProvider>(context, listen: false);

    setState(() => _isLoading = true);

    try {
      // Validate items
      if (_items.any((item) => item.description.isEmpty || item.price <= 0)) {
        throw Exception('Please check item details.');
      }

      if (_dueDate == null) {
        throw Exception('Due date is required.');
      }

      final user = Provider.of<AuthProvider>(context, listen: false).user;
      if (user == null) throw Exception('Please log in first.');

      // Validate company information (with fallbacks)
      final String finalBusinessName = _businessNameController.text.isNotEmpty
          ? _businessNameController.text
          : user.companyName ?? user.fullName;
      final String finalBusinessEmail = _businessEmailController.text.isNotEmpty
          ? _businessEmailController.text
          : user.email;
      final String finalBusinessPhone = _businessPhoneController.text.isNotEmpty
          ? _businessPhoneController.text
          : user.phoneNumber;
      final String finalBusinessAddress =
          _businessAddressController.text.isNotEmpty
              ? _businessAddressController.text
              : user.address ?? '';

      if (finalBusinessName.isEmpty ||
          finalBusinessEmail.isEmpty ||
          finalBusinessPhone.isEmpty ||
          (finalBusinessAddress.isEmpty && _businessAddressImage == null)) {
        throw Exception('Company information is incomplete.');
      }

      final String? finalBusinessLogo = _businessLogo?.path ?? user.logoPath;
      final String? finalBusinessSignature =
          _businessSignature?.path ?? user.signaturePath;

      // --- REAL eTIMS SIGNING ---
      String? etimsSignature;
      String? etimsCuNumber;
      String? etimsQrCode;
      String etimsStatus = 'pending';

      if (user.etimsVscuKey != null && user.etimsVscuKey!.isNotEmpty) {
        debugPrint('--- INITIATING REAL eTIMS SIGNING ---');
        try {
          final etimsService = EtimsService();
          final signingResult = await etimsService.submitInvoice({
            'invoice_number': 'INV-${DateTime.now().millisecondsSinceEpoch}',
            'client_name': _clientNameController.text,
            'total': _total,
            'tax_amount': _taxAmount,
            'items': _items.map((i) => i.toJson()).toList(),
          });

          if (signingResult['status'] == 'SUCCESS') {
            etimsSignature = signingResult['signature'];
            etimsCuNumber = signingResult['cu_number'];
            etimsQrCode = signingResult['qr_code'];
            etimsStatus = 'signed';
            debugPrint('eTIMS Signed Successfully: $etimsCuNumber');
          }
        } catch (e) {
          debugPrint('eTIMS Signing Error: $e');
        }
      }

      final invoice = Invoice(
        id: widget.editingInvoice?.id ?? '', // Use existing ID if editing
        invoiceNumber: widget.editingInvoice?.invoiceNumber ??
            'INV-${DateTime.now().millisecondsSinceEpoch}',
        createdAt: widget.editingInvoice?.createdAt ?? DateTime.now(),
        dueDate: _dueDate!,
        status: widget.editingInvoice?.status ?? InvoiceStatus.draft,
        clientName: _clientNameController.text,
        clientEmail: _clientEmailController.text,
        clientPhone: _clientPhoneController.text,
        clientAddress: _clientAddressController.text,
        items: List.from(_items),
        subtotal: _subtotal,
        taxRate: _taxRate,
        taxAmount: _taxAmount,
        total: _total,
        notes: _notesController.text,
        currency: _selectedCurrency.code,
        businessName: finalBusinessName,
        businessEmail: finalBusinessEmail,
        businessPhone: finalBusinessPhone,
        businessAddress: finalBusinessAddress,
        businessLogoUrl: finalBusinessLogo,
        businessSignatureUrl: finalBusinessSignature,
        businessAddressImageUrl: _businessAddressImage?.path,
        etimsSignature: etimsSignature ?? widget.editingInvoice?.etimsSignature,
        etimsCuNumber: etimsCuNumber ?? widget.editingInvoice?.etimsCuNumber,
        etimsQrCode: etimsQrCode ?? widget.editingInvoice?.etimsQrCode,
        etimsStatus: etimsStatus != 'pending'
            ? etimsStatus
            : (widget.editingInvoice?.etimsStatus ?? 'pending'),
      );

      if (!mounted) return;

      // Proactive Connectivity Check
      final connectivityResult = await Connectivity().checkConnectivity();
      final bool isOffline =
          connectivityResult.contains(ConnectivityResult.none);

      Invoice? createdInvoice;

      if (isOffline) {
        debugPrint('Device is offline, saving to offline queue...');
        await OfflineQueueService.addToQueue(
            'invoice',
            widget.editingInvoice != null ? 'update' : 'create',
            invoice.toJson(),
            metadata: {'share_intent': 'pending'});
        createdInvoice = invoice; // Treat as success locally

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content:
                  Text('Offline: Invoice saved to queue. Syncing when online.'),
              backgroundColor: Colors.orange,
              duration: Duration(seconds: 3),
            ),
          );
        }
      } else {
        try {
          if (widget.editingInvoice != null) {
            createdInvoice = await invoiceProvider.updateInvoice(invoice);
          } else {
            createdInvoice = await invoiceProvider.createInvoice(invoice);
          }
        } catch (e) {
          // Only catch SocketException or specific network errors if possible
          // But for generic robustness:
          if (e.toString().contains('SocketException') ||
              e is SocketException ||
              e.toString().contains('Network')) {
            // --- OFFLINE MODE ---
            debugPrint('Network error, saving to offline queue... $e');

            await OfflineQueueService.addToQueue(
                'invoice',
                widget.editingInvoice != null ? 'update' : 'create',
                invoice.toJson(),
                metadata: {'share_intent': 'pending'});

            createdInvoice = invoice; // Treat as success locally

            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      'Offline: Invoice saved to queue. Will sync when online.'),
                  backgroundColor: Colors.orange,
                  duration: Duration(seconds: 3),
                ),
              );
            }
          } else {
            rethrow; // Re-throw if it's not a network error
          }
        }
      }

      if (createdInvoice == null) {
        throw Exception('Could not process invoice.');
      }

      // Save to history
      await SearchHistoryService.saveCompanyInfo({
        'name': _businessNameController.text,
        'email': _businessEmailController.text,
        'phone': _businessPhoneController.text,
        'address': _businessAddressController.text,
      });

      await SearchHistoryService.saveClientInfo({
        'name': _clientNameController.text,
        'email': _clientEmailController.text,
        'phone': _clientPhoneController.text,
        'address': _clientAddressController.text,
      });

      // Schedule Due Date Notification (Mobile only)
      if (!kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool('notifications_enabled') ?? true) {
          try {
            await NotificationService().scheduleNotification(
              id: invoice.invoiceNumber.hashCode,
              title: 'Invoice Due: ${invoice.clientName}',
              body: 'Invoice #${invoice.invoiceNumber} is due today.',
              scheduledDate: _dueDate!,
            );
          } catch (e) {
            debugPrint('Failed to schedule notification: $e');
          }
        }
      }

      if (!mounted) return;
      // Show Success & Share Options
      _showShareDialog(createdInvoice);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create invoice: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _parseInvoiceText(String text) async {
    setState(() => _isLoading = true);

    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('AI is reading your invoice...'),
          duration: Duration(seconds: 45),
        ));
    }

    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        // Re-discover the backend URL on retry so a dropped USB/adb-reverse
        // tunnel or a Wi-Fi change does not permanently break AI autofill.
        final String baseUrl =
            await ApiConfig.resolveBaseUrl(force: attempt > 0);
        debugPrint('--- AI PARSE REQUEST (attempt ${attempt + 1}) ---');
        debugPrint('URL: $baseUrl/api/v1/ai/parse-invoice');
        debugPrint('Text: $text');
        debugPrint('------------------------------------');

        final http.Response response = await http
            .post(
              Uri.parse('$baseUrl/api/v1/ai/parse-invoice'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'text': text}),
            )
            .timeout(const Duration(seconds: 60));

        if (response.statusCode != 200) {
          throw Exception(_aiServerErrorMessage(response));
        }

        final Object? decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException(
              'The AI returned an unexpected response.');
        }
        final Map<String, dynamic> data = decoded;

        if (!mounted) return;
        final List<String> filledFields = [];
        final List<String> missingFields = [];

        // Puts each detail the AI found into its exact form field. Fields the
        // AI did not return are only listed as missing when still empty.
        void applyField(
          String key,
          TextEditingController controller,
          String label, {
          bool required = true,
        }) {
          final Object? value = data[key];
          if (value != null && value.toString().trim().isNotEmpty) {
            controller.text = value.toString().trim();
            filledFields.add(label);
          } else if (required && controller.text.trim().isEmpty) {
            missingFields.add(label);
          }
        }

        // Accepts "2026-09-30", "30/09/2026", "30-09-2026", ISO timestamps
        // and wording like "tomorrow", "in 7 days" or "due next week".
        DateTime? parseAiDueDate(Object? raw) {
          if (raw == null) return null;
          final String value = raw.toString().trim();
          if (value.isEmpty) return null;
          final String lower = value.toLowerCase();
          final DateTime now = DateTime.now();

          if (lower.contains('tomorrow')) {
            return DateTime(now.year, now.month, now.day)
                .add(const Duration(days: 1));
          }

          final RegExpMatch? relative =
              RegExp(r'(\d+)\s*(day|days|week|weeks|month|months)')
                  .firstMatch(lower);
          if (relative != null) {
            final int amount = int.tryParse(relative.group(1)!) ?? 0;
            final String unit = relative.group(2)!;
            if (unit.startsWith('week')) {
              return DateTime(now.year, now.month, now.day + amount * 7);
            }
            if (unit.startsWith('month')) {
              return DateTime(now.year, now.month + amount, now.day);
            }
            return DateTime(now.year, now.month, now.day + amount);
          }

          final List<String> datePatterns = [
            'yyyy-MM-dd',
            'dd/MM/yyyy',
            'dd-MM-yyyy',
            'yyyy/MM/dd',
            'MM/dd/yyyy',
          ];
          final String datePart = value.split(RegExp(r'[T\s]')).first;
          for (final String pattern in datePatterns) {
            try {
              return DateFormat(pattern).parse(datePart);
            } catch (_) {
              // Try the next pattern.
            }
          }
          try {
            return DateTime.parse(value);
          } catch (_) {
            return null;
          }
        }

        setState(() {
          _isLoading = false;

          applyField('client_name', _clientNameController, 'Client Name');
          applyField('client_email', _clientEmailController, 'Client Email');
          applyField('client_phone', _clientPhoneController, 'Client Phone');
          applyField(
            'client_address',
            _clientAddressController,
            'Client Address',
          );

          applyField('business_name', _businessNameController, 'Company Name');
          applyField(
              'business_email', _businessEmailController, 'Company Email');
          applyField(
              'business_phone', _businessPhoneController, 'Company Phone');
          applyField(
            'business_address',
            _businessAddressController,
            'Company Address',
          );

          // Optional extra notes (delivery terms, instructions, etc.).
          final Object? notes = data['notes'];
          if (notes != null && notes.toString().trim().isNotEmpty) {
            _notesController.text = notes.toString().trim();
            filledFields.add('Notes');
          }

          // Due date when the AI found one in the description.
          final DateTime? dueDate = parseAiDueDate(data['due_date']);
          if (dueDate != null) {
            final DateTime today = DateUtils.dateOnly(DateTime.now());
            final DateTime target =
                dueDate.isBefore(today) ? today : DateUtils.dateOnly(dueDate);
            _dueDate = target;
            _dueDateController.text = DateFormat('dd/MM/yyyy').format(target);
            filledFields.add('Due Date');
          } else if (_dueDate == null && _dueDateController.text.isEmpty) {
            missingFields.add('Due Date');
          }

          // Currency when the AI detected one the app supports.
          final Object? aiCurrency = data['currency'];
          if (aiCurrency != null && aiCurrency.toString().trim().isNotEmpty) {
            final String wanted = aiCurrency.toString().trim().toUpperCase();
            for (final Currency currency in CurrencyService.currencies) {
              if (currency.code.toUpperCase() == wanted) {
                _selectedCurrency = currency;
                filledFields.add('Currency');
                break;
              }
            }
          }

          // Line items, or a single "Service/Goods" line from the total.
          final Object? itemsRaw = data['items'];
          final bool hasItems = itemsRaw is List && itemsRaw.isNotEmpty;
          final Object? totalRaw = data['total_amount'];
          if (hasItems) {
            _items.clear();
            for (final Object? item in itemsRaw) {
              if (item is! Map<String, dynamic>) continue;
              _items.add(InvoiceItem(
                description: item['description']?.toString() ?? 'Item',
                quantity: parseDouble(item['quantity'], 1.0),
                price: parseDouble(item['price'] ?? item['unit_price'], 0.0),
              ));
            }
            if (_items.isEmpty) {
              _items.add(InvoiceItem(
                description: 'Service/Goods',
                quantity: 1.0,
                price: parseDouble(totalRaw, 0.0),
              ));
            }
            filledFields.add('Invoice Items (${_items.length})');
          } else if (totalRaw != null &&
              totalRaw.toString().trim().isNotEmpty) {
            _items.clear();
            _items.add(InvoiceItem(
              description: 'Service/Goods',
              quantity: 1.0,
              price: parseDouble(totalRaw, 0.0),
            ));
            filledFields.add('Total Amount');
          } else {
            missingFields.add('Items/Total');
          }

          _calculateTotal();
        });

        if (!mounted) return;
        final String message = filledFields.isNotEmpty
            ? 'AI Success! Filled: ${filledFields.join(', ')}'
            : 'AI finished but no new data was found.';
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              duration: const Duration(seconds: 5),
              action: missingFields.isNotEmpty
                  ? SnackBarAction(
                      label: 'Fill More',
                      onPressed: () {
                        _showSmartFillDialog(
                          initialText:
                              'Please provide these details I could not find: '
                              '${missingFields.join(', ')}. ',
                        );
                      },
                    )
                  : null,
            ),
          );
        return;
      } on SocketException catch (e) {
        lastError = e;
        debugPrint('AI request connection failed (attempt ${attempt + 1}) - '
            're-discovering backend URL and retrying once.');
      } on TimeoutException {
        lastError =
            Exception('The AI took too long to respond. Please try again.');
        debugPrint('AI request timed out (attempt ${attempt + 1}).');
      } on FormatException catch (e) {
        // The response was not readable JSON; retrying will not help.
        if (mounted) {
          _showAiError(context, e, text);
        }
        return;
      } catch (e) {
        // The server answered (e.g. missing AI key or billing error).
        if (mounted) {
          _showAiError(context, e, text);
        }
        return;
      }
    }

    if (mounted) {
      _showAiError(
        context,
        lastError ?? Exception('The AI request failed. Please try again.'),
        text,
      );
    }
  }

  String _aiServerErrorMessage(http.Response response) {
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final Object? detail = decoded['detail'];
        if (detail != null && detail.toString().isNotEmpty) {
          return detail.toString();
        }
      }
    } catch (_) {
      // Fall through to the generic message below.
    }
    return 'AI service failed (HTTP ${response.statusCode}). Please try again.';
  }

  void _showAiError(BuildContext context, Object error, String originalText) {
    if (mounted) {
      setState(() => _isLoading = false);
    }
    String errorMsg = error.toString();
    if (errorMsg.startsWith('Exception: ')) {
      errorMsg = errorMsg.substring('Exception: '.length);
    }
    if (errorMsg.contains('SocketException') ||
        errorMsg.contains('Connection refused') ||
        errorMsg.contains('Failed host lookup') ||
        errorMsg.contains('ClientException')) {
      errorMsg =
          'Cannot reach the AI server. Please check your internet connection '
          '(if using USB, run: adb reverse tcp:8000 tcp:8000).';
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('AI Error: $errorMsg'),
          duration: const Duration(seconds: 7),
          backgroundColor: Colors.redAccent,
          action: SnackBarAction(
            label: 'Retry',
            textColor: Colors.white,
            onPressed: () => _parseInvoiceText(originalText),
          ),
        ),
      );
  }

  // Helper to handle double parsing from AI / External sources
  double parseDouble(dynamic val, double def) {
    if (val == null) return def;
    if (val is num) return val.toDouble();
    if (val is String) {
      // Remove currency symbols or commas if AI accidentally includes them
      final clean = val.replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(clean) ?? def;
    }
    return def;
  }

  void _showSmartFillDialog({String? initialText}) {
    final textController = TextEditingController(text: initialText);
    if (initialText != null) {
      // Set cursor to end
      textController.selection = TextSelection.fromPosition(
        TextPosition(offset: textController.text.length),
      );
    }
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.auto_awesome, color: AppColors.primary),
            const SizedBox(width: 8),
            Text('AI Assistant',
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chat with your AI assistant to auto-fill this invoice. You can use natural language, Swahili, or even make typos!',
              style: GoogleFonts.inter(fontSize: 13, color: Colors.grey[700]),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: textController,
              autofocus: true,
              maxLines: 4,
              decoration: InputDecoration(
                hintText:
                    "I'm here to help! Just describe the invoice, e.g. 'To Muriuki, 8000 for Web Design'",
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
                fillColor: Colors.grey[50],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              if (textController.text.isNotEmpty) {
                _parseInvoiceText(textController.text);
              }
            },
            icon: const Icon(Icons.auto_awesome, size: 16),
            label: const Text('Auto Fill'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Create Invoice',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.psychology,
                color: AppColors.primary, size: 28),
            tooltip: 'AI Assistant',
            onPressed: _isLoading ? null : _showSmartFillDialog,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 8.0),
            child: TextButton(
              onPressed: _isLoading ? null : _saveInvoice,
              style: TextButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Text('Save',
                      style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: FormBuilder(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Company Information Section
              ExpansionTile(
                title: Text(
                  'Company Information',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                initiallyExpanded: true,
                children: [
                  const SizedBox(height: 8),

                  // Company Logo
                  Text(
                    'Company Logo',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DragDropImagePicker(
                    label: 'Tap or Drop Company Logo Here',
                    initialImage: _businessLogo,
                    onImageSelected: (file) {
                      setState(() {
                        _businessLogo = file;
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  // Company Name
                  RawAutocomplete<Map<String, String>>(
                    textEditingController: _businessNameController,
                    focusNode: FocusNode(), // Or manage a focus node if needed
                    optionsBuilder: (TextEditingValue textEditingValue) async {
                      return await SearchHistoryService.getCompanySuggestions(
                          textEditingValue.text);
                    },
                    displayStringForOption: (Map<String, String> option) =>
                        option['name'] ?? '',
                    onSelected: (Map<String, String> selection) {
                      _businessNameController.text = selection['name'] ?? '';
                      _businessEmailController.text = selection['email'] ?? '';
                      _businessPhoneController.text = selection['phone'] ?? '';
                      _businessAddressController.text =
                          selection['address'] ?? '';
                    },
                    fieldViewBuilder:
                        (context, controller, focusNode, onFieldSubmitted) {
                      return FormBuilderTextField(
                        name: 'businessName_field',
                        controller: controller,
                        focusNode: focusNode,
                        decoration: InputDecoration(
                          labelText: 'Company Name',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          suffixIcon: const Icon(Icons.history, size: 20),
                        ),
                        validator: FormBuilderValidators.required(
                            errorText: 'Please enter company name'),
                      );
                    },
                    optionsViewBuilder: (context, onSelected, options) {
                      return Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 4.0,
                          child: SizedBox(
                            width: MediaQuery.of(context).size.width - 64,
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (BuildContext context, int index) {
                                final Map<String, String> option =
                                    options.elementAt(index);
                                return ListTile(
                                  title: Text(option['name'] ?? ''),
                                  subtitle: Text(option['email'] ?? ''),
                                  onTap: () => onSelected(option),
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Company Email
                  FormBuilderTextField(
                    name: 'businessEmail',
                    controller: _businessEmailController,
                    decoration: InputDecoration(
                      labelText: 'Company Email',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: FormBuilderValidators.compose([
                      FormBuilderValidators.required(
                          errorText: 'Please enter company email'),
                      FormBuilderValidators.email(
                          errorText: 'Please enter a valid email'),
                    ]),
                  ),
                  const SizedBox(height: 12),

                  // Company Phone
                  FormBuilderTextField(
                    name: 'businessPhone',
                    controller: _businessPhoneController,
                    decoration: InputDecoration(
                      labelText: 'Company Phone',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: FormBuilderValidators.required(
                        errorText: 'Please enter company phone'),
                  ),
                  const SizedBox(height: 12),

                  // Company Address
                  FormBuilderTextField(
                    name: 'businessAddress',
                    controller: _businessAddressController,
                    decoration: InputDecoration(
                      labelText: 'Company Address (Text)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    maxLines: 2,
                    validator: _businessAddressImage == null
                        ? FormBuilderValidators.required(
                            errorText:
                                'Please enter company address or upload an image')
                        : null, // Optional if image provided
                  ),
                  const SizedBox(height: 12),

                  // Company Address Image (Optional)
                  DragDropImagePicker(
                    label: 'Or Drop Address/Header Image Here',
                    initialImage: _businessAddressImage,
                    height: 80,
                    onImageSelected: (file) {
                      setState(() {
                        _businessAddressImage = file;
                        // Clear text validation if image is present?
                        // For now, let's keep both or one required.
                        // I made text optional above if image is there, need to call setState to trigger rebuild/validation check ui?
                        // FormBuilder validation might need a manual trigger.
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  // Company Signature
                  Text(
                    'Company Signature',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DragDropImagePicker(
                    label: 'Tap or Drop Signature Here',
                    initialImage: _businessSignature,
                    onImageSelected: (file) {
                      setState(() {
                        _businessSignature = file;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              ),

              // Currency Selection
              Text(
                'Currency',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<Currency>(
                    value: _selectedCurrency,
                    isExpanded: true,
                    items: CurrencyService.currencies.map((currency) {
                      return DropdownMenuItem<Currency>(
                        value: currency,
                        child: Row(
                          children: [
                            Text(
                              currency.symbol,
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              currency.code,
                              style: GoogleFonts.inter(
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '(${currency.name})',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (currency) {
                      if (currency != null) {
                        setState(() {
                          _selectedCurrency = currency;
                          _calculateTotal();
                        });
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Client Information
              Text(
                'Client Information',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              RawAutocomplete<Map<String, String>>(
                textEditingController: _clientNameController,
                focusNode: FocusNode(),
                optionsBuilder: (TextEditingValue textEditingValue) async {
                  return await SearchHistoryService.getClientSuggestions(
                      textEditingValue.text);
                },
                displayStringForOption: (Map<String, String> option) =>
                    option['name'] ?? '',
                onSelected: (Map<String, String> selection) {
                  _clientNameController.text = selection['name'] ?? '';
                  _clientEmailController.text = selection['email'] ?? '';
                  _clientPhoneController.text = selection['phone'] ?? '';
                  _clientAddressController.text = selection['address'] ?? '';
                },
                fieldViewBuilder:
                    (context, controller, focusNode, onFieldSubmitted) {
                  return FormBuilderTextField(
                    name: 'clientName_field',
                    controller: controller,
                    focusNode: focusNode,
                    decoration: InputDecoration(
                      labelText: 'Client Name',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      suffixIcon: const Icon(Icons.history, size: 20),
                    ),
                    validator: FormBuilderValidators.required(
                        errorText: 'Please enter client name'),
                  );
                },
                optionsViewBuilder: (context, onSelected, options) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4.0,
                      child: SizedBox(
                        width: MediaQuery.of(context).size.width - 32,
                        child: ListView.builder(
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          itemCount: options.length,
                          itemBuilder: (BuildContext context, int index) {
                            final Map<String, String> option =
                                options.elementAt(index);
                            return ListTile(
                              title: Text(option['name'] ?? ''),
                              subtitle: Text(option['email'] ?? ''),
                              onTap: () => onSelected(option),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              FormBuilderTextField(
                name: 'clientEmail',
                controller: _clientEmailController,
                decoration: InputDecoration(
                  labelText: 'Client Email',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                validator: FormBuilderValidators.compose([
                  FormBuilderValidators.required(
                      errorText: 'Please enter client email'),
                  FormBuilderValidators.email(
                      errorText: 'Please enter a valid email'),
                ]),
              ),
              const SizedBox(height: 12),
              FormBuilderTextField(
                name: 'clientPhone',
                controller: _clientPhoneController,
                decoration: InputDecoration(
                  labelText: 'Client Phone',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                validator: FormBuilderValidators.required(
                    errorText: 'Please enter client phone'),
              ),
              const SizedBox(height: 12),
              FormBuilderTextField(
                name: 'clientAddress',
                controller: _clientAddressController,
                decoration: InputDecoration(
                  labelText: 'Client Address',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 2,
                validator: FormBuilderValidators.required(
                    errorText: 'Please enter client address'),
              ),
              const SizedBox(height: 16),

              // Due Date
              Text(
                'Due Date',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              FormBuilderTextField(
                name: 'dueDate',
                controller: _dueDateController,
                decoration: InputDecoration(
                  labelText: 'Due Date',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.calendar_today),
                    onPressed: _selectDueDate,
                  ),
                ),
                readOnly: true,
                validator: FormBuilderValidators.required(
                    errorText: 'Please select a due date'),
                onTap: _selectDueDate,
              ),
              const SizedBox(height: 16),

              // Invoice Items
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Invoice Items',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _addItem,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Item'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).primaryColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._items.asMap().entries.map((entry) {
                final index = entry.key;
                final item = entry.value;
                return InvoiceItemForm(
                  key: ValueKey(index),
                  item: item,
                  currency: _selectedCurrency,
                  onRemove: () => _removeItem(index),
                  onUpdate: (updatedItem) => _updateItem(index, updatedItem),
                );
              }),
              const SizedBox(height: 16),

              // Tax
              Text(
                'Tax',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              FormBuilderTextField(
                name: 'taxRate',
                initialValue: '0',
                decoration: InputDecoration(
                  labelText: 'Tax Rate (%)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixText: '%',
                ),
                keyboardType: TextInputType.number,
                validator: FormBuilderValidators.numeric(
                    errorText: 'Please enter a valid number'),
                onChanged: (value) {
                  if (value != null && value.isNotEmpty) {
                    _taxRate = double.tryParse(value) ?? 0.0;
                    _calculateTotal();
                  }
                },
              ),
              const SizedBox(height: 16),

              // Notes
              Text(
                'Notes',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              FormBuilderTextField(
                name: 'notes',
                controller: _notesController,
                decoration: InputDecoration(
                  labelText: 'Additional Notes',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 16),

              // Total
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Subtotal:',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '${_selectedCurrency.symbol}${_subtotal.toStringAsFixed(2)}',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Tax ($_taxRate%):',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '${_selectedCurrency.symbol}${_taxAmount.toStringAsFixed(2)}',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total:',
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${_selectedCurrency.symbol}${_total.toStringAsFixed(2)}',
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).primaryColor,
                          ),
                        ),
                      ],
                    ),
                    if (_selectedCurrency.code != 'USD') ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Approx. in USD:',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              color: Colors.grey[600],
                            ),
                          ),
                          FutureBuilder<double>(
                            future: CurrencyConverter.convert(
                              _selectedCurrency.code,
                              'USD',
                              _total,
                            ),
                            builder: (context, snapshot) {
                              if (snapshot.hasData) {
                                return Text(
                                  '\$${snapshot.data!.toStringAsFixed(2)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                );
                              }
                              return const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Save Button
              CustomButton(
                text: 'Create Invoice',
                onPressed: _saveInvoice,
                isLoading: _isLoading,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Share Dialog ---
  void _showShareDialog(Invoice invoice) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.green, size: 28),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Invoice Created!',
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Would you like to share invoice #${invoice.invoiceNumber} '
                'with the client now?',
                style: GoogleFonts.inter(color: Colors.grey[700]),
              ),
              const SizedBox(height: 24),
              // WhatsApp Share - opens WhatsApp directly with the invoice PDF
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    _shareInvoice(invoice, whatsapp: true);
                  },
                  icon: const Icon(Icons.chat_bubble, color: Colors.white),
                  label: const Text('Share via WhatsApp'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Email Share - opens the email/OS share sheet with the PDF
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    _shareInvoice(invoice, whatsapp: false);
                  },
                  icon: const Icon(Icons.email, color: Colors.white),
                  label: const Text('Share via Email'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(); // Close dialog
                Navigator.of(context).pop(); // Go back to dashboard
              },
              child: Text(
                'Later',
                style: GoogleFonts.inter(
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Shares the invoice PDF straight to WhatsApp or the email/OS share sheet,
  /// even when the invoice is still pending an offline sync.
  Future<void> _shareInvoice(Invoice invoice, {required bool whatsapp}) async {
    try {
      if (whatsapp) {
        await InvoiceSharingService.shareViaWhatsApp(invoice);
      } else {
        await InvoiceSharingService.shareViaEmail(invoice);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}
