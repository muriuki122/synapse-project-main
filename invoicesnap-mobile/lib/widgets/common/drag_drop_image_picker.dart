import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

class DragDropImagePicker extends StatefulWidget {
  final File? initialImage;
  final Function(File) onImageSelected;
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
  File? _image;

  @override
  void initState() {
    super.initState();
    _image = widget.initialImage;
  }

  @override
  void didUpdateWidget(DragDropImagePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialImage != oldWidget.initialImage) {
      setState(() {
        _image = widget.initialImage;
      });
    }
  }

  Future<void> _pickImage() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 80,
    );

    if (pickedFile != null) {
      final file = File(pickedFile.path);
      setState(() {
        _image = file;
      });
      widget.onImageSelected(file);
    }
  }

  void _processDroppedFiles(List<XFile> files) {
    if (files.isEmpty) return;

    // Take the first file
    final droppedFile = files.first;
    final file = File(droppedFile.path);

    // Basic validation for image extensions (optional but good UI)
    final ext = droppedFile.path.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'webp'].contains(ext)) {
      setState(() {
        _image = file;
      });
      widget.onImageSelected(file);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please drop an image file (JPG, PNG)')),
      );
    }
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
          child: _image != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        _image!,
                        fit: BoxFit.cover,
                      ),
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
              : Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _isDragging
                            ? Icons.download
                            : Icons.add_photo_alternate,
                        size: 40,
                        color: _isDragging
                            ? Theme.of(context).primaryColor
                            : Colors.grey[600],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _isDragging ? 'Drop Image Here' : widget.label,
                        style: GoogleFonts.inter(
                          color: _isDragging
                              ? Theme.of(context).primaryColor
                              : Colors.grey[600],
                          fontWeight:
                              _isDragging ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      if (!_isDragging) // Show hint only when not dragging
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
        ),
      ),
    );
  }
}
