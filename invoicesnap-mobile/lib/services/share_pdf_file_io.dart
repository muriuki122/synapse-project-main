import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<XFile> createPdfShareFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  final Directory tempDir = await getTemporaryDirectory();
  final File pdfFile = File('${tempDir.path}/$fileName');
  await pdfFile.writeAsBytes(bytes, flush: true);
  return XFile(
    pdfFile.path,
    mimeType: 'application/pdf',
    name: fileName,
  );
}
