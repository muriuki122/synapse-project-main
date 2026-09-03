import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

class PlatformAwareImage extends StatelessWidget {
  final String? imagePath;
  final Uint8List? imageBytes;
  final double? width;
  final double? height;
  final BoxFit fit;

  // --- FIX IS ON THIS LINE ---
  const PlatformAwareImage({
    super.key, // <-- Changed from `Key? key` to `super.key`
    this.imagePath,
    this.imageBytes,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  }) : assert(imagePath != null || imageBytes != null);

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      if (imageBytes == null) {
        return _buildPlaceholder();
      }
      return Image.memory(
        imageBytes!,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stack) => _buildErrorWidget(),
      );
    }

    if (imagePath != null) {
      final file = File(imagePath!);
      if (!file.existsSync()) {
        return _buildErrorWidget();
      }
      return Image.file(
        file,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stack) => _buildErrorWidget(),
      );
    }

    if (imageBytes != null) {
      return Image.memory(
        imageBytes!,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stack) => _buildErrorWidget(),
      );
    }

    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    return Container(
      width: width,
      height: height,
      color: Colors.grey[300],
      child: Icon(Icons.image, color: Colors.grey[700]),
    );
  }

  Widget _buildErrorWidget() {
    return Container(
      width: width,
      height: height,
      color: Colors.red[100],
      child: Icon(Icons.broken_image, color: Colors.red[700]),
    );
  }
}
