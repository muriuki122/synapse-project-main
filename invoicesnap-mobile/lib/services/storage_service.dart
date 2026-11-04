// Local cache for the signed-in business's company profile.
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/company_info.dart';
import 'account_scope.dart';

class StorageService {
  static const String _legacyKey = 'company_info';

  static String _companyKey(String ownerId) => 'company_info_v2:$ownerId';

  Future<CompanyInfo?> getCompanyInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final String? ownerId = await AccountScope.currentUserId();
    if (ownerId == null) return null;

    final String scopedKey = _companyKey(ownerId);
    String? companyInfoJson = prefs.getString(scopedKey);

    // Migrate the former device-wide cache once, assigning it to the account
    // signed in during the upgrade. Subsequent accounts get their own record.
    if (companyInfoJson == null) {
      final String? legacyJson = prefs.getString(_legacyKey);
      if (legacyJson != null) {
        await prefs.setString(scopedKey, legacyJson);
        await prefs.remove(_legacyKey);
        companyInfoJson = legacyJson;
      }
    }

    if (companyInfoJson != null) {
      try {
        final decoded = jsonDecode(companyInfoJson);
        if (decoded is Map<String, dynamic>) {
          return CompanyInfo.fromJson(decoded);
        }
      } catch (error) {
        debugPrint('Ignoring invalid cached company profile: $error');
        await prefs.remove(scopedKey);
      }
    }

    return null;
  }

  Future<void> saveCompanyInfo(CompanyInfo companyInfo) async {
    final String? ownerId = await AccountScope.currentUserId();
    if (ownerId == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _companyKey(ownerId),
      jsonEncode(companyInfo.toJson()),
    );
  }

  // ... other methods
}
