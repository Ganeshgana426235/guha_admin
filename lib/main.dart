import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:guha_admin/screens/organisations_screen.dart';
import 'package:guha_admin/screens/sample_tags_screen.dart';
import 'package:guha_admin/screens/store_requests_screen.dart';
import 'package:guha_admin/screens/store_screen.dart';
import 'firebase_options.dart'; 
import 'screens/dashboard_screen.dart';
import 'screens/user_management_screen.dart';
import 'screens/template_screen.dart';
import 'screens/sample_templates_screen.dart'; // Added import for Sample Templates
import 'screens/login_screen.dart';
import 'screens/requests_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const IDMasterApp());
}

class IDMasterApp extends StatelessWidget {
  const IDMasterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ID Master Admin',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueAccent),
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        useMaterial3: true,
      ),
      // Use home with a StreamBuilder to handle auth state persistence
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (snapshot.hasData) {
            return const DashboardScreen();
          }
          return const LoginScreen();
        },
      ),
      routes: {
        '/dashboard': (context) => const DashboardScreen(),
        '/users': (context) => const UserManagementScreen(),
        '/templates': (context) => const TemplateScreen(),
        '/sample_templates': (context) => const SampleTemplatesScreen(), 
        '/organisations': (context) => const OrganisationsScreen(), 
        '/sample_tags': (context) => const SampleTagsScreen(), // Added route mapping
        '/requests': (context) => const RequestsScreen(),
        "/store": (context) => const StoreScreen(),
        "/store_requests": (context) => const StoreRequestsScreen(),
      },
    );
  }
}