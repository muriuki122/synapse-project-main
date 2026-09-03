class Constants {
  // --- DYNAMIC BASE URL ---
  // This automatically selects the correct URL based on the platform.
  static String get baseUrl {
    // This is the DEFAULT URL if no custom URL is set in settings.
    // For Android Emulator:
    return 'http://10.0.2.2:8000';
    // For Physical Device (adjust as needed if not using Settings):
    // return 'http://192.168.0.101:8000';
  }

  // --- The rest of your constants remain the same ---
  static const String authEndpoint = '/api/v1/auth';
  static const String userEndpoint = '/api/v1/users';
  static const String invoiceEndpoint = '/api/v1/invoices';

  // Storage Keys
  static const String tokenKey = 'auth_token';
  static const String userKey = 'user_data';

  // App Settings
  static const String appName = 'InvoiceSnap';
  static const String appVersion = '1.0.0';
}
