#!/usr/bin/env python3
"""
CRM Ntfy — Interface d'administration pour le système d'alertes chute.
Accès : https://crm.srv1456553.hstgr.cloud  (ou http://IP:5050 via Tailscale)
"""
import base64
import json
import os
import re
import secrets
import string
import subprocess
import unicodedata
from datetime import datetime
from functools import wraps
from pathlib import Path

import requests
from flask import Flask, flash, redirect, render_template, request, session, url_for

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET_KEY", secrets.token_hex(32))

BASE_DIR  = Path("/app")
DATA_FILE = BASE_DIR / "config" / "pilot_data.json"
LOG_FILE  = BASE_DIR / "scripts" / "provision_log.json"
ENV_FILE  = BASE_DIR / ".env"


# ══════════════════════════════════════════════════════════════
# Config & helpers
# ══════════════════════════════════════════════════════════════

def load_env() -> dict:
    env = {}
    if ENV_FILE.exists():
        with open(ENV_FILE) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, _, v = line.partition("=")
                    env[k.strip()] = v.strip()
    return env

def get_ntfy_internal_url() -> str:
    return os.environ.get("NTFY_INTERNAL_URL", "http://ntfy")

def get_admin_creds() -> tuple[str, str]:
    env = load_env()
    return env.get("NTFY_ADMIN_USER", "admin"), env.get("NTFY_ADMIN_PASSWORD", "")

def get_crm_password() -> str:
    return os.environ.get("CRM_ADMIN_PASSWORD") or load_env().get("CRM_ADMIN_PASSWORD", "admin")

def slugify(text: str) -> str:
    text = unicodedata.normalize("NFD", text)
    text = "".join(c for c in text if unicodedata.category(c) != "Mn")
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")

def generate_password(length: int = 16) -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


# ══════════════════════════════════════════════════════════════
# Auth
# ══════════════════════════════════════════════════════════════

def login_required(f):
    @wraps(f)
    def decorated(*args, **kwargs):
        if not session.get("logged_in"):
            return redirect(url_for("login"))
        return f(*args, **kwargs)
    return decorated


# ══════════════════════════════════════════════════════════════
# Données pilote
# ══════════════════════════════════════════════════════════════

def load_data() -> dict:
    if not DATA_FILE.exists():
        return {"seniors": []}
    with open(DATA_FILE) as f:
        return json.load(f)

def save_data(data: dict) -> None:
    with open(DATA_FILE, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)

def append_log(entries: list[dict]) -> None:
    existing = []
    if LOG_FILE.exists():
        with open(LOG_FILE) as f:
            existing = json.load(f)
    existing.extend(entries)
    with open(LOG_FILE, "w") as f:
        json.dump(existing, f, indent=2, ensure_ascii=False)

def next_senior_id(data: dict) -> int:
    return max((s["id"] for s in data["seniors"]), default=0) + 1

def next_aidant_id(data: dict) -> str:
    ids = [a["id"] for s in data["seniors"] for a in s["aidants"] if a["id"].startswith("a")]
    nums = [int(x[1:]) for x in ids if x[1:].isdigit()]
    return f"a{max(nums, default=0) + 1}"


# ══════════════════════════════════════════════════════════════
# Ntfy CLI (via docker exec)
# ══════════════════════════════════════════════════════════════

def ntfy_cmd(*args, password: str = "") -> tuple[bool, str]:
    if password:
        cmd = ["docker", "exec", "-e", f"NTFY_PASSWORD={password}", "ntfy", "ntfy", *args]
    else:
        cmd = ["docker", "exec", "ntfy", "ntfy", *args]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        return r.returncode == 0, (r.stdout + r.stderr).strip()
    except Exception as e:
        return False, str(e)

def ntfy_user_exists(email: str) -> bool:
    _, out = ntfy_cmd("user", "list")
    return email in out

def ntfy_user_list_raw() -> str:
    _, out = ntfy_cmd("user", "list")
    return out

def ntfy_create_user(email: str, password: str) -> bool:
    ok, _ = ntfy_cmd("user", "add", "--role=user", email, password=password)
    return ok

def ntfy_change_password(email: str, password: str) -> bool:
    ok, _ = ntfy_cmd("user", "change-pass", email, password=password)
    return ok

def ntfy_set_permission(email: str, topic: str) -> bool:
    ok, _ = ntfy_cmd("access", email, topic, "read-only")
    return ok

def ntfy_health() -> bool:
    try:
        r = requests.get(f"{get_ntfy_internal_url()}/v1/health", timeout=5)
        return r.status_code == 200 and "healthy" in r.text
    except Exception:
        return False


# ══════════════════════════════════════════════════════════════
# Ntfy API — envoi d'alertes
# ══════════════════════════════════════════════════════════════

def ntfy_send(senior: dict, alert_type: str) -> tuple[bool, str]:
    url       = get_ntfy_internal_url()
    user, pwd = get_admin_creds()
    topic     = senior["topic"]
    heure     = datetime.now().strftime("%H:%M")

    if alert_type == "test":
        title = f"[TEST] Systeme - {senior['prenom']}"
        body  = f"Notification de test - {heure}\nSysteme operationnel pour {senior['prenom']}."
        prio  = "low"
        tags  = "test_tube"
    else:
        title = f"ALERTE Chute - {senior['prenom']}"
        body  = (
            f"{senior['prenom']} est tombe(e) - {heure}\n"
            f"{senior.get('adresse', '')}"
        )
        prio  = "urgent"
        tags  = "rotating_light,warning"

    creds = base64.b64encode(f"{user}:{pwd}".encode()).decode()
    try:
        r = requests.post(
            f"{url}/{topic}",
            headers={
                "Authorization": f"Basic {creds}",
                "Title":    title,
                "Priority": prio,
                "Tags":     tags,
            },
            data=body.encode("utf-8"),
            timeout=10,
        )
        return r.status_code == 200, f"HTTP {r.status_code}"
    except Exception as e:
        return False, str(e)


# ══════════════════════════════════════════════════════════════
# Provision
# ══════════════════════════════════════════════════════════════

def provision_aidants(senior: dict) -> list[dict]:
    """Crée/met à jour les comptes ntfy pour tous les aidants d'un senior."""
    results = []
    topic   = senior["topic"]
    for aidant in senior["aidants"]:
        email    = aidant["email"]
        password = generate_password()
        errors   = []

        if ntfy_user_exists(email):
            ntfy_change_password(email, password)
            created = False
        else:
            ok = ntfy_create_user(email, password)
            created = ok
            if not ok:
                errors.append("Echec creation compte")

        perm_ok = ntfy_set_permission(email, topic)
        if not perm_ok:
            errors.append(f"Echec permission {topic}")

        results.append({
            "aidant_id":   aidant["id"],
            "email":       email,
            "prenom":      aidant["prenom"],
            "password":    password,
            "timestamp":   datetime.now().isoformat(),
            "topics":      [topic],
            "created":     created,
            "permissions": [topic] if perm_ok else [],
            "mail_sent":   False,
            "errors":      errors,
        })
    return results


# ══════════════════════════════════════════════════════════════
# Routes — Auth
# ══════════════════════════════════════════════════════════════

@app.route("/login", methods=["GET", "POST"])
def login():
    error = None
    if request.method == "POST":
        if request.form.get("password") == get_crm_password():
            session["logged_in"] = True
            return redirect(url_for("dashboard"))
        error = "Mot de passe incorrect."
    return render_template("login.html", error=error)

@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


# ══════════════════════════════════════════════════════════════
# Routes — Dashboard
# ══════════════════════════════════════════════════════════════

@app.route("/")
@login_required
def dashboard():
    data    = load_data()
    healthy = ntfy_health()
    return render_template("dashboard.html", seniors=data.get("seniors", []), healthy=healthy)


# ══════════════════════════════════════════════════════════════
# Routes — Seniors
# ══════════════════════════════════════════════════════════════

@app.route("/senior/add", methods=["GET", "POST"])
@login_required
def senior_add():
    if request.method == "POST":
        data   = load_data()
        prenom = request.form["prenom"].strip()
        nom    = request.form["nom"].strip()
        sid    = next_senior_id(data)
        topic  = f"alerte-{slugify(prenom)}-{sid}"
        senior = {
            "id":        sid,
            "prenom":    prenom,
            "nom":       nom,
            "adresse":   request.form.get("adresse", "").strip(),
            "device_id": request.form.get("device_id", f"sensor-{sid:03d}").strip(),
            "topic":     topic,
            "aidants":   [],
        }
        data["seniors"].append(senior)
        save_data(data)
        flash(f"Senior {prenom} {nom} créé — topic : <code>{topic}</code>", "success")
        return redirect(url_for("senior_detail", senior_id=sid))
    return render_template("senior_add.html")


@app.route("/senior/<int:senior_id>")
@login_required
def senior_detail(senior_id):
    data   = load_data()
    senior = next((s for s in data["seniors"] if s["id"] == senior_id), None)
    if not senior:
        flash("Senior introuvable.", "danger")
        return redirect(url_for("dashboard"))
    return render_template("senior.html", senior=senior)


@app.route("/senior/<int:senior_id>/provision", methods=["POST"])
@login_required
def provision_senior(senior_id):
    data   = load_data()
    senior = next((s for s in data["seniors"] if s["id"] == senior_id), None)
    if not senior:
        flash("Senior introuvable.", "danger")
        return redirect(url_for("dashboard"))

    if not senior["aidants"]:
        flash("Aucun aidant à provisionner.", "warning")
        return redirect(url_for("senior_detail", senior_id=senior_id))

    results  = provision_aidants(senior)
    log_rows = [{k: v for k, v in r.items() if k != "prenom" and k != "password"} for r in results]
    append_log(log_rows)

    lines = [
        f"<strong>{r['prenom']}</strong> ({r['email']}) — "
        f"mdp : <code>{r['password']}</code>"
        for r in results
    ]
    flash("Provision terminée :<br>" + "<br>".join(lines), "success pw")
    return redirect(url_for("senior_detail", senior_id=senior_id))


@app.route("/senior/<int:senior_id>/alert/<alert_type>", methods=["POST"])
@login_required
def send_alert(senior_id, alert_type):
    if alert_type not in ("test", "chute"):
        flash("Type d'alerte inconnu.", "danger")
        return redirect(url_for("dashboard"))
    data   = load_data()
    senior = next((s for s in data["seniors"] if s["id"] == senior_id), None)
    if not senior:
        flash("Senior introuvable.", "danger")
        return redirect(url_for("dashboard"))
    ok, detail = ntfy_send(senior, alert_type)
    label = "test" if alert_type == "test" else "CHUTE"
    if ok:
        flash(f"Alerte {label} envoyée pour <strong>{senior['prenom']}</strong>.", "success")
    else:
        flash(f"Erreur envoi alerte {label} : {detail}", "danger")
    return redirect(url_for("senior_detail", senior_id=senior_id))


# ══════════════════════════════════════════════════════════════
# Routes — Aidants
# ══════════════════════════════════════════════════════════════

@app.route("/senior/<int:senior_id>/aidant/add", methods=["GET", "POST"])
@login_required
def aidant_add(senior_id):
    data   = load_data()
    senior = next((s for s in data["seniors"] if s["id"] == senior_id), None)
    if not senior:
        flash("Senior introuvable.", "danger")
        return redirect(url_for("dashboard"))

    if request.method == "POST":
        email    = request.form["email"].strip().lower()
        password = generate_password()
        aidant   = {
            "id":        next_aidant_id(data),
            "prenom":    request.form["prenom"].strip(),
            "nom":       request.form["nom"].strip(),
            "email":     email,
            "telephone": request.form.get("telephone", "").strip(),
            "relation":  request.form.get("relation", "").strip(),
        }
        senior["aidants"].append(aidant)
        save_data(data)

        if ntfy_user_exists(email):
            ntfy_change_password(email, password)
            created = False
        else:
            ntfy_create_user(email, password)
            created = True

        ntfy_set_permission(email, senior["topic"])
        append_log([{
            "aidant_id":   aidant["id"],
            "email":       email,
            "timestamp":   datetime.now().isoformat(),
            "topics":      [senior["topic"]],
            "created":     created,
            "permissions": [senior["topic"]],
            "mail_sent":   False,
            "errors":      [],
        }])

        action = "créé" if created else "mis à jour"
        flash(
            f"Compte <strong>{email}</strong> {action}.<br>"
            f"Mot de passe : <code>{password}</code><br>"
            f"Topic : <code>{senior['topic']}</code>",
            "success pw",
        )
        return redirect(url_for("senior_detail", senior_id=senior_id))

    return render_template("aidant_add.html", senior=senior)


@app.route("/aidant/reset-password", methods=["POST"])
@login_required
def reset_password():
    email     = request.form["email"]
    senior_id = int(request.form["senior_id"])
    password  = generate_password()
    ok        = ntfy_change_password(email, password)
    if ok:
        flash(
            f"Nouveau mot de passe pour <strong>{email}</strong> :<br>"
            f"<code style='font-size:1.2em'>{password}</code>",
            "success pw",
        )
    else:
        flash(f"Erreur lors de la réinitialisation pour {email}.", "danger")
    return redirect(url_for("senior_detail", senior_id=senior_id))


# ══════════════════════════════════════════════════════════════
# Routes — Logs & Utilisateurs
# ══════════════════════════════════════════════════════════════

@app.route("/logs")
@login_required
def logs():
    entries = []
    if LOG_FILE.exists():
        with open(LOG_FILE) as f:
            entries = list(reversed(json.load(f)))
    return render_template("logs.html", entries=entries)

@app.route("/users")
@login_required
def users():
    output = ntfy_user_list_raw()
    return render_template("users.html", output=output)


# ══════════════════════════════════════════════════════════════
# Démarrage
# ══════════════════════════════════════════════════════════════

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=False)
