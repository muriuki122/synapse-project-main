// in lib/services/storage_service.dart
// This file is perfect as is.
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/company_info.dart'; // Make sure this path is correct

class StorageService {
  Future<CompanyInfo?> getCompanyInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final companyInfoJson = prefs.getString('company_info');

    if (companyInfoJson != null) {
      final Map<String, dynamic> companyInfoMap = jsonDecode(companyInfoJson);
      // This will now work because we added fromJson to CompanyInfo
      return CompanyInfo.fromJson(companyInfoMap);
    }

    return null;
  }

  Future<void> saveCompanyInfo(CompanyInfo companyInfo) async {
    final prefs = await SharedPreferences.getInstance();
    // This will now work because we added toJson to CompanyInfo
    await prefs.setString('company_info', jsonEncode(companyInfo.toJson()));
  }

  // ... other methods
}
