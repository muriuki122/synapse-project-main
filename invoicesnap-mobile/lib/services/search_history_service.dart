import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class SearchHistoryService {
  static const String _companyHistoryKey = 'company_search_history';
  static const String _clientHistoryKey = 'client_search_history';
  static const int _maxItems = 10;

  /// Saves company info to history
  static Future<void> saveCompanyInfo(Map<String, String> info) async {
    await _saveToHistory(_companyHistoryKey, info, 'name');
  }

  /// Saves client info to history
  static Future<void> saveClientInfo(Map<String, String> info) async {
    await _saveToHistory(_clientHistoryKey, info, 'name');
  }

  /// Gets company suggestions matching the query
  static Future<List<Map<String, String>>> getCompanySuggestions(
      String query) async {
    return _getSuggestions(_companyHistoryKey, query);
  }

  /// Gets client suggestions matching the query
  static Future<List<Map<String, String>>> getClientSuggestions(
      String query) async {
    return _getSuggestions(_clientHistoryKey, query);
  }

  static Future<void> _saveToHistory(
      String key, Map<String, String> info, String uniqueField) async {
    if (info[uniqueField] == null || info[uniqueField]!.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final List<String> history = prefs.getStringList(key) ?? [];

    // Convert to list of maps
    List<Map<String, String>> items =
        history.map((e) => Map<String, String>.from(jsonDecode(e))).toList();

    // Remove existing item if present
    items.removeWhere((item) => item[uniqueField] == info[uniqueField]);

    // Add to front
    items.insert(0, info);

    // Trim history
    if (items.length > _maxItems) {
      items = items.sublist(0, _maxItems);
    }

    // Save back
    await prefs.setStringList(key, items.map((e) => jsonEncode(e)).toList());
  }

  static Future<List<Map<String, String>>> _getSuggestions(
      String key, String query) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> history = prefs.getStringList(key) ?? [];

    List<Map<String, String>> items =
        history.map((e) => Map<String, String>.from(jsonDecode(e))).toList();

    if (query.isEmpty) return items;

    final lowercaseQuery = query.toLowerCase();
    return items.where((item) {
      final name = item['name']?.toLowerCase() ?? '';
      return name.contains(lowercaseQuery);
    }).toList();
  }
}
