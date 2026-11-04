import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import 'share_pdf_file_stub.dart' if (dart.library.io) 'share_pdf_file_io.dart'
    as platform;

/// Builds the [XFile] handed to the share sheet.
///
/// The web build never touches `dart:io` or `path_provider`; the PDF stays in
/// memory so Chrome can share it through the Web Share API (or download it in
/// a fallback path). Native builds still use a temporary file because the
/// platform share sheets expect a real path.
Future<XFile> createPdfShareFile({
  required Uint8List bytes,
  required String fileName,
}) =>
    platform.createPdfShareFile(bytes: bytes, fileName: fileName);
