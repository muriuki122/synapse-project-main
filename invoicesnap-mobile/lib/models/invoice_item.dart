class InvoiceItem {
  final String description;
  final double quantity;
  final double price;

  InvoiceItem({
    required this.description,
    required this.quantity,
    required this.price,
  });

  factory InvoiceItem.fromJson(Map<String, dynamic> json) {
    return InvoiceItem(
      description: json['description'] ?? '',
      quantity: (json['quantity'] ?? 1).toDouble(),
      // Handle both unit_price (backend) and price (legacy/local)
      price: (json['unit_price'] ?? json['price'] ?? 0.0).toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'description': description,
      'quantity': quantity,
      'unit_price': price, // Backend expects 'unit_price'
    };
  }
}
