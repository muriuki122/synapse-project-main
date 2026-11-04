import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../common/stored_image.dart';

class PlatformAwareImage extends StatelessWidget {
  final String? imagePath;
  final Uint8List? imageBytes;
  final double? width;
  final double? height;
  final BoxFit fit;

  const PlatformAwareImage({
    super.key,
    this.imagePath,
    this.imageBytes,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  }) : assert(imagePath != null || imageBytes != null);

  @override
  Widget build(BuildContext context) {
    return StoredImage(
      source: imagePath,
      imageBytes: imageBytes,
      width: width,
      height: height,
      fit: fit,
      placeholder: _buildPlaceholder(),
      errorWidget: _buildErrorWidget(),
    );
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
