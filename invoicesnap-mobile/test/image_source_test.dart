import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:invoicesnap/utils/image_source.dart';

void main() {
  test('inline image source round-trips through the byte loader', () async {
    final bytes = Uint8List.fromList(List<int>.generate(64, (index) => index));
    final source = inlineImageSource(bytes, name: 'company_logo.png');

    expect(isInlineImage(source), isTrue);
    expect(source, startsWith('data:image/png;base64,'));
    expect(await loadImageBytes(source), bytes);
  });

  test('image name validation accepts supported extensions and MIME types', () {
    expect(isSupportedImageName('logo.PNG'), isTrue);
    expect(isSupportedImageName('signature.webp'), isTrue);
    expect(
      isSupportedImageName('upload.bin', mimeType: 'image/jpeg'),
      isTrue,
    );
    expect(isSupportedImageName('document.pdf'), isFalse);
  });
}
