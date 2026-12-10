import "dart:convert";
import "package:http/http.dart" as http;
import "../config/api_config.dart";
import "../models/auth_response.dart";
import "auth_session_storage.dart";

class AuthService {
  static Future<String?> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
  }) async {
    final uri = Uri.parse("${ApiConfig.baseUrl}/api/Auth/register");

    final response = await http.post(
      uri,
      headers: {"Content-Type": "application/json", "Accept": "*/*"},
      body: jsonEncode({
        "email": email.trim(),
        "password": password.trim(),
        "firstName": firstName.trim(),
        "lastName": lastName.trim(),
      }),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data["message"]?.toString() ?? "Student registered successfully.";
    }

    try {
      final data = jsonDecode(response.body);
      return data["message"]?.toString() ?? "Registration failed.";
    } catch (_) {
      return "Registration failed. Status: ${response.statusCode}";
    }
  }

  static Future<AuthResponse?> login({
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse("${ApiConfig.baseUrl}/api/Auth/login");

    final response = await http.post(
      uri,
      headers: {"Content-Type": "application/json", "Accept": "*/*"},
      body: jsonEncode({"email": email.trim(), "password": password.trim()}),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final auth = AuthResponse.fromJson(data);

      await AuthSessionStorage.saveSession(
        token: auth.token,
        email: auth.email,
        fullName: auth.fullName,
        role: auth.role,
      );

      return auth;
    }

    return null;
  }

  static Future<String?> getToken() async {
    return AuthSessionStorage.getToken();
  }

  static Future<void> logout() async {
    await AuthSessionStorage.clearSession();
  }
}
