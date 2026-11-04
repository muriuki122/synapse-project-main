import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

Future<XFile> createPdfShareFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  return XFile.fromData(
    bytes,
    mimeType: 'application/pdf',
    name: fileName,
  );
}
