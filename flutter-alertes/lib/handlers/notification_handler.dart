import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';

// Canaux Android — créés une seule fois au démarrage de l'app
const AndroidNotificationChannel channelUrgent = AndroidNotificationChannel(
  'alertes_urgentes',
  'Alertes Urgentes',
  description: 'Alertes de chute nécessitant une action immédiate',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
  enableLights: true,
  ledColor: Color(0xFFE53935),
);

const AndroidNotificationChannel channelDefault = AndroidNotificationChannel(
  'alertes_standard',
  'Alertes Standard',
  description: 'Confirmations et notifications système',
  importance: Importance.high,
  playSound: true,
);

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

Future<void> initLocalNotifications() async {
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    ),
  );

  await localNotifications.initialize(initSettings);

  // Créer les canaux Android
  final androidPlugin =
      localNotifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.createNotificationChannel(channelUrgent);
  await androidPlugin?.createNotificationChannel(channelDefault);
}

// Handler appelé quand l'app est FERMÉE ou en BACKGROUND
// Doit être une fonction top-level (pas dans une classe)
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await initLocalNotifications();

  _showLocalNotification(message);
}

void _showLocalNotification(RemoteMessage message) {
  final data = message.data;
  final title = data['title'] as String? ??
      message.notification?.title ??
      'Alerte';
  final body = data['message'] as String? ??
      message.notification?.body ??
      '';
  final priority = int.tryParse(data['priority'] as String? ?? '3') ?? 3;
  final isUrgent = priority >= 4;

  final channel = isUrgent ? channelUrgent : channelDefault;

  localNotifications.show(
    message.hashCode,
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: channel.importance,
        priority:
            isUrgent ? Priority.max : Priority.high,
        playSound: true,
        enableVibration: true,
        color: isUrgent
            ? const Color(0xFFE53935)
            : const Color(0xFF00AEEF),
        icon: '@mipmap/ic_launcher',
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: isUrgent
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
    ),
  );
}

// À appeler dans main() pour gérer les messages FCM en foreground
void setupForegroundNotifications() {
  FirebaseMessaging.onMessage.listen((message) {
    _showLocalNotification(message);
  });
}
