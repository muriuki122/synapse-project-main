class InvoiceItem {
  final String description;
  final double quantity;
  final double price;
  final String? kraItemCode;
  final String? kraItemClassCode;
  final String? kraUnitCode;

  InvoiceItem({
    required this.description,
    required this.quantity,
    required this.price,
    this.kraItemCode,
    this.kraItemClassCode,
    this.kraUnitCode,
  });

  factory InvoiceItem.fromJson(Map<String, dynamic> json) {
    String? optionalText(Object? value) {
      final text = value?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    }

    return InvoiceItem(
      description: json['description'] ?? '',
      quantity: (json['quantity'] ?? 1).toDouble(),
      // Handle both unit_price (backend) and price (legacy/local)
      price: (json['unit_price'] ?? json['price'] ?? 0.0).toDouble(),
      kraItemCode: optionalText(json['kra_item_code']),
      kraItemClassCode: optionalText(json['kra_item_class_code']),
      kraUnitCode: optionalText(json['kra_unit_code']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'description': description,
      'quantity': quantity,
      'unit_price': price, // Backend expects 'unit_price'
      'kra_item_code': kraItemCode,
      'kra_item_class_code': kraItemClassCode,
      'kra_unit_code': kraUnitCode,
    };
  }
}
