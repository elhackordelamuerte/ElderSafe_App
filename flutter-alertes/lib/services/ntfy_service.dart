import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;

import '../config/env.dart';
import '../models/alerte.dart';

class NtfyService {
  String _baseUrl = Env.ntfyBaseUrl;
  String? _username;
  String? _password;
  String? _fcmToken;
  String? _lastMessageId;

  final _alertesController = StreamController<AlerteChute>.broadcast();
  http.Client? _sseClient;
  bool _reconnecting = false;
  bool _disposed = false;
  List<String> _topics = [];

  Stream<AlerteChute> get alertesStream => _alertesController.stream;

  Future<void> initialize({
    required String ntfyUrl,
    required String username,
    required String password,
    required List<String> topics,
  }) async {
    _baseUrl = ntfyUrl;
    _username = username;
    _password = password;
    _topics = topics;

    // Récupérer et enregistrer le FCM token de façon sécurisée (non bloquante)
    try {
      _fcmToken = await FirebaseMessaging.instance
          .getToken()
          .timeout(const Duration(seconds: 4));
      if (_fcmToken != null) {
        await _registerFcmToken(_fcmToken!);
      }
    } catch (e) {
      // Échec silencieux si Firebase n'est pas dispo (ex: clés fictives sur simulateur)
      print("FCM token non disponible : $e");
    }

    // Renouvellement automatique du token FCM (sécurisé)
    try {
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        _fcmToken = newToken;
        await _registerFcmToken(newToken);
      });
    } catch (_) {}

    // Lancer la connexion SSE
    _connectSse();
  }

  // Valide les credentials contre le serveur Ntfy
  // Retourne null si OK, sinon le message d'erreur
  Future<String?> validateCredentials({
    required String ntfyUrl,
    required String username,
    required String password,
  }) async {
    try {
      final response = await http
          .get(
            Uri.parse('$ntfyUrl/v1/account'),
            headers: {'Authorization': _buildBasicAuth(username, password)},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) return null;
      if (response.statusCode == 401) return 'Identifiant ou mot de passe incorrect.';
      if (response.statusCode == 403) return 'Accès refusé.';
      return 'Erreur serveur (${response.statusCode}).';
    } on SocketException {
      return 'Impossible de joindre le serveur. Vérifiez votre connexion.';
    } on TimeoutException {
      return 'Le serveur ne répond pas (timeout).';
    } catch (e) {
      return 'Erreur de connexion : $e';
    }
  }

  // Récupère les topics accessibles depuis l'API ntfy (/v1/account)
  Future<List<String>> fetchTopics({
    required String ntfyUrl,
    required String username,
    required String password,
  }) async {
    try {
      final response = await http
          .get(
            Uri.parse('$ntfyUrl/v1/account'),
            headers: {'Authorization': _buildBasicAuth(username, password)},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        // ntfy v2 uses 'access', older versions may use 'grants'
        final access = (data['access'] as List?) ?? (data['grants'] as List?) ?? [];
        final topics = access
            .where((g) {
              if (g is! Map) return false;
              final perm = (g['permission'] as String?) ?? '';
              return perm.contains('read') || perm == 'ro' || perm == 'rw';
            })
            .map((g) => g['topic'] as String)
            .where((t) => t.startsWith('alerte-'))
            .toList();
        return topics;
      }
    } catch (_) {}
    return [];
  }

  // Enregistre le FCM token auprès du serveur Ntfy pour chaque topic
  Future<void> _registerFcmToken(String fcmToken) async {
    if (_username == null || _password == null) return;
    try {
      await http.post(
        Uri.parse('$_baseUrl/v1/account/token'),
        headers: {
          'Authorization': _basicAuth,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'token': fcmToken,
          'topics': _topics,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Silencieux — le push fonctionnera quand même via upstream-base-url
    }
  }

  // Connexion SSE — maintient la connexion et reconnecte en cas d'erreur
  Future<void> _connectSse() async {
    if (_disposed || _topics.isEmpty) return;

    final topicsStr = _topics.join(',');
    final sinceParam = _lastMessageId != null
        ? 'since=$_lastMessageId'
        : 'since=10m'; // rattrapage 10 min au premier lancement

    final uri = Uri.parse('$_baseUrl/$topicsStr/json?$sinceParam');

    _sseClient?.close();
    _sseClient = http.Client();

    try {
      final request = http.Request('GET', uri);
      request.headers['Authorization'] = _basicAuth;
      request.headers['Accept'] = 'application/x-ndjson';

      final response = await _sseClient!.send(request);

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      await for (final line in response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (_disposed) return;
        if (line.trim().isEmpty) continue;
        _processLine(line);
      }
    } catch (_) {
      if (_disposed) return;
    }

    // Reconnexion automatique avec backoff
    if (!_disposed && !_reconnecting) {
      _reconnecting = true;
      await Future.delayed(const Duration(seconds: 5));
      _reconnecting = false;
      _connectSse();
    }
  }

  void _processLine(String line) {
    try {
      final json = jsonDecode(line) as Map<String, dynamic>;
      final event = json['event'] as String?;

      if (event == 'keepalive' || event == 'open') return;
      if (event != 'message') return;

      _lastMessageId = json['id'] as String?;
      final alerte = AlerteChute.fromNtfyMessage(json);
      _alertesController.add(alerte);
    } catch (_) {}
  }

  // Reconnecter manuellement (pull-to-refresh)
  Future<void> reconnect() async {
    _sseClient?.close();
    await _connectSse();
  }

  String get _basicAuth =>
      _buildBasicAuth(_username ?? '', _password ?? '');

  String _buildBasicAuth(String username, String password) {
    final credentials = base64Encode(utf8.encode('$username:$password'));
    return 'Basic $credentials';
  }

  void dispose() {
    _disposed = true;
    _sseClient?.close();
    _alertesController.close();
  }
}
