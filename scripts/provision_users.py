#!/usr/bin/env python3
"""
provision_users.py
Crée les comptes Ntfy et les permissions pour tous les aidants
définis dans config/pilot_data.json.

Usage :
    python3 scripts/provision_users.py
    python3 scripts/provision_users.py --dry-run    # Simulation sans modification
    python3 scripts/provision_users.py --senior 1   # Un seul senior (par ID)
"""

import argparse
import json
import logging
import os
import re
import secrets
import smtplib
import string
import subprocess
import sys
import unicodedata
from datetime import datetime
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from pathlib import Path
from typing import Optional

# ── Chemins ───────────────────────────────────────────────────
SCRIPT_DIR   = Path(__file__).parent
PROJECT_DIR  = SCRIPT_DIR.parent
DATA_FILE    = PROJECT_DIR / "config" / "pilot_data.json"
LOG_FILE     = SCRIPT_DIR / "provision_log.json"
ENV_FILE     = PROJECT_DIR / ".env"

# ── Logging ───────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S"
)
log = logging.getLogger(__name__)


# ══════════════════════════════════════════════════════════════
# Utilitaires
# ══════════════════════════════════════════════════════════════

def load_env() -> dict:
    """Charge le fichier .env dans os.environ."""
    env = {}
    if not ENV_FILE.exists():
        log.error(f".env introuvable : {ENV_FILE}")
        sys.exit(1)
    with open(ENV_FILE) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, _, val = line.partition("=")
                env[key.strip()] = val.strip()
                os.environ[key.strip()] = val.strip()
    return env


def slugify(text: str) -> str:
    """Convertit 'Hélène' en 'helene'."""
    text = unicodedata.normalize("NFD", text)
    text = "".join(c for c in text if unicodedata.category(c) != "Mn")
    text = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return text


def generate_password(length: int = 16) -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


def ntfy_cmd(*args, dry_run: bool = False, password: str = "") -> bool:
    """Exécute une commande ntfy dans le container Docker."""
    # ntfy accepte le mot de passe uniquement via NTFY_PASSWORD (pas --password=)
    if password:
        cmd = ["docker", "exec", "-e", f"NTFY_PASSWORD={password}", "ntfy", "ntfy", *args]
    else:
        cmd = ["docker", "exec", "ntfy", "ntfy", *args]
    if dry_run:
        safe = [f"NTFY_PASSWORD=***" if "NTFY_PASSWORD=" in a else a for a in cmd]
        log.info(f"  [DRY-RUN] {' '.join(safe)}")
        return True
    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            log.warning(f"  ntfy stderr: {result.stderr.strip()}")
        return result.returncode == 0
    except subprocess.TimeoutExpired:
        log.error("  Timeout lors de l'exécution de la commande ntfy")
        return False


def user_exists(username: str) -> bool:
    """Vérifie si un utilisateur Ntfy existe déjà."""
    result = subprocess.run(
        ["docker", "exec", "ntfy", "ntfy", "user", "list"],
        capture_output=True, text=True, timeout=15
    )
    return username in result.stdout


# ══════════════════════════════════════════════════════════════
# Envoi de mail
# ══════════════════════════════════════════════════════════════

def send_credentials_email(
    aidant: dict,
    password: str,
    seniors_names: list[str],
    ntfy_url: str,
    dry_run: bool = False
) -> bool:
    """Envoie le mail de credentials à un aidant."""

    smtp_host = os.environ.get("SMTP_HOST", "localhost")
    smtp_port = int(os.environ.get("SMTP_PORT", 587))
    smtp_user = os.environ.get("SMTP_USER", "")
    smtp_pass = os.environ.get("SMTP_PASSWORD", "")
    smtp_from = os.environ.get("SMTP_FROM", "alertes@srv1456553.hstgr.cloud")
    from_name = os.environ.get("SMTP_FROM_NAME", "Système Alertes Chute")

    seniors_list = "\n".join(f"  • {n}" for n in seniors_names)

    body = f"""Bonjour {aidant['prenom']},

Vous avez été enregistré(e) comme contact d'urgence dans notre système
de détection de chutes. Vous recevrez des alertes pour :

{seniors_list}

════════════════════════════════════
  VOS INFORMATIONS DE CONNEXION
════════════════════════════════════

  Application  : Ntfy (gratuite)
  Serveur      : {ntfy_url}
  Identifiant  : {aidant['email']}
  Mot de passe : {password}

════════════════════════════════════

INSTALLATION EN 3 ÉTAPES (5 minutes) :

  1. Téléchargez "Ntfy" sur l'App Store ou Google Play (application gratuite)

  2. Ouvrez l'application
     → Icône ≡ (menu) → Paramètres → Compte
     → Serveur : {ntfy_url}
     → Identifiant et mot de passe ci-dessus

  3. Vous recevrez automatiquement les alertes.
     Aucune autre configuration requise.

En cas de difficulté, votre technicien peut vous assister.

Cordialement,
{from_name}

---
Ce message est confidentiel. Ne pas transférer.
"""
    if dry_run:
        log.info(f"  [DRY-RUN] Mail à {aidant['email']} : credentials générés (non envoyé)")
        return True

    try:
        msg = MIMEMultipart("alternative")
        msg["Subject"] = "🔔 Vos accès au système d'alertes"
        msg["From"]    = f"{from_name} <{smtp_from}>"
        msg["To"]      = aidant["email"]
        msg.attach(MIMEText(body, "plain", "utf-8"))

        with smtplib.SMTP(smtp_host, smtp_port) as server:
            server.ehlo()
            if smtp_port != 25:
                server.starttls()
            if smtp_user and smtp_pass:
                server.login(smtp_user, smtp_pass)
            server.send_message(msg)

        log.info(f"  ✉ Mail envoyé à {aidant['email']}")
        return True

    except Exception as e:
        log.error(f"  Erreur envoi mail à {aidant['email']} : {e}")
        return False


# ══════════════════════════════════════════════════════════════
# Logique principale
# ══════════════════════════════════════════════════════════════

def provision_aidant(
    aidant: dict,
    topics: list[str],
    seniors_names: list[str],
    ntfy_url: str,
    dry_run: bool = False
) -> dict:
    """
    Crée ou met à jour un compte aidant et ses permissions.
    Retourne un dict de résultat pour le log.
    """
    username = aidant["email"]
    result = {
        "aidant_id":    aidant["id"],
        "email":        username,
        "timestamp":    datetime.now().isoformat(),
        "topics":       topics,
        "created":      False,
        "permissions":  [],
        "mail_sent":    False,
        "errors":       []
    }

    log.info(f"  Provisioning : {aidant['prenom']} {aidant['nom']} ({username})")

    # Générer le mot de passe
    password = generate_password(16)

    # Créer ou mettre à jour le compte
    if not user_exists(username) or dry_run:
        ok = ntfy_cmd("user", "add", "--role=user", username, dry_run=dry_run, password=password)
        if ok:
            result["created"] = True
            log.info(f"    ✓ Compte créé")
        else:
            result["errors"].append("Échec création compte")
            log.error(f"    ✗ Échec création compte {username}")
    else:
        # Mettre à jour le mot de passe pour renvoyer les credentials
        ok = ntfy_cmd("user", "change-pass", username, dry_run=dry_run, password=password)
        result["created"] = False  # existant, mis à jour
        log.info(f"    ↻ Compte existant — mot de passe mis à jour")

    # Assigner les permissions (read-only sur chaque topic)
    for topic in topics:
        ok = ntfy_cmd("access", username, topic, "read-only", dry_run=dry_run)
        if ok:
            result["permissions"].append(topic)
            log.info(f"    ✓ Accès : {topic} (read-only)")
        else:
            result["errors"].append(f"Échec permission {topic}")
            log.warning(f"    ✗ Échec permission {topic} pour {username}")

    # Envoyer le mail
    mail_ok = send_credentials_email(
        aidant, password, seniors_names, ntfy_url, dry_run=dry_run
    )
    result["mail_sent"] = mail_ok

    return result


def provision_all(
    data: dict,
    ntfy_url: str,
    filter_senior_id: Optional[int] = None,
    dry_run: bool = False
) -> list[dict]:
    """
    Provision tous les aidants de tous les seniors.
    Déduplique les aidants qui surveillent plusieurs seniors.
    """
    # Construire la map : email → {aidant, topics[], seniors_names[]}
    aidant_map: dict[str, dict] = {}

    seniors = data["seniors"]
    if filter_senior_id:
        seniors = [s for s in seniors if s["id"] == filter_senior_id]
        if not seniors:
            log.error(f"Senior ID {filter_senior_id} introuvable.")
            sys.exit(1)

    for senior in seniors:
        topic = senior.get("topic") or f"alerte-{slugify(senior['prenom'])}-{senior['id']}"
        senior["topic"] = topic  # assurer la cohérence

        for aidant in senior["aidants"]:
            email = aidant["email"]
            if email not in aidant_map:
                aidant_map[email] = {
                    "aidant":        aidant,
                    "topics":        [],
                    "seniors_names": []
                }
            aidant_map[email]["topics"].append(topic)
            aidant_map[email]["seniors_names"].append(senior["prenom"])

    log.info(f"\n=== Provision {len(aidant_map)} aidants pour {len(seniors)} seniors ===\n")

    results = []
    for email, entry in aidant_map.items():
        result = provision_aidant(
            aidant=entry["aidant"],
            topics=entry["topics"],
            seniors_names=entry["seniors_names"],
            ntfy_url=ntfy_url,
            dry_run=dry_run
        )
        results.append(result)

    return results


# ══════════════════════════════════════════════════════════════
# Sauvegarde du log
# ══════════════════════════════════════════════════════════════

def save_log(results: list[dict]) -> None:
    existing = []
    if LOG_FILE.exists():
        with open(LOG_FILE) as f:
            existing = json.load(f)
    existing.extend(results)
    with open(LOG_FILE, "w") as f:
        json.dump(existing, f, indent=2, ensure_ascii=False)
    log.info(f"\nLog sauvegardé : {LOG_FILE}")


# ══════════════════════════════════════════════════════════════
# Point d'entrée
# ══════════════════════════════════════════════════════════════

def main():
    parser = argparse.ArgumentParser(description="Provision aidants Ntfy depuis pilot_data.json")
    parser.add_argument("--dry-run", action="store_true", help="Simulation sans modification")
    parser.add_argument("--senior", type=int, help="ID du senior à traiter uniquement")
    args = parser.parse_args()

    if args.dry_run:
        log.info("MODE DRY-RUN — Aucune modification ne sera effectuée")

    # Charger l'environnement
    env = load_env()
    ntfy_url = env.get("NTFY_BASE_URL", "https://ntfy.srv1456553.hstgr.cloud")

    # Charger les données pilote
    if not DATA_FILE.exists():
        log.error(f"Fichier de données introuvable : {DATA_FILE}")
        log.error("Créer config/pilot_data.json depuis le template dans docs/PILOT_DATA.md")
        sys.exit(1)

    with open(DATA_FILE) as f:
        data = json.load(f)

    log.info(f"Données chargées : {len(data['seniors'])} seniors")

    # Provision
    results = provision_all(
        data=data,
        ntfy_url=ntfy_url,
        filter_senior_id=args.senior,
        dry_run=args.dry_run
    )

    # Résumé
    total      = len(results)
    created    = sum(1 for r in results if r["created"])
    mails_ok   = sum(1 for r in results if r["mail_sent"])
    errors     = sum(1 for r in results if r["errors"])

    print("\n" + "═" * 50)
    print(f"  Résumé provision")
    print("═" * 50)
    print(f"  Aidants traités  : {total}")
    print(f"  Comptes créés    : {created}")
    print(f"  Comptes mis à j. : {total - created}")
    print(f"  Mails envoyés    : {mails_ok}/{total}")
    print(f"  Erreurs          : {errors}")
    print("═" * 50)

    if not args.dry_run:
        save_log(results)

    if errors > 0:
        log.warning(f"{errors} erreur(s) détectée(s). Consulter {LOG_FILE}")
        sys.exit(1)


if __name__ == "__main__":
    main()
