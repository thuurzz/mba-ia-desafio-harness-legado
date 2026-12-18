#!/usr/bin/env bash
# Comando único de gates do Balcão (G1-G10, R1, R2).
# Roda todas as verificações sem parar na primeira falha.
# Imprime uma linha por violação no formato:
#   <ID> <caminho-relativo> [<dependencia>]
# Sai com código != 0 se qualquer regra falhar.
set -uo pipefail

export NO_COLOR=1
export FORCE_COLOR=0
export LC_ALL=C

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/balcao-gates.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

VIOLATIONS="$TMP/violations.txt"
: > "$VIOLATIONS"
FAILED=0

record_fail() {
  FAILED=1
}

# --- G1: TypeScript (tsc --noEmit) ---
run_tsc() {
  local pkg=$1
  local out="$TMP/tsc-$pkg.out"
  local rc=0
  (cd "$ROOT/$pkg" && ./node_modules/.bin/tsc --noEmit --pretty false > "$out" 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    record_fail
    node -e '
      const fs = require("node:fs");
      const path = require("node:path");
      const [root, pkg, file] = process.argv.slice(1);
      const text = fs.readFileSync(file, "utf8");
      const seen = new Set();
      const re = /^(.+?)\(\d+,\d+\):\s*error\s+TS\d+:/gm;
      let m;
      while ((m = re.exec(text)) !== null) {
        const rel = path.relative(root, path.resolve(root, pkg, m[1].trim())).split(path.sep).join("/");
        seen.add(rel);
      }
      if (seen.size === 0) seen.add(`${pkg}/tsconfig.json`);
      for (const rel of seen) console.log(`G1 ${rel}`);
    ' "$ROOT" "$pkg" "$out" >> "$VIOLATIONS"
  fi
}

# --- G2: ESLint (sem erro e sem warning) ---
run_eslint() {
  local pkg=$1
  shift
  local out="$TMP/eslint-$pkg.json"
  local err="$TMP/eslint-$pkg.err"
  local rc=0
  (cd "$ROOT/$pkg" && ./node_modules/.bin/eslint --format json --max-warnings 0 "$@" > "$out" 2> "$err") || rc=$?
  if [ "$rc" -ne 0 ]; then
    record_fail
    node -e '
      const fs = require("node:fs");
      const path = require("node:path");
      const [root, pkg, file] = process.argv.slice(1);
      const seen = new Set();
      try {
        const results = JSON.parse(fs.readFileSync(file, "utf8"));
        for (const r of results) {
          if (r.messages && r.messages.length > 0) {
            const rel = path.relative(root, r.filePath).split(path.sep).join("/");
            seen.add(rel);
          }
        }
      } catch {
        // fallback below
      }
      if (seen.size === 0) seen.add(`${pkg}/eslint.config.mjs`);
      for (const rel of seen) console.log(`G2 ${rel}`);
    ' "$ROOT" "$pkg" "$out" >> "$VIOLATIONS"
  fi
}

# --- G3: Testes unitários da API (vitest) ---
run_vitest() {
  local json="$TMP/vitest.json"
  local log="$TMP/vitest.log"
  local rc=0
  (cd "$ROOT/api" && ./node_modules/.bin/vitest run --reporter=json --outputFile="$json" > "$log" 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    record_fail
    node -e '
      const fs = require("node:fs");
      const path = require("node:path");
      const [root, file] = process.argv.slice(1);
      const seen = new Set();
      try {
        const data = JSON.parse(fs.readFileSync(file, "utf8"));
        for (const r of data.testResults || []) {
          if (r.status === "failed") {
            const rel = path.relative(root, r.name).split(path.sep).join("/");
            seen.add(rel);
          }
        }
      } catch {
        // fallback below
      }
      if (seen.size === 0) seen.add("api/vitest.config.mts");
      for (const rel of seen) console.log(`G3 ${rel}`);
    ' "$ROOT" "$json" >> "$VIOLATIONS"
  fi
}

# --- G4-G8, R1, R2: Regras arquiteturais e próprias (AST TypeScript) ---
run_arch_rules() {
  local out="$TMP/arch.out"
  local err="$TMP/arch.err"
  local rc=0
  node "$ROOT/scripts/check-rules.mjs" "$ROOT" > "$out" 2> "$err" || rc=$?
  if [ "$rc" -ne 0 ]; then
    record_fail
    cat "$err" >&2
    echo "G4 scripts/check-rules.mjs" >> "$VIOLATIONS"
  elif [ -s "$out" ]; then
    record_fail
    cat "$out" >> "$VIOLATIONS"
  fi
}

# --- G9: Imports circulares (madge) ---
run_madge() {
  local pkg=$1
  local exts=$2
  local out="$TMP/madge-$pkg.json"
  local err="$TMP/madge-$pkg.err"
  local rc=0
  (cd "$ROOT/$pkg" && ./node_modules/.bin/madge --circular --extensions "$exts" --ts-config tsconfig.json --json src > "$out" 2> "$err") || rc=$?
  if [ "$rc" -ne 0 ] || [ "$(tr -d '[:space:]' < "$out")" != "[]" ]; then
    node -e '
      const fs = require("node:fs");
      const [pkg, file, rcStr] = process.argv.slice(1);
      const rc = Number(rcStr);
      const seen = new Set();
      try {
        const cycles = JSON.parse(fs.readFileSync(file, "utf8"));
        if (Array.isArray(cycles)) {
          for (const cycle of cycles) {
            for (const f of cycle) {
              seen.add(`${pkg}/src/${f.replace(/\\/g, "/")}`);
            }
          }
        }
      } catch {
        // fallback below
      }
      if (seen.size === 0 && rc !== 0) seen.add(`${pkg}/src`);
      for (const rel of seen) console.log(`G9 ${rel}`);
    ' "$pkg" "$out" "$rc" >> "$VIOLATIONS"
    if [ "$rc" -ne 0 ] || grep -q "^G9 $pkg/" "$VIOLATIONS"; then
      record_fail
    fi
  fi
}

# --- G10: Código morto, exports e dependências sem uso (knip) ---
run_knip() {
  local pkg=$1
  local out="$TMP/knip-$pkg.json"
  local err="$TMP/knip-$pkg.err"
  local rc=0
  (cd "$ROOT/$pkg" && ./node_modules/.bin/knip --no-progress --include-entry-exports --reporter json > "$out" 2> "$err") || rc=$?
  if [ "$rc" -ne 0 ] || [ -s "$out" ]; then
    local parsed="$TMP/knip-$pkg.lines"
    node -e '
      const fs = require("node:fs");
      const [pkg, file, rcStr] = process.argv.slice(1);
      const rc = Number(rcStr);
      const lines = new Set();
      try {
        const raw = fs.readFileSync(file, "utf8").trim();
        if (raw) {
          const data = JSON.parse(raw);
          // Knip v6 format: { issues: [...] }
          // Knip v5 format: { files: [...], issues: [...] }
          for (const f of data.files || []) {
            const name = typeof f === "string" ? f : f.name;
            if (name) lines.add(`G10 ${pkg}/${name.replace(/\\/g, "/")}`);
          }
          for (const issue of data.issues || []) {
            const issueFile = (issue.file || "").replace(/\\/g, "/");
            for (const f of issue.files || []) {
              const name = typeof f === "string" ? f : f.name;
              lines.add(`G10 ${pkg}/${(name || issueFile).replace(/\\/g, "/")}`);
            }
            for (const key of ["dependencies", "devDependencies", "optionalPeerDependencies"]) {
              for (const dep of issue[key] || []) {
                const name = typeof dep === "string" ? dep : dep.name;
                if (name) lines.add(`G10 ${pkg}/${issueFile || "package.json"} ${name}`);
              }
            }
            for (const key of ["exports", "types", "nsExports", "nsTypes", "namespaceMembers", "enumMembers", "classMembers"]) {
              const items = issue[key] || [];
              if (items.length > 0 && issueFile) {
                lines.add(`G10 ${pkg}/${issueFile}`);
              }
            }
          }
        }
      } catch {
        if (rc !== 0) lines.add(`G10 ${pkg}/package.json`);
      }
      for (const l of lines) console.log(l);
    ' "$pkg" "$out" "$rc" > "$parsed"
    if [ -s "$parsed" ]; then
      record_fail
      cat "$parsed" >> "$VIOLATIONS"
    fi
  fi
}

run_tsc api
run_tsc web
run_eslint api src prisma test
run_eslint web src
run_vitest
run_arch_rules
run_madge api ts
run_madge web ts,tsx
run_knip api
run_knip web

if [ -s "$VIOLATIONS" ]; then
  node -e '
    const fs = require("node:fs");
    const lines = [...new Set(fs.readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean))];
    const rank = (line) => {
      const id = line.split(" ", 1)[0];
      const prefix = id[0] === "G" ? 0 : 1;
      const num = Number(id.slice(1)) || 0;
      return [prefix, num];
    };
    lines.sort((a, b) => {
      const [pa, na] = rank(a);
      const [pb, nb] = rank(b);
      if (pa !== pb) return pa - pb;
      if (na !== nb) return na - nb;
      return a.localeCompare(b, "en");
    });
    for (const l of lines) console.log(l);
  ' "$VIOLATIONS"
  exit 1
fi

exit "$FAILED"
