import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../providers/alertes_provider.dart';
import '../widgets/alerte_card.dart';
import 'setup_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alertes'),
        leading: const _ConnectionIndicator(),
        actions: [
          _PopupMenu(),
        ],
      ),
      body: const _AlertesList(),
    );
  }
}

class _ConnectionIndicator extends StatelessWidget {
  const _ConnectionIndicator();

  @override
  Widget build(BuildContext context) {
    final isConnected = context.watch<AlertesProvider>().isConnected;
    return Tooltip(
      message: isConnected ? 'Connecté' : 'Déconnecté',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: isConnected ? kSuccessGreen : kGrey,
            shape: BoxShape.circle,
            boxShadow: [
              if (isConnected)
                BoxShadow(
                  color: kSuccessGreen.withOpacity(0.5),
                  blurRadius: 6,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PopupMenu extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AlertesProvider>();

    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (value) async {
        if (value == 'logout') {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Se déconnecter ?'),
              content: const Text(
                'Vous ne recevrez plus d\'alertes. Vous pourrez vous reconnecter à tout moment.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: kAlertRed),
                  child: const Text('Déconnecter'),
                ),
              ],
            ),
          );
          if (confirm == true && context.mounted) {
            await context.read<AlertesProvider>().logout();
            if (context.mounted) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const SetupScreen()),
              );
            }
          }
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'account',
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                provider.aidant?.nomComplet ?? '',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Text(
                provider.aidant?.email ?? '',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'logout',
          child: Row(
            children: [
              Icon(Icons.logout, size: 18),
              SizedBox(width: 10),
              Text('Se déconnecter'),
            ],
          ),
        ),
      ],
    );
  }
}

class _AlertesList extends StatelessWidget {
  const _AlertesList();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AlertesProvider>();

    if (provider.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: kPrimary),
      );
    }

    if (provider.error != null && provider.alertes.isEmpty) {
      return _ErrorView(
        message: provider.error!,
        onRetry: () => context.read<AlertesProvider>().refresh(),
      );
    }

    if (provider.alertes.isEmpty) {
      return _EmptyView(
        onRefresh: () => context.read<AlertesProvider>().refresh(),
      );
    }

    return RefreshIndicator(
      color: kPrimary,
      onRefresh: () => context.read<AlertesProvider>().refresh(),
      child: ListView(
        children: [
          _SummaryHeader(alertes: provider.alertes),
          ...provider.alertes.map((a) => AlerteCard(key: ValueKey(a.id), alerte: a)),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _SummaryHeader extends StatelessWidget {
  final List alertes;

  const _SummaryHeader({required this.alertes});

  @override
  Widget build(BuildContext context) {
    final nonPec = alertes.where((a) => !a.priseEnCharge).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Text(
            '${alertes.length} alerte${alertes.length > 1 ? 's' : ''}',
            style: TextStyle(
              color: Colors.grey[600],
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (nonPec > 0) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: kAlertRed,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$nonPec en attente',
                style: const TextStyle(
                  color: kWhite,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
          const Spacer(),
          Text(
            'Mis à jour ${DateFormat('HH:mm').format(DateTime.now())}',
            style: TextStyle(color: Colors.grey[400], fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  final VoidCallback onRefresh;

  const _EmptyView({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.notifications_none, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text(
            'Aucune alerte',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.grey[500],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tout va bien pour le moment.',
            style: TextStyle(color: Colors.grey[400], fontSize: 14),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualiser'),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.wifi_off, size: 56, color: kGrey),
            const SizedBox(height: 16),
            const Text(
              'Connexion perdue',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kTextDark,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[500], fontSize: 13),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}
