# PROMPT — Intégration Ntfy + FCM dans une application Flutter
# À coller directement dans Claude Code dans le répertoire racine de ton projet Flutter

---

## Contexte du projet

Je développe une application Flutter pour un système de détection de chutes de personnes âgées.
J'ai un serveur **Ntfy auto-hébergé** sur mon VPS (`https://ntfy.srv1456553.hstgr.cloud`)
qui reçoit les alertes depuis un Raspberry Pi et doit les pousser vers l'application mobile.

Je veux utiliser **Ntfy comme backend de notifications** avec les **push natifs FCM (Android)**
et **APNs (iOS)** — Option B — afin que les aidants reçoivent les alertes même application fermée.

---

## Architecture cible

```
Raspberry Pi
    │  POST alerte chute
    ▼
Serveur Ntfy (VPS)
    │
    ├──▶ FCM (Firebase Cloud Messaging) ──▶ Android (app fermée)
    └──▶ APNs (Apple Push Notifications) ──▶ iOS (app fermée)
                                                │
                                                ▼
                                        App Flutter (aidant)
                                        ├── Notification push reçue
                                        ├── Bouton "Je m'en charge"
                                        └── Confirmation aux autres aidants
```

---

## Informations serveur Ntfy

```
URL           : https://ntfy.srv1456553.hstgr.cloud
Auth          : Basic auth (login + mot de passe par utilisateur)
Auth par défaut : deny-all (aucun accès anonyme)
Topics        : alerte-{prenom}-{id}  (ex: alerte-roger-1)
Admin user    : admin (seul compte qui publie)
Aidants       : comptes read-only, un par aidant
```

---

## Ce que tu dois faire

### Étape 1 — Configuration Firebase (FCM)

1. Créer le fichier `firebase_options.dart` avec FlutterFire CLI
2. Ajouter `firebase_core` et `firebase_messaging` dans `pubspec.yaml`
3. Configurer `google-services.json` (Android) et `GoogleService-Info.plist` (iOS)
4. Initialiser Firebase dans `main.dart`

### Étape 2 — Configuration Ntfy côté serveur

Modifier le fichier `/opt/ntfy-deploy/ntfy/server.yml` sur le VPS pour activer FCM :

```yaml
# Ajouter ces lignes dans server.yml
firebase-key-file: /etc/ntfy/firebase-credentials.json
```

Et pour iOS/APNs :
```yaml
apns-key-file:  /etc/ntfy/apns-key.p8
apns-key-id:    XXXXXXXXXX      # À remplacer
apns-team-id:   XXXXXXXXXX      # À remplacer
apns-bundle-id: com.tonapp.alerteschutes  # À adapter
```

Créer le script `scripts/upload_fcm_config.sh` qui :
- Copie `firebase-credentials.json` dans le container Ntfy
- Redémarre le container pour prendre en compte la config
- Vérifie que Ntfy a bien chargé la config FCM

### Étape 3 — Enregistrement du device token Flutter

Créer le service `lib/services/ntfy_service.dart` qui :

1. **Récupère le FCM token** du device au démarrage
2. **S'enregistre auprès de Ntfy** en envoyant le token via l'API
3. **S'abonne aux topics** correspondant aux seniors de cet aidant
4. **Écoute les messages** en foreground via `FirebaseMessaging.onMessage`
5. **Gère les messages** en background via `FirebaseMessaging.onBackgroundMessage`
6. **Stocke les credentials** Ntfy (login/mot de passe) en local avec `flutter_secure_storage`

```dart
// Interface attendue du service
class NtfyService {
  // Initialisation complète au démarrage de l'app
  Future<void> initialize({
    required String ntfyUrl,
    required String username,
    required String password,
    required List<String> topics,  // ex: ['alerte-roger-1', 'alerte-helene-2']
  });

  // Enregistre le device token FCM auprès du serveur Ntfy
  Future<void> registerDeviceToken(String fcmToken, String topic);

  // Envoie la confirmation "Je m'en charge" au backend
  Future<void> confirmerPriseEnCharge({
    required int seniorId,
    required String aidantNom,
  });

  // Stream d'alertes reçues (pour l'UI)
  Stream<AlerteChute> get alertesStream;
}
```

### Étape 4 — Modèles de données

Créer `lib/models/alerte.dart` :

```dart
class AlerteChute {
  final int seniorId;
  final String seniorPrenom;
  final String adresse;
  final DateTime timestamp;
  final String topic;
  bool priseEnCharge;
  String? priseEnChargeParNom;
}
```

Créer `lib/models/aidant.dart` :

```dart
class Aidant {
  final String prenom;
  final String nom;
  final String email;
  final String ntfyUsername;
  final List<String> topics;  // topics de ses seniors
}
```

### Étape 5 — Écrans Flutter

#### Écran de configuration (premier lancement)
Fichier : `lib/screens/setup_screen.dart`

- Champ : URL du serveur Ntfy
- Champ : Identifiant (email)
- Champ : Mot de passe
- Bouton : "Se connecter"
- Validation : appel API Ntfy pour vérifier les credentials
- Sauvegarde des credentials dans `flutter_secure_storage`

#### Écran principal — Liste des alertes
Fichier : `lib/screens/home_screen.dart`

- Liste des alertes reçues (les plus récentes en haut)
- Chaque alerte affiche : nom du senior, heure, adresse
- Badge rouge si non prise en charge
- Badge vert si prise en charge (avec nom de l'aidant responsable)
- Pull-to-refresh

#### Widget alerte individuelle
Fichier : `lib/widgets/alerte_card.dart`

- Affiche les infos du senior
- Bouton "✅ Je m'en charge" (visible uniquement si pas encore pris en charge)
- Une fois cliqué : appel API → notification aux autres aidants → UI mise à jour
- Désactivé si quelqu'un d'autre a déjà pris en charge

#### Écran de détail alerte
Fichier : `lib/screens/alerte_detail_screen.dart`

- Toutes les infos du senior
- Historique des statuts (détecté → pris en charge)
- Carte (optionnel) avec l'adresse

### Étape 6 — Gestion des notifications

Créer `lib/handlers/notification_handler.dart` :

```dart
// Handler background (doit être top-level function, pas dans une classe)
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  // Parser le message Ntfy et afficher la notification locale
  // avec flutter_local_notifications
}
```

Comportements attendus :

| Situation | Comportement |
|---|---|
| App ouverte (foreground) | Afficher un dialog/banner + son d'alerte |
| App en background | Notification push système avec bouton |
| App fermée | Notification push système, ouvre l'app au tap |
| Perte réseau | Mettre en queue et retry à la reconnexion |

### Étape 7 — Gestion du bouton "Je m'en charge"

Quand l'aidant appuie sur le bouton :

```dart
// 1. Appel POST vers le backend (VPS ou Raspberry Pi)
POST https://backend.srv1456553.hstgr.cloud/api/pec/{seniorId}
Body: { "aidant_nom": "Marie Dupont", "aidant_email": "marie@example.com" }

// 2. Le backend met à jour la DB et publie sur Ntfy :
// → Tous les aidants du même topic reçoivent la confirmation
// → Le message de l'aidant qui a cliqué est mis à jour localement
```

Implémenter `lib/services/backend_service.dart` :
- `Future<bool> confirmerPriseEnCharge(int seniorId, String aidantNom)`
- Gestion d'erreur avec retry (max 3 tentatives)
- Feedback utilisateur (loading + confirmation ou erreur)

---

## Dépendances pubspec.yaml à ajouter

```yaml
dependencies:
  flutter:
    sdk: flutter

  # Firebase
  firebase_core: ^3.0.0
  firebase_messaging: ^15.0.0

  # Notifications locales (foreground)
  flutter_local_notifications: ^17.0.0

  # Stockage sécurisé des credentials Ntfy
  flutter_secure_storage: ^9.0.0

  # HTTP pour appels API Ntfy et backend
  http: ^1.2.0

  # State management
  provider: ^6.1.0          # ou riverpod selon préférence

  # UI
  intl: ^0.19.0              # formatage dates
  cached_network_image: ^3.3.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0
```

---

## Configuration Android requise

Fichier `android/app/build.gradle` :
```groovy
// Ajouter dans defaultConfig
minSdkVersion 21
```

Fichier `android/app/src/main/AndroidManifest.xml` :
```xml
<!-- Permissions notifications -->
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>

<!-- Service FCM -->
<service
    android:name="com.google.firebase.messaging.FirebaseMessagingService"
    android:exported="false">
  <intent-filter>
    <action android:name="com.google.firebase.MESSAGING_EVENT"/>
  </intent-filter>
</service>
```

---

## Configuration iOS requise

Fichier `ios/Runner/Info.plist` — ajouter :
```xml
<key>UIBackgroundModes</key>
<array>
  <string>fetch</string>
  <string>remote-notification</string>
</array>
```

Dans Xcode :
- Signing & Capabilities → + Capability → Push Notifications
- Signing & Capabilities → + Capability → Background Modes → Remote notifications

---

## Structure de fichiers attendue

```
lib/
├── main.dart                          # Initialisation Firebase + app
├── models/
│   ├── alerte.dart                    # Modèle AlerteChute
│   └── aidant.dart                    # Modèle Aidant
├── services/
│   ├── ntfy_service.dart              # Intégration Ntfy + FCM token
│   └── backend_service.dart           # Appels API backend (prise en charge)
├── handlers/
│   └── notification_handler.dart      # Background message handler
├── screens/
│   ├── setup_screen.dart              # Configuration initiale
│   ├── home_screen.dart               # Liste des alertes
│   └── alerte_detail_screen.dart      # Détail d'une alerte
├── widgets/
│   └── alerte_card.dart               # Card alerte avec bouton PEC
└── providers/
    └── alertes_provider.dart          # State management des alertes

scripts/ (VPS — à créer dans /opt/ntfy-deploy/scripts/)
└── upload_fcm_config.sh               # Upload credentials FCM dans Ntfy
```

---

## Variables d'environnement Flutter

Créer `lib/config/env.dart` :

```dart
class Env {
  static const ntfyBaseUrl   = String.fromEnvironment('NTFY_URL',
      defaultValue: 'https://ntfy.srv1456553.hstgr.cloud');
  static const backendUrl    = String.fromEnvironment('BACKEND_URL',
      defaultValue: 'https://backend.srv1456553.hstgr.cloud');
}
```

Lancer avec : `flutter run --dart-define=NTFY_URL=https://ntfy.srv1456553.hstgr.cloud`

---

## Tests à implémenter

Créer `test/ntfy_service_test.dart` :
- Test : enregistrement du token FCM auprès de Ntfy
- Test : parsing d'un message de notification entrant
- Test : appel de prise en charge avec réponse 200
- Test : gestion d'erreur réseau (timeout, 401, 403)

---

## Points d'attention

1. **Le token FCM change** : implémenter `FirebaseMessaging.instance.onTokenRefresh`
   pour re-enregistrer le nouveau token auprès de Ntfy automatiquement

2. **Permissions Android 13+** : demander `POST_NOTIFICATIONS` au runtime
   via `Permission.notification.request()` (package `permission_handler`)

3. **iOS sandbox vs production** : utiliser l'environnement APNs correct
   (sandbox pour debug, production pour release)

4. **Ntfy et les push natifs** : Ntfy envoie les push via FCM/APNs uniquement
   si le device token a été enregistré via un `PUT` sur le topic.
   L'app doit donc s'enregistrer à chaque démarrage.

5. **Sécurité** : ne jamais stocker les credentials Ntfy en clair.
   Utiliser exclusivement `flutter_secure_storage`.

---

## Commande de démarrage pour Claude Code

```
Lance-toi par l'Étape 1 (configuration Firebase).
Pour chaque étape, crée les fichiers dans l'ordre indiqué,
vérifie que le code compile avant de passer à l'étape suivante,
et signale-moi si tu as besoin d'informations supplémentaires
(bundle ID iOS, clés Firebase, etc.).
```
