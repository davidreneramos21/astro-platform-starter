#!/usr/bin/env bash
# ================================================================
#  OpenClaw — Script de Instalação Completo para Hostinger VPS
#  Ubuntu 22.04 / 24.04 LTS
#
#  USO:
#    chmod +x scripts/setup.sh
#    sudo bash scripts/setup.sh
#
#  O script faz tudo:
#  1. Atualiza o sistema
#  2. Instala Docker + Docker Compose v2
#  3. Configura UFW (firewall)
#  4. Instala Nginx + Certbot
#  5. Configura OpenClaw com Docker
#  6. Obtém certificado SSL
#  7. Conecta o Telegram
# ================================================================

set -euo pipefail

# ----------------------------------------------------------------
#  Cores para output
# ----------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

log()    { echo -e "${GREEN}[✓]${NC} $*"; }
info()   { echo -e "${BLUE}[→]${NC} $*"; }
warn()   { echo -e "${YELLOW}[!]${NC} $*"; }
error()  { echo -e "${RED}[✗]${NC} $*"; exit 1; }
title()  { echo -e "\n${BOLD}${BLUE}════════════════════════════════════════${NC}"; echo -e "${BOLD}  $*${NC}"; echo -e "${BOLD}${BLUE}════════════════════════════════════════${NC}\n"; }

# ----------------------------------------------------------------
#  Verificação de root
# ----------------------------------------------------------------
[[ $EUID -ne 0 ]] && error "Execute como root: sudo bash scripts/setup.sh"

# ----------------------------------------------------------------
#  Diretório base do projeto
# ----------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_DIR"

# ----------------------------------------------------------------
#  Carrega .env se existir
# ----------------------------------------------------------------
if [[ -f .env ]]; then
  set -a
  source .env
  set +a
  log ".env carregado"
fi

# ================================================================
title "ETAPA 1 — Informações necessárias"
# ================================================================

# Domínio
if [[ -z "${DOMAIN:-}" ]]; then
  read -rp "Seu domínio (ex: openclaw.seusite.com.br) [deixe vazio para usar IP]: " DOMAIN
fi

# Email Let's Encrypt
if [[ -n "$DOMAIN" && -z "${LETSENCRYPT_EMAIL:-}" ]]; then
  read -rp "E-mail para Let's Encrypt: " LETSENCRYPT_EMAIL
fi

# Anthropic API Key
if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  read -rp "Anthropic API Key (obtenha em console.anthropic.com) [Enter para pular]: " ANTHROPIC_API_KEY
fi

# Telegram Bot Token
if [[ -z "${TELEGRAM_BOT_TOKEN:-}" ]]; then
  echo ""
  warn "Para criar um bot do Telegram:"
  warn "  1. Abra o Telegram e busque por @BotFather"
  warn "  2. Envie /newbot e siga as instruções"
  warn "  3. Copie o token gerado (formato: 123456789:AAH...)"
  echo ""
  read -rp "Token do Telegram Bot (@BotFather) [Enter para pular por agora]: " TELEGRAM_BOT_TOKEN
fi

# Gera token do gateway se não existir
if [[ -z "${OPENCLAW_GATEWAY_TOKEN:-}" ]]; then
  OPENCLAW_GATEWAY_TOKEN=$(openssl rand -hex 32)
  log "Token do Gateway gerado: ${OPENCLAW_GATEWAY_TOKEN}"
fi

# TZ
TZ="${TZ:-America/Sao_Paulo}"

# ================================================================
title "ETAPA 2 — Atualizando o sistema"
# ================================================================
apt-get update -qq
apt-get upgrade -y -qq
apt-get install -y -qq \
  curl wget git openssl ufw \
  apt-transport-https ca-certificates gnupg lsb-release
log "Sistema atualizado"

# ================================================================
title "ETAPA 3 — Instalando Docker"
# ================================================================
if command -v docker &>/dev/null; then
  log "Docker já instalado: $(docker --version)"
else
  info "Instalando Docker..."
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
    | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg

  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
    https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
    > /etc/apt/sources.list.d/docker.list

  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin

  systemctl enable --now docker
  log "Docker instalado: $(docker --version)"
fi

# Docker Compose v2
if ! docker compose version &>/dev/null; then
  error "Docker Compose v2 não encontrado. Instale o docker-compose-plugin."
fi
log "Docker Compose: $(docker compose version --short)"

# ================================================================
title "ETAPA 4 — Configurando Firewall (UFW)"
# ================================================================
ufw default deny incoming  2>/dev/null || true
ufw default allow outgoing 2>/dev/null || true
ufw allow 22/tcp   2>/dev/null || true   # SSH
ufw limit 22/tcp   2>/dev/null || true   # Rate limit SSH
ufw allow 80/tcp   2>/dev/null || true   # HTTP
ufw allow 443/tcp  2>/dev/null || true   # HTTPS
echo "y" | ufw enable 2>/dev/null || true
log "Firewall configurado (portas: 22, 80, 443)"

# ================================================================
title "ETAPA 5 — Criando arquivo .env"
# ================================================================
cat > .env <<EOF
# OpenClaw — Gerado pelo setup.sh em $(date)
OPENCLAW_GATEWAY_TOKEN=${OPENCLAW_GATEWAY_TOKEN}
ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY:-}
OPENAI_API_KEY=${OPENAI_API_KEY:-}
CLAUDE_AI_SESSION_KEY=${CLAUDE_AI_SESSION_KEY:-}
CLAUDE_WEB_SESSION_KEY=${CLAUDE_WEB_SESSION_KEY:-}
CLAUDE_WEB_COOKIE=${CLAUDE_WEB_COOKIE:-}
TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN:-}
DOMAIN=${DOMAIN:-}
LETSENCRYPT_EMAIL=${LETSENCRYPT_EMAIL:-}
TZ=${TZ}
EOF
chmod 600 .env
log ".env criado com segurança"

# ================================================================
title "ETAPA 6 — Criando estrutura de diretórios"
# ================================================================
mkdir -p data/openclaw data/workspace data/certbot/conf data/certbot/www
# OpenClaw roda como uid 1000 (node user) dentro do container
chown -R 1000:1000 data/openclaw data/workspace 2>/dev/null || true
log "Diretórios criados"

# ================================================================
title "ETAPA 7 — Copiando configuração do OpenClaw"
# ================================================================
if [[ ! -f data/openclaw/openclaw.json ]]; then
  cp config/openclaw.json data/openclaw/openclaw.json

  # Injeta o token do Telegram no config se fornecido
  if [[ -n "${TELEGRAM_BOT_TOKEN:-}" ]]; then
    sed -i "s|\${TELEGRAM_BOT_TOKEN}|${TELEGRAM_BOT_TOKEN}|g" \
      data/openclaw/openclaw.json
  fi

  chown 1000:1000 data/openclaw/openclaw.json
  log "openclaw.json copiado para data/openclaw/"
else
  warn "openclaw.json já existe — mantido sem alterações"
fi

# ================================================================
title "ETAPA 8 — Configurando Nginx"
# ================================================================
# Configuração sem SSL primeiro (para poder obter o certificado)
configure_nginx_http() {
  local domain="${1:-}"
  local server_name="_"
  [[ -n "$domain" ]] && server_name="$domain"

  cat > nginx/openclaw.conf <<NGINXEOF
# Nginx — OpenClaw Reverse Proxy
# Gerado por setup.sh

# Redireciona HTTP → HTTPS (ativado depois do Certbot)
server {
    listen 80;
    server_name ${server_name};

    # Desafio ACME para Let's Encrypt
    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    # Sem domínio/SSL: proxy direto no HTTP
    location / {
        proxy_pass http://openclaw-gateway:18789;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
    }
}
NGINXEOF
}

configure_nginx_https() {
  local domain="$1"
  cat > nginx/openclaw.conf <<NGINXEOF
# Nginx — OpenClaw Reverse Proxy com SSL
# Gerado por setup.sh

# HTTP → redireciona para HTTPS
server {
    listen 80;
    server_name ${domain};

    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}

# HTTPS — proxy para OpenClaw Gateway
server {
    listen 443 ssl;
    server_name ${domain};
    http2 on;

    ssl_certificate     /etc/letsencrypt/live/${domain}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${domain}/privkey.pem;

    # Configurações de segurança SSL recomendadas
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 10m;

    # HSTS
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;
    add_header X-Frame-Options SAMEORIGIN always;
    add_header X-Content-Type-Options nosniff always;

    # Proxy para o Gateway
    location / {
        proxy_pass http://openclaw-gateway:18789;
        proxy_http_version 1.1;

        # Suporte a WebSocket (obrigatório para OpenClaw)
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";

        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;

        # Timeouts longos para streaming de respostas da IA
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
        proxy_connect_timeout 60s;

        # Buffer para respostas grandes
        proxy_buffering off;
        proxy_cache off;
    }
}
NGINXEOF
}

configure_nginx_http "${DOMAIN:-}"
log "nginx/openclaw.conf configurado"

# ================================================================
title "ETAPA 9 — Iniciando OpenClaw"
# ================================================================
info "Baixando imagem do OpenClaw (pode levar alguns minutos)..."
docker compose pull openclaw-gateway nginx

info "Iniciando serviços..."
docker compose up -d openclaw-gateway nginx

# Aguarda o gateway ficar pronto
info "Aguardando o Gateway ficar saudável..."
MAX_WAIT=120
WAITED=0
while ! docker compose exec -T openclaw-gateway \
    curl -fsS http://127.0.0.1:18789/healthz &>/dev/null; do
  sleep 5
  WAITED=$((WAITED + 5))
  [[ $WAITED -ge $MAX_WAIT ]] && {
    warn "Timeout aguardando o gateway. Verifique: docker compose logs openclaw-gateway"
    break
  }
  echo -n "."
done
echo ""
log "OpenClaw Gateway iniciado"

# ================================================================
title "ETAPA 10 — Configurando SSL com Let's Encrypt"
# ================================================================
if [[ -n "${DOMAIN:-}" && -n "${LETSENCRYPT_EMAIL:-}" ]]; then
  info "Obtendo certificado SSL para ${DOMAIN}..."

  docker compose run --rm --profile ssl certbot certonly \
    --webroot \
    --webroot-path=/var/www/certbot \
    --email "${LETSENCRYPT_EMAIL}" \
    --agree-tos \
    --no-eff-email \
    -d "${DOMAIN}" \
    || warn "Falha ao obter SSL. Verifique se o domínio aponta para este IP."

  if [[ -d "data/certbot/conf/live/${DOMAIN}" ]]; then
    # Atualiza nginx para HTTPS
    configure_nginx_https "${DOMAIN}"
    docker compose exec nginx nginx -s reload
    log "SSL configurado para https://${DOMAIN}"

    # Cron job para renovação automática
    CRON_JOB="0 3 * * * cd ${PROJECT_DIR} && docker compose run --rm --profile ssl certbot renew --quiet && docker compose exec nginx nginx -s reload"
    (crontab -l 2>/dev/null | grep -qF "certbot renew") \
      || (crontab -l 2>/dev/null; echo "$CRON_JOB") | crontab -
    log "Renovação automática de SSL configurada (cron: diário 03:00)"
  fi
else
  warn "Domínio/email não configurados — SSL pulado. Configure depois com scripts/renew-ssl.sh"
fi

# ================================================================
title "ETAPA 11 — Conectando Telegram"
# ================================================================
if [[ -n "${TELEGRAM_BOT_TOKEN:-}" ]]; then
  info "Adicionando canal Telegram..."

  docker compose run --rm --profile cli openclaw-cli \
    channels add --channel telegram --token "${TELEGRAM_BOT_TOKEN}" \
    || warn "Falha ao adicionar canal. Pode ser que já esteja configurado via openclaw.json"

  echo ""
  warn "═══════════════════════════════════════════════════════"
  warn "  AÇÃO NECESSÁRIA — Pareamento do Telegram"
  warn "═══════════════════════════════════════════════════════"
  warn "  1. Abra o Telegram"
  warn "  2. Busque pelo seu bot e envie /start"
  warn "  3. Você receberá um código de pareamento"
  warn "  4. Execute o comando abaixo substituindo CODE:"
  warn ""
  warn "     bash scripts/pair-telegram.sh CODE"
  warn ""
  warn "  Após parear, teste enviando 'status' para o bot"
  warn "═══════════════════════════════════════════════════════"
else
  warn "Token do Telegram não configurado. Adicione depois:"
  warn "  1. Edite .env → TELEGRAM_BOT_TOKEN=seu_token"
  warn "  2. Execute: bash scripts/setup-telegram.sh"
fi

# ================================================================
title "INSTALAÇÃO CONCLUÍDA 🦞"
# ================================================================
GATEWAY_URL="http://$(curl -s ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}'):18789"
[[ -n "${DOMAIN:-}" ]] && {
  if [[ -d "data/certbot/conf/live/${DOMAIN}" ]]; then
    GATEWAY_URL="https://${DOMAIN}"
  else
    GATEWAY_URL="http://${DOMAIN}"
  fi
}

echo ""
echo -e "${BOLD}  Dashboard:${NC} ${GATEWAY_URL}"
echo -e "${BOLD}  Token:    ${NC} ${OPENCLAW_GATEWAY_TOKEN}"
echo ""
echo -e "${YELLOW}  ⚠  Guarde o token acima em lugar seguro!${NC}"
echo ""
echo -e "${BOLD}  Comandos úteis:${NC}"
echo "  docker compose logs -f openclaw-gateway   # ver logs"
echo "  docker compose restart openclaw-gateway   # reiniciar"
echo "  bash scripts/update.sh                    # atualizar"
echo "  bash scripts/pair-telegram.sh CODE        # parear Telegram"
echo ""
log "Setup concluído!"
