import 'package:flutter/foundation.dart';

class ApiConfig {
  static const String baseUrlWindows = 'https://localhost:7164';
  static const String baseUrlAndroidEmulator = 'https://10.0.2.2:7164';
  static const String baseUrlPhone = 'https://192.168.1.100:7164';
  static const String _configuredBaseUrl = String.fromEnvironment(
    'ONLIUM_API_BASE_URL',
  );

  static String get baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (kIsWeb) return baseUrlWindows;

    return switch (defaultTargetPlatform) {
      TargetPlatform.android => baseUrlAndroidEmulator,
      TargetPlatform.iOS => baseUrlPhone,
      _ => baseUrlWindows,
    };
  }
}
