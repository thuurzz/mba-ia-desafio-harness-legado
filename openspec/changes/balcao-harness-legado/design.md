# Design — harness do Balcão

## Arquitetura em camadas

```mermaid
flowchart TD
    subgraph Harness
        UP[scripts/up.sh]
        DOWN[scripts/down.sh]
        GATES[scripts/gates.sh]
        HOOK[.git/hooks/pre-commit]
    end
    subgraph Estado por copia
        STATE[.balcao/state.env]
    end
    subgraph Infra compartilhada
        PG[Postgres container balcao-postgres<br/>porta dinâmica]
    end
    subgraph Copia A
        DB_A[(db balcao_&lt;slugA&gt;)]
        API_A[API :4001]
        W_A[worker]
        F_A[front :5174]
    end
    subgraph Copia B
        DB_B[(db balcao_&lt;slugB&gt;)]
        API_B[API :4002]
        W_B[worker]
        F_B[front :5175]
    end

    UP --> STATE --> API_A & W_A & F_A
    UP --> PG
    PG --> DB_A & DB_B
    GATES --> API_A
    HOOK --> GATES
    DOWN --> API_A & W_A & F_A & DB_A
```

## Decisões de design

### Isolamento entre cópias

- **Um database por cópia no mesmo Postgres** (decisão do Arthur), não um container por cópia.
  O container `balcao-postgres` é compartilhado; cada cópia cria o seu `balcao_<slug>` (slug =
  8 primeiros hex do sha256 do path absoluto da worktree, que é único por cópia).
- **Portas dinâmicas**: a subida acha a primeira porta livre a partir de 4001 (API) e 5174 (front),
  e o Postgres a partir de 5433. Nunca assume porta fixa — é isso que permite duas cópias e
  evita colisão com serviços do host (Honcho na 5432, litellm na 4000, observados em produção).
- **Anexos por cópia**: `UPLOAD_DIR` aponta para `.balcao/uploads/` da própria worktree.
- **Estado por cópia** em `.balcao/state.env` (git-ignorado): slug, portas, nome do banco, pasta
  de anexos. A subida reusa o estado para manter identidade estável; o down usa o estado.

### Scripts de ambiente

- `up.sh` (do clone limpo): sobe/garante o Postgres compartilhado → cria o database da cópia →
  gera `api/.env` e `web/.env` → `prisma generate` + `migrate deploy` + `seed` idempotente →
  sobe API + worker + front em sessões novas → imprime endereços, banco e anexos.
- `down.sh`: mata os processos **pelo path da worktree** (não por PID — ver pitfall) e remove o
  database da cópia com `dropdb --force`. Não derruba o Postgres compartilhado.
- **Seed idempotente**: `upsert` por email; tickets só são criados se o banco está vazio.
  Rodar a subida duas vezes não duplica nem quebra.

### Gates

- Um único comando (`scripts/gates.sh`) roda todas as regras sem parar na primeira falha e imprime
  uma linha por violação: `G<id> <arquivo>` (para dep sem uso, acrescenta o nome da dep).
- Ferramentas (decisão do Arthur): `tsc` (G1), ESLint (G2), `knip` (G10), `madge` (G9),
  grep/script próprio para as regras de camada (G4–G8, R1, R2).
- **Detecção genérica, não lista hardcoded**: o avaliador planta violações em arquivos novos com
  outras formas de escrever o mesmo erro. Cada varredura se restringe às pastas da regra.
- G6 e G8 contam `import type` — a detecção pega `import type { X } from 'express'` também.

### Regras próprias (R1, R2)

- **R1 — PrismaClient único**: `new PrismaClient(` só em `api/src/repositories/prisma.ts`.
  Motivação: `jobs/triage-worker.ts` cria instância própria, duplicando a conexão e burlando o
  log/validação central.
- **R2 — Sem segredo com fallback inseguro**: `JWT_SECRET` não pode ter default hardcoded
  (`|| 'dev-secret'`). Motivação: se a variável sumir, tokens saem assinados com segredo público.

### Hook de Git

- `pre-commit` roda no mínimo tipo + lint e bloqueia o commit quando falham. Instalado
  automaticamente pelo `up.sh` num clone novo (sem passo extra).

### Documentação

- `AGENTS.md` na raiz, ≤60 linhas, como índice (subir/derrubar/gates, contas da seed, regras de
  camada, onde está o detalhe) — progressive disclosure.
- `CLAUDE.md` passa a apontar para o `AGENTS.md`.
- `README.md` reescrito para humanos com as seções do Entregável.

### Registro de incidentes

- `docs/incidentes.md` com ≥3 entradas reais (erro de agente → mudança no harness → hash do
  commit). Gerado durante a execução real, não fabricado.

## Pitfalls identificados (alimentam o registro de incidentes)

1. **`setsid` + `npm run` cria cadeia de processos cujo PID capturado não é líder do grupo** —
   `kill -TERM -- -$pid` não mata nada. Solução: matar por path da worktree (`pgrep -f "$ROOT"`).
2. **`npm ci` não roda `prisma generate`** — o seed falha com
   `Cannot find module '.prisma/client/default'`. Solução: `prisma generate` explícito no up.
3. **Documentação mente** (o CLAUDE.md atual cita `controllers/`, `middlewares/`, `tests/` e
   `npm run migrate` que não existem) — o AGENTS.md reescrito resolve isso.
