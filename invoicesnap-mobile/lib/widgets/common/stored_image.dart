import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../utils/image_source.dart';

/// Renders an image stored as a local path, URL, or inline data URI.
class StoredImage extends StatefulWidget {
  final String? source;
  final Uint8List? imageBytes;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;
  final Widget? errorWidget;

  const StoredImage({
    super.key,
    this.source,
    this.imageBytes,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.placeholder,
    this.errorWidget,
  });

  @override
  State<StoredImage> createState() => _StoredImageState();
}

class _StoredImageState extends State<StoredImage> {
  Future<Uint8List?>? _bytesFuture;

  @override
  void initState() {
    super.initState();
    _bytesFuture = loadImageBytes(widget.source);
  }

  @override
  void didUpdateWidget(StoredImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) {
      _bytesFuture = loadImageBytes(widget.source);
    }
  }

  @override
  Widget build(BuildContext context) {
    final immediateBytes = widget.imageBytes;
    if (immediateBytes != null && immediateBytes.isNotEmpty) {
      return _buildImage(immediateBytes);
    }

    final source = widget.source;
    if (source == null || source.trim().isEmpty) {
      return widget.placeholder ?? const SizedBox.shrink();
    }

    return FutureBuilder<Uint8List?>(
      future: _bytesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return widget.placeholder ?? const SizedBox.shrink();
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return widget.errorWidget ??
              widget.placeholder ??
              const SizedBox.shrink();
        }
        return _buildImage(bytes);
      },
    );
  }

  Widget _buildImage(Uint8List bytes) {
    return Image.memory(
      bytes,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) =>
          widget.errorWidget ?? widget.placeholder ?? const SizedBox.shrink(),
    );
  }
}
