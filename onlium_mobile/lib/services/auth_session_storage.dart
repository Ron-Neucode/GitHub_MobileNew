import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthSessionStorage {
  AuthSessionStorage._();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static const _keys = <String>[
    'token',
    'email',
    'fullName',
    'role',
    'firstName',
    'lastName',
    'phoneNumber',
    'address',
    'birthDate',
  ];

  static Future<Map<String, String?>> loadSession() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final session = <String, String?>{};
      for (final key in _keys) {
        session[key] = prefs.getString(key);
      }
      return session;
    }

    final session = <String, String?>{};
    for (final key in _keys) {
      session[key] = await _secureStorage.read(key: key);
    }

    final hasSecureSession =
        session['token'] != null && session['token']!.isNotEmpty;
    if (hasSecureSession) {
      return session;
    }

    final prefs = await SharedPreferences.getInstance();
    for (final key in _keys) {
      final legacyValue = prefs.getString(key);
      if (legacyValue != null) {
        await _secureStorage.write(key: key, value: legacyValue);
        session[key] = legacyValue;
        await prefs.remove(key);
      }
    }

    return session;
  }

  static Future<void> saveSession({
    required String token,
    required String email,
    required String fullName,
    required String role,
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? address,
    String? birthDate,
  }) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('token', token);
      await prefs.setString('email', email);
      await prefs.setString('fullName', fullName);
      await prefs.setString('role', role);
      await _writeWebOptional(prefs, 'firstName', firstName);
      await _writeWebOptional(prefs, 'lastName', lastName);
      await _writeWebOptional(prefs, 'phoneNumber', phoneNumber);
      await _writeWebOptional(prefs, 'address', address);
      await _writeWebOptional(prefs, 'birthDate', birthDate);
      return;
    }

    await _secureStorage.write(key: 'token', value: token);
    await _secureStorage.write(key: 'email', value: email);
    await _secureStorage.write(key: 'fullName', value: fullName);
    await _secureStorage.write(key: 'role', value: role);

    await _writeOptional('firstName', firstName);
    await _writeOptional('lastName', lastName);
    await _writeOptional('phoneNumber', phoneNumber);
    await _writeOptional('address', address);
    await _writeOptional('birthDate', birthDate);

    final prefs = await SharedPreferences.getInstance();
    for (final key in _keys) {
      await prefs.remove(key);
    }
  }

  static Future<void> saveProfile({
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? address,
    String? birthDate,
    String? fullName,
  }) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await _writeWebOptional(prefs, 'firstName', firstName);
      await _writeWebOptional(prefs, 'lastName', lastName);
      await _writeWebOptional(prefs, 'phoneNumber', phoneNumber);
      await _writeWebOptional(prefs, 'address', address);
      await _writeWebOptional(prefs, 'birthDate', birthDate);
      await _writeWebOptional(prefs, 'fullName', fullName);
      return;
    }

    await _writeOptional('firstName', firstName);
    await _writeOptional('lastName', lastName);
    await _writeOptional('phoneNumber', phoneNumber);
    await _writeOptional('address', address);
    await _writeOptional('birthDate', birthDate);
    await _writeOptional('fullName', fullName);
  }

  static Future<String?> getToken() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('token');
    }
    return _secureStorage.read(key: 'token');
  }

  static Future<void> clearSession() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      for (final key in _keys) {
        await prefs.remove(key);
      }
      return;
    }

    await _secureStorage.deleteAll();

    final prefs = await SharedPreferences.getInstance();
    for (final key in _keys) {
      await prefs.remove(key);
    }
  }

  static Future<void> _writeOptional(String key, String? value) async {
    if (value == null || value.isEmpty) {
      return;
    }
    await _secureStorage.write(key: key, value: value);
  }

  static Future<void> _writeWebOptional(
    SharedPreferences prefs,
    String key,
    String? value,
  ) async {
    if (value == null || value.isEmpty) {
      return;
    }
    await prefs.setString(key, value);
  }
}
