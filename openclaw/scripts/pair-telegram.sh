#!/usr/bin/env bash
# ================================================================
#  OpenClaw — Parear conta Telegram com o bot
#
#  USO:
#    bash scripts/pair-telegram.sh SEU_CODIGO_DE_PAREAMENTO
#
#  Como obter o código:
#    1. Abra o Telegram
#    2. Busque pelo seu bot (o que você criou via @BotFather)
#    3. Envie /start para o bot
#    4. O bot responderá com um código de pareamento
#    5. Cole o código aqui
# ================================================================
set -euo pipefail

CODE="${1:-}"

if [[ -z "$CODE" ]]; then
  echo "Uso: bash scripts/pair-telegram.sh SEU_CODIGO"
  echo ""
  echo "Como obter o código:"
  echo "  1. Abra o Telegram"
  echo "  2. Envie /start para o seu bot"
  echo "  3. O bot responderá com um código"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_DIR"

echo "[→] Aprovando pareamento Telegram com código: ${CODE}"

docker compose run --rm --profile cli openclaw-cli \
  pairing approve telegram "${CODE}"

echo ""
echo "[✓] Pareamento aprovado com sucesso!"
echo ""
echo "Agora teste enviando 'status' para o seu bot no Telegram."
echo "Você deve receber uma resposta confirmando que está tudo funcionando."
echo ""
echo "Para configurar segurança (allowlist), edite:"
echo "  data/openclaw/openclaw.json → channels.telegram.allowFrom"
echo "  Adicione seu Telegram ID (descubra via @userinfobot)"
echo ""
echo "Depois reinicie: docker compose restart openclaw-gateway"
