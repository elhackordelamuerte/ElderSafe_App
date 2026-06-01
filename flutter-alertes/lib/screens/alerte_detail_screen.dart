import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../models/alerte.dart';
import '../providers/alertes_provider.dart';

class AlerteDetailScreen extends StatefulWidget {
  final AlerteChute alerte;

  const AlerteDetailScreen({super.key, required this.alerte});

  @override
  State<AlerteDetailScreen> createState() => _AlerteDetailScreenState();
}

class _AlerteDetailScreenState extends State<AlerteDetailScreen> {
  bool _isPecLoading = false;

  Future<void> _onPriseEnCharge() async {
    setState(() => _isPecLoading = true);

    final success = await context
        .read<AlertesProvider>()
        .confirmerPriseEnCharge(widget.alerte);

    if (!mounted) return;
    setState(() => _isPecLoading = false);

    if (!success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Erreur réseau — réessayez dans quelques secondes.'),
          backgroundColor: kAlertRed,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Prise en charge confirmée. Les autres aidants ont été notifiés.'),
          backgroundColor: kSuccessGreen,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerte = widget.alerte;
    final isPec = alerte.priseEnCharge;

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        title: Text('Alerte — ${alerte.seniorPrenom}'),
        leading: const BackButton(),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildStatusCard(alerte, isPec),
            const SizedBox(height: 16),
            _buildInfoCard(alerte),
            const SizedBox(height: 16),
            _buildTimelineCard(alerte),
            const SizedBox(height: 24),
            if (!isPec) _buildPecButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(AlerteChute alerte, bool isPec) {
    final color = isPec ? kSuccessGreen : kAlertRed;
    final icon = isPec ? Icons.check_circle : Icons.warning_amber_rounded;
    final label = isPec ? 'Prise en charge' : 'ALERTE CHUTE';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(icon, color: kWhite, size: 52),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(
              color: kWhite,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            alerte.seniorPrenom,
            style: const TextStyle(
              color: kWhite,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(AlerteChute alerte) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Informations',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: kTextDark,
              ),
            ),
            const SizedBox(height: 14),
            _InfoRow(
              icon: Icons.person_outline,
              label: 'Senior',
              value: alerte.seniorPrenom,
            ),
            _InfoRow(
              icon: Icons.location_on_outlined,
              label: 'Adresse',
              value: alerte.adresse.isNotEmpty
                  ? alerte.adresse
                  : 'Non renseignée',
            ),
            _InfoRow(
              icon: Icons.access_time,
              label: 'Heure de chute',
              value: DateFormat('HH:mm  ·  dd/MM/yyyy')
                  .format(alerte.timestamp),
            ),
            _InfoRow(
              icon: Icons.topic,
              label: 'Topic',
              value: alerte.topic,
              isCode: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineCard(AlerteChute alerte) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Historique',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: kTextDark,
              ),
            ),
            const SizedBox(height: 14),
            _TimelineItem(
              color: kAlertRed,
              icon: Icons.warning_amber_rounded,
              label: 'Chute détectée',
              time: DateFormat('HH:mm:ss').format(alerte.timestamp),
              isFirst: true,
            ),
            if (alerte.priseEnCharge) ...[
              _TimelineItem(
                color: kSuccessGreen,
                icon: Icons.check_circle,
                label: alerte.priseEnChargeParNom != null
                    ? 'Prise en charge par ${alerte.priseEnChargeParNom}'
                    : 'Prise en charge',
                time: alerte.priseEnChargeAt != null
                    ? DateFormat('HH:mm:ss').format(alerte.priseEnChargeAt!)
                    : '',
              ),
            ] else ...[
              _TimelineItem(
                color: kGrey,
                icon: Icons.hourglass_empty,
                label: 'En attente de prise en charge…',
                time: '',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPecButton() {
    return SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isPecLoading ? null : _onPriseEnCharge,
        icon: _isPecLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    color: kWhite, strokeWidth: 2.5),
              )
            : const Icon(Icons.check_circle_outline),
        label: const Text('Je m\'en charge', style: TextStyle(fontSize: 16)),
        style: ElevatedButton.styleFrom(
          backgroundColor: kSuccessGreen,
          elevation: 3,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isCode;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.isCode = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: kPrimary),
          const SizedBox(width: 10),
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey[500],
                  fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: kTextDark,
                fontFamily: isCode ? 'monospace' : null,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineItem extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final String time;
  final bool isFirst;

  const _TimelineItem({
    required this.color,
    required this.icon,
    required this.label,
    required this.time,
    this.isFirst = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Timeline dot + line
        Column(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: kWhite, size: 16),
            ),
            Container(
              width: 2,
              height: 32,
              color: Colors.grey[200],
            ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextDark,
                  ),
                ),
                if (time.isNotEmpty)
                  Text(
                    time,
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
