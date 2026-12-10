import 'package:flutter/foundation.dart';

class ApiConfig {
  static const String _baseUrlLocalhost = 'http://localhost:5027';
  static const String _baseUrlAndroidEmulator = 'http://10.0.2.2:5027';
  static const String _configuredBaseUrl = String.fromEnvironment(
    'ONLIUM_API_BASE_URL',
  );
  static const String _configuredTicketDeskBaseUrl = String.fromEnvironment(
    'TICKETDESK_BASE_URL',
  );

  static Uri get ticketDeskBaseUri {
    final value = _configuredTicketDeskBaseUrl.trim();
    if (value.isEmpty) {
      throw StateError(
        'Set TICKETDESK_BASE_URL to the TicketDesk origin to enable direct access.',
      );
    }

    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError.value(
        value,
        'TICKETDESK_BASE_URL',
        'Must be a TicketDesk origin without credentials, path, query, or fragment.',
      );
    }

    final isHttps = uri.scheme == 'https';
    final isLocalDebugHttp =
        kDebugMode &&
        uri.scheme == 'http' &&
        const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host);
    if (!isHttps && !isLocalDebugHttp) {
      throw ArgumentError.value(
        value,
        'TICKETDESK_BASE_URL',
        'Use HTTPS, except for localhost during debug builds.',
      );
    }

    return uri.replace(path: '');
  }

  static String get baseUrl {
    final configuredBaseUrl = _configuredBaseUrl.trim();
    if (configuredBaseUrl.isNotEmpty) {
      return _validateBaseUrl(configuredBaseUrl);
    }

    if (!kDebugMode) {
      throw StateError(
        'Set ONLIUM_API_BASE_URL to the deployed HTTPS API origin.',
      );
    }

    if (kIsWeb) return _baseUrlLocalhost;

    return switch (defaultTargetPlatform) {
      TargetPlatform.android => _baseUrlAndroidEmulator,
      _ => _baseUrlLocalhost,
    };
  }

  static String _validateBaseUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError.value(
        value,
        'ONLIUM_API_BASE_URL',
        'Must be an API origin without credentials, path, query, or fragment.',
      );
    }

    final isHttps = uri.scheme == 'https';
    final isLocalDebugHttp =
        kDebugMode &&
        uri.scheme == 'http' &&
        const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host);
    if (!isHttps && !isLocalDebugHttp) {
      throw ArgumentError.value(
        value,
        'ONLIUM_API_BASE_URL',
        'Use HTTPS, except for localhost during debug builds.',
      );
    }

    return uri.replace(path: '').toString().replaceFirst(RegExp(r'/$'), '');
  }
}
