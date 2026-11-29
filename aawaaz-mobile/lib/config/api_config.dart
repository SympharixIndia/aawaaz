import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Backend connection settings, read from the bundled `.env` (see §1.1 of SPEC_V3).
/// Falls back to emulator defaults if `.env` isn't loaded (e.g. in widget tests).
class ApiConfig {
  static String _get(String key, String fallback) =>
      dotenv.isInitialized ? (dotenv.maybeGet(key) ?? fallback) : fallback;

  static String get scheme => _get('API_SCHEME', 'http');
  static String get host => _get('API_HOST', '10.0.2.2');
  static String get port => _get('API_PORT', '8080');

  /// On web the app is served by the backend itself, so we talk to the same
  /// origin the browser loaded — whatever host/port that is (no `.env` needed).
  /// On mobile there's no page origin, so we use the `.env` host/port.
  static String get baseUrl =>
      kIsWeb ? Uri.base.origin : '$scheme://$host:$port';
}
