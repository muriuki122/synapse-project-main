import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class EtimsOcrService {
  static Future<String> extractText(String imagePath) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw UnsupportedError(
        'Document text recognition is available on Android and iOS. '
        'Use a QR code scanner or manual entry on this platform.',
      );
    }

    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final input = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(input);
      return recognized.text.trim();
    } finally {
      await recognizer.close();
    }
  }
}
