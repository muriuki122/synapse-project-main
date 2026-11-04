import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Resolves the backend base URL for the current build/device.
///
/// Selection order:
/// 1. `--dart-define=API_BASE_URL=...` compile-time override.
/// 2. A URL saved by the user in the in-app "Server Configuration" dialog.
/// 3. A previously auto-discovered URL that worked (stored locally).
/// 4. Live probing of candidates in order:
///    - `http://127.0.0.1:8000` (works while `adb reverse` is active over USB)
///    - `http://<myComputerIp>:8000` (works when phone and PC share Wi-Fi/LAN)
///
/// Release builds always use the hosted backend.
class ApiConfig {
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  // NETWORK CONFIGURATION
  // Physical-device builds prefer localhost over USB (`adb reverse`), then
  // fall back to this computer's LAN address so the app keeps working even
  // when `adb reverse` is not running (phone and PC on the same network).
  static const bool useHostedBackend = false;
  static const bool isPhysicalAndroidDevice = true;

  /// Your computer's LAN IPv4 address (run `ipconfig` on Windows to find it).
  /// This is only a fallback candidate - the app probes it automatically and
  /// remembers whatever URL actually works.
  static const String myComputerIp = '192.168.1.101';

  // SharedPreferences keys. `base_url` is written by the Server
  // Configuration dialog; `auto_base_url` is written by discovery.
  static const String _manualUrlKey = 'base_url';
  static const String _autoUrlKey = 'auto_base_url';

  static String? _resolved;
  static Future<String>? _inFlight;

  /// Clears the in-memory URL so the next request re-reads saved settings.
  static void reset() {
    _resolved = null;
    _inFlight = null;
  }

  /// Synchronous view of the current best URL. Before [resolveBaseUrl]
  /// finishes this is the platform default for the build.
  static String get baseUrl => _resolved ?? defaultBaseUrl;

  static String get defaultBaseUrl {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    if (kIsWeb) return 'http://localhost:8000';
    if (kReleaseMode) return 'https://synapse-project.onrender.com';
    if (Platform.isAndroid) {
      if (useHostedBackend) return 'https://synapse-project.onrender.com';
      return isPhysicalAndroidDevice
          ? 'http://127.0.0.1:8000'
          : 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  /// Candidate base URLs probed at runtime, in preference order.
  static List<String> get _candidates {
    if (_envBaseUrl.isNotEmpty) return [_envBaseUrl];
    if (kReleaseMode) return ['https://synapse-project.onrender.com'];
    if (kIsWeb) return ['http://localhost:8000'];

    if (Platform.isAndroid) {
      if (useHostedBackend) return ['https://synapse-project.onrender.com'];
      final candidates = <String>['http://127.0.0.1:8000'];
      if (isPhysicalAndroidDevice) {
        final ip = myComputerIp.trim();
        if (ip.isNotEmpty && ip != '127.0.0.1') {
          candidates.add('http://$ip:8000');
        }
      } else {
        candidates.add('http://10.0.2.2:8000');
      }
      return candidates;
    }

    return ['http://127.0.0.1:8000'];
  }

  /// Returns the best backend URL, probing live candidates at most once per
  /// process. Pass `force: true` after a failed request to re-discover.
  static Future<String> resolveBaseUrl({bool force = false}) {
    if (!force) {
      if (_resolved != null) return Future.value(_resolved);
      if (_inFlight != null) return _inFlight!;
    }
    final future = _doResolve(force: force);
    if (!force) _inFlight = future;
    return future;
  }

  static Future<String> _doResolve({required bool force}) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. A saved URL wins only while it is reachable. A stale manual value
      //    must not prevent USB/LAN auto-discovery from recovering.
      final manual = prefs.getString(_manualUrlKey);
      if (manual != null && manual.isNotEmpty) {
        if (await _isReachable(manual)) {
          _resolved = manual;
          return manual;
        }
        debugPrint(
            'ApiConfig: saved URL $manual is unreachable - auto-discovering.');
      }

      // 2. Reuse a previously discovered working URL on later launches, but
      //    verify it still answers so a stale cache (e.g. a USB tunnel that
      //    was dropped) never wastes a request on a dead address.
      if (!force) {
        final cached = prefs.getString(_autoUrlKey);
        if (cached != null && cached.isNotEmpty) {
          if (await _isReachable(cached)) {
            _resolved = cached;
            return cached;
          }
          debugPrint(
              'ApiConfig: cached URL $cached no longer reachable - re-discovering.');
        }
      }

      // 3. Otherwise probe candidates until one answers.
      for (final candidate in _candidates) {
        if (await _isReachable(candidate)) {
          _resolved = candidate;
          try {
            await prefs.setString(_autoUrlKey, candidate);
          } catch (_) {
            // Best-effort cache only.
          }
          return candidate;
        }
      }
    } catch (e) {
      debugPrint('ApiConfig.resolveBaseUrl error: $e');
    }

    final fallback = defaultBaseUrl;
    _resolved = fallback;
    return fallback;
  }

  static Future<bool> _isReachable(String baseUrl) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/docs'))
          .timeout(const Duration(milliseconds: 1200));
      // Any HTTP answer (even a 4xx) proves a backend answered here.
      return response.statusCode < 500;
    } catch (_) {
      return false;
    }
  }
}
