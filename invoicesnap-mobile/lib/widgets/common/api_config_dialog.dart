import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http; // Added
import 'package:invoicesnap/core/api_config.dart';
import 'package:invoicesnap/services/auth_service.dart';

class ApiConfigDialog extends StatefulWidget {
  const ApiConfigDialog({super.key});

  @override
  State<ApiConfigDialog> createState() => _ApiConfigDialogState();
}

class _ApiConfigDialogState extends State<ApiConfigDialog> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _authService = AuthService();
  static const String _baseUrlKey = 'base_url';
  bool _isLoading = false; // Changed initial value to false
  String? _testResult;
  Color _testColor = Colors.grey;

  @override
  void initState() {
    super.initState();
    _loadUrl(); // Changed from _loadCurrentUrl
  }

  Future<void> _loadUrl() async {
    // Renamed from _loadCurrentUrl
    final url = await _authService.getBaseUrl();
    if (mounted) {
      setState(() {
        _urlController.text = url;
      });
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _isLoading = true;
      _testResult = 'Testing...';
      _testColor = Colors.blue;
    });

    final urlStr = _urlController.text.trim();
    if (urlStr.isEmpty) {
      setState(() {
        _testResult = 'Failed: URL cannot be empty';
        _testColor = Colors.red;
        _isLoading = false;
      });
      return;
    }

    // Normalize
    final String url =
        urlStr.endsWith('/') ? urlStr.substring(0, urlStr.length - 1) : urlStr;

    try {
      final uri = Uri.parse('$url/test-cors');
      // Using a timeout to fail fast
      final response = await http.get(uri).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        setState(() {
          _testResult = 'Success: Connected!';
          _testColor = Colors.green;
        });
      } else {
        setState(() {
          _testResult = 'Error: Status ${response.statusCode}';
          _testColor = Colors.orange;
        });
      }
    } catch (e) {
      setState(() {
        _testResult = 'Failed: ${e.toString().replaceAll('Exception: ', '')}';
        _testColor = Colors.red;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveUrl() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    // Normalize URL: remove trailing slash
    String url = _urlController.text.trim();
    if (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_baseUrlKey, url);
      ApiConfig.reset();

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Server URL updated successfully.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save settings: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resetToDefault() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_baseUrlKey);
      await prefs.remove('auto_base_url');
      ApiConfig.reset();

      // Reload the default
      final defaultUrl = await _authService.getBaseUrl();
      if (mounted) {
        _urlController.text = defaultUrl;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Reset to default URL.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        'Server Configuration',
        style: GoogleFonts.inter(fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 300,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Configure the backend API URL. This allows you to connect to the server from different networks or emulators.',
                      style: GoogleFonts.inter(
                          fontSize: 12, color: Colors.grey[600]),
                    ),
                    const SizedBox(height: 16),

                    // Test Connection Section
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isLoading ? null : _testConnection,
                            icon: _isLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.network_check),
                            label: const Text('Test Connection'),
                          ),
                        ),
                      ],
                    ),
                    if (_testResult != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _testResult!,
                          style: GoogleFonts.inter(
                              color: _testColor,
                              fontSize: 12,
                              fontWeight: FontWeight.bold),
                        ),
                      ),

                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _urlController,
                      decoration: const InputDecoration(
                        labelText: 'API Base URL',
                        hintText: 'http://192.168.x.x:8000',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.link),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter a URL';
                        }
                        if (!value.startsWith('http')) {
                          return 'URL must start with http:// or https://';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : _resetToDefault,
          child: const Text('Reset Default'),
        ),
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _saveUrl,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
