import 'package:flutter/material.dart';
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
  final _descriptionController = TextEditingController();
  final _quantityController = TextEditingController();
  final _priceController = TextEditingController();

  @override
  void initState() {
    super.initState();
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
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _updateItem() {
    final quantity = double.tryParse(_quantityController.text) ?? 1.0;
    final price = double.tryParse(_priceController.text) ?? 0.0;

    final updatedItem = InvoiceItem(
      description: _descriptionController.text,
      quantity: quantity,
      price: price,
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
