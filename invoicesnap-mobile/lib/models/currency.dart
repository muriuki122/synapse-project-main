// lib/models/currency.dart
class Currency {
  final String code;
  final String name;
  final String symbol;
  final double exchangeRate; // Rate to USD

  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    required this.exchangeRate,
  });
}
