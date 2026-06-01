class NtfyAction {
  final String label;
  final String url;
  final String method;
  final Map<String, String> headers;
  final String? body;

  const NtfyAction({
    required this.label,
    required this.url,
    this.method = 'POST',
    this.headers = const {},
    this.body,
  });

  factory NtfyAction.fromJson(Map<String, dynamic> json) => NtfyAction(
        label: json['label'] as String? ?? '',
        url: json['url'] as String? ?? '',
        method: json['method'] as String? ?? 'POST',
        headers: Map<String, String>.from(
          (json['headers'] as Map?)?.cast<String, String>() ?? {},
        ),
        body: json['body'] as String?,
      );
}

class AlerteChute {
  final String id;
  final int seniorId;
  final String seniorPrenom;
  final String seniorNom;
  final String adresse;
  final DateTime timestamp;
  final String topic;
  final int priority;
  final List<String> tags;
  final List<NtfyAction> actions;
  bool priseEnCharge;
  String? priseEnChargeParNom;
  DateTime? priseEnChargeAt;

  AlerteChute({
    required this.id,
    required this.seniorId,
    required this.seniorPrenom,
    required this.seniorNom,
    required this.adresse,
    required this.timestamp,
    required this.topic,
    this.priority = 3,
    this.tags = const [],
    this.actions = const [],
    this.priseEnCharge = false,
    this.priseEnChargeParNom,
    this.priseEnChargeAt,
  });

  bool get isUrgent => priority >= 4;

  factory AlerteChute.fromNtfyMessage(Map<String, dynamic> json) {
    final topic = json['topic'] as String? ?? '';
    final title = json['title'] as String? ?? '';
    final message = json['message'] as String? ?? '';

    final (seniorId, seniorPrenom) = _parseTopic(topic);

    final isPec = title.toLowerCase().contains('prise en charge') ||
        title.toLowerCase().contains('pec') ||
        title.toLowerCase().contains('s\'occupe');

    String? pecPar;
    if (isPec) {
      // Le message de PEC contient le nom de l'aidant
      // Format : "Marie Dupont s'occupe de Roger. Aucune action requise."
      final match = RegExp(r'^(.+?) s\'occupe').firstMatch(message);
      pecPar = match?.group(1);
    }

    return AlerteChute(
      id: json['id'] as String? ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      seniorId: seniorId,
      seniorPrenom: seniorPrenom,
      seniorNom: '',
      adresse: _extractAdresse(message),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        ((json['time'] as int? ?? 0) * 1000),
      ),
      topic: topic,
      priority: json['priority'] as int? ?? 3,
      tags: List<String>.from(json['tags'] as List? ?? []),
      actions: ((json['actions'] as List?) ?? [])
          .map((a) => NtfyAction.fromJson(a as Map<String, dynamic>))
          .toList(),
      priseEnCharge: isPec,
      priseEnChargeParNom: pecPar,
      priseEnChargeAt: isPec ? DateTime.now() : null,
    );
  }

  // Construit une AlerteChute depuis les data FCM (push background)
  factory AlerteChute.fromFcmData(Map<String, dynamic> data) {
    final topic = data['topic'] as String? ?? '';
    final (seniorId, seniorPrenom) = _parseTopic(topic);

    return AlerteChute(
      id: data['id'] as String? ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      seniorId: seniorId,
      seniorPrenom: seniorPrenom,
      seniorNom: '',
      adresse: _extractAdresse(data['message'] as String? ?? ''),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(data['time'] as String? ?? '0')! * 1000,
      ),
      topic: topic,
      priority: int.tryParse(data['priority'] as String? ?? '3') ?? 3,
    );
  }

  // Extrait seniorId et seniorPrenom depuis "alerte-roger-1"
  static (int, String) _parseTopic(String topic) {
    final parts = topic.split('-');
    if (parts.length < 3) return (0, 'Inconnu');
    final id = int.tryParse(parts.last) ?? 0;
    final prenom = _capitalize(parts[1]);
    return (id, prenom);
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  // Extrait l'adresse depuis "Roger est tombé — 14h32 — 12 rue des Lilas, Paris"
  static String _extractAdresse(String message) {
    final parts = message.split('—');
    if (parts.length >= 3) return parts.last.trim();
    if (parts.length == 2) return parts.last.trim();
    return message;
  }

  AlerteChute copyWith({
    bool? priseEnCharge,
    String? priseEnChargeParNom,
    DateTime? priseEnChargeAt,
  }) =>
      AlerteChute(
        id: id,
        seniorId: seniorId,
        seniorPrenom: seniorPrenom,
        seniorNom: seniorNom,
        adresse: adresse,
        timestamp: timestamp,
        topic: topic,
        priority: priority,
        tags: tags,
        actions: actions,
        priseEnCharge: priseEnCharge ?? this.priseEnCharge,
        priseEnChargeParNom:
            priseEnChargeParNom ?? this.priseEnChargeParNom,
        priseEnChargeAt: priseEnChargeAt ?? this.priseEnChargeAt,
      );
}
