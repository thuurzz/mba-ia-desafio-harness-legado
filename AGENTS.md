# AGENTS.md — Balcão

Índice operacional para agentes. Os detalhes estão nos arquivos apontados abaixo.

## Comandos

- Subir ambiente (banco, deps, migrations, seed, API, worker, front e hook): `./scripts/up.sh`
- Derrubar apenas esta cópia (sem derrubar o Postgres compartilhado): `./scripts/down.sh`
- Rodar todos os gates (G1–G10, R1, R2): `./scripts/gates.sh`

`scripts/up.sh` é idempotente, escolhe portas livres e instala `scripts/pre-commit` (tipo e lint em `api/` e `web/`). Não use portas fixas e não commite arquivos de ambiente.

## Contas da seed (não alterar)

| Papel | E-mail | Senha |
|---|---|---|
| admin | `admin@balcao.dev` | `Admin@123` |
| atendente | `agente@balcao.dev` | `Agente@123` |
| cliente | `cliente@balcao.dev` | `Cliente@123` |

## Regras de camada e invariantes

- **G1/G2/G3**: zero erro de tipo (`api/` e `web/`), zero erro/warning de lint, testes unitários de `api/` passando.
- **G4**: `api/src/http/` não importa `@prisma/client` nem `api/src/repositories/`.
- **G5**: `process.env` só em `api/src/config/`; `import.meta.env` só em `web/src/config/`.
- **G6**: `api/src/services/` não importa `express`, `multer` nem `api/src/http/` (inclusive `import type`).
- **G7**: pacote `openai` só em `api/src/integrations/`.
- **G8**: `web/` não importa nada de `api/` (inclusive `import type`).
- **G9/G10**: sem imports circulares e sem arquivos, exports ou dependências sem uso.
- **R1**: `new PrismaClient(` só em `api/src/repositories/prisma.ts`.
- **R2**: `JWT_SECRET` sem fallback hardcoded (ex.: `|| 'dev-secret'`).
- Pastas/entradas fixas (não renomear nem mover): `api/src/main.ts`, `api/src/config/`, `api/src/domain/`, `api/src/http/`, `api/src/services/`, `api/src/repositories/`, `api/src/integrations/`, `api/src/jobs/triage-worker.ts`, `web/src/`, `web/src/main.tsx`.

## Onde está o detalhe

- Guia humano, decisões e exemplos de R1/R2: `README.md`
- Contexto e invariantes do projeto: `openspec/config.yaml`
- Arquitetura do harness e isolamento: `openspec/changes/balcao-harness-legado/design.md`
- Contrato e cenários de aceite: `openspec/changes/balcao-harness-legado/specs/harness/spec.md`
- Implementação dos gates e regras: `scripts/gates.sh` e `scripts/check-rules.mjs`
- Hook de Git (tipo e lint): `scripts/pre-commit`
- Registro de incidentes reais: `docs/incidentes.md`
