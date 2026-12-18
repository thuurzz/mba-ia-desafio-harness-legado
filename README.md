# Balcão

Central de chamados com triagem automática por IA. Clientes abrem chamados, um worker em segundo plano classifica categoria e prioridade, atendentes assumem e respondem, e administradores acompanham estatísticas.

- `api/`: API em Express + Prisma e worker de triagem.
- `web/`: front-end em React + Vite.
- `scripts/`: harness de ambiente (`up.sh`, `down.sh`), gates (`gates.sh`, `check-rules.mjs`) e hook (`pre-commit`).
- `blackbox/`: suíte de testes caixa-preta da API.

---

## Como rodar

### Pré-requisitos

- **Node.js >= 22**
- **Docker** (em execução, com permissão para rodar `docker run` e `docker exec`)

### Comandos principais

```bash
# Subir o ambiente completo (clone limpo ou repetição idempotente)
./scripts/up.sh

# Derrubar apenas esta cópia (sem derrubar o Postgres compartilhado)
./scripts/down.sh

# Rodar todos os gates de qualidade e arquitetura (G1–G10, R1, R2)
./scripts/gates.sh
```

O `./scripts/up.sh` automatiza tudo sem passos manuais: sobe (ou reutiliza) o container Postgres compartilhado, cria o banco isolado da cópia, escolhe portas livres, gera `api/.env` e `web/.env`, instala dependências com `npm ci` (quando ausentes), executa `prisma generate`, `prisma migrate deploy` e `npm run seed` (idempotente), instala o hook `pre-commit` em `.git/hooks/pre-commit` e inicia API, worker e front.

Rodar `./scripts/up.sh` novamente sem derrubar antes reinicia os processos da cópia sem duplicar dados da seed.

Por padrão a IA roda em modo fake (`AI_MODE=fake`), classificando por palavras-chave sem exigir chave externa.

### O que a subida informa

Ao finalizar, o `./scripts/up.sh` imprime os endereços e caminhos desta cópia:

```text
Balcão no ar (cópia <slug>):
  API:     http://localhost:<porta-api>
  Front:   http://localhost:<porta-front>
  Banco:   postgresql://balcao:***@127.0.0.1:<porta-db>/balcao_<slug>
  Anexos:  <caminho-da-copia>/.balcao/uploads
```

### Testes caixa-preta

Com a API e o worker no ar (a partir da raiz):

```bash
cd blackbox && npm ci && API_URL=http://localhost:<porta-api> npm test
```

---

## Contas da seed

| Papel | E-mail | Senha |
|---|---|---|
| admin | `admin@balcao.dev` | `Admin@123` |
| atendente | `agente@balcao.dev` | `Agente@123` |
| cliente | `cliente@balcao.dev` | `Cliente@123` |

---

## Gates

O comando `./scripts/gates.sh` executa todas as verificações abaixo **sem parar na primeira falha**, imprime uma linha por violação no formato `<ID> <arquivo>` (acrescentando o nome da dependência quando for o caso) e sai com código diferente de zero se qualquer regra falhar.

| ID | Regra | Ferramenta |
|---|---|---|
| **G1** | Zero erro de tipo em `api/` e `web/` | TypeScript (`tsc --noEmit`) |
| **G2** | Zero erro ou warning de lint em `api/` e `web/` (inclui variável/import sem uso e `any` explícito) | ESLint (`eslint --max-warnings 0`) |
| **G3** | Testes unitários da API (`api/src/**/*.test.ts`) passam sem banco | Vitest (`vitest run`) |
| **G4** | Nada em `api/src/http/` importa `@prisma/client` nem `api/src/repositories/` | AST TypeScript (`scripts/check-rules.mjs`) |
| **G5** | `process.env` só em `api/src/config/`; `import.meta.env` só em `web/src/config/` | AST TypeScript (`scripts/check-rules.mjs`) |
| **G6** | Nada em `api/src/services/` importa `express`, `multer` nem `api/src/http/` (inclui `import type`) | AST TypeScript (`scripts/check-rules.mjs`) |
| **G7** | Pacote `openai` só em `api/src/integrations/` | AST TypeScript (`scripts/check-rules.mjs`) |
| **G8** | Nada em `web/` importa arquivos de `api/` (inclui `import type`) | AST TypeScript (`scripts/check-rules.mjs`) |
| **G9** | Sem imports circulares em `api/src/` nem `web/src/` | Madge (`madge --circular`) |
| **G10** | Sem arquivos, exports ou dependências sem uso em `api/` e `web/` | Knip (`knip --include-entry-exports`) |
| **R1** | `new PrismaClient(` só pode aparecer em `api/src/repositories/prisma.ts` | AST TypeScript (`scripts/check-rules.mjs`) |
| **R2** | `JWT_SECRET` sem fallback hardcoded (ex.: `\|\| 'dev-secret'`, `?? '...'`, `.default('...')`) | AST TypeScript (`scripts/check-rules.mjs`) |

### Hook de Git (`pre-commit`)

O `./scripts/up.sh` copia `scripts/pre-commit` para `.git/hooks/pre-commit` (usando `git rev-parse --git-path` para funcionar também em *worktrees*). Antes de cada commit, o hook roda **typecheck (G1)** e **lint (G2)** em `api/` e `web/` e bloqueia o commit em caso de falha.

### Como testar as regras próprias (R1 e R2)

#### Exemplo de violação — R1 (`PrismaClient` fora de `api/src/repositories/prisma.ts`)

```bash
printf "import { PrismaClient } from '@prisma/client'\nexport const db = new PrismaClient()\n" > api/src/services/exemplo-r1.ts
./scripts/gates.sh
rm api/src/services/exemplo-r1.ts
```

A saída deve falhar (código `1`) contendo `R1 api/src/services/exemplo-r1.ts` (além de `G10` por ser um arquivo sem uso).

#### Exemplo de violação — R2 (`JWT_SECRET` com fallback hardcoded)

```bash
printf "export const segredo = process.env.JWT_SECRET || 'dev-secret'\n" > api/src/config/exemplo-r2.ts
./scripts/gates.sh
rm api/src/config/exemplo-r2.ts
```

A saída deve falhar (código `1`) contendo `R2 api/src/config/exemplo-r2.ts` (além de `G10` por ser um arquivo sem uso).

---

## Decisões

### Isolamento entre cópias (*worktrees*)

- **Banco por cópia no mesmo Postgres**: em vez de subir um container por cópia, um único container `balcao-postgres` (Postgres 16) é compartilhado. Cada cópia cria seu próprio database `balcao_<slug>`, onde `<slug>` são os 8 primeiros caracteres hexadecimais do SHA-256 do caminho absoluto da *worktree*.
- **Portas dinâmicas**: `scripts/lib.sh` busca a primeira porta livre em `127.0.0.1` a partir de `5433` (Postgres), `4001` (API) e `5174` (front). As portas da cópia ficam salvas em `.balcao/state.env` (ignorado pelo Git) para reutilização em subidas repetidas.
- **Anexos por cópia**: `UPLOAD_DIR` aponta para `.balcao/uploads/` dentro da própria *worktree*.
- **Derrubada segura**: `scripts/down.sh` encerra apenas processos `node`/`esbuild` cujo comando referencia o caminho da cópia e remove o database com `dropdb --force`, mantendo o container `balcao-postgres` ativo para outras cópias.

### Correção das violações existentes

Todas as violações encontradas no código legado foram corrigidas mantendo o contrato HTTP intacto:

- **Camadas e ciclo (G4, G6, G9 — `5601cb3`)**: extraídos `api/src/domain/errors.ts`, `api/src/domain/ticket.ts`, `health-repository.ts`, `stats-repository.ts`, `health-service.ts`, `stats-service.ts`, `services/container.ts` e `utils/ticket-ref.ts` para desacoplar `http/`, `services/` e `repositories/` e quebrar import circular.
- **Configuração e regras próprias (G5, R1, R2 — `f21b7dc`)**: leituras de `process.env` centralizadas em `api/src/config/env.ts` (com `JWT_SECRET` e `DATABASE_URL` obrigatórios, sem fallback hardcoded) e `import.meta.env` em `web/src/config/env.ts`; removido o `new PrismaClient()` duplicado de `api/src/jobs/triage-worker.ts`, que passou a reutilizar `api/src/repositories/prisma.ts`.
- **Integrações e front (G7, G8 — `90e30ff`)**: rotas passaram a usar `api/src/integrations/ai-client.ts` em vez de importar `openai` diretamente; tipos de ticket foram definidos em `web/src/domain/ticket.ts` para eliminar imports de `api/` no front.
- **Tipos e lint (G1, G2 — `246d1cc`)**: substituídos `any` explícitos e removidas variáveis/imports sem uso em `api/` e `web/`.
- **Código morto (G10 — `81bbbd9`)**: removido `api/src/utils/legacy-sla.ts`, exports sem uso e dependências não utilizadas (`lodash` em `api/` e `axios` em `web/`).

### Documentação para agentes

O `CLAUDE.md` original (114 linhas) continha instruções falsas e desatualizadas (citava pastas inexistentes como `controllers/`, `middlewares/` e `tests/`, comandos inexistentes como `npm run migrate`, além de incentivar portas fixas e uso de `any`). Ele foi substituído por um apontador curto para [`AGENTS.md`](AGENTS.md), que funciona como índice conciso (≤ 60 linhas, *progressive disclosure*) contendo apenas comandos e caminhos reais, contas da seed, regras de camada e links para os detalhes em `openspec/` e `scripts/`.

---

## Registro de incidentes

Erros reais encontrados durante o trabalho com agentes e as mudanças aplicadas no harness para impedir que se repitam estão documentados em [`docs/incidentes.md`](docs/incidentes.md).
