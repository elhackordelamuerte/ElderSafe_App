# CLAUDE.md — Déploiement Ntfy sur VPS Hostinger

## Contexte du projet

Tu dois déployer et configurer une instance **Ntfy** auto-hébergée sur un VPS Hostinger existant.
Cette instance sert à envoyer des **notifications push d'alerte de chute** à une liste de contacts
(aidants) liés à des seniors. Phase pilote : ~10 seniors, chacun avec sa propre liste de contacts.

## Architecture cible

```
Internet
   │
   ▼
Traefik (déjà déployé, port 80/443, Let's Encrypt)
   │  reverse proxy HTTPS
   ▼
Ntfy container (port interne 80)
   │  auth par utilisateur + topic par senior
   ▼
App Ntfy (iOS/Android) sur les téléphones des aidants
```

## Informations VPS

| Paramètre        | Valeur                        |
|------------------|-------------------------------|
| IP               | 187.124.32.166                |
| Hostname         | srv1456553.hstgr.cloud        |
| Domaine Ntfy     | ntfy.srv1456553.hstgr.cloud   |
| Docker           | installé                      |
| Traefik          | déjà déployé (voir docs/TRAEFIK_EXISTING.md) |
| Réseau Docker    | à créer : `traefik-net`       |

## Documents de référence

Lis ces fichiers dans l'ordre avant de commencer :

1. `docs/TRAEFIK_EXISTING.md` — Configuration Traefik existante et réseau Docker
2. `docs/NTFY_ARCHITECTURE.md` — Architecture Ntfy, auth, topics, permissions
3. `docs/PILOT_DATA.md` — Données pilote : 10 seniors + leurs contacts aidants
4. `docs/SECURITY.md` — Règles de sécurité à respecter impérativement

## Fichiers à produire

Claude Code doit créer les fichiers suivants (structure exacte) :

```
ntfy-deploy/
├── docker-compose.yml          # Service Ntfy intégré à Traefik
├── ntfy/
│   ├── server.yml              # Configuration serveur Ntfy
│   └── user.db                 # Créé automatiquement au premier run
├── scripts/
│   ├── setup.sh                # Script d'installation complet
│   ├── provision_users.py      # Création comptes + permissions depuis pilot_data.json
│   ├── send_alert.py           # Fonction d'envoi d'alerte multi-aidants
│   └── test_alert.py           # Script de test end-to-end
├── config/
│   └── pilot_data.json         # Données pilote (seniors + aidants)
└── .env.example                # Variables d'environnement requises
```

## Tâches à exécuter dans l'ordre

### Étape 1 — Préparation environnement
- [ ] Créer le réseau Docker `traefik-net` s'il n'existe pas
- [ ] Créer les répertoires nécessaires sur le VPS
- [ ] Copier `.env.example` en `.env` et demander les valeurs manquantes

### Étape 2 — Déploiement Ntfy
- [ ] Déployer le `docker-compose.yml` avec Ntfy + labels Traefik
- [ ] Vérifier que Ntfy répond sur `https://ntfy.srv1456553.hstgr.cloud`
- [ ] Vérifier que le certificat Let's Encrypt est bien émis

### Étape 3 — Configuration auth & utilisateurs
- [ ] Créer l'utilisateur admin Ntfy
- [ ] Lancer `provision_users.py` pour créer tous les comptes aidants
- [ ] Vérifier les permissions par topic (un topic par senior)

### Étape 4 — Tests
- [ ] Lancer `test_alert.py` pour chaque senior pilote
- [ ] Vérifier la réception sur un appareil de test
- [ ] Vérifier les logs Ntfy

## Contraintes impératives

- HTTPS obligatoire via Traefik + Let's Encrypt (déjà configuré)
- Auth Ntfy en mode `deny-all` par défaut — personne n'accède sans credentials
- Un topic par senior, nommé `alerte-{prenom}-{id}` (ex: `alerte-roger-1`)
- Chaque aidant n'a accès qu'aux topics de SES seniors (read-only)
- Le compte admin seul peut publier sur tous les topics
- Mots de passe générés aléatoirement (16 chars), jamais hardcodés
- Toutes les données sensibles dans `.env`, jamais dans les fichiers versionnés
- Utiliser le réseau Docker `traefik-net` partagé avec Traefik

## Commandes utiles

```bash
# Démarrer Ntfy
docker compose up -d

# Vérifier les logs
docker compose logs -f ntfy

# Créer un utilisateur manuellement
docker exec ntfy ntfy user add --role=user <username>

# Vérifier les permissions
docker exec ntfy ntfy access <username>

# Tester l'envoi d'une notification
curl -u admin:PASSWORD https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1 \
  -d "Test alerte chute" \
  -H "Title: Test" \
  -H "Priority: urgent"
```
