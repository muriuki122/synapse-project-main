// lib/services/currency_service.dart
import 'package:invoicesnap/models/currency.dart';

class CurrencyService {
  static const List<Currency> currencies = [
    Currency(code: 'USD', name: 'US Dollar', symbol: '\$', exchangeRate: 1.0),
    Currency(code: 'EUR', name: 'Euro', symbol: '€', exchangeRate: 0.92),
    Currency(
        code: 'GBP', name: 'British Pound', symbol: '£', exchangeRate: 0.79),
    Currency(
        code: 'JPY', name: 'Japanese Yen', symbol: '¥', exchangeRate: 149.50),
    Currency(
        code: 'KES',
        name: 'Kenyan Shilling',
        symbol: 'KSh',
        exchangeRate: 147.50),
    Currency(
        code: 'CAD',
        name: 'Canadian Dollar',
        symbol: 'C\$',
        exchangeRate: 1.36),
    Currency(
        code: 'AUD',
        name: 'Australian Dollar',
        symbol: 'A\$',
        exchangeRate: 1.52),
    Currency(
        code: 'CNY', name: 'Chinese Yuan', symbol: '¥', exchangeRate: 7.24),
    Currency(
        code: 'INR', name: 'Indian Rupee', symbol: '₹', exchangeRate: 82.86),
    Currency(
        code: 'ZAR',
        name: 'South African Rand',
        symbol: 'R',
        exchangeRate: 19.07),
  ];

  static Currency? getCurrencyByCode(String code) {
    try {
      return currencies.firstWhere((currency) => currency.code == code);
    } catch (e) {
      return null;
    }
  }
}
