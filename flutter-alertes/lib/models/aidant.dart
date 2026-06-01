class Aidant {
  final String prenom;
  final String nom;
  final String email;
  final String ntfyUsername;
  final List<String> topics;

  const Aidant({
    required this.prenom,
    required this.nom,
    required this.email,
    required this.ntfyUsername,
    required this.topics,
  });

  String get nomComplet => '$prenom $nom'.trim();

  factory Aidant.fromJson(Map<String, dynamic> json) => Aidant(
        prenom: json['prenom'] as String? ?? '',
        nom: json['nom'] as String? ?? '',
        email: json['email'] as String? ?? '',
        ntfyUsername: json['ntfyUsername'] as String? ?? '',
        topics: List<String>.from(json['topics'] as List? ?? []),
      );

  Map<String, dynamic> toJson() => {
        'prenom': prenom,
        'nom': nom,
        'email': email,
        'ntfyUsername': ntfyUsername,
        'topics': topics,
      };
}
