import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../providers/alertes_provider.dart';
import '../services/ntfy_service.dart';
import 'home_screen.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _prenomCtrl = TextEditingController();
  final _nomCtrl = TextEditingController();
  final _topicsCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;
  List<String>? _topicsFound;

  static const _ntfyUrl = 'https://ntfy.srv1456553.hstgr.cloud';

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _prenomCtrl.dispose();
    _nomCtrl.dispose();
    _topicsCtrl.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final ntfyService = NtfyService();

    // 1. Valider les credentials
    final error = await ntfyService.validateCredentials(
      ntfyUrl: _ntfyUrl,
      username: _usernameCtrl.text.trim(),
      password: _passwordCtrl.text,
    );

    if (error != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = error;
      });
      return;
    }

    // 2. Récupérer les topics (manuel ou auto-découverte)
    List<String> topics;
    final manualTopics = _topicsCtrl.text.trim();
    if (manualTopics.isNotEmpty) {
      topics = manualTopics
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
    } else {
      topics = await ntfyService.fetchTopics(
        ntfyUrl: _ntfyUrl,
        username: _usernameCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
    }

    if (!mounted) return;

    if (topics.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage =
            'Aucun topic trouvé. Saisissez le topic manuellement.';
      });
      return;
    }

    setState(() {
      _topicsFound = topics;
      _isLoading = false;
    });

    // 3. Afficher les topics trouvés et demander confirmation
    final confirmed = await _showTopicsDialog(topics);
    if (!confirmed || !mounted) return;

    setState(() => _isLoading = true);

    // 4. Enregistrer et se connecter
    await context.read<AlertesProvider>().connectWithCredentials(
          username: _usernameCtrl.text.trim(),
          password: _passwordCtrl.text,
          topics: topics,
          prenom: _prenomCtrl.text.trim(),
          nom: _nomCtrl.text.trim(),
          email: _usernameCtrl.text.trim(),
        );

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Future<bool> _showTopicsDialog(List<String> topics) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Alertes assignées'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Vous êtes assigné(e) aux alertes de :',
                  style: TextStyle(color: Colors.grey[600]),
                ),
                const SizedBox(height: 12),
                ...topics.map((t) => _TopicChip(topic: t)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Confirmer'),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              _buildHeader(),
              const SizedBox(height: 48),
              _buildForm(),
              const SizedBox(height: 32),
              _buildConnectButton(),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                _buildErrorBanner(),
              ],
              const SizedBox(height: 40),
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: kPrimary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Icon(Icons.notifications_active,
              color: kWhite, size: 44),
        ),
        const SizedBox(height: 20),
        const Text(
          'Alertes Aidants',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: kTextDark,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Connectez-vous pour recevoir\nles alertes de vos seniors.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            color: Colors.grey[600],
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Prénom
          TextFormField(
            controller: _prenomCtrl,
            decoration: const InputDecoration(
              labelText: 'Votre prénom',
              prefixIcon: Icon(Icons.person_outline),
            ),
            textCapitalization: TextCapitalization.words,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Requis' : null,
          ),
          const SizedBox(height: 14),

          // Nom
          TextFormField(
            controller: _nomCtrl,
            decoration: const InputDecoration(
              labelText: 'Votre nom',
              prefixIcon: Icon(Icons.person_outline),
            ),
            textCapitalization: TextCapitalization.words,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Requis' : null,
          ),
          const SizedBox(height: 14),

          // Email / Identifiant
          TextFormField(
            controller: _usernameCtrl,
            decoration: const InputDecoration(
              labelText: 'Adresse e-mail (identifiant)',
              prefixIcon: Icon(Icons.email_outlined),
              hintText: 'ex: marie.dupont@example.com',
            ),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Requis';
              if (!v.contains('@')) return 'Email invalide';
              return null;
            },
          ),
          const SizedBox(height: 14),

          // Mot de passe
          TextFormField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Mot de passe',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (v) =>
                (v == null || v.isEmpty) ? 'Requis' : null,
          ),
          const SizedBox(height: 14),

          // Topics (optionnel — auto-détection si vide)
          TextFormField(
            controller: _topicsCtrl,
            decoration: const InputDecoration(
              labelText: 'Topic(s) ntfy (optionnel)',
              prefixIcon: Icon(Icons.tag),
              hintText: 'ex: alerte-roger-1',
              helperText: 'Laissez vide pour auto-détection',
            ),
            autocorrect: false,
            keyboardType: TextInputType.text,
          ),
        ],
      ),
    );
  }

  Widget _buildConnectButton() {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _connect,
        child: _isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: kWhite,
                  strokeWidth: 2.5,
                ),
              )
            : const Text('Se connecter'),
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kAlertRed.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kAlertRed.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: kAlertRed, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: kAlertRed, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Text(
      'Serveur : $_ntfyUrl',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 11,
        color: Colors.grey[400],
      ),
    );
  }
}

class _TopicChip extends StatelessWidget {
  final String topic;

  const _TopicChip({required this.topic});

  String _label() {
    // "alerte-roger-1" → "Roger (alerte-roger-1)"
    final parts = topic.split('-');
    if (parts.length >= 3) {
      final prenom =
          parts[1][0].toUpperCase() + parts[1].substring(1);
      return '$prenom  ·  $topic';
    }
    return topic;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Icon(Icons.person, color: kPrimary, size: 18),
          const SizedBox(width: 8),
          Text(
            _label(),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
