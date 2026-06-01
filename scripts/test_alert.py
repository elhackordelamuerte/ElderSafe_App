#!/usr/bin/env python3
"""
test_alert.py
Tests end-to-end du système Ntfy.
À lancer après setup.sh et provision_users.py.

Usage :
    python3 scripts/test_alert.py                    # Tous les tests
    python3 scripts/test_alert.py --senior-id 1      # Un senior
    python3 scripts/test_alert.py --skip-auth-tests  # Sans tests d'auth (plus rapide)
"""

import argparse
import base64
import json
import logging
import os
import sys
from pathlib import Path

import requests

SCRIPT_DIR  = Path(__file__).parent
PROJECT_DIR = SCRIPT_DIR.parent
DATA_FILE   = PROJECT_DIR / "config" / "pilot_data.json"
ENV_FILE    = PROJECT_DIR / ".env"

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
log = logging.getLogger(__name__)

# ── Résultats ─────────────────────────────────────────────────
RESULTS = []

def test(name: str):
    def decorator(fn):
        def wrapper(*args, **kwargs):
            try:
                ok, detail = fn(*args, **kwargs)
                status = "✓ PASS" if ok else "✗ FAIL"
                RESULTS.append({"test": name, "ok": ok, "detail": detail})
                log.info(f"  {status} — {name}")
                if not ok:
                    log.warning(f"         → {detail}")
            except Exception as e:
                RESULTS.append({"test": name, "ok": False, "detail": str(e)})
                log.error(f"  ✗ ERROR — {name} : {e}")
        return wrapper
    return decorator


def load_env() -> dict:
    config = {}
    if ENV_FILE.exists():
        with open(ENV_FILE) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, val = line.partition("=")
                    config[key.strip()] = val.strip()
    return config


def auth_header(user: str, password: str) -> str:
    return "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()


# ══════════════════════════════════════════════════════════════
# Tests
# ══════════════════════════════════════════════════════════════

def test_health(ntfy_url: str) -> tuple[bool, str]:
    """Test : Ntfy répond sur /v1/health."""
    r = requests.get(f"{ntfy_url}/v1/health", timeout=10)
    ok = r.status_code == 200 and "healthy" in r.text
    return ok, f"HTTP {r.status_code} — {r.text[:80]}"


def test_https(ntfy_url: str) -> tuple[bool, str]:
    """Test : HTTPS actif avec certificat valide."""
    if not ntfy_url.startswith("https://"):
        return False, "URL ne commence pas par https://"
    try:
        r = requests.get(f"{ntfy_url}/v1/health", timeout=10, verify=True)
        return True, f"Certificat TLS valide — HTTP {r.status_code}"
    except requests.exceptions.SSLError as e:
        return False, f"Erreur SSL : {e}"


def test_anonymous_denied(ntfy_url: str, topic: str) -> tuple[bool, str]:
    """Test : accès anonyme refusé (401)."""
    r = requests.get(f"{ntfy_url}/{topic}/json", timeout=10)
    ok = r.status_code in (401, 403)
    return ok, f"HTTP {r.status_code} (attendu 401 ou 403)"


def test_admin_can_publish(ntfy_url: str, admin_user: str, admin_pass: str, topic: str) -> tuple[bool, str]:
    """Test : admin peut publier sur n'importe quel topic."""
    r = requests.post(
        f"{ntfy_url}/{topic}",
        headers={
            "Authorization": auth_header(admin_user, admin_pass),
            "Title": "Test automatique",
            "Priority": "low",
            "Tags": "test_tube",
        },
        data="Test automatique du système — peut être ignoré.",
        timeout=10
    )
    ok = r.status_code == 200
    return ok, f"HTTP {r.status_code}"


def test_wrong_topic_denied(ntfy_url: str, username: str, password: str, wrong_topic: str) -> tuple[bool, str]:
    """Test : un aidant ne peut pas accéder à un topic non assigné."""
    r = requests.get(
        f"{ntfy_url}/{wrong_topic}/json",
        headers={"Authorization": auth_header(username, password)},
        timeout=10
    )
    ok = r.status_code in (401, 403)
    return ok, f"HTTP {r.status_code} (attendu 401 ou 403)"


def test_send_test_notification(senior: dict, config: dict) -> tuple[bool, str]:
    """Test : envoi d'une notification de test pour un senior."""
    from send_alert import envoyer_alerte_test
    ok = envoyer_alerte_test(senior, config)
    return ok, "Notification de test envoyée" if ok else "Échec envoi"


# ══════════════════════════════════════════════════════════════
# Runner
# ══════════════════════════════════════════════════════════════

def main():
    parser = argparse.ArgumentParser(description="Tests end-to-end Ntfy")
    parser.add_argument("--senior-id", type=int, help="Tester un seul senior")
    parser.add_argument("--skip-auth-tests", action="store_true")
    args = parser.parse_args()

    env = load_env()
    ntfy_url   = env.get("NTFY_BASE_URL", "https://ntfy.srv1456553.hstgr.cloud")
    admin_user = env.get("NTFY_ADMIN_USER", "admin")
    admin_pass = env.get("NTFY_ADMIN_PASSWORD", "")

    if not admin_pass:
        log.error("NTFY_ADMIN_PASSWORD non configuré dans .env")
        sys.exit(1)

    config = {
        "NTFY_BASE_URL": ntfy_url,
        "NTFY_ADMIN_USER": admin_user,
        "NTFY_ADMIN_PASSWORD": admin_pass,
        "BACKEND_URL": env.get("BACKEND_URL", ""),
    }

    # Charger les données pilote
    if not DATA_FILE.exists():
        log.error(f"Fichier de données introuvable : {DATA_FILE}")
        sys.exit(1)

    with open(DATA_FILE) as f:
        data = json.load(f)

    seniors = data["seniors"]
    if args.senior_id:
        seniors = [s for s in seniors if s["id"] == args.senior_id]

    print(f"\n{'═'*55}")
    print(f"  Tests Ntfy — {ntfy_url}")
    print(f"{'═'*55}\n")

    # ── Tests globaux ──────────────────────────────────────────
    print("── Santé & HTTPS ──")
    r1 = test_health(ntfy_url)
    log.info(f"  {'✓ PASS' if r1[0] else '✗ FAIL'} — Ntfy health check")
    RESULTS.append({"test": "health", "ok": r1[0], "detail": r1[1]})

    r2 = test_https(ntfy_url)
    log.info(f"  {'✓ PASS' if r2[0] else '✗ FAIL'} — HTTPS + TLS")
    RESULTS.append({"test": "https", "ok": r2[0], "detail": r2[1]})

    if not args.skip_auth_tests:
        print("\n── Auth & permissions ──")
        for senior in seniors[:2]:  # Tester 2 seniors max pour les tests d'auth
            topic = senior["topic"]

            r3 = test_anonymous_denied(ntfy_url, topic)
            log.info(f"  {'✓ PASS' if r3[0] else '✗ FAIL'} — Accès anonyme refusé ({topic})")
            RESULTS.append({"test": f"anon_denied_{topic}", "ok": r3[0], "detail": r3[1]})

            r4 = test_admin_can_publish(ntfy_url, admin_user, admin_pass, topic)
            log.info(f"  {'✓ PASS' if r4[0] else '✗ FAIL'} — Admin peut publier ({topic})")
            RESULTS.append({"test": f"admin_publish_{topic}", "ok": r4[0], "detail": r4[1]})

    # ── Tests de notification par senior ──────────────────────
    print("\n── Notifications de test ──")
    for senior in seniors:
        r = test_send_test_notification(senior, config)
        log.info(f"  {'✓ PASS' if r[0] else '✗ FAIL'} — Notif test : {senior['prenom']} ({senior['topic']})")
        RESULTS.append({"test": f"notif_test_{senior['id']}", "ok": r[0], "detail": r[1]})

    # ── Résumé ────────────────────────────────────────────────
    total  = len(RESULTS)
    passed = sum(1 for r in RESULTS if r["ok"])
    failed = total - passed

    print(f"\n{'═'*55}")
    print(f"  Résultats : {passed}/{total} tests réussis")
    if failed:
        print(f"  ⚠  {failed} test(s) échoué(s) :")
        for r in RESULTS:
            if not r["ok"]:
                print(f"     ✗ {r['test']} — {r['detail']}")
    print(f"{'═'*55}\n")

    sys.exit(0 if failed == 0 else 1)


if __name__ == "__main__":
    main()
