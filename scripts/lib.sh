#!/usr/bin/env bash
# Helpers compartilhados pelos scripts do harness do Balcão.
# Não rode direto — é carregado com `source`.

# Identificador curto da cópia, derivado do caminho absoluto do repositório.
# Duas worktrees têm caminhos diferentes -> slugs diferentes.
balcao_slug() {
  local root
  root="$(cd "$(dirname "${BASH_SOURCE[1]}")/.." && pwd)"
  printf '%s' "$root" | sha256sum | cut -c1-8
}

# Porta livre: testa bind em 127.0.0.1 e avança se ocupada.
balcao_free_port() {
  local start="$1"
  local p="$start"
  while :; do
    if ! (exec 3<>/dev/tcp/127.0.0.1/$p) 2>/dev/null; then
      echo "$p"
      return 0
    fi
    p=$((p + 1))
  done
}

# Raiz do repositório (chamador é scripts/up.sh ou scripts/down.sh).
balcao_root() {
  cd "$(dirname "${BASH_SOURCE[1]}")/.." && pwd
}

# Mata os processos desta cópia de forma segura: só processos cujo comm é
# node/esbuild (os binários que o Balcão realmente roda) E cujo cmdline contém
# o path desta worktree. NUNCA mata o shell que invoca o script (o path pode
# aparecer no cmdline do bash -c do chamador, então filtrar por comm é essencial).
balcao_kill_copy() {
  local root="$1"
  local pids
  pids="$(ps -eo pid=,comm=,args= | awk -v r="$root" '$2 ~ /^node/ || $2 == "esbuild" { if (index($0, r)) print $1 }')"
  if [ -n "$pids" ]; then
    echo "$pids" | xargs -r kill 2>/dev/null || true
  fi
}
