# SECURITY.md — Contraintes de sécurité

## Règles absolues (ne jamais enfreindre)

### 1. Aucun secret dans les fichiers versionnés
- Tous les mots de passe dans `.env` uniquement
- `.env` listé dans `.gitignore`
- `.env.example` contient uniquement les clés, jamais les valeurs

### 2. Auth Ntfy en deny-all
```yaml
auth-default-access: "deny-all"
```
Personne ne peut s'abonner ou publier sans credentials valides.

### 3. HTTPS obligatoire
- Ntfy expose uniquement le port 80 en interne (vers Traefik)
- Traefik gère le TLS/Let's Encrypt
- Aucun port Ntfy exposé directement sur l'hôte

### 4. Principe du moindre privilège
- Aidants : `read-only` sur leurs topics uniquement
- Admin : seul compte autorisé à publier
- Pas de compte avec accès global sauf admin

### 5. Mots de passe
- Générés avec `secrets.token_urlsafe(16)` (Python)
- Jamais affichés dans les logs
- Stockés hashés par Ntfy dans `user.db`
- Envoyés une seule fois par mail chiffré (SMTP TLS)

## Variables d'environnement requises

```bash
# .env (à créer depuis .env.example)

# Ntfy admin
NTFY_ADMIN_USER=admin
NTFY_ADMIN_PASSWORD=           # Généré par setup.sh

# Domaine
NTFY_BASE_URL=https://ntfy.srv1456553.hstgr.cloud
NTFY_DOMAIN=ntfy.srv1456553.hstgr.cloud

# Mail (relay pour envoi des credentials aux aidants)
SMTP_HOST=localhost
SMTP_PORT=587
SMTP_USER=
SMTP_PASSWORD=
SMTP_FROM=alertes@srv1456553.hstgr.cloud

# Backend webhook (Raspberry Pi ou VPS)
BACKEND_URL=https://backend.srv1456553.hstgr.cloud

# Traefik
ACME_EMAIL=                    # Email pour Let's Encrypt
```

## Vérifications de sécurité post-déploiement

```bash
# 1. Vérifier que le port 80 Ntfy n'est PAS exposé publiquement
curl http://187.124.32.166:8080
# Doit retourner : Connection refused (ou timeout)

# 2. Vérifier que HTTPS fonctionne
curl -I https://ntfy.srv1456553.hstgr.cloud
# Doit retourner : HTTP/2 200

# 3. Vérifier que l'accès anonyme est refusé
curl https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1
# Doit retourner : 401 Unauthorized

# 4. Vérifier que l'accès sans le bon topic est refusé
curl -u marie.dupont:PASSWORD https://ntfy.srv1456553.hstgr.cloud/alerte-pierre-3
# Doit retourner : 403 Forbidden

# 5. Vérifier que marie peut accéder à son topic
curl -u marie.dupont:PASSWORD https://ntfy.srv1456553.hstgr.cloud/alerte-roger-1
# Doit retourner : 200 (connexion SSE)
```

## .gitignore obligatoire

```gitignore
.env
ntfy/user.db
ntfy/cache.db
scripts/provision_log.json
*.log
__pycache__/
*.pyc
```

## Données personnelles (RGPD)

- Les données des seniors et aidants (noms, emails, téléphones) sont des données personnelles
- `config/pilot_data.json` ne doit PAS être versionné (ajouter au .gitignore)
- Un `.gitignore` strict est généré par `setup.sh`
- Les logs Ntfy ne doivent pas contenir de données personnelles (topics anonymisés par ID)
