#!/usr/bin/env bash
# setup.sh — Installation complète Ntfy sur VPS Hostinger
# Usage : bash setup.sh
# Prérequis : Docker installé, Traefik déjà déployé

set -euo pipefail

# ── Couleurs ──────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()      { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# ══════════════════════════════════════════════════════════════
# 1. VÉRIFICATIONS PRÉALABLES
# ══════════════════════════════════════════════════════════════

log_info "=== Vérifications préalables ==="

# Docker disponible ?
command -v docker &>/dev/null || log_error "Docker non installé."
log_ok "Docker trouvé : $(docker --version)"

# Docker Compose disponible ?
docker compose version &>/dev/null || log_error "Docker Compose plugin non trouvé."
log_ok "Docker Compose trouvé."

# Python 3 disponible ?
command -v python3 &>/dev/null || log_error "Python3 non trouvé."
log_ok "Python3 trouvé : $(python3 --version)"

# Traefik tourne ?
if ! docker ps --format '{{.Names}}' | grep -q 'traefik'; then
  log_warn "Container Traefik non détecté. Vérifier que Traefik est déployé."
  read -rp "Continuer quand même ? (o/N) : " CONT
  [[ "$CONT" == "o" || "$CONT" == "O" ]] || exit 1
else
  log_ok "Traefik détecté."
fi

# ══════════════════════════════════════════════════════════════
# 2. FICHIER .env
# ══════════════════════════════════════════════════════════════

log_info "=== Configuration .env ==="

ENV_FILE="$PROJECT_DIR/.env"

if [[ ! -f "$ENV_FILE" ]]; then
  cp "$PROJECT_DIR/.env.example" "$ENV_FILE"
  log_ok ".env créé depuis .env.example"
fi

# Générer le mot de passe admin si vide
CURRENT_PASS=$(grep '^NTFY_ADMIN_PASSWORD=' "$ENV_FILE" | cut -d'=' -f2)
if [[ -z "$CURRENT_PASS" ]]; then
  ADMIN_PASS=$(python3 -c "import secrets, string; print(''.join(secrets.choice(string.ascii_letters + string.digits) for _ in range(24)))")
  sed -i "s/^NTFY_ADMIN_PASSWORD=.*/NTFY_ADMIN_PASSWORD=${ADMIN_PASS}/" "$ENV_FILE"
  log_ok "Mot de passe admin généré et sauvegardé dans .env"
else
  ADMIN_PASS="$CURRENT_PASS"
  log_info "Mot de passe admin déjà défini."
fi

# Demander l'email ACME si vide
ACME_EMAIL=$(grep '^ACME_EMAIL=' "$ENV_FILE" | cut -d'=' -f2)
if [[ -z "$ACME_EMAIL" ]]; then
  read -rp "Email pour Let's Encrypt (ACME) : " ACME_EMAIL
  sed -i "s/^ACME_EMAIL=.*/ACME_EMAIL=${ACME_EMAIL}/" "$ENV_FILE"
fi

# Charger le .env
set -a; source "$ENV_FILE"; set +a

# ══════════════════════════════════════════════════════════════
# 3. RÉSEAU DOCKER
# ══════════════════════════════════════════════════════════════

log_info "=== Réseau Docker ==="

if docker network ls --format '{{.Name}}' | grep -q '^traefik-net$'; then
  log_ok "Réseau traefik-net déjà existant."
else
  docker network create traefik-net
  log_ok "Réseau traefik-net créé."
fi

# ══════════════════════════════════════════════════════════════
# 4. RÉPERTOIRES
# ══════════════════════════════════════════════════════════════

log_info "=== Création des répertoires ==="

mkdir -p "$PROJECT_DIR/ntfy"
log_ok "Répertoires créés."

# ══════════════════════════════════════════════════════════════
# 5. VÉRIFICATION DNS
# ══════════════════════════════════════════════════════════════

log_info "=== Vérification DNS ==="

NTFY_DOMAIN="${NTFY_DOMAIN:-ntfy.srv1456553.hstgr.cloud}"

if command -v nslookup &>/dev/null; then
  RESOLVED=$(nslookup "$NTFY_DOMAIN" 2>/dev/null | grep 'Address:' | tail -1 | awk '{print $2}')
  if [[ "$RESOLVED" == "187.124.32.166" ]]; then
    log_ok "DNS OK : $NTFY_DOMAIN → $RESOLVED"
  else
    log_warn "DNS non résolu ou IP incorrecte pour $NTFY_DOMAIN (trouvé: '$RESOLVED')"
    log_warn "Configurer l'enregistrement A dans le panneau Hostinger avant de continuer."
    read -rp "Continuer quand même ? (o/N) : " CONT_DNS
    [[ "$CONT_DNS" == "o" || "$CONT_DNS" == "O" ]] || exit 1
  fi
else
  log_warn "nslookup non disponible, vérification DNS ignorée."
fi

# ══════════════════════════════════════════════════════════════
# 6. DÉPLOIEMENT NTFY
# ══════════════════════════════════════════════════════════════

log_info "=== Déploiement Ntfy ==="

cd "$PROJECT_DIR"

# Pull l'image
docker pull binwiederhier/ntfy:latest
log_ok "Image Ntfy à jour."

# Démarrer le container
docker compose up -d
log_ok "Container Ntfy démarré."

# Attendre que Ntfy soit prêt
log_info "Attente démarrage Ntfy (15s)..."
sleep 15

# Vérifier la santé
HEALTHY=false
for i in {1..10}; do
  if docker exec ntfy wget -q --tries=1 http://localhost:80/v1/health -O- 2>/dev/null | grep -q 'ok'; then
    HEALTHY=true
    break
  fi
  log_info "Tentative $i/10..."
  sleep 5
done

if [[ "$HEALTHY" != "true" ]]; then
  log_error "Ntfy ne répond pas. Vérifier les logs : docker logs ntfy"
fi
log_ok "Ntfy opérationnel."

# ══════════════════════════════════════════════════════════════
# 7. CRÉATION COMPTE ADMIN
# ══════════════════════════════════════════════════════════════

log_info "=== Création compte admin ==="

ADMIN_USER="${NTFY_ADMIN_USER:-admin}"

# Vérifier si admin existe déjà
if docker exec ntfy ntfy user list 2>/dev/null | grep -q "^${ADMIN_USER}"; then
  log_warn "Utilisateur admin déjà existant — mise à jour du mot de passe."
  docker exec ntfy ntfy user change-pass --password "${ADMIN_PASS}" "${ADMIN_USER}"
else
  docker exec ntfy ntfy user add \
    --role=admin \
    --password "${ADMIN_PASS}" \
    "${ADMIN_USER}"
  log_ok "Compte admin '${ADMIN_USER}' créé."
fi

# ══════════════════════════════════════════════════════════════
# 8. VÉRIFICATION HTTPS
# ══════════════════════════════════════════════════════════════

log_info "=== Vérification HTTPS (peut prendre 30-60s pour Let's Encrypt) ==="

sleep 10

for i in {1..12}; do
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "https://${NTFY_DOMAIN}/v1/health" 2>/dev/null || echo "000")
  if [[ "$HTTP_CODE" == "200" ]]; then
    log_ok "HTTPS opérationnel sur https://${NTFY_DOMAIN}"
    break
  fi
  log_info "Tentative $i/12 (HTTP $HTTP_CODE) — Let's Encrypt en cours..."
  sleep 10
done

if [[ "$HTTP_CODE" != "200" ]]; then
  log_warn "HTTPS pas encore disponible. Let's Encrypt peut prendre quelques minutes."
  log_warn "Vérifier : docker logs ntfy && docker logs traefik | grep ntfy"
fi

# ══════════════════════════════════════════════════════════════
# 9. .gitignore
# ══════════════════════════════════════════════════════════════

log_info "=== Génération .gitignore ==="

cat > "$PROJECT_DIR/.gitignore" << 'EOF'
.env
ntfy/user.db
ntfy/cache.db
ntfy/attachments/
config/pilot_data.json
scripts/provision_log.json
*.log
__pycache__/
*.pyc
*.pyo
.DS_Store
EOF
log_ok ".gitignore créé."

# ══════════════════════════════════════════════════════════════
# 10. RÉSUMÉ
# ══════════════════════════════════════════════════════════════

echo ""
echo -e "${GREEN}════════════════════════════════════════${NC}"
echo -e "${GREEN}  Installation Ntfy terminée avec succès${NC}"
echo -e "${GREEN}════════════════════════════════════════${NC}"
echo ""
echo "  URL Ntfy     : https://${NTFY_DOMAIN}"
echo "  Admin user   : ${ADMIN_USER}"
echo "  Admin pass   : ${ADMIN_PASS}"
echo ""
echo -e "${YELLOW}  ⚠ Garder ces credentials en lieu sûr${NC}"
echo ""
echo "  Prochaine étape :"
echo "  1. Remplir config/pilot_data.json avec les données des seniors"
echo "  2. Lancer : python3 scripts/provision_users.py"
echo ""
