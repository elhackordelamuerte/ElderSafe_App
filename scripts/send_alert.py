#!/usr/bin/env python3
"""
send_alert.py
Fonctions d'envoi d'alertes Ntfy depuis le Raspberry Pi (ou le VPS).
Ce module est importable par le code du Raspberry Pi.

Usage direct :
    python3 scripts/send_alert.py --senior-id 1 --type chute
    python3 scripts/send_alert.py --senior-id 1 --type pec --aidant "Marie Dupont"
"""

import argparse
import base64
import json
import logging
import os
import sys
from datetime import datetime
from pathlib import Path

import requests

# ── Logging ───────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s"
)
log = logging.getLogger(__name__)

SCRIPT_DIR  = Path(__file__).parent
PROJECT_DIR = SCRIPT_DIR.parent
DATA_FILE   = PROJECT_DIR / "config" / "pilot_data.json"
ENV_FILE    = PROJECT_DIR / ".env"


# ══════════════════════════════════════════════════════════════
# Configuration
# ══════════════════════════════════════════════════════════════

def load_config() -> dict:
    """Charge les variables d'environnement depuis .env."""
    config = {}
    if ENV_FILE.exists():
        with open(ENV_FILE) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, val = line.partition("=")
                    config[key.strip()] = val.strip()

    # Fallback sur les variables d'environnement système (Raspberry Pi)
    config["NTFY_BASE_URL"]       = config.get("NTFY_BASE_URL")       or os.environ.get("NTFY_BASE_URL", "")
    config["NTFY_ADMIN_USER"]     = config.get("NTFY_ADMIN_USER")     or os.environ.get("NTFY_ADMIN_USER", "admin")
    config["NTFY_ADMIN_PASSWORD"] = config.get("NTFY_ADMIN_PASSWORD") or os.environ.get("NTFY_ADMIN_PASSWORD", "")
    config["BACKEND_URL"]         = config.get("BACKEND_URL")         or os.environ.get("BACKEND_URL", "")

    if not config["NTFY_BASE_URL"]:
        log.error("NTFY_BASE_URL non configuré.")
        sys.exit(1)
    if not config["NTFY_ADMIN_PASSWORD"]:
        log.error("NTFY_ADMIN_PASSWORD non configuré.")
        sys.exit(1)

    return config


def get_auth_header(user: str, password: str) -> str:
    """Génère le header Authorization Basic."""
    credentials = base64.b64encode(f"{user}:{password}".encode()).decode()
    return f"Basic {credentials}"


# ══════════════════════════════════════════════════════════════
# Envoi d'alertes
# ══════════════════════════════════════════════════════════════

def envoyer_alerte_chute(
    senior: dict,
    config: dict,
    timeout: int = 10
) -> bool:
    """
    Envoie une alerte de chute à tous les aidants d'un senior.

    Args:
        senior  : dict avec id, prenom, adresse, topic
        config  : dict de configuration (NTFY_BASE_URL, credentials)
        timeout : timeout HTTP en secondes

    Returns:
        True si la notification a été publiée avec succès
    """
    ntfy_url     = config["NTFY_BASE_URL"].rstrip("/")
    admin_user   = config["NTFY_ADMIN_USER"]
    admin_pass   = config["NTFY_ADMIN_PASSWORD"]
    backend_url  = config.get("BACKEND_URL", "")
    topic        = senior["topic"]
    heure        = datetime.now().strftime("%H:%M")

    # Action "Je m'en charge" → webhook vers le backend
    action = ""
    if backend_url:
        action = (
            f"http, Je m'en charge, "
            f"{backend_url}/api/pec/{senior['id']}, "
            f"method=POST, "
            f"headers.Content-Type=application/json, "
            f"body={{\"senior_id\":{senior['id']}}}"
        )

    headers = {
        "Authorization": get_auth_header(admin_user, admin_pass),
        "Title":         f"ALERTE Chute - {senior['prenom']}",
        "Priority":      "urgent",
        "Tags":          "rotating_light,warning",
        "Content-Type":  "text/plain; charset=utf-8",
    }
    if action:
        headers["Actions"] = action

    body = (
        f"{senior['prenom']} est tombé(e) — {heure}\n"
        f"📍 {senior['adresse']}"
    )

    try:
        response = requests.post(
            f"{ntfy_url}/{topic}",
            headers=headers,
            data=body.encode("utf-8"),
            timeout=timeout
        )
        response.raise_for_status()
        log.info(f"✓ Alerte chute envoyée : {senior['prenom']} → topic {topic}")
        return True

    except requests.exceptions.ConnectionError:
        log.error(f"✗ Impossible de joindre le serveur Ntfy ({ntfy_url})")
        return False
    except requests.exceptions.Timeout:
        log.error(f"✗ Timeout lors de l'envoi de l'alerte pour {senior['prenom']}")
        return False
    except requests.exceptions.HTTPError as e:
        log.error(f"✗ Erreur HTTP {e.response.status_code} : {e.response.text}")
        return False


def envoyer_confirmation_pec(
    senior: dict,
    aidant_nom: str,
    config: dict,
    timeout: int = 10
) -> bool:
    """
    Notifie tous les aidants qu'une personne a pris en charge le senior.

    Args:
        senior     : dict du senior concerné
        aidant_nom : Nom complet de l'aidant qui s'en charge
        config     : dict de configuration
        timeout    : timeout HTTP

    Returns:
        True si la notification a été publiée
    """
    ntfy_url   = config["NTFY_BASE_URL"].rstrip("/")
    admin_user = config["NTFY_ADMIN_USER"]
    admin_pass = config["NTFY_ADMIN_PASSWORD"]
    topic      = senior["topic"]

    headers = {
        "Authorization": get_auth_header(admin_user, admin_pass),
        "Title":         f"PEC - {senior['prenom']}",
        "Priority":      "default",
        "Tags":          "white_check_mark",
        "Content-Type":  "text/plain; charset=utf-8",
    }

    body = (
        f"{aidant_nom} s'occupe de {senior['prenom']}.\n"
        f"Aucune action requise de votre part."
    )

    try:
        response = requests.post(
            f"{ntfy_url}/{topic}",
            headers=headers,
            data=body.encode("utf-8"),
            timeout=timeout
        )
        response.raise_for_status()
        log.info(f"✓ Confirmation PEC envoyée : {aidant_nom} → {senior['prenom']}")
        return True

    except Exception as e:
        log.error(f"✗ Erreur envoi confirmation PEC : {e}")
        return False


def envoyer_alerte_test(
    senior: dict,
    config: dict
) -> bool:
    """Envoie une notification de test (non urgente, sans bouton d'action)."""
    ntfy_url   = config["NTFY_BASE_URL"].rstrip("/")
    admin_user = config["NTFY_ADMIN_USER"]
    admin_pass = config["NTFY_ADMIN_PASSWORD"]
    topic      = senior["topic"]
    heure      = datetime.now().strftime("%H:%M:%S")

    headers = {
        "Authorization": get_auth_header(admin_user, admin_pass),
        "Title":         f"[TEST] Systeme - {senior['prenom']}",
        "Priority":      "low",
        "Tags":          "test_tube",
        "Content-Type":  "text/plain; charset=utf-8",
    }

    body = f"Notification de test — {heure}\nSystème opérationnel pour {senior['prenom']}."

    try:
        response = requests.post(
            f"{ntfy_url}/{topic}",
            headers=headers,
            data=body.encode("utf-8"),
            timeout=10
        )
        response.raise_for_status()
        log.info(f"✓ Test envoyé : {senior['prenom']} → topic {topic}")
        return True
    except Exception as e:
        log.error(f"✗ Erreur test : {e}")
        return False


# ══════════════════════════════════════════════════════════════
# Point d'entrée CLI
# ══════════════════════════════════════════════════════════════

def main():
    parser = argparse.ArgumentParser(description="Envoyer une alerte Ntfy")
    parser.add_argument("--senior-id",  type=int, required=True, help="ID du senior")
    parser.add_argument("--type", choices=["chute", "pec", "test"], required=True,
                        help="Type de notification")
    parser.add_argument("--aidant", type=str, help="Nom de l'aidant (pour type=pec)")
    args = parser.parse_args()

    # Charger config et données
    config = load_config()

    if not DATA_FILE.exists():
        log.error(f"Fichier de données introuvable : {DATA_FILE}")
        sys.exit(1)

    with open(DATA_FILE) as f:
        data = json.load(f)

    # Trouver le senior
    senior = next((s for s in data["seniors"] if s["id"] == args.senior_id), None)
    if not senior:
        log.error(f"Senior ID {args.senior_id} introuvable.")
        sys.exit(1)

    log.info(f"Senior : {senior['prenom']} {senior['nom']} — topic : {senior['topic']}")

    # Dispatcher
    if args.type == "chute":
        ok = envoyer_alerte_chute(senior, config)
    elif args.type == "pec":
        if not args.aidant:
            log.error("--aidant requis pour le type 'pec'")
            sys.exit(1)
        ok = envoyer_confirmation_pec(senior, args.aidant, config)
    elif args.type == "test":
        ok = envoyer_alerte_test(senior, config)

    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
