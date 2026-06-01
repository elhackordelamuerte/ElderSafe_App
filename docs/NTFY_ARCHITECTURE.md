# NTFY_ARCHITECTURE.md — Architecture Ntfy pour le projet chute

## Vue d'ensemble

Ntfy est un système de notifications push open source auto-hébergeable.
Les aidants installent l'app Ntfy sur leur téléphone, se connectent au serveur
avec leurs credentials, et reçoivent automatiquement les alertes de leurs seniors.

## Modèle de données Ntfy

```
Serveur Ntfy
├── Utilisateur : admin          (role: admin — publie sur tous les topics)
├── Utilisateur : marie.dupont   (role: user — lit alerte-roger-1)
├── Utilisateur : jean.martin    (role: user — lit alerte-roger-1, alerte-helene-2)
└── Utilisateur : sophie.bernard (role: user — lit alerte-helene-2)

Topics (un par senior) :
├── alerte-roger-1
├── alerte-helene-2
├── alerte-pierre-3
└── ... (un par senior pilote)
```

## Convention de nommage des topics

```
Format : alerte-{prenom_minuscule}-{id_senior}
Exemples :
  alerte-roger-1
  alerte-helene-2
  alerte-pierre-3
  alerte-marie-4
```

Règles :
- Prénom en minuscules, sans accents, sans espaces
- ID numérique séquentiel unique
- Jamais deux seniors avec le même topic
- Le topic est secret : seuls les aidants enregistrés y ont accès

## Configuration server.yml

```yaml
# /opt/ntfy/server.yml
base-url: "https://ntfy.srv1456553.hstgr.cloud"
listen-http: ":80"

# Auth : personne n'accède sans credentials
auth-file: "/var/lib/ntfy/user.db"
auth-default-access: "deny-all"

# Limites adaptées à la phase pilote
# 10 seniors × ~5 aidants = 50 users max
# Volume faible : alertes de chute seulement
attachment-expiry-duration: "168h"
keepalive-interval: "45s"
manager-interval: "1m"

# Cache pour les notifications manquées (si app offline)
cache-file: "/var/lib/ntfy/cache.db"
cache-duration: "12h"

# Désactiver l'inscription publique
enable-signup: false

# Désactiver les topics anonymes
enable-reservations: false

# Logs
log-level: "info"
log-format: "json"
```

## Modèle de permissions

### Admin (le système / Raspberry Pi)
- Peut publier sur TOUS les topics
- Peut lire tous les topics
- Credentials stockés dans `.env` sur le VPS et sur le Raspberry Pi

### Aidant (Marie, Jean, etc.)
- Peut LIRE uniquement les topics de ses seniors
- Ne peut PAS publier
- Ne peut PAS voir les autres topics

```bash
# Exemple de permissions pour Marie (aidante de Roger et Hélène)
ntfy access marie.dupont alerte-roger-1   read-only
ntfy access marie.dupont alerte-helene-2  read-only

# Marie ne voit PAS alerte-pierre-3
```

## Flux d'une notification

```
1. Capteur détecte chute de Roger
2. Raspberry Pi POST vers https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1
   Authorization: Basic <admin_base64>
   Headers: Title, Priority: urgent, Actions
3. Ntfy diffuse à TOUS les abonnés du topic alerte-roger-1
   → Marie reçoit la notif (abonnée à alerte-roger-1)
   → Jean reçoit la notif (abonné à alerte-roger-1)
4. Marie clique "Je m'en charge"
   → Ntfy envoie le webhook HTTP vers le backend
5. Backend notifie Jean : "Marie s'en charge"
```

## Format de la notification d'alerte

```
Title   : 🚨 Chute détectée — Roger
Body    : Roger est tombé — 14h32 — 12 rue des Lilas, Paris
Priority: urgent
Tags    : warning
Actions : [Bouton "✅ Je m'en charge" → POST backend/pec/{senior_id}]
```

## Format de la notification de prise en charge

```
Title   : ✅ Prise en charge confirmée
Body    : Marie Dupont s'occupe de Roger. Aucune action requise.
Priority: default
Tags    : white_check_mark
```

## API d'envoi (depuis Raspberry Pi)

```python
import requests
import base64

NTFY_URL   = "https://ntfy.srv1456553.hstgr.cloud"
ADMIN_USER = "admin"           # depuis .env
ADMIN_PASS = "GENERATED_PASS"  # depuis .env

def publier_alerte(topic: str, senior: dict, backend_url: str):
    credentials = base64.b64encode(
        f"{ADMIN_USER}:{ADMIN_PASS}".encode()
    ).decode()

    response = requests.post(
        f"{NTFY_URL}/{topic}",
        headers={
            "Authorization": f"Basic {credentials}",
            "Title":    f"Chute détectée — {senior['prenom']}",
            "Priority": "urgent",
            "Tags":     "warning,rotating_light",
            "Actions":  f"http, Je m'en charge, {backend_url}/pec/{senior['id']}, method=POST",
        },
        data=f"{senior['prenom']} est tombé(e) — {senior['adresse']}",
        timeout=10
    )
    response.raise_for_status()
    return response
```

## Installation de l'app par les aidants

L'aidant reçoit un mail avec :
1. URL du serveur : `https://ntfy.srv1456553.hstgr.cloud`
2. Son identifiant (email)
3. Son mot de passe généré
4. Instructions : Paramètres → Compte → renseigner les 3 champs

L'abonnement aux topics se fait **automatiquement** côté serveur.
L'aidant n'a rien d'autre à configurer.

## Surveillance et maintenance

```bash
# Voir les utilisateurs enregistrés
docker exec ntfy ntfy user list

# Voir les permissions d'un utilisateur
docker exec ntfy ntfy access marie.dupont

# Ajouter un nouvel aidant en cours de pilote
docker exec ntfy ntfy user add --role=user nouveau.contact
docker exec ntfy ntfy access nouveau.contact alerte-roger-1 read-only

# Supprimer un aidant
docker exec ntfy ntfy user del ancien.contact

# Voir les stats de messages
docker exec ntfy ntfy user stats
```
