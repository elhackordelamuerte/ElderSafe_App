import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/env.dart';

class BackendService {
  // Envoie la confirmation "Je m'en charge" au backend
  // Retry automatique 3 fois avec backoff exponentiel
  Future<bool> confirmerPriseEnCharge({
    required int seniorId,
    required String aidantNom,
    required String aidantEmail,
  }) async {
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        final response = await http
            .post(
              Uri.parse('${Env.backendUrl}/api/pec/$seniorId'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'aidant_nom': aidantNom,
                'aidant_email': aidantEmail,
              }),
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200 || response.statusCode == 201) {
          return true;
        }
        // 4xx = pas la peine de retry
        if (response.statusCode >= 400 && response.statusCode < 500) {
          return false;
        }
      } on SocketException {
        // Pas de réseau — on retry
      } on Exception {
        if (attempt == 3) return false;
      }

      if (attempt < 3) {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
    return false;
  }
}
