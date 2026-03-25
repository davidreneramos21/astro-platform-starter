#!/usr/bin/env bash
# ================================================================
#  OpenClaw — Ativar/Renovar HTTPS com Let's Encrypt
#
#  USO (após ter um domínio apontando para este servidor):
#    bash scripts/enable-https.sh
# ================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_DIR"

if [[ -f .env ]]; then set -a; source .env; set +a; fi

if [[ -z "${DOMAIN:-}" ]]; then
  read -rp "Domínio (ex: openclaw.seusite.com.br): " DOMAIN
fi
if [[ -z "${LETSENCRYPT_EMAIL:-}" ]]; then
  read -rp "E-mail para Let's Encrypt: " LETSENCRYPT_EMAIL
fi

echo "[→] Obtendo certificado SSL para ${DOMAIN}..."
docker compose run --rm --profile ssl certbot certonly \
  --webroot \
  --webroot-path=/var/www/certbot \
  --email "${LETSENCRYPT_EMAIL}" \
  --agree-tos \
  --no-eff-email \
  -d "${DOMAIN}"

if [[ -d "data/certbot/conf/live/${DOMAIN}" ]]; then
  echo "[→] Configurando Nginx para HTTPS..."
  cat > nginx/openclaw.conf <<NGINX
server {
    listen 80;
    server_name ${DOMAIN};
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 301 https://\$host\$request_uri; }
}
server {
    listen 443 ssl;
    server_name ${DOMAIN};
    http2 on;
    ssl_certificate     /etc/letsencrypt/live/${DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${DOMAIN}/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_session_cache shared:SSL:10m;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;
    location / {
        proxy_pass http://openclaw-gateway:18789;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_read_timeout 86400s;
        proxy_send_timeout 86400s;
        proxy_buffering off;
    }
}
NGINX

  docker compose exec nginx nginx -s reload
  echo "[✓] HTTPS ativo em https://${DOMAIN}"

  # Cron de renovação automática
  CRON="0 3 * * * cd ${PROJECT_DIR} && docker compose run --rm --profile ssl certbot renew --quiet && docker compose exec nginx nginx -s reload"
  (crontab -l 2>/dev/null | grep -qF "certbot renew") \
    || (crontab -l 2>/dev/null; echo "$CRON") | crontab -
  echo "[✓] Renovação automática de SSL configurada"
else
  echo "[✗] Falha ao obter certificado. Verifique se o domínio ${DOMAIN} aponta para o IP deste servidor."
  exit 1
fi
