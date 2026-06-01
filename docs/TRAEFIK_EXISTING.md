# TRAEFIK_EXISTING.md — Configuration Traefik existante

## État actuel

Traefik est **déjà déployé et fonctionnel** sur le VPS. Ne pas le modifier ni le redéployer.
Il tourne en `network_mode: host` et écoute sur les ports 80 et 443.

## Fichier docker-compose Traefik (référence, ne pas toucher)

```yaml
services:
  traefik:
    image: traefik:latest
    restart: unless-stopped
    network_mode: host
    command:
      - --api.dashboard=false
      - --api.insecure=false
      - --log.level=INFO
      - --providers.docker=true
      - --providers.docker.exposedbydefault=false
      - --entrypoints.web.address=:80
      - --entrypoints.websecure.address=:443
      - --certificatesresolvers.letsencrypt.acme.httpchallenge=true
      - --certificatesresolvers.letsencrypt.acme.httpchallenge.entrypoint=web
      - --certificatesresolvers.letsencrypt.acme.email=${ACME_EMAIL}
      - --certificatesresolvers.letsencrypt.acme.storage=/letsencrypt/acme.json
      - --entrypoints.web.http.redirections.entrypoint.to=websecure
      - --entrypoints.web.http.redirections.entrypoint.scheme=https
    volumes:
      - traefik-letsencrypt:/letsencrypt
      - /var/run/docker.sock:/var/run/docker.sock:ro

volumes:
  traefik-letsencrypt:
```

## Point critique : network_mode host + Docker bridge

Traefik tourne en `network_mode: host`, ce qui signifie qu'il voit directement
les ports de la machine hôte. Pour qu'il puisse router vers Ntfy :

**Ntfy doit exposer son port sur l'hôte** (ex: `127.0.0.1:8080:80`)
ET les labels Traefik doivent pointer vers `host-gateway` ou l'IP hôte.

### Solution retenue : réseau Docker partagé

Créer un réseau Docker bridge nommé `traefik-net` et y connecter Ntfy.
Traefik, même en mode host, peut accéder aux containers sur ce réseau
via leur nom de service Docker grâce au socket Docker monté.

```bash
# Créer le réseau une seule fois
docker network create traefik-net
```

Ntfy sera accessible par Traefik via le nom de service `ntfy` sur le port `80`.

## Labels Traefik requis pour Ntfy

```yaml
labels:
  - "traefik.enable=true"
  - "traefik.docker.network=traefik-net"
  - "traefik.http.routers.ntfy.rule=Host(`ntfy.srv1456553.hstgr.cloud`)"
  - "traefik.http.routers.ntfy.entrypoints=websecure"
  - "traefik.http.routers.ntfy.tls=true"
  - "traefik.http.routers.ntfy.tls.certresolver=letsencrypt"
  - "traefik.http.services.ntfy.loadbalancer.server.port=80"
```

## Certificat Let's Encrypt

- Résolveur : `letsencrypt` (déjà configuré dans Traefik)
- Challenge : HTTP (port 80 doit être accessible depuis internet)
- Domaine cible : `ntfy.srv1456553.hstgr.cloud`
- Email ACME : défini dans la variable `${ACME_EMAIL}` du `.env` Traefik

## Vérification Traefik avant déploiement

```bash
# Vérifier que Traefik tourne
docker ps | grep traefik

# Vérifier les logs Traefik
docker logs traefik --tail=50

# Vérifier que le port 443 est ouvert
curl -I https://srv1456553.hstgr.cloud 2>&1 | head -5
```

## Résolution DNS requise

Avant de déployer Ntfy, s'assurer que le sous-domaine est résolu :

```bash
# Vérifier la résolution DNS
nslookup ntfy.srv1456553.hstgr.cloud

# Doit retourner : 187.124.32.166
```

Si le DNS n'est pas configuré, ajouter un enregistrement A dans le panneau
Hostinger : `ntfy` → `187.124.32.166`
