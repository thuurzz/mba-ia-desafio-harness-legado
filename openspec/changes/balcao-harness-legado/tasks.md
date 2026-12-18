# Tarefas — Balcão harness

Fases em ordem. Cada tarefa mapeia para invariante(s) ou critério(s) de aceite do enunciado.

## Fase 0 — Sentir o problema (concluída)

- [x] Fork público + clone do repositório base
- [x] Mapear endereços fixos (portas, DATABASE_URL, UPLOAD_DIR, API_URL do front, CORS) e
      violações G4/G5/G6/G7/G8/G10 presentes no código

## Fase 1 — Harness de ambiente (concluída)

- [x] `scripts/up.sh`: sobe banco + API + worker + front de um clone limpo, imprime endereços
- [x] `scripts/down.sh`: derruba só a cópia (por path), `dropdb --force`
- [x] Seed idempotente (upsert por email)
- [x] CORS parametrizado por env
- [x] Verificado: duas worktrees rodando juntas, isolamento de chamados/anexos, down não afeta a outra

## Fase 2 — Gates (em andamento — delegada ao Antigravity)

- [ ] `scripts/gates.sh` com G1–G10 + R1 + R2 (uma linha por violação, exit != 0)
- [ ] Validar com `kit-gates/verificar.sh` (todas as violações barradas)
- [ ] Refatorar as violações atuais até os gates passarem na main (comportamento intacto)

## Fase 3 — Hook + documentação

- [ ] Hook `pre-commit` (tipo + lint) instalado pelo up.sh
- [ ] `AGENTS.md` ≤60 linhas (índice)
- [ ] `CLAUDE.md` apontando para AGENTS.md
- [ ] `README.md` reescrito para humanos (seções do Entregável)
- [ ] `docs/incidentes.md` com ≥3 entradas reais + hash de commit

## Fase 4 — Validação final

- [ ] Reproduzir o fluxo do avaliador (passos 1–11) do zero
- [ ] Suíte caixa-preta do repo base contra as duas cópias
- [ ] `git grep` sem supressões; `wc -l AGENTS.md` ≤60; `git show --stat <hash>` de cada incidente
- [ ] Conferir pastas/entradas fixas intactas

## Mapeamento tarefa → invariante/critério

| Tarefa | Invariante / critério |
|---|---|
| up.sh/down.sh | "ambiente que sobe sozinho" + "duas worktrees" |
| seed idempotente | "subir de novo sem duplicar seed" |
| gates.sh G1-G10 | gates que barram desvio (G1-G10) |
| gates.sh R1-R2 | "pelo menos duas regras suas" |
| hook pre-commit | "hook roda gates antes de cada commit" |
| AGENTS.md ≤60 | "AGENTS.md enxuto, índice" |
| incidentes.md | "registro de incidentes, ≥3 entradas" |
| caixa-preta 2 cópias | "API funciona exatamente como antes" |
