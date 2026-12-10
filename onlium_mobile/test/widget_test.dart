import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onlium_mobile/providers/auth_provider.dart';
import 'package:onlium_mobile/screens/auth/auth_gate.dart';
import 'package:onlium_mobile/screens/auth/forgot_password_screen.dart';
import 'package:onlium_mobile/screens/auth/login_screen.dart';
import 'package:onlium_mobile/screens/auth/register_screen.dart';
import 'package:onlium_mobile/screens/auth/startup_screen.dart';
import 'package:onlium_mobile/screens/enrollment/continuing_enrollment.dart';
import 'package:onlium_mobile/screens/enrollment/enrollment_screen.dart';
import 'package:onlium_mobile/screens/instructor/instructor_issue_reports_screen.dart';
import 'package:onlium_mobile/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final secureStorageData = <String, String>{};

  setUp(() {
    secureStorageData.clear();
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      secureStorageData,
    );
  });

  testWidgets('enrollment draft initializes after restoration registration', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        restorationScopeId: 'test_app',
        home: Scaffold(
          body: BaseEnrollmentScreen(
            studentType: EnrollmentStudentType.newIncoming,
            requiredDocuments: ['Report Card'],
            existingDraft: {
              'id': 'draft-id',
              'studentType': 'NewIncoming',
              'firstName': 'Avery',
            },
          ),
        ),
      ),
    );

    expect(find.text('Avery'), findsOneWidget);
  });

  testWidgets('continuing enrollment requires a supported gender', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(home: Scaffold(body: ContinuingEnrollment())),
      ),
    );
    await tester.pumpAndSettle();

    final genderField = find.byType(DropdownButtonFormField<String>);
    expect(genderField, findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(genderField)
          .validator
          ?.call(null),
      'Please select your gender',
    );

    await tester.tap(genderField);
    await tester.pumpAndSettle();
    expect(find.text('Male'), findsOneWidget);
    expect(find.text('Female'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('continuing enrollment pre-fills prior application gender', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(
          home: Scaffold(
            body: ContinuingEnrollment(
              previousApplication: {
                'id': 'previous-application',
                'programCode': 'BSIT',
                'gender': 'Female',
                'preferredSchedule': 'Afternoon',
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stringDropdowns = tester
        .widgetList<DropdownButtonFormField<String>>(
          find.byType(DropdownButtonFormField<String>),
        )
        .map((dropdown) => dropdown.initialValue)
        .toList();
    expect(stringDropdowns, contains('Female'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('issue reports require title, description, and location', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: InstructorIssueReportsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Submit issue report'));
    await tester.pumpAndSettle();

    expect(find.text('This field is required.'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ticket conversation fits a short viewport', (tester) async {
    tester.view.physicalSize = const Size(1620, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'token': 'test-token',
      'role': 'Instructor',
    });
    final authProvider = AuthProvider();
    addTearDown(authProvider.dispose);

    await http.runWithClient(
      () async {
        expect(
          await authProvider.login('instructor@example.com', 'password'),
          isTrue,
        );
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: authProvider,
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(body: InstructorIssueReportsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('View conversation'), findsOneWidget);
        await tester.ensureVisible(find.text('View conversation'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('View conversation'));
        await tester.pumpAndSettle();

        expect(find.text('2 replies'), findsOneWidget);
        expect(find.text('Send reply'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/Auth/login')) {
          return http.Response(
            jsonEncode({
              'token': 'test-token',
              'email': 'instructor@example.com',
              'fullName': 'Instructor',
              'role': 'Instructor',
            }),
            200,
          );
        }
        if (path.endsWith('/notifications')) {
          return http.Response('[]', 200);
        }
        if (path.endsWith('/tickets/1/replies')) {
          return http.Response(
            jsonEncode([
              {
                'id': 1,
                'message': 'First message',
                'authorName': 'Instructor',
                'authorRole': 'user',
                'createdAt': '2026-11-25T10:17:00Z',
              },
              {
                'id': 2,
                'message': 'Second message',
                'authorName': 'Support',
                'authorRole': 'technician',
                'createdAt': '2026-11-25T10:20:00Z',
              },
            ]),
            200,
          );
        }
        return http.Response(
          jsonEncode([
            {
              'id': 1,
              'title': 'Broken keyboard',
              'description': 'It will not work',
              'category': 'Hardware',
              'priority': 'Medium',
              'status': 'Open',
              'location': 'Room 1',
              'createdAt': '2026-11-25T10:00:00Z',
            },
          ]),
          200,
        );
      }),
    );
  });

  testWidgets('admin accounts are directed to the web portal', (tester) async {
    secureStorageData
      ..['token'] = 'test-token'
      ..['role'] = 'Admin';

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(home: AuthGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'Please use the web portal for administrator access.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('auth screens render in a mobile-sized viewport', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const StartupScreen()),
    );
    expect(find.text('Your campus,\nin your pocket.'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(theme: AppTheme.light, home: const LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(theme: AppTheme.light, home: const RegisterScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Join Onlium'), findsOneWidget);
    expect(find.text('First name'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const ForgotPasswordScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.text('Send reset code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
