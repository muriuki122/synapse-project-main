import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:invoicesnap/models/currency.dart';
import 'package:invoicesnap/models/invoice_item.dart';

class InvoiceItemForm extends StatefulWidget {
  final InvoiceItem item;
  final Currency currency;
  final VoidCallback? onRemove;
  final Function(InvoiceItem) onUpdate;

  const InvoiceItemForm({
    super.key,
    required this.item,
    required this.currency,
    this.onRemove,
    required this.onUpdate,
  });

  @override
  InvoiceItemFormState createState() => InvoiceItemFormState();
}

class InvoiceItemFormState extends State<InvoiceItemForm> {
  late final String _fieldPrefix;
  final _descriptionController = TextEditingController();
  final _quantityController = TextEditingController();
  final _priceController = TextEditingController();
  final _kraItemCodeController = TextEditingController();
  final _kraItemClassController = TextEditingController();
  final _kraUnitCodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fieldPrefix = 'invoice_item_${identityHashCode(this)}';
    _syncFromItem();
  }

  @override
  void didUpdateWidget(covariant InvoiceItemForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The parent may replace this row's item (e.g. AI autofill or editing an
    // existing invoice) while Flutter keeps this State alive, so refresh the
    // text controllers whenever a different item instance is pushed down.
    if (oldWidget.item != widget.item) {
      _syncFromItem();
    }
  }

  void _syncFromItem() {
    if (_descriptionController.text != widget.item.description) {
      _descriptionController.text = widget.item.description;
    }
    final quantityText = widget.item.quantity.toString();
    if (_quantityController.text != quantityText) {
      _quantityController.text = quantityText;
    }
    final priceText = widget.item.price.toString();
    if (_priceController.text != priceText) {
      _priceController.text = priceText;
    }
    final itemCode = widget.item.kraItemCode ?? '';
    if (_kraItemCodeController.text != itemCode) {
      _kraItemCodeController.text = itemCode;
    }
    final itemClass = widget.item.kraItemClassCode ?? '';
    if (_kraItemClassController.text != itemClass) {
      _kraItemClassController.text = itemClass;
    }
    final unitCode = widget.item.kraUnitCode ?? '';
    if (_kraUnitCodeController.text != unitCode) {
      _kraUnitCodeController.text = unitCode;
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    _kraItemCodeController.dispose();
    _kraItemClassController.dispose();
    _kraUnitCodeController.dispose();
    super.dispose();
  }

  void _updateItem() {
    final quantity = double.tryParse(_quantityController.text) ?? 1.0;
    final price = double.tryParse(_priceController.text) ?? 0.0;
    String? optionalCode(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    final updatedItem = InvoiceItem(
      description: _descriptionController.text,
      quantity: quantity,
      price: price,
      kraItemCode: optionalCode(_kraItemCodeController),
      kraItemClassCode: optionalCode(_kraItemClassController),
      kraUnitCode: optionalCode(_kraUnitCodeController),
    );

    widget.onUpdate(updatedItem);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Item Details',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.onRemove != null)
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: widget.onRemove,
                ),
            ],
          ),
          const SizedBox(height: 12),
          FormBuilderTextField(
            name: 'description',
            controller: _descriptionController,
            decoration: InputDecoration(
              labelText: 'Description',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            validator: FormBuilderValidators.required(
                errorText: 'Please enter a description'),
            onChanged: (_) => _updateItem(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FormBuilderTextField(
                  name: 'quantity',
                  controller: _quantityController,
                  decoration: InputDecoration(
                    labelText: 'Quantity',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  keyboardType: TextInputType.number,
                  validator: FormBuilderValidators.required(
                      errorText: 'Please enter a quantity'),
                  onChanged: (_) => _updateItem(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FormBuilderTextField(
                  name: 'price',
                  controller: _priceController,
                  decoration: InputDecoration(
                    labelText: 'Price (${widget.currency.symbol})',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  keyboardType: TextInputType.number,
                  validator: FormBuilderValidators.required(
                      errorText: 'Please enter a price'),
                  onChanged: (_) => _updateItem(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              initiallyExpanded: (widget.item.kraItemCode ?? '').isNotEmpty ||
                  (widget.item.kraItemClassCode ?? '').isNotEmpty,
              title: Text(
                'KRA eTIMS item details',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Use the item code, classification and unit registered with KRA. '
                'Leave blank to invoice without eTIMS submission.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FormBuilderTextField(
                        name: '${_fieldPrefix}_kra_item_code',
                        controller: _kraItemCodeController,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[A-Za-z0-9._:-]'),
                          ),
                          LengthLimitingTextInputFormatter(20),
                        ],
                        decoration: InputDecoration(
                          labelText: 'KRA item code',
                          hintText: 'KE1NTXU0000001',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        validator: (value) {
                          final code = (value ?? '').trim();
                          if (code.isEmpty) return null;
                          if (code.length > 20) {
                            return 'Maximum 20 characters';
                          }
                          return null;
                        },
                        onChanged: (_) => _updateItem(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FormBuilderTextField(
                        name: '${_fieldPrefix}_kra_item_class',
                        controller: _kraItemClassController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Classification code',
                          hintText: '5059690800',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        validator: (value) {
                          final code = (value ?? '').trim();
                          if (code.isEmpty) return null;
                          if (!RegExp(r'^[0-9]{8,10}$').hasMatch(code)) {
                            return 'Use 8-10 digits';
                          }
                          return null;
                        },
                        onChanged: (_) => _updateItem(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FormBuilderTextField(
                  name: '${_fieldPrefix}_kra_unit',
                  controller: _kraUnitCodeController,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                    LengthLimitingTextInputFormatter(5),
                  ],
                  decoration: InputDecoration(
                    labelText: 'KRA quantity unit code (optional)',
                    hintText: 'U',
                    helperText:
                        'Use the KRA unit code for this item; U is used when blank.',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => _updateItem(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Total: ${widget.currency.symbol}${(widget.item.quantity * widget.item.price).toStringAsFixed(2)}',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
