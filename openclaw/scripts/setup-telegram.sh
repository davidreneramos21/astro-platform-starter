#!/usr/bin/env bash
# ================================================================
#  OpenClaw — Configurar/Reconfigurar Telegram
#
#  Use este script se:
#  - Não configurou o Telegram durante o setup.sh
#  - Quer trocar o token do bot
#  - O bot parou de responder
#
#  USO:
#    bash scripts/setup-telegram.sh
# ================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_DIR"

# Carrega .env
if [[ -f .env ]]; then
  set -a; source .env; set +a
fi

echo ""
echo "╔══════════════════════════════════════════════════╗"
echo "║   OpenClaw — Configuração do Telegram Bot        ║"
echo "╚══════════════════════════════════════════════════╝"
echo ""

if [[ -z "${TELEGRAM_BOT_TOKEN:-}" ]]; then
  echo "Como criar um Bot no Telegram:"
  echo "  1. Abra o Telegram e busque por @BotFather"
  echo "  2. Envie /newbot"
  echo "  3. Escolha um nome para o bot (ex: Meu Assistente IA)"
  echo "  4. Escolha um username (deve terminar com 'bot', ex: meuassistente_bot)"
  echo "  5. Copie o token gerado (formato: 123456789:AAH...)"
  echo ""
  read -rp "Cole o token do BotFather aqui: " TELEGRAM_BOT_TOKEN

  if [[ -z "$TELEGRAM_BOT_TOKEN" ]]; then
    echo "[✗] Token não fornecido. Saindo."
    exit 1
  fi

  # Atualiza o .env
  if grep -q "TELEGRAM_BOT_TOKEN=" .env 2>/dev/null; then
    sed -i "s|TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}|" .env
  else
    echo "TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}" >> .env
  fi
  echo "[✓] Token salvo no .env"
fi

echo ""
echo "[→] Adicionando canal Telegram ao OpenClaw..."
docker compose run --rm --profile cli openclaw-cli \
  channels add --channel telegram --token "${TELEGRAM_BOT_TOKEN}" \
  && echo "[✓] Canal Telegram adicionado!" \
  || echo "[!] Canal pode já estar configurado — continuando..."

echo ""
echo "══════════════════════════════════════════════════"
echo "  PRÓXIMO PASSO — Parear sua conta Telegram"
echo "══════════════════════════════════════════════════"
echo ""
echo "  1. Abra o Telegram"
echo "  2. Busque pelo username do seu bot"
echo "  3. Envie /start"
echo "  4. Copie o código de pareamento que o bot enviar"
echo "  5. Execute:"
echo ""
echo "     bash scripts/pair-telegram.sh SEU_CODIGO"
echo ""
