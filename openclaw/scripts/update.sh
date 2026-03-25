#!/usr/bin/env bash
# ================================================================
#  OpenClaw — Atualizar para a última versão
#
#  USO:
#    bash scripts/update.sh
#
#  O OpenClaw mantém compatibilidade retroativa entre versões,
#  então atualizar não quebra configurações ou histórico.
# ================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PROJECT_DIR"

echo "[→] Verificando versão atual..."
CURRENT=$(docker compose exec -T openclaw-gateway \
  node -e "console.log(require('/app/package.json').version)" 2>/dev/null || echo "desconhecida")
echo "    Versão atual: ${CURRENT}"

echo "[→] Baixando nova imagem..."
docker compose pull openclaw-gateway

echo "[→] Reiniciando com nova versão..."
docker compose up -d --no-deps openclaw-gateway

echo "[→] Aguardando o gateway ficar saudável..."
sleep 10
MAX_WAIT=60; WAITED=0
while ! docker compose exec -T openclaw-gateway \
    curl -fsS http://127.0.0.1:18789/healthz &>/dev/null; do
  sleep 5; WAITED=$((WAITED+5))
  [[ $WAITED -ge $MAX_WAIT ]] && { echo "[!] Timeout"; break; }
  echo -n "."
done
echo ""

NEW=$(docker compose exec -T openclaw-gateway \
  node -e "console.log(require('/app/package.json').version)" 2>/dev/null || echo "desconhecida")
echo "[✓] Atualizado: ${CURRENT} → ${NEW}"

# Remove imagens antigas
docker image prune -f --filter "label=org.opencontainers.image.title=openclaw" 2>/dev/null || true
echo "[✓] Imagens antigas removidas"
