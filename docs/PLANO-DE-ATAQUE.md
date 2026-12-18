# Plano de ataque — Balcão: domando um legado para agentes

Repo: `~/Development/mba-ia-desafio-harness-legado` (fork público `thuurzz/mba-ia-desafio-harness-legado`)

## Objetivo

Entregar um harness que permite a qualquer agente, num clone limpo, subir o Balcão inteiro
(API + worker + front + banco + seed), rodar duas worktrees em paralelo sem colisão, e provar
que não quebrou nada via gates. Nenhuma feature nova, nenhuma mudança de comportamento.
A suíte caixa-preta é o contrato.

## Mapa do legado (já levantado)

### Endereços fixos (causam a colisão)
- Porta API: `api/src/main.ts` → `PORT || 4000`
- Porta front: `web/vite.config.ts` → `5173` + `strictPort`
- Porta banco: `docker-compose.yml` → `5432`
- URL banco: `api/.env.example` → `localhost:5432/balcao`
- CORS: `api/src/http/app.ts` → `http://localhost:5173` hardcoded
- Anexos: `api/src/services/attachment-service.ts` → `/tmp/balcao/uploads`
- API_URL do front: `client.ts`, `tickets.ts`, `TicketDetailPage.tsx` → `http://localhost:4000`

### Violações de invariantes já presentes
- G4: `stats.ts`→prisma; `tickets.ts`/`auth.ts`/`attachments.ts`→repositories
- G5: `main.ts`, `attachment-service.ts`, `triage-worker.ts`, `middlewares/auth.ts`, `routes/tickets.ts`, `ai-client.ts` (process.env fora de config/)
- G6: `attachment-service.ts` (Request express + HttpError), `ticket-service.ts` (HttpError)
- G7: `routes/tickets.ts` importa/instancia OpenAI
- G8: `web/src/api/tickets.ts:2` e `TicketDetailPage.tsx:17` → `import type ... api/src/domain/ticket`
- G10: `utils/legacy-sla.ts` aparentemente órfão (confirmar com detector)

### Travas propositais
- Seed não-idempotente (`prisma.user.create` sem upsert)
- CLAUDE.md mente (controllers/, middlewares/, tests/, npm run migrate, app.ts — nada existe)
- `npm run migrate` não existe

## Arquitetura do harness

### Camada 1 — Configuração por cópia (worktree)
Um único arquivo de estado por cópia, gerado na primeira subida e reutilizado depois
(ex.: `.balcao/state.json` ou variáveis exportadas por um `scripts/env.sh`):

```
BALCAO_API_PORT      (porta livre)
BALCAO_FRONT_PORT    (porta livre)
BALCAO_DB_PORT       (porta livre)
BALCAO_DB_NAME       (balcao_<slug> ou outro Postgres)
BALCAO_UPLOAD_DIR    (pasta própria, ex.: .balcao/uploads)
BALCAO_DB_URL        (derivada)
```

Estratégia de isolamento: **um banco (schema/database) por cópia no mesmo Postgres**, ou
**um Postgres por cópia em porta dinâmica**. Decidir na implementação — o banco por cópia
é mais simples de derrubar sem afetar a outra.

### Camada 2 — Scripts de ambiente (up/down)
- `scripts/up.sh`: do clone limpo → docker (Postgres em porta dinâmica), `.env` da API e do
  web (VITE_API_URL), migrations, seed idempotente, sobe API + worker + front. Informa na
  saída: endereços da API e do front, banco e pasta de anexos.
- `scripts/down.sh`: derruba só o que a subida daquela cópia iniciou (por PID/compose project
  name + porta), sem afetar outras cópias.
- Seed idempotente: `upsert` por email único.
- Endereço fixo eliminado: tudo lê de env gerado (PORT, DATABASE_URL, UPLOAD_DIR, VITE_API_URL),
  CORS passa a ser configurável (env `CORS_ORIGIN` ou derivado do front).

### Camada 3 — Gates (um comando)
`scripts/gates.sh` (ou node) orquestra, sem parar na primeira falha, e imprime uma linha por
violação (`G<id> <arquivo>`; para dep sem uso, também o nome):

- G1 (tipo): `tsc --noEmit` em api/ e web/
- G2 (lint): ESLint em api/ e web/ (unused vars/imports + `any` explícito)
- G3 (testes): `npm test` em api/
- G4: grep/AST — nenhum `api/src/http/**` importa `@prisma/client` nem `api/src/repositories/**`
- G5: `process.env` só em `api/src/config/**`; `import.meta.env` só em `web/src/config/**`
- G6: `api/src/services/**` não importa express/multer/`http/**` (incl. type-only)
- G7: `openai` só em `api/src/integrations/**`
- G8: `web/**` não importa `api/**` (incl. type-only)
- G9: import circular (madge/dpdm ou próprio)
- G10: código morto (arquivo/export/dep sem uso) — knip/ts-prune
- + 2 regras próprias (a definir no Balcão, com motivação + violação versionada)

Ferramentas: decisão na implementação (eslint + tsc + knip + madge + grep AST). O importante
é que cada regra detecte violações genéricas, não só as do kit.

### Camada 4 — Hook de Git
`pre-commit` que roda no mínimo tipo + lint (e idealmente os gates), bloqueando commit que
falhe. Instalado automaticamente pelo `up` num clone novo (husky ou git hooks + `.git/hooks`
via script sem passo extra).

### Camada 5 — Documentação que não mente
- `AGENTS.md` (raiz, ≤60 linhas): índice — subir, derrubar, gates, contas da seed, regras de
  camada, onde está o detalhe. Progressive disclosure.
- `CLAUDE.md` vira apontador para `AGENTS.md`.
- `README.md` reescrito para humanos (seções do Entregável).
- Todo comando/caminho citado existe e funciona.

### Camada 6 — Registro de incidentes
`docs/incidentes.md` com ≥3 entradas reais (erro de agente → mudança no harness → hash do
commit). Gerado durante a execução real com agentes, não fabricado.

## Ordem de execução (micro-passos)

Fase 0 — Sentir o problema (feito)
- [x] Fork + clone
- [x] Mapear endereços fixos e violações
- [ ] Subir uma vez seguindo o README (num ambiente que não colida com Honcho/litellm —
      usar porta dinâmica só pra observação, sem alterar nada ainda)

Fase 1 — Harness de ambiente
1. Escrever `scripts/up.sh` e `scripts/down.sh` (portas/banco/anexos por cópia)
2. Seed idempotente (upsert)
3. Parametrizar código: PORT/DATABASE_URL/UPLOAD_DIR/VITE_API_URL/CORS via env gerado
4. Testar: clone limpo sobe; segunda subida não duplica seed; duas worktrees sobem juntas

Fase 2 — Gates
5. Escrever `scripts/gates.sh` com G1–G10 + 2 regras próprias
6. Rodar: gates acendem o código inteiro (lista de violações)
7. Refatorar violações (comportamento intacto) até gates passarem na main
8. Validar com `kit-gates/verificar.sh`

Fase 3 — Hook + docs
9. Hook de git (tipo + lint) instalado pelo up
10. AGENTS.md + CLAUDE.md apontando + README humano
11. docs/incidentes.md (≥3 entradas reais com hash)

Fase 4 — Validação final
12. Reproduzir o fluxo do avaliador passo a passo (passos 1–11 do enunciado)
13. Suíte caixa-preta contra as duas cópias
14. `git grep` sem supressões; `wc -l AGENTS.md` ≤60; `git show --stat` de cada incidente

## Riscos / atenção
- G6 e G8 contam imports só de tipo — a ferramenta precisa capturar `import type`.
- `npm install` pode reescrever package-lock (usar flag que respeita lockfile).
- Avaliador planta violações em arquivos NOVOS nas pastas fixas — gates não podem depender
  de lista hardcoded de arquivos.
- Não derrubar Honcho (5432) nem litellm (4000) do Arthur.
- Regra do Arthur: nunca publicar/produção sem avisar; commit fase a fase.

## Decisões (Arthur)
- Banco: **um database por cópia no mesmo Postgres**, porta dinâmica.
- Gates: **tsc + ESLint + knip + madge**.
- Agentes de código: **fase 2 (refatorar violações) e fase 4 (validar)**; o resto o Blue conduz.
- Regras próprias: **R1 e R2 aprovadas** (ver abaixo).

### Regras próprias propostas (2)
- **R1 — PrismaClient único**: `new PrismaClient(` só em `api/src/repositories/prisma.ts`.
  Motivação: `jobs/triage-worker.ts:4` cria uma instância própria, duplicando a conexão e
  ignorando o log/validação central de `repositories/prisma.ts`. Worker deve importar `prisma`.
  Violação versionada: reintroduzir `new PrismaClient` no worker → gates falham.
- **R2 — Sem segredo com fallback inseguro**: `JWT_SECRET` não pode ter default hardcoded
  (`|| 'dev-secret'`). Motivação: `middlewares/auth.ts:4` usa `process.env.JWT_SECRET || 'dev-secret'`;
  se a variável sumir, tokens saem assinados com segredo público. Exigir o segredo do env gerado.
  Violação versionada: voltar o `|| 'dev-secret'` → gates falham.
