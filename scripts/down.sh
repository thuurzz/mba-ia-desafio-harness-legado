#!/usr/bin/env bash
# Derruba só o que a subida DESTA cópia iniciou, sem afetar as outras.
# O Postgres compartilhado é deixado de pé (outras cópias podem usá-lo).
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

# Encerra os processos desta cópia (grupo de processos, não só o npm).
for p in api worker front; do
  pidfile="$STATE_DIR/$p.pid"
  if [ -f "$pidfile" ]; then
    pid="$(cat "$pidfile")"
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
      log "$p encerrado (pid $pid)"
    fi
    rm -f "$pidfile"
  fi
done
sleep 1

# Remove o database DESTA cópia (não toca nos das outras).
if [ -n "${DB_NAME:-}" ]; then
  docker exec "$DB_CONTAINER" psql -U balcao -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" 2>/dev/null | grep -q 1 \
    && docker exec "$DB_CONTAINER" dropdb -U balcao "$DB_NAME" \
    && log "database $DB_NAME removido"
fi

rm -f "$STATE"
log "cópia $SLUG derrubada"
