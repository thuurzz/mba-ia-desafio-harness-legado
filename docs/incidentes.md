# Registro de incidentes

Erros reais encontrados durante a construção e execução do harness por agentes, a mudança aplicada no harness para impedir a repetição e o commit correspondente.

---

## 1. `pgrep -f "$ROOT"` matava o próprio shell chamador

- **O que aconteceu**: `scripts/up.sh` e `scripts/down.sh` usavam `pgrep -f "$ROOT" | grep -v -w "$$"` para localizar os processos da cópia. Esse filtro excluía apenas o PID do próprio script, mas não o shell pai que o invocava (por exemplo, `bash -c ... <caminho> ...`), cujo cmdline também continha `$ROOT`. Com isso, o script enviava `SIGTERM` ao shell chamador e interrompia a própria execução no meio da subida/derrubada.
- **Mudança no harness**: A seleção de processos passou a usar `ps -eo pid=,comm=,args=` filtrado com `awk`, encerrando apenas processos cujo `comm` é `^node` ou `esbuild` e cujo cmdline contém `$ROOT` (em `scripts/up.sh` e `scripts/down.sh`, além de adicionar o helper `balcao_kill_copy` em `scripts/lib.sh`). Assim, o shell chamador nunca é atingido.
- **Commit**: `96c0b9f`

---

## 2. `setsid` + `npm run` não encerrava a cadeia de processos por grupo de PID

- **O que aconteceu**: Na versão inicial dos scripts (`27987a8`), `scripts/up.sh` subia API, worker e front com `setsid npm run ... &` salvando `$!` em arquivos `.pid`, e `scripts/down.sh` (além da limpeza no `up.sh`) usava `kill -TERM -- "-$pid"`. Como `setsid` + `npm run` gera uma cadeia de processos em que o PID capturado não é líder do grupo dos filhos reais, o `kill` não encerrava os serviços e o `dropdb` falhava com `being accessed by other users`.
- **Mudança no harness**:
  - `569e5c4`: trocou o encerramento em `scripts/down.sh` e `scripts/up.sh` para buscar pelo caminho absoluto da *worktree* (com segunda passada após `sleep 2` no `down.sh` para netos como `esbuild` do `tsx`) e adicionou `--force` ao `dropdb`.
  - `b2a6eee`: removeu a dependência de `state.env` na limpeza inicial de `scripts/up.sh` e incluiu a segunda passada após `sleep 2`, para limpar também processos órfãos deixados quando o arquivo de estado já foi removido. *(O uso de `pgrep -f` introduzido nesses commits originou o incidente 1, corrigido em `96c0b9f`.)*
- **Commits**: `569e5c4` e `b2a6eee`

---

## 3. `npm ci` não roda `prisma generate`

- **O que aconteceu**: Ao testar a subida do ambiente em um clone limpo (sem `node_modules`), após o `npm ci`, o `npm run seed` falhava com `Cannot find module '.prisma/client/default'`, porque `npm ci` não executa a geração do Prisma Client.
- **Mudança no harness**: Adicionado `npx prisma generate` explicitamente no `scripts/up.sh` antes de `npx prisma migrate deploy && npm run seed`, garantindo que o Prisma Client seja gerado automaticamente em toda subida a partir do zero.
- **Commit**: `27987a8`
