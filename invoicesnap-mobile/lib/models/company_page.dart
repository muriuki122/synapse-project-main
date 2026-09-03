// ==================== IMPORTS ====================
// All imports must be at the top of the file.
import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart' as file_selector;
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb; // <-- MOVED TO TOP
import 'company_info.dart';

// ==================== START: PlatformAwareImage Class ====================
class PlatformAwareImage extends StatelessWidget {
  final String? imagePath;
  final Uint8List? imageBytes;
  final double? width;
  final double? height;
  final BoxFit fit;

  // FIX #2: Added the 'key' parameter to the constructor
  const PlatformAwareImage({
    super.key, // <-- ADDED THIS
    this.imagePath,
    this.imageBytes,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  }) : assert(imagePath != null || imageBytes != null);

  @override
  Widget build(BuildContext context) {
    // FIX #1: kIsWeb is now defined because the import is at the top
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
// ==================== END: PlatformAwareImage Class ====================

class CompanyPage extends StatefulWidget {
  const CompanyPage({super.key});

  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  CompanyInfo _companyInfo = CompanyInfo(
    companyName: 'My Awesome Company',
    address: '123 Main St',
    email: 'contact@awesome.com',
    phone: '555-1234',
  );

  void _handleFilePicked(bool isLogo, file_selector.XFile file) async {
    final String path = file.path;
    final Uint8List bytes = await file.readAsBytes();

    setState(() {
      if (isLogo) {
        _companyInfo = _companyInfo.copyWith(
          logoPath: path,
          logoBytes: bytes,
        );
      } else {
        _companyInfo = _companyInfo.copyWith(
          signaturePath: path,
          signatureBytes: bytes,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Company Information')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            _buildDropZone(
              label: 'Company Logo',
              isLogo: true,
              imageWidget: PlatformAwareImage(
                key: ValueKey(
                    'logo_${_companyInfo.logoPath}'), // It's good practice to add a key
                imagePath: _companyInfo.logoPath,
                imageBytes: _companyInfo.logoBytes,
                height: 150,
              ),
            ),
            SizedBox(height: 20),
            _buildDropZone(
              label: 'Company Signature',
              isLogo: false,
              imageWidget: PlatformAwareImage(
                key: ValueKey(
                    'signature_${_companyInfo.signaturePath}'), // And here
                imagePath: _companyInfo.signaturePath,
                imageBytes: _companyInfo.signatureBytes,
                height: 150,
              ),
            ),
            SizedBox(height: 40),
            Text('Company Name: ${_companyInfo.companyName}'),
          ],
        ),
      ),
    );
  }

  Widget _buildDropZone({
    required String label,
    required bool isLogo,
    required Widget imageWidget,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontWeight: FontWeight.bold)),
        SizedBox(height: 8),
        DragTarget<String>(
          builder: (context, candidateData, rejectedData) {
            bool hasImage = (isLogo && _companyInfo.logoBytes != null) ||
                (!isLogo && _companyInfo.signatureBytes != null);

            return Container(
              height: 150,
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
              ),
              child: !hasImage
                  ? Center(
                      child: TextButton(
                        onPressed: () => _pickFile(isLogo),
                        child: Text('Click to Browse or Drag a File Here'),
                      ),
                    )
                  : imageWidget,
            );
          },
          onAcceptWithDetails: (details) async {
            final file = file_selector.XFile(details.data);
            _handleFilePicked(isLogo, file);
          },
        ),
      ],
    );
  }

  Future<void> _pickFile(bool isLogo) async {
    final file_selector.XFile? file = await file_selector.openFile(
      acceptedTypeGroups: [
        const file_selector.XTypeGroup(
          label: 'Images',
          extensions: ['jpg', 'jpeg', 'png', 'gif'],
        ),
      ],
    );

    if (file != null) {
      _handleFilePicked(isLogo, file);
    }
  }
}
