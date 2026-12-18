#!/usr/bin/env bash
# Derruba só o que a subida DESTA cópia iniciou, sem afetar as outras.
# Mata os processos pelo PATH da worktree (único por cópia) — não por PID,
# porque `setsid` + `npm run` criam uma cadeia de processos cujo PID capturado
# não é líder do grupo. O Postgres compartilhado fica de pé.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ROOT="$(balcao_root)"
SLUG="$(balcao_slug)"
STATE_DIR="$ROOT/.balcao"
STATE="$STATE_DIR/state.env"
DB_CONTAINER="balcao-postgres"

log() { echo "[balcao] $*"; }

if [ ! -f "$STATE" ]; then
  log "esta cópia não tem estado registrado — nada a derrubar"
  exit 0
fi

# shellcheck disable=SC1090
source "$STATE"

# Mata todo processo cujo comando aponta para este diretório de trabalho.
# O pattern usa o caminho real (resolvido) para casar node/tsx/vite/npm/sh.
# Exclui o próprio processo deste script ($$).
kill_copy() {
  local pids
  pids="$(pgrep -f "$ROOT" | grep -v -w "$$" || true)"
  if [ -n "$pids" ]; then
    log "encerrando $(echo "$pids" | wc -l) processo(s) desta cópia"
    echo "$pids" | xargs -r kill 2>/dev/null || true
  fi
}

kill_copy
sleep 2

# Alguns netos (esbuild do tsx) podem demorar; garante com uma segunda passada.
kill_copy

# Remove o database DESTA cópia (não toca nos das outras), encerrando conexões.
if [ -n "${DB_NAME:-}" ]; then
  if docker exec "$DB_CONTAINER" psql -U balcao -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" 2>/dev/null | grep -q 1; then
    docker exec "$DB_CONTAINER" dropdb -U balcao --force "$DB_NAME" \
      && log "database $DB_NAME removido"
  fi
fi

rm -f "$STATE"
log "cópia $SLUG derrubada"
