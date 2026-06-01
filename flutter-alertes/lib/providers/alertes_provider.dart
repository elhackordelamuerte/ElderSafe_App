import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config/env.dart';
import '../models/aidant.dart';
import '../models/alerte.dart';
import '../services/backend_service.dart';
import '../services/ntfy_service.dart';

class AlertesProvider extends ChangeNotifier {
  final NtfyService _ntfyService;
  final BackendService _backendService;
  final FlutterSecureStorage _storage;

  List<AlerteChute> _alertes = [];
  bool _isLoading = false;
  bool _isConnected = false;
  String? _error;
  StreamSubscription<AlerteChute>? _alertesSub;
  Aidant? _aidant;

  AlertesProvider({
    required NtfyService ntfyService,
    required BackendService backendService,
    required FlutterSecureStorage storage,
  })  : _ntfyService = ntfyService,
        _backendService = backendService,
        _storage = storage;

  List<AlerteChute> get alertes => List.unmodifiable(_alertes);
  bool get isLoading => _isLoading;
  bool get isConnected => _isConnected;
  String? get error => _error;
  Aidant? get aidant => _aidant;

  // Vérifie si des credentials sont déjà enregistrés
  Future<bool> hasCredentials() async {
    final username = await _storage.read(key: 'ntfy_username');
    return username != null && username.isNotEmpty;
  }

  // Initialisation au démarrage depuis les credentials sauvegardés
  Future<void> initialize() async {
    final username = await _storage.read(key: 'ntfy_username');
    final password = await _storage.read(key: 'ntfy_password');
    final topicsJson = await _storage.read(key: 'ntfy_topics');
    final prenom = await _storage.read(key: 'aidant_prenom') ?? '';
    final nom = await _storage.read(key: 'aidant_nom') ?? '';
    final email = await _storage.read(key: 'aidant_email') ?? username ?? '';

    if (username == null || password == null || topicsJson == null) return;

    final topics = List<String>.from(
      jsonDecode(topicsJson) as List,
    );

    _aidant = Aidant(
      prenom: prenom,
      nom: nom,
      email: email,
      ntfyUsername: username,
      topics: topics,
    );

    await _connect(
      username: username,
      password: password,
      topics: topics,
    );
  }

  // Connexion après le setup initial
  Future<void> connectWithCredentials({
    required String username,
    required String password,
    required List<String> topics,
    required String prenom,
    required String nom,
    required String email,
  }) async {
    await _saveCredentials(
      username: username,
      password: password,
      topics: topics,
      prenom: prenom,
      nom: nom,
      email: email,
    );

    _aidant = Aidant(
      prenom: prenom,
      nom: nom,
      email: email,
      ntfyUsername: username,
      topics: topics,
    );

    await _connect(
      username: username,
      password: password,
      topics: topics,
    );
  }

  Future<void> _connect({
    required String username,
    required String password,
    required List<String> topics,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _ntfyService.initialize(
        ntfyUrl: Env.ntfyBaseUrl,
        username: username,
        password: password,
        topics: topics,
      );

      _alertesSub?.cancel();
      _alertesSub = _ntfyService.alertesStream.listen(
        _onAlerteReceived,
        onError: (Object e) {
          _error = e.toString();
          _isConnected = false;
          notifyListeners();
        },
      );

      _isConnected = true;
    } catch (e) {
      _error = 'Impossible de se connecter : $e';
      _isConnected = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _onAlerteReceived(AlerteChute alerte) {
    final index = _alertes.indexWhere((a) => a.id == alerte.id);
    if (index != -1) {
      // Mise à jour d'une alerte existante (ex: PEC reçue)
      _alertes[index] = alerte;
    } else {
      _alertes.insert(0, alerte);
    }
    notifyListeners();
  }

  // Confirme la prise en charge d'une alerte (bouton "Je m'en charge")
  Future<bool> confirmerPriseEnCharge(AlerteChute alerte) async {
    if (_aidant == null) return false;

    final success = await _backendService.confirmerPriseEnCharge(
      seniorId: alerte.seniorId,
      aidantNom: _aidant!.nomComplet,
      aidantEmail: _aidant!.email,
    );

    if (success) {
      final index = _alertes.indexWhere((a) => a.id == alerte.id);
      if (index != -1) {
        _alertes[index] = _alertes[index].copyWith(
          priseEnCharge: true,
          priseEnChargeParNom: _aidant!.nomComplet,
          priseEnChargeAt: DateTime.now(),
        );
        notifyListeners();
      }
    }

    return success;
  }

  // Reconnexion manuelle (pull-to-refresh)
  Future<void> refresh() async {
    await _ntfyService.reconnect();
  }

  // Déconnexion et suppression des credentials
  Future<void> logout() async {
    await _storage.deleteAll();
    _alertesSub?.cancel();
    _alertes = [];
    _aidant = null;
    _isConnected = false;
    _error = null;
    notifyListeners();
  }

  Future<void> _saveCredentials({
    required String username,
    required String password,
    required List<String> topics,
    required String prenom,
    required String nom,
    required String email,
  }) async {
    await Future.wait([
      _storage.write(key: 'ntfy_username', value: username),
      _storage.write(key: 'ntfy_password', value: password),
      _storage.write(key: 'ntfy_topics', value: jsonEncode(topics)),
      _storage.write(key: 'aidant_prenom', value: prenom),
      _storage.write(key: 'aidant_nom', value: nom),
      _storage.write(key: 'aidant_email', value: email),
    ]);
  }

  @override
  void dispose() {
    _alertesSub?.cancel();
    _ntfyService.dispose();
    super.dispose();
  }
}
