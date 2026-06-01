import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import 'config/theme.dart';
import 'firebase_options.dart';
import 'handlers/notification_handler.dart';
import 'providers/alertes_provider.dart';
import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/backend_service.dart';
import 'services/ntfy_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Handler pour les messages FCM reçus app FERMÉE / BACKGROUND
  FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);

  // Initialiser les notifications locales (foreground)
  await initLocalNotifications();

  // Afficher les notifications FCM en foreground
  setupForegroundNotifications();

  // Demander la permission iOS
  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
    criticalAlert: true,
  );

  // iOS — afficher la notification même si l'app est en foreground
  await FirebaseMessaging.instance
      .setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  runApp(const AlertesApp());
}

class AlertesApp extends StatelessWidget {
  const AlertesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AlertesProvider(
        ntfyService: NtfyService(),
        backendService: BackendService(),
        storage: const FlutterSecureStorage(
          aOptions: AndroidOptions(encryptedSharedPreferences: true),
        ),
      ),
      child: MaterialApp(
        title: 'Alertes Aidants',
        theme: buildTheme(),
        home: const _AppRouter(),
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}

class _AppRouter extends StatefulWidget {
  const _AppRouter();

  @override
  State<_AppRouter> createState() => _AppRouterState();
}

class _AppRouterState extends State<_AppRouter> {
  bool? _hasCredentials;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final provider = context.read<AlertesProvider>();
    final has = await provider.hasCredentials();

    if (has) {
      await provider.initialize();
    }

    if (mounted) setState(() => _hasCredentials = has);
  }

  @override
  Widget build(BuildContext context) {
    if (_hasCredentials == null) {
      return const Scaffold(
        backgroundColor: kBackground,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: kPrimary),
              SizedBox(height: 16),
              Text(
                'Connexion…',
                style: TextStyle(color: kGrey, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    return _hasCredentials! ? const HomeScreen() : const SetupScreen();
  }
}
