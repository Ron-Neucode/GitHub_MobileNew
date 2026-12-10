import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/auth_provider.dart';
import 'providers/enrollment_provider.dart';
import 'screens/auth/auth_gate.dart';
import 'services/data_sync_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => EnrollmentProvider()),
        ChangeNotifierProxyProvider<AuthProvider, DataSyncService>(
          create: (_) => DataSyncService(),
          update: (_, authProvider, dataSyncService) {
            final service = dataSyncService!;
            service.updateToken(
              authProvider.isAuthenticated ? authProvider.token : null,
            );
            return service;
          },
        ),
      ],
      child: MaterialApp(
        title: 'Onlium Mobile',
        debugShowCheckedModeBanner: false,
        restorationScopeId: 'onlium_mobile',
        theme: AppTheme.light,
        home: const AuthGate(),
      ),
    );
  }
}
