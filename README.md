# Ntfy — Système d'alertes chute

Déploiement Ntfy auto-hébergé sur VPS Hostinger pour le projet de détection de chutes.  
Chaque senior a un topic dédié. Les aidants reçoivent des alertes push sur leur téléphone via l'app Ntfy.

---

## Table des matières

1. [Informations VPS](#informations-vps)
2. [Comment fonctionne Ntfy](#comment-fonctionne-ntfy)
3. [API — Référence pour développeurs](#api--référence-pour-développeurs)
4. [Guide technicien — Déploiement initial](#guide-technicien--déploiement-initial)
5. [Guide technicien — Ajouter un senior et ses contacts](#guide-technicien--ajouter-un-senior-et-ses-contacts)
6. [Guide technicien — Ajouter un contact à un senior existant](#guide-technicien--ajouter-un-contact-à-un-senior-existant)
7. [Guide aidant — Installer et configurer l'application](#guide-aidant--installer-et-configurer-lapplication)
8. [Commandes utiles](#commandes-utiles)
9. [Structure du projet](#structure-du-projet)

---

## Informations VPS

| Paramètre   | Valeur                                        |
|-------------|-----------------------------------------------|
| IP          | 187.124.32.166                                |
| Hostname    | srv1456553.hstgr.cloud                        |
| URL Ntfy    | https://ntfy.srv1456553.hstgr.cloud           |
| Répertoire  | /root/Works/ntfy-deploy                       |

---

## Comment fonctionne Ntfy

### Modèle pub/sub — Topics

Ntfy fonctionne sur un modèle **publish / subscribe** autour de **topics**.

```
Producteur (Raspberry Pi / backend)
    │
    │  POST /alerte-roger-1   ← publie un message
    ▼
Serveur Ntfy
    │
    ├──► Aidant A (abonné à alerte-roger-1) ── reçoit la notification
    └──► Aidant B (abonné à alerte-roger-1) ── reçoit la notification
```

Un **topic** est simplement une chaîne de caractères dans l'URL.  
Dans ce projet, un topic = un senior : `alerte-{prenom}-{id}`.

### Authentification

Le serveur est en mode `deny-all` : toute requête sans credentials est rejetée (HTTP 401).

Ntfy utilise **HTTP Basic Auth** :

```
Authorization: Basic <base64(username:password)>
```

Deux rôles :
- **admin** — peut publier sur tous les topics, lire tout
- **user** — peut uniquement lire les topics pour lesquels il a une permission explicite

### Notifications push iOS/Android

L'app Ntfy officielle reçoit les notifications push même en arrière-plan grâce à un **relais APNs/FCM** :

```
Serveur Ntfy  ──►  ntfy.sh (relais)  ──►  Apple APNs / Google FCM  ──►  Téléphone
```

Le relais ntfy.sh ne transmet qu'un signal de réveil ("tu as un message").  
L'app va ensuite chercher le contenu sur **votre** serveur — vos données ne passent pas par ntfy.sh.

Ce relais est activé via `upstream-base-url: "https://ntfy.sh"` dans `server.yml`.

### Cycle de vie d'une alerte chute

```
1. Capteur Raspberry Pi détecte une chute
2. POST sur https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1
   → avec Title, Priority: urgent, et un bouton d'action "Je m'en charge"
3. Le serveur notifie tous les abonnés du topic
4. Les aidants reçoivent une notification push urgente sur leur téléphone
5. Le premier aidant appuie sur "Je m'en charge"
   → l'app envoie une requête HTTP vers le backend (champ Actions du message)
6. Le backend publie un message de confirmation sur le même topic
   → les autres aidants sont informés que la situation est prise en charge
```

---

## API — Référence pour développeurs

### Base URL

```
https://ntfy.srv1456553.hstgr.cloud
```

### Authentification

Toutes les requêtes doivent inclure les credentials de l'aidant :

```http
Authorization: Basic <base64(username:password)>
```

Exemple avec `marie.dupont` / `monmotdepasse` :

```bash
# base64("marie.dupont:monmotdepasse")
curl -u marie.dupont:monmotdepasse https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1/json
```

Codes de retour d'authentification :
| Code | Signification |
|------|---------------|
| `200` | OK |
| `401` | Credentials manquants ou incorrects |
| `403` | Credentials valides mais topic non autorisé pour cet utilisateur |

---

### Recevoir des notifications

L'app mobile doit **écouter** un topic pour recevoir les messages en temps réel.  
Ntfy propose trois mécanismes selon l'usage :

#### Option 1 — Flux JSON continu (SSE / streaming) — recommandé pour une app mobile

```
GET /{topic}/json
```

Le serveur garde la connexion ouverte et envoie chaque nouveau message en JSON, une ligne par message (newline-delimited JSON).

```bash
curl -u marie.dupont:pass \
  https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1/json
```

Chaque événement reçu ressemble à :

```json
{
  "id":       "TAfN8pJ5Fk7P",
  "time":     1780342471,
  "expires":  1780385671,
  "event":    "message",
  "topic":    "alerte-roger-1",
  "title":    "Chute détectée — Roger",
  "message":  "Roger est tombé — 14h32 — 12 rue des Lilas, Paris",
  "priority": 5,
  "tags":     ["warning", "rotating_light"],
  "actions": [
    {
      "action": "http",
      "label":  "Je m'en charge",
      "url":    "https://backend.srv1456553.hstgr.cloud/pec/1",
      "method": "POST"
    }
  ]
}
```

**Paramètres de query utiles :**

| Paramètre | Exemple | Effet |
|-----------|---------|-------|
| `since`   | `?since=10m` | Messages des 10 dernières minutes (rattrapage hors-ligne) |
| `since`   | `?since=<id>` | Messages depuis un ID spécifique |
| `poll=1`  | `?poll=1` | Ne pas garder la connexion ouverte — retourne juste les messages en cache |

Exemple de rattrapage après reconnexion :

```
GET /alerte-roger-1/json?since=30m
```

#### Option 2 — WebSocket

```
GET /{topic}/ws   (upgrade: websocket)
```

Même format JSON que SSE, mais via WebSocket. Adapté si votre framework mobile le préfère.

#### Option 3 — Polling simple

```
GET /{topic}/json?poll=1
```

Retourne tous les messages en cache (12h) puis ferme la connexion. À utiliser si SSE/WebSocket n'est pas disponible, mais peu efficace en batterie.

---

### Écouter plusieurs topics à la fois

L'app peut écouter plusieurs topics d'un seul appel en les séparant par des virgules :

```
GET /alerte-roger-1,alerte-helene-2/json
```

Utile si un aidant est contact de plusieurs seniors.

---

### Format d'un message — Champs importants

| Champ | Type | Description |
|-------|------|-------------|
| `id` | string | Identifiant unique du message |
| `time` | int (unix) | Timestamp d'envoi |
| `event` | string | `"message"` (notification) ou `"keepalive"` (ping de connexion — ignorer) |
| `topic` | string | Topic sur lequel le message a été publié |
| `title` | string | Titre affiché dans la notification push |
| `message` | string | Corps du message |
| `priority` | int | `1`=min, `2`=low, `3`=default, `4`=high, `5`=urgent |
| `tags` | array | Emojis/labels — ex: `["warning"]` → emoji ⚠️ |
| `actions` | array | Boutons d'action (voir ci-dessous) |

**Valeur `event: "keepalive"` :** le serveur envoie un ping toutes les 45s pour maintenir la connexion. L'app doit ignorer ces événements (ne pas les afficher comme des notifications).

#### Champ `actions` — Boutons interactifs

Chaque action dans le tableau `actions` peut déclencher une requête HTTP quand l'utilisateur appuie sur le bouton :

```json
{
  "action": "http",
  "label":  "Je m'en charge",
  "url":    "https://backend.srv1456553.hstgr.cloud/pec/1",
  "method": "POST",
  "headers": {},
  "body":   ""
}
```

L'app mobile doit, quand l'utilisateur tape le bouton :
1. Exécuter la requête HTTP décrite (`method` + `url` + `headers` + `body`)
2. Indiquer à l'utilisateur que l'action a été envoyée

---

### Priorités et comportement attendu sur mobile

| Priorité | Valeur | Comportement recommandé |
|----------|--------|-------------------------|
| urgent   | `5`    | Son fort + vibration même en silencieux, notification persistante |
| high     | `4`    | Son normal + vibration |
| default  | `3`    | Notification standard |
| low      | `2`    | Notification silencieuse |
| min      | `1`    | Pas de son, badge uniquement |

Les alertes de chute sont toujours envoyées en priorité `urgent` (5).  
Les confirmations de prise en charge sont en priorité `default` (3).

---

### Vérifier l'état du serveur

```
GET /v1/health
```

Pas d'authentification requise. Retourne `{"healthy": true}` si le serveur tourne.

---

### Récupérer les infos de l'utilisateur connecté

```
GET /v1/account
Authorization: Basic <credentials>
```

Retourne les détails du compte (username, role, abonnements actifs).

---

## Guide technicien — Déploiement initial

> A faire une seule fois lors de la mise en service du serveur.

### Prérequis

- Docker + Docker Compose installés
- Traefik déployé sur le réseau `traefik-net`
- Port **443 ouvert** dans le pare-feu Hostinger hPanel (VPS > Firewall)
- Domaine `ntfy.srv1456553.hstgr.cloud` pointant vers l'IP du VPS

### Etape 1 — Configurer l'environnement

```bash
cd /root/Works/ntfy-deploy
cp .env.example .env
nano .env
```

Renseigner au minimum :

```env
NTFY_ADMIN_PASSWORD=<mot_de_passe_fort_16_chars>
ACME_EMAIL=votre@email.com
```

### Etape 2 — Lancer l'installation

```bash
bash scripts/setup.sh
```

Ce script :
- Crée le réseau Docker `traefik-net` si absent
- Démarre le container Ntfy
- Crée le compte admin
- Vérifie que Ntfy répond en HTTPS

### Etape 3 — Vérifier le certificat TLS

```bash
curl -sv https://ntfy.srv1456553.hstgr.cloud/v1/health 2>&1 | grep -E "issuer|expire|HTTP"
```

Le certificat doit être émis par **Let's Encrypt** (pas self-signed).  
Si ce n'est pas le cas, vérifier que le port 443 est ouvert dans hPanel puis :

```bash
cd /docker/traefik && docker compose up -d --force-recreate
```

### Etape 4 — Remplir les données pilote

Editer `config/pilot_data.json` avec les vraies informations des seniors et aidants.  
Voir la section [Ajouter un senior](#guide-technicien--ajouter-un-senior-et-ses-contacts) pour le format.

### Etape 5 — Provisionner tous les comptes

```bash
python3 scripts/provision_users.py
```

Ce script crée un compte Ntfy pour chaque aidant et lui assigne les permissions read-only sur les topics de ses seniors.

### Etape 6 — Tests end-to-end

```bash
python3 scripts/test_alert.py
```

Tous les tests doivent passer (16/16 en phase pilote 10 seniors).

---

## Guide technicien — Ajouter un senior et ses contacts

### 1. Editer `config/pilot_data.json`

Ajouter un bloc senior dans le tableau `"seniors"` :

```json
{
  "id": 11,
  "prenom": "Jeanne",
  "nom": "Moreau",
  "adresse": "5 rue des Acacias, Paris 75017",
  "device_id": "sensor-011",
  "topic": "alerte-jeanne-11",
  "aidants": [
    {
      "id": "a20",
      "prenom": "Paul",
      "nom": "Moreau",
      "email": "paul.moreau@example.com",
      "telephone": "+33611223344",
      "relation": "fils"
    }
  ]
}
```

Règles de nommage :
- `id` : entier unique, croissant
- `topic` : `alerte-{prenom_minuscule}-{id}` (ex: `alerte-jeanne-11`)
- `device_id` : identifiant du capteur Raspberry Pi
- L'`id` des aidants (`"a20"` etc.) doit être unique dans tout le fichier

### 2. Provisionner uniquement ce senior

```bash
cd /root/Works/ntfy-deploy
python3 scripts/provision_users.py --senior 11
```

Cela crée les comptes des aidants de ce senior sans retoucher les autres.

### 3. Envoyer une alerte de test pour vérifier

```bash
python3 scripts/send_alert.py --senior-id 11 --type test
```

Les aidants du senior 11 doivent recevoir une notification sur leur téléphone.

### 4. Tester une alerte de chute simulée

```bash
python3 scripts/send_alert.py --senior-id 11 --type chute
```

---

## Guide technicien — Ajouter un contact à un senior existant

### 1. Ajouter l'aidant dans `config/pilot_data.json`

Trouver le senior concerné et ajouter l'aidant dans son tableau `"aidants"` :

```json
{
  "id": "a21",
  "prenom": "Sophie",
  "nom": "Moreau",
  "email": "sophie.moreau@example.com",
  "telephone": "+33622334455",
  "relation": "fille"
}
```

### 2. Re-provisionner uniquement ce senior

```bash
python3 scripts/provision_users.py --senior 1
```

Le script détecte les comptes existants et crée uniquement les nouveaux.

### 3. Vérifier les permissions

```bash
docker exec ntfy ntfy user list
```

Le nouvel aidant doit apparaître avec `read-only access to topic alerte-xxx`.

---

## Guide aidant — Installer et configurer l'application

> Ce guide est destiné aux aidants (famille, voisins) qui vont recevoir les alertes.

### Etape 1 — Télécharger l'application Ntfy

| Plateforme | Lien |
|------------|------|
| Android    | Google Play Store — rechercher **"Ntfy"** (développeur : binwiederhier) |
| iPhone/iPad | App Store — rechercher **"Ntfy"** (développeur : binwiederhier) |

L'application est **gratuite**.

### Etape 2 — Configurer le serveur

Au premier lancement :

1. Appuyer sur l'icône **≡** (menu hamburger) en haut à gauche
2. Aller dans **Paramètres** (Settings)
3. Aller dans **Compte** (Account) ou **Default server**
4. Changer le serveur par défaut :
   ```
   https://ntfy.srv1456553.hstgr.cloud
   ```

### Etape 3 — Se connecter avec ses identifiants

Les identifiants vous ont été communiqués par votre technicien par mail.

1. Dans **Paramètres > Compte**, appuyer sur **Se connecter** (Login)
2. Renseigner :
   - **Identifiant** : votre adresse e-mail (ex: `marie.dupont@example.com`)
   - **Mot de passe** : le mot de passe reçu par e-mail
3. Valider

### Etape 4 — S'abonner aux alertes

Une fois connecté :

1. Appuyer sur le **+** en bas à droite pour ajouter un topic
2. Dans le champ "Topic name", saisir le topic de votre senior  
   (ex : `alerte-roger-1` pour Roger)
3. Vérifier que le serveur indiqué est bien `https://ntfy.srv1456553.hstgr.cloud`
4. Appuyer sur **Subscribe**

> Le nom exact du topic vous est communiqué par le technicien.

### Etape 5 — Vérifier la réception

Le technicien enverra une notification de test. Vous devez recevoir une notification avec le titre **[TEST] Systeme - Roger** (ou le prénom de votre senior).

Si vous ne recevez rien :
- Vérifier que les notifications sont autorisées pour l'app Ntfy dans les réglages du téléphone
- Vérifier que vous êtes bien abonné au bon topic
- Contacter le technicien

### Fonctionnement des alertes

Quand une chute est détectée :

| Ce que vous voyez | Signification |
|-------------------|---------------|
| **ALERTE Chute - Roger** | Alerte urgente, agir immédiatement |
| **PEC - Roger** | Un aidant s'est signalé, situation prise en charge |
| **[TEST] Systeme - Roger** | Test technique, aucune action requise |

La priorité **urgent** déclenche une sonnerie même si le téléphone est en silencieux.

---

## Commandes utiles

```bash
# Depuis /root/Works/ntfy-deploy

# Tester toute l'infrastructure
python3 scripts/test_alert.py

# Envoyer une alerte de test pour un senior
python3 scripts/send_alert.py --senior-id 1 --type test

# Simuler une alerte de chute
python3 scripts/send_alert.py --senior-id 1 --type chute

# Provisionner tous les aidants (ou un seul senior)
python3 scripts/provision_users.py
python3 scripts/provision_users.py --senior 1

# Lister tous les utilisateurs et leurs permissions
docker exec ntfy ntfy user list

# Logs Ntfy en direct
docker compose logs -f ntfy

# Redémarrer Ntfy
docker compose restart ntfy

# Vérifier le certificat TLS
curl -sv https://ntfy.srv1456553.hstgr.cloud/v1/health 2>&1 | grep -E "issuer|expire"
```

---

## Structure du projet

```
ntfy-deploy/
├── CLAUDE.md                   <- Instructions Claude Code
├── README.md                   <- Ce fichier
├── docker-compose.yml          <- Service Ntfy + labels Traefik
├── .env.example                <- Variables d'environnement (template)
├── .env                        <- Secrets (jamais versionné)
├── .gitignore
├── ntfy/
│   └── server.yml              <- Configuration serveur Ntfy
├── config/
│   └── pilot_data.json         <- Seniors + aidants (jamais versionné)
├── scripts/
│   ├── setup.sh                <- Installation complète
│   ├── provision_users.py      <- Creation comptes + permissions
│   ├── send_alert.py           <- Envoi d'alertes (importable par Raspberry Pi)
│   └── test_alert.py           <- Tests end-to-end
└── docs/
    ├── TRAEFIK_EXISTING.md     <- Config Traefik existante
    ├── NTFY_ARCHITECTURE.md    <- Architecture et API Ntfy
    ├── PILOT_DATA.md           <- Format pilot_data.json
    └── SECURITY.md             <- Regles de securite
```
