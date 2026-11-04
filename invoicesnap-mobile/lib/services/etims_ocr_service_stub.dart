class EtimsOcrService {
  static Future<String> extractText(String imagePath) async {
    throw UnsupportedError(
      'Document text recognition is available in the Android and iOS app. '
      'On web, scan a QR code or enter the details manually.',
    );
  }
}
