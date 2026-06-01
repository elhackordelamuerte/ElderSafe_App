import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../models/alerte.dart';
import '../providers/alertes_provider.dart';
import '../screens/alerte_detail_screen.dart';

class AlerteCard extends StatefulWidget {
  final AlerteChute alerte;

  const AlerteCard({super.key, required this.alerte});

  @override
  State<AlerteCard> createState() => _AlerteCardState();
}

class _AlerteCardState extends State<AlerteCard> {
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerte = widget.alerte;
    final isPec = alerte.priseEnCharge;
    final isUrgent = alerte.isUrgent && !isPec;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AlerteDetailScreen(alerte: alerte),
        ),
      ),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isUrgent
                ? kAlertRed.withOpacity(0.4)
                : isPec
                    ? kSuccessGreen.withOpacity(0.3)
                    : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            // Bandeau coloré en haut de la card
            _StatusBanner(isPec: isPec, isUrgent: isUrgent),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(alerte, isPec),
                  const SizedBox(height: 8),
                  _buildAdresse(alerte.adresse),
                  const SizedBox(height: 12),
                  if (!isPec) _buildPecButton(),
                  if (isPec) _buildPecInfo(alerte),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(AlerteChute alerte, bool isPec) {
    return Row(
      children: [
        // Avatar senior
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: isPec
                ? kSuccessGreen.withOpacity(0.12)
                : kAlertRed.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Text(
              alerte.seniorPrenom.isNotEmpty
                  ? alerte.seniorPrenom[0].toUpperCase()
                  : '?',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: isPec ? kSuccessGreen : kAlertRed,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Nom + heure
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                alerte.seniorPrenom,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                DateFormat('HH:mm  ·  dd/MM/yyyy').format(alerte.timestamp),
                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
              ),
            ],
          ),
        ),

        // Badge priorité
        _PriorityBadge(priority: alerte.priority, isPec: isPec),
      ],
    );
  }

  Widget _buildAdresse(String adresse) {
    if (adresse.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        Icon(Icons.location_on_outlined, size: 15, color: Colors.grey[500]),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            adresse,
            style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildPecButton() {
    return SizedBox(
      height: 42,
      child: ElevatedButton.icon(
        onPressed: _isPecLoading ? null : _onPriseEnCharge,
        icon: _isPecLoading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(color: kWhite, strokeWidth: 2),
              )
            : const Icon(Icons.check_circle_outline, size: 18),
        label: const Text('Je m\'en charge'),
      ),
    );
  }

  Widget _buildPecInfo(AlerteChute alerte) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: kSuccessGreen.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: kSuccessGreen, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              alerte.priseEnChargeParNom != null
                  ? 'Pris en charge par ${alerte.priseEnChargeParNom}'
                  : 'Situation prise en charge',
              style: const TextStyle(
                color: kSuccessGreen,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final bool isPec;
  final bool isUrgent;

  const _StatusBanner({required this.isPec, required this.isUrgent});

  @override
  Widget build(BuildContext context) {
    if (isPec) {
      return _banner(kSuccessGreen, Icons.check_circle, 'Prise en charge');
    }
    if (isUrgent) {
      return _banner(kAlertRed, Icons.warning_amber_rounded, 'ALERTE CHUTE');
    }
    return const SizedBox.shrink();
  }

  Widget _banner(Color color, IconData icon, String label) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          Icon(icon, color: kWhite, size: 15),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: kWhite,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}

class _PriorityBadge extends StatelessWidget {
  final int priority;
  final bool isPec;

  const _PriorityBadge({required this.priority, required this.isPec});

  @override
  Widget build(BuildContext context) {
    if (isPec) {
      return const Icon(Icons.check_circle, color: kSuccessGreen, size: 22);
    }

    final (label, color) = switch (priority) {
      5 => ('URGENT', kAlertRed),
      4 => ('HAUTE', Colors.orange),
      3 => ('NORMALE', kPrimary),
      2 => ('BASSE', kGrey),
      _ => ('MIN', kGrey),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
