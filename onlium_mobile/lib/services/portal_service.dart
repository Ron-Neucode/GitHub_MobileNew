import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

class PortalServiceException implements Exception {
  final String message;

  const PortalServiceException(this.message);

  @override
  String toString() => message;
}

class PortalService {
  static Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  static Map<String, String> _headers(String token, {bool json = false}) => {
    'Accept': 'application/json',
    'Authorization': 'Bearer $token',
    if (json) 'Content-Type': 'application/json',
  };

  static Future<List<Map<String, dynamic>>> _getList(
    String path,
    String token, {
    Map<String, String>? query,
  }) async {
    final response = await http.get(
      _uri(path, query),
      headers: _headers(token),
    );
    _ensureSuccess(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const PortalServiceException(
        'The server returned an invalid list.',
      );
    }
    return decoded
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  static Future<Map<String, dynamic>> _sendJson(
    String method,
    String path,
    String token, {
    Map<String, dynamic>? body,
  }) async {
    final uri = _uri(path);
    final headers = _headers(token, json: body != null);
    final encoded = body == null ? null : jsonEncode(body);
    final response = switch (method) {
      'POST' => await http.post(uri, headers: headers, body: encoded),
      'PUT' => await http.put(uri, headers: headers, body: encoded),
      'DELETE' => await http.delete(uri, headers: headers),
      _ => throw ArgumentError.value(method, 'method'),
    };
    _ensureSuccess(response);
    if (response.body.isEmpty) return {};
    final decoded = jsonDecode(response.body);
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  static void _ensureSuccess(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    var message = 'Request failed (${response.statusCode}).';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['message'] != null) {
        message = decoded['message'].toString();
      }
    } on FormatException {
      // The server may return a non-JSON error body.
    }
    throw PortalServiceException(message);
  }

  static Future<Map<String, dynamic>> validateInstructorInvitation(
    String invitationToken,
  ) async {
    final response = await http.post(
      _uri('auth/instructor-invitations/validate'),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'token': invitationToken.trim()}),
    );
    _ensureSuccess(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const PortalServiceException(
        'The server returned an invalid invitation response.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  static Future<void> completeInstructorInvitation({
    required String invitationToken,
    required String password,
  }) async {
    final response = await http.post(
      _uri('auth/instructor-invitations/complete'),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'token': invitationToken.trim(), 'password': password}),
    );
    _ensureSuccess(response);
  }

  static Future<List<Map<String, dynamic>>> getInstructorClasses(
    String token,
  ) => _getList('instructor/classes', token);

  static Future<List<Map<String, dynamic>>> getAttendance(
    String token,
    String classId,
    DateTime date,
  ) async {
    final result = await http.get(
      _uri('instructor/classes/$classId/attendance', {'date': _dateOnly(date)}),
      headers: _headers(token),
    );
    _ensureSuccess(result);
    final decoded = jsonDecode(result.body);
    if (decoded is! Map || decoded['students'] is! List) {
      throw const PortalServiceException(
        'The server returned an invalid roster.',
      );
    }
    return (decoded['students'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  static Future<void> saveAttendance(
    String token,
    String classId,
    DateTime date,
    List<Map<String, dynamic>> students,
  ) async {
    await _sendJson(
      'PUT',
      'instructor/classes/$classId/attendance',
      token,
      body: {'date': _dateOnly(date), 'students': students},
    );
  }

  static Future<List<Map<String, dynamic>>> getAttendanceReport(
    String token,
    String classId,
    DateTime from,
    DateTime to,
  ) async {
    final response = await http.get(
      _uri('instructor/classes/$classId/attendance/report', {
        'from': _dateOnly(from),
        'to': _dateOnly(to),
      }),
      headers: _headers(token),
    );
    _ensureSuccess(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map || decoded['students'] is! List) {
      throw const PortalServiceException(
        'The server returned an invalid report.',
      );
    }
    return (decoded['students'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getInstructorAnnouncements(
    String token,
  ) => _getList('instructor/announcements', token);

  static Future<List<Map<String, dynamic>>> getInstructorIssueTickets(
    String token,
  ) => _getList('instructor/helpdesk/tickets', token);

  static Future<Map<String, dynamic>> createInstructorIssueTicket(
    String token, {
    required String title,
    required String description,
    required String category,
    required String priority,
    required String location,
  }) async {
    final response = await http.post(
      _uri('instructor/helpdesk/tickets'),
      headers: _headers(token, json: true),
      body: jsonEncode({
        'title': title,
        'description': description,
        'category': category,
        'priority': priority,
        'location': location,
      }),
    );
    _ensureSuccess(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map || decoded['id'] == null) {
      throw const PortalServiceException(
        'The server returned an invalid issue report.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  static Future<List<Map<String, dynamic>>> getInstructorIssueReplies(
    String token,
    String ticketId,
  ) => _getList('instructor/helpdesk/tickets/$ticketId/replies', token);

  static Future<Map<String, dynamic>> createInstructorIssueReply(
    String token,
    String ticketId, {
    required String message,
  }) => _sendJson(
    'POST',
    'instructor/helpdesk/tickets/$ticketId/replies',
    token,
    body: {'message': message},
  );

  static Future<List<Map<String, dynamic>>> getInstructorIssueNotifications(
    String token,
  ) => _getList('instructor/helpdesk/notifications', token);

  static Future<void> markInstructorIssueNotificationRead(
    String token,
    String notificationId,
  ) async {
    await _sendJson(
      'POST',
      'instructor/helpdesk/notifications/$notificationId/read',
      token,
    );
  }

  static Future<String> createInstructorTicketDeskSession(String token) async {
    final response = await _sendJson('POST', 'instructor/helpdesk/sso', token);
    final ticketDeskToken = response['token']?.toString();
    if (ticketDeskToken == null || ticketDeskToken.isEmpty) {
      throw const PortalServiceException(
        'The server returned an invalid TicketDesk sign-in.',
      );
    }
    return ticketDeskToken;
  }

  static Future<void> saveAnnouncement(
    String token, {
    String? id,
    required String classId,
    required String title,
    required String description,
    DateTime? eventDate,
  }) async {
    final body = <String, dynamic>{
      'sectionStudyLoadId': classId,
      'title': title,
      'description': description,
      'eventDate': eventDate?.toIso8601String(),
    };
    await _sendJson(
      id == null ? 'POST' : 'PUT',
      id == null ? 'instructor/announcements' : 'instructor/announcements/$id',
      token,
      body: body,
    );
  }

  static Future<void> deleteAnnouncement(String token, String id) async {
    await _sendJson('DELETE', 'instructor/announcements/$id', token);
  }

  static Future<List<Map<String, dynamic>>> getClassMaterials(
    String token,
    String classId,
  ) => _getList('instructor/classes/$classId/materials', token);

  static Future<void> addClassMaterial(
    String token, {
    required String classId,
    required String title,
    required String description,
    DateTime? dueDate,
    PlatformFile? file,
    String? url,
  }) async {
    if (file != null) {
      final extension = file.extension?.toLowerCase();
      if (!const {
        'pdf',
        'docx',
        'pptx',
        'xlsx',
        'csv',
        'txt',
        'png',
        'jpg',
        'jpeg',
      }.contains(extension)) {
        throw const PortalServiceException(
          'This file type is not supported for class materials.',
        );
      }
      final fileSize = await file.length();
      if (fileSize == null) {
        throw const PortalServiceException(
          'The selected file size could not be determined.',
        );
      }
      if (fileSize > 20 * 1024 * 1024) {
        throw const PortalServiceException(
          'Class material files must be 20 MB or smaller.',
        );
      }
    }
    if (file == null) {
      final parsedUrl = Uri.tryParse(url ?? '');
      if (parsedUrl == null ||
          parsedUrl.scheme != 'https' ||
          parsedUrl.host.isEmpty) {
        throw const PortalServiceException(
          'Class material links must use HTTPS.',
        );
      }
    }
    final request = http.MultipartRequest(
      'POST',
      _uri('instructor/classes/$classId/materials'),
    )..headers.addAll(_headers(token));
    request.fields['title'] = title;
    request.fields['description'] = description;
    if (dueDate != null) {
      request.fields['dueDate'] =
          '${dueDate.year.toString().padLeft(4, '0')}-'
          '${dueDate.month.toString().padLeft(2, '0')}-'
          '${dueDate.day.toString().padLeft(2, '0')}';
    }
    if (file != null) {
      final bytes = await file.readAsBytes();
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: file.name),
      );
    } else if (url != null && url.trim().isNotEmpty) {
      request.fields['url'] = url.trim();
    }

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    _ensureSuccess(response);
  }

  static Future<void> deleteClassMaterial(String token, String id) async {
    await _sendJson('DELETE', 'instructor/materials/$id', token);
  }

  static Future<void> saveInstructorMaterial(
    String token, {
    required String id,
    required String fileName,
  }) async {
    final response = await http.get(
      _uri('class-materials/$id/file'),
      headers: _headers(token),
    );
    _ensureSuccess(response);
    final savedPath = await FilePicker.saveFile(
      dialogTitle: 'Save class material',
      fileName: fileName,
      bytes: Uint8List.fromList(response.bodyBytes),
    );
    if (savedPath == null) {
      throw const PortalServiceException('The file was not saved.');
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentAnnouncements(
    String token,
  ) => _getList('SchoolCalendar/class-announcements', token);

  static Future<List<Map<String, dynamic>>> getSchoolCalendarEvents(
    String token,
  ) => _getList('SchoolCalendar/events', token);

  static Future<List<Map<String, dynamic>>> getStudentMaterials(String token) =>
      _getList('student/class-materials', token);

  static Future<List<Map<String, dynamic>>> getStudentApplications(
    String token,
  ) => _getList('Applications/mine', token);

  static Future<List<Map<String, dynamic>>> getPaymentRequests(String token) =>
      _getList('payment-requests/mine', token);

  static Future<void> uploadPaymentReceipt(
    String token, {
    required String applicationId,
    required PlatformFile file,
  }) async {
    final extension = file.extension?.toLowerCase();
    if (!const {'jpg', 'jpeg', 'png', 'pdf'}.contains(extension)) {
      throw const PortalServiceException('Choose a JPG, PNG, or PDF receipt.');
    }
    final fileSize = await file.length();
    if (fileSize == null) {
      throw const PortalServiceException(
        'The selected receipt size could not be determined.',
      );
    }
    if (fileSize > 5 * 1024 * 1024) {
      throw const PortalServiceException(
        'Receipt files must be 5 MB or smaller.',
      );
    }
    final bytes = await file.readAsBytes();

    final request = http.MultipartRequest(
      'POST',
      _uri('payment-requests/applications/$applicationId/receipt'),
    )..headers.addAll(_headers(token));
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: file.name),
    );
    final response = await http.Response.fromStream(await request.send());
    _ensureSuccess(response);
  }

  static Future<void> savePaymentReceipt(
    String token, {
    required String paymentRequestId,
    required String fileName,
  }) async {
    final response = await http.get(
      _uri('payment-requests/$paymentRequestId/receipt'),
      headers: _headers(token),
    );
    _ensureSuccess(response);
    final savedPath = await FilePicker.saveFile(
      dialogTitle: 'Save payment receipt',
      fileName: fileName,
      bytes: Uint8List.fromList(response.bodyBytes),
    );
    if (savedPath == null) {
      throw const PortalServiceException('The receipt was not saved.');
    }
  }

  static Future<void> saveStudentMaterial(
    String token, {
    required String id,
    required String fileName,
  }) async {
    final response = await http.get(
      _uri('class-materials/$id/file'),
      headers: _headers(token),
    );
    _ensureSuccess(response);
    final bytes = Uint8List.fromList(response.bodyBytes);
    final savedPath = await FilePicker.saveFile(
      dialogTitle: 'Save class material',
      fileName: fileName,
      bytes: bytes,
    );
    if (savedPath == null) {
      throw const PortalServiceException('The file was not saved.');
    }
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
