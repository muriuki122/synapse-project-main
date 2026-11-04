import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../utils/image_source.dart';

class DragDropImagePicker extends StatefulWidget {
  final String? initialImage;
  final ValueChanged<String> onImageSelected;
  final String label;
  final double height;

  const DragDropImagePicker({
    super.key,
    this.initialImage,
    required this.onImageSelected,
    required this.label,
    this.height = 120,
  });

  @override
  State<DragDropImagePicker> createState() => _DragDropImagePickerState();
}

class _DragDropImagePickerState extends State<DragDropImagePicker> {
  final ImagePicker _picker = ImagePicker();
  bool _isDragging = false;
  String? _imageSource;
  Future<Uint8List?>? _previewFuture;

  @override
  void initState() {
    super.initState();
    _setSource(widget.initialImage);
  }

  @override
  void didUpdateWidget(DragDropImagePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialImage != oldWidget.initialImage) {
      setState(() {
        _setSource(widget.initialImage);
      });
    }
  }

  void _setSource(String? source) {
    _imageSource = source;
    _previewFuture =
        source == null || source.isEmpty ? null : loadImageBytes(source);
  }

  Future<void> _pickImage() async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
      );
      if (pickedFile != null) {
        await _selectFile(pickedFile);
      }
    } catch (error) {
      _showError('Could not open the selected image: $error');
    }
  }

  Future<void> _processDroppedFiles(List<XFile> files) async {
    if (files.isEmpty) {
      return;
    }
    await _selectFile(files.first);
  }

  Future<void> _selectFile(XFile file) async {
    final name = file.name.isNotEmpty ? file.name : file.path;
    if (!isSupportedImageName(name, mimeType: file.mimeType)) {
      _showError('Please choose a JPG, PNG, GIF, WEBP, or BMP image.');
      return;
    }

    try {
      String source;
      if (kIsWeb || file.path.isEmpty) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) {
          _showError('The selected image is empty.');
          return;
        }
        source = inlineImageSource(
          bytes,
          name: name,
          mimeType: file.mimeType,
        );
      } else {
        source = file.path;
      }

      if (!mounted) {
        return;
      }
      setState(() {
        _setSource(source);
      });
      widget.onImageSelected(source);
    } catch (error) {
      _showError('Could not read the selected image: $error');
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragDone: (detail) {
        _processDroppedFiles(detail.files);
      },
      onDragEntered: (detail) {
        setState(() {
          _isDragging = true;
        });
      },
      onDragExited: (detail) {
        setState(() {
          _isDragging = false;
        });
      },
      child: GestureDetector(
        onTap: _pickImage,
        child: Container(
          height: widget.height,
          width: double.infinity,
          decoration: BoxDecoration(
            color: _isDragging
                // FIX 1: Replaced withOpacity with withValues
                ? Theme.of(context).primaryColor.withValues(alpha: 0.1)
                : Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _isDragging
                  ? Theme.of(context).primaryColor
                  : Colors.grey[300]!,
              width: _isDragging ? 2 : 1,
              style: _isDragging
                  ? BorderStyle.solid
                  : BorderStyle.solid, // Could use dash pattern logic if needed
            ),
          ),
          child: _imageSource != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildPreview(),
                      // Overlay to indicate editable
                      Container(
                        // FIX 2: Replaced withOpacity with withValues
                        color: Colors.black.withValues(
                            alpha: 0.0), // Transparent usually, or hover effect
                        child: Center(
                            child: _isDragging
                                ? const Icon(Icons.download,
                                    size: 40, color: Colors.white)
                                : null),
                      ),
                    ],
                  ),
                )
              : _buildEmptyState(context),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 110;
        final color =
            _isDragging ? Theme.of(context).primaryColor : Colors.grey[600];

        return Center(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: compact ? 4 : 8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _isDragging ? Icons.download : Icons.add_photo_alternate,
                  size: compact ? 26 : 40,
                  color: color,
                ),
                SizedBox(height: compact ? 3 : 8),
                Flexible(
                  child: Text(
                    _isDragging ? 'Drop Image Here' : widget.label,
                    maxLines: compact ? 2 : null,
                    overflow: compact ? TextOverflow.ellipsis : null,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: compact ? 11 : null,
                      color: color,
                      fontWeight:
                          _isDragging ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
                if (!_isDragging && !compact)
                  Text(
                    '(Tap or Drag & Drop)',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: Colors.grey[400],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreview() {
    return FutureBuilder<Uint8List?>(
      future: _previewFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return Center(
            child: Icon(Icons.broken_image, color: Colors.grey[600], size: 36),
          );
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      },
    );
  }
}
