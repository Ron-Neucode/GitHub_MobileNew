import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onlium_mobile/providers/auth_provider.dart';
import 'package:onlium_mobile/screens/auth/auth_gate.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('admin accounts are directed to the web portal', (tester) async {
    SharedPreferences.setMockInitialValues({
      'token': 'test-token',
      'role': 'Admin',
    });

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
}
