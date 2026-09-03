// lib/utils/currency_converter.dart
import 'package:dio/dio.dart';
import 'package:invoicesnap/services/currency_service.dart';

class CurrencyConverter {
  static final Dio _dio = Dio();

  static Future<double> convert(String from, String to, double amount) async {
    if (from == to) return amount;

    // For demo purposes, we'll use the predefined exchange rates
    // In a real app, you might want to fetch real-time rates from an API
    final fromCurrency = CurrencyService.getCurrencyByCode(from);
    final toCurrency = CurrencyService.getCurrencyByCode(to);

    if (fromCurrency == null || toCurrency == null) {
      throw Exception('Currency not supported.');
    }

    // Convert to USD first, then to target currency
    final amountInUSD = amount / fromCurrency.exchangeRate;
    final result = amountInUSD * toCurrency.exchangeRate;

    return result;
  }

  // Alternative method to fetch real-time rates from an API
  static Future<double> convertWithAPI(
      String from, String to, double amount) async {
    try {
      final response = await _dio.get(
        'https://api.exchangerate-api.com/v4/latest/$from',
      );

      if (response.statusCode == 200) {
        final rates = response.data['rates'];
        final rate = rates[to] ?? 1.0;
        return amount * rate;
      } else {
        throw Exception('Could not update exchange rates.');
      }
    } catch (e) {
      // Fallback to predefined rates if API fails
      return convert(from, to, amount);
    }
  }
}
