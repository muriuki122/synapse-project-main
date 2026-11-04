import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const Set<String> _supportedImageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
};

const Map<String, String> _mimeTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
};

const Set<String> _supportedImageMimeTypes = {
  'image/jpeg',
  'image/png',
  'image/gif',
  'image/webp',
  'image/bmp',
};

final Map<String, Uint8List> _imageBytesCache = {};
const int _imageBytesCacheMax = 24;

bool isInlineImage(String? source) =>
    source != null && source.startsWith('data:image/');

String? imageMimeType(String name, {String? suppliedMimeType}) {
  final normalizedMime = suppliedMimeType?.toLowerCase();
  if (normalizedMime == 'image/jpg') {
    return 'image/jpeg';
  }
  if (normalizedMime != null &&
      _supportedImageMimeTypes.contains(normalizedMime)) {
    return normalizedMime;
  }
  final extension = _extensionOf(name);
  return _mimeTypes[extension];
}

bool isSupportedImageName(String name, {String? mimeType}) {
  return _supportedImageExtensions.contains(_extensionOf(name)) ||
      imageMimeType(name, suppliedMimeType: mimeType) != null;
}

String inlineImageSource(
  Uint8List bytes, {
  required String name,
  String? mimeType,
}) {
  final resolvedMime =
      imageMimeType(name, suppliedMimeType: mimeType) ?? 'image/jpeg';
  return 'data:$resolvedMime;base64,${base64Encode(bytes)}';
}

/// Loads image bytes from a data URI, HTTP(S) URL, or local file path.
///
/// Browser builds cannot read local filesystem paths, so web-picked images
/// should be stored as data URIs.
Future<Uint8List?> loadImageBytes(String? source) async {
  if (source == null || source.trim().isEmpty) {
    return null;
  }

  final cached = _imageBytesCache[source];
  if (cached != null) {
    return cached;
  }

  try {
    Uint8List? bytes;
    if (isInlineImage(source)) {
      final comma = source.indexOf(',');
      if (comma < 0 || !source.substring(0, comma).contains(';base64')) {
        return null;
      }
      bytes = base64Decode(source.substring(comma + 1));
    } else if (source.startsWith('http://') || source.startsWith('https://')) {
      final response = await http.get(
        Uri.parse(source),
        headers: const {'Accept': 'image/*'},
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        bytes = response.bodyBytes;
      }
    } else if (!kIsWeb) {
      final file = File(source);
      if (await file.exists()) {
        bytes = await file.readAsBytes();
      }
    }

    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    if (_imageBytesCache.length >= _imageBytesCacheMax) {
      _imageBytesCache.remove(_imageBytesCache.keys.first);
    }
    _imageBytesCache[source] = bytes;
    return bytes;
  } catch (error) {
    debugPrint('Unable to load image source: ');
    return null;
  }
}

String _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) {
    return '';
  }
  return name.substring(dot + 1).toLowerCase();
}
