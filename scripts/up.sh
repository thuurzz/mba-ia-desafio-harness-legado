#!/usr/bin/env bash
# Sobe o Balcão inteiro a partir de um clone limpo, sem nenhum passo extra.
# Cada cópia (worktree) tem suas portas, seu database e sua pasta de anexos.
# Rodar de novo, sem derrubar antes, funciona (seed idempotente).
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ROOT="$(balcao_root)"
SLUG="$(balcao_slug)"
STATE_DIR="$ROOT/.balcao"
STATE="$STATE_DIR/state.env"
mkdir -p "$STATE_DIR"

log() { echo "[balcao] $*"; }

# ---------------------------------------------------------------------------
# Hook de Git (pre-commit): instalado automaticamente e de forma idempotente.
# Usa `git rev-parse --git-path` para funcionar em clone comum e em worktree
# (onde `.git` é um arquivo, não um diretório).
# ---------------------------------------------------------------------------
if [ -f "$ROOT/scripts/pre-commit" ] && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  HOOK_REL="$(git -C "$ROOT" rev-parse --git-path hooks/pre-commit)"
  case "$HOOK_REL" in
    /*) HOOK_DST="$HOOK_REL" ;;
    *)  HOOK_DST="$ROOT/$HOOK_REL" ;;
  esac
  mkdir -p "$(dirname "$HOOK_DST")"
  cp "$ROOT/scripts/pre-commit" "$HOOK_DST"
  chmod +x "$HOOK_DST"
  log "hook pre-commit instalado em $HOOK_DST"
fi

# ---------------------------------------------------------------------------
# Postgres compartilhado (uma instância para todas as cópias).
# Cada cópia cria o SEU database dentro dele.
# ---------------------------------------------------------------------------
DB_CONTAINER="balcao-postgres"

if ! docker inspect "$DB_CONTAINER" >/dev/null 2>&1; then
  DB_PORT="$(balcao_free_port 5433)"
  log "subindo Postgres compartilhado na porta $DB_PORT"
  docker run -d --name "$DB_CONTAINER" \
    -e POSTGRES_USER=balcao -e POSTGRES_PASSWORD=balcao -e POSTGRES_DB=balcao \
    -p "127.0.0.1:$DB_PORT:5432" \
    postgres:16 >/dev/null
else
  docker start "$DB_CONTAINER" >/dev/null 2>&1 || true
  DB_PORT="$(docker port "$DB_CONTAINER" 5432/tcp | head -1 | sed 's/.*://')"
  log "Postgres compartilhado já existe na porta $DB_PORT"
fi

for i in $(seq 1 30); do
  docker exec "$DB_CONTAINER" pg_isready -U balcao >/dev/null 2>&1 && break
  sleep 1
done

DB_NAME="balcao_$SLUG"
if ! docker exec "$DB_CONTAINER" psql -U balcao -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" | grep -q 1; then
  docker exec "$DB_CONTAINER" createdb -U balcao "$DB_NAME"
  log "database $DB_NAME criado"
fi

# ---------------------------------------------------------------------------
# Portas e pasta de anexos desta cópia.
# Reutiliza as do estado se a cópia já subiu antes (identidade estável).
# ---------------------------------------------------------------------------
if [ -f "$STATE" ]; then
  # shellcheck disable=SC1090
  source "$STATE"
  log "reutilizando portas do estado anterior (API $API_PORT, front $FRONT_PORT)"
else
  API_PORT="$(balcao_free_port 4001)"
  FRONT_PORT="$(balcao_free_port 5174)"
fi
UPLOAD_DIR="$STATE_DIR/uploads"
mkdir -p "$UPLOAD_DIR"

# ---------------------------------------------------------------------------
# Gera os .env desta cópia.
# ---------------------------------------------------------------------------
cat > "$ROOT/api/.env" <<EOF
DATABASE_URL=postgresql://balcao:balcao@127.0.0.1:$DB_PORT/$DB_NAME
JWT_SECRET=$(openssl rand -hex 32)
AI_MODE=fake
UPLOAD_DIR=$UPLOAD_DIR
PORT=$API_PORT
CORS_ORIGIN=http://localhost:$FRONT_PORT
TRIAGE_INTERVAL_MS=2000
EOF

cat > "$ROOT/web/.env" <<EOF
VITE_API_URL=http://localhost:$API_PORT
EOF

# ---------------------------------------------------------------------------
# Dependências (npm ci respeita o lockfile como está).
# ---------------------------------------------------------------------------
if [ ! -d "$ROOT/api/node_modules" ]; then
  log "instalando dependências da API"
  ( cd "$ROOT/api" && npm ci )
fi
if [ ! -d "$ROOT/web/node_modules" ]; then
  log "instalando dependências do front"
  ( cd "$ROOT/web" && npm ci )
fi

# ---------------------------------------------------------------------------
# Banco migrado + seed (idempotente).
# ---------------------------------------------------------------------------
log "migrando banco e carregando seed"
( cd "$ROOT/api" && npx prisma generate && npx prisma migrate deploy && npm run seed )

# ---------------------------------------------------------------------------
# Encerra processos anteriores desta cópia (idempotência do "up de novo").
# ---------------------------------------------------------------------------
# Encerra processos anteriores desta cópia (idempotência do "up de novo").
# Mata por PATH + comm (só node/esbuild), nunca o shell que invoca o script.
# Sempre roda (não depende do state.env): processos órfãos de um down que
# removeu o estado mas não matou tudo também são limpos aqui.
old_pids="$(ps -eo pid=,comm=,args= | awk -v r="$ROOT" '$2 ~ /^node/ || $2 == "esbuild" { if (index($0, r)) print $1 }')"
if [ -n "$old_pids" ]; then
  echo "$old_pids" | xargs -r kill 2>/dev/null || true
  sleep 2
  # segunda passada para netos (esbuild do tsx)
  old_pids="$(ps -eo pid=,comm=,args= | awk -v r="$ROOT" '$2 ~ /^node/ || $2 == "esbuild" { if (index($0, r)) print $1 }')"
  [ -n "$old_pids" ] && echo "$old_pids" | xargs -r kill 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# Sobe API, worker e front (sessões novas, para matar o grupo no down).
# ---------------------------------------------------------------------------
log "subindo API (porta $API_PORT), worker e front (porta $FRONT_PORT)"
( cd "$ROOT/api" && setsid npm run start >"$STATE_DIR/api.log" 2>&1 < /dev/null & echo $! >"$STATE_DIR/api.pid" )
( cd "$ROOT/api" && setsid npm run worker >"$STATE_DIR/worker.log" 2>&1 < /dev/null & echo $! >"$STATE_DIR/worker.pid" )
( cd "$ROOT/web" && setsid npm run dev -- --port "$FRONT_PORT" >"$STATE_DIR/front.log" 2>&1 < /dev/null & echo $! >"$STATE_DIR/front.pid" )

cat > "$STATE" <<EOF
SLUG=$SLUG
API_PORT=$API_PORT
FRONT_PORT=$FRONT_PORT
DB_PORT=$DB_PORT
DB_NAME=$DB_NAME
UPLOAD_DIR=$UPLOAD_DIR
EOF

echo ""
echo "Balcão no ar (cópia $SLUG):"
echo "  API:     http://localhost:$API_PORT"
echo "  Front:   http://localhost:$FRONT_PORT"
echo "  Banco:   postgresql://balcao:***@127.0.0.1:$DB_PORT/$DB_NAME"
echo "  Anexos:  $UPLOAD_DIR"
