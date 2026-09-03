import 'package:flutter/foundation.dart';
import '../models/company_info.dart';
import '../services/storage_service.dart';

class CompanyProvider with ChangeNotifier {
  final StorageService _storageService = StorageService();
  CompanyInfo? _companyInfo;

  CompanyInfo? get companyInfo => _companyInfo;

  Future<void> loadCompanyInfo() async {
    _companyInfo = await _storageService.getCompanyInfo();
    notifyListeners();
  }

  Future<void> updateCompanyInfo(CompanyInfo companyInfo) async {
    _companyInfo = companyInfo;
    await _storageService.saveCompanyInfo(companyInfo);
    notifyListeners();
  }

  Future<void> updateLogo(String? logoPath) async {
    if (_companyInfo != null) {
      _companyInfo = CompanyInfo(
        logoPath: logoPath,
        companyName: _companyInfo!.companyName,
        address: _companyInfo!.address,
        signaturePath: _companyInfo!.signaturePath,
        email: _companyInfo!.email,
        phone: _companyInfo!.phone,
      );
      await _storageService.saveCompanyInfo(_companyInfo!);
      notifyListeners();
    }
  }

  Future<void> updateSignature(String? signaturePath) async {
    if (_companyInfo != null) {
      _companyInfo = CompanyInfo(
        logoPath: _companyInfo!.logoPath,
        companyName: _companyInfo!.companyName,
        address: _companyInfo!.address,
        signaturePath: signaturePath,
        email: _companyInfo!.email,
        phone: _companyInfo!.phone,
      );
      await _storageService.saveCompanyInfo(_companyInfo!);
      notifyListeners();
    }
  }
}
