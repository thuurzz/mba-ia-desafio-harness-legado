# Spec — harness do Balcão

## ADDED Requirements

### Requirement: subir o ambiente de um clone limpo

O harness DEVE subir API, worker e front a partir de um clone limpo, com o banco migrado e a
seed carregada, sem nenhum outro passo manual.

#### Scenario: subida a partir de clone limpo

- **GIVEN** um clone limpo do fork (sem `.env`, sem `node_modules`, sem estado)
- **WHEN** o operador roda o comando de subida
- **THEN** a API, o worker e o front ficam no ar
- **AND** o banco está migrado e a seed carregada
- **AND** a saída informa os endereços da API e do front, o banco e a pasta de anexos da cópia

#### Scenario: subida repetida sem derrubar

- **GIVEN** o ambiente já está no ar
- **WHEN** o operador roda a subida de novo, sem derrubar antes
- **THEN** a subida termina sem erro
- **AND** as contas da seed continuam entrando
- **AND** a seed não é duplicada

### Requirement: duas cópias isoladas ao mesmo tempo

Duas worktrees do repositório DEVEM rodar ao mesmo tempo, cada uma com portas, banco, pasta de
anexos e worker próprios, sem vazar dados entre si.

#### Scenario: isolamento de chamados e anexos

- **GIVEN** duas cópias (A e B) no ar, cada uma com seu banco e pasta de anexos
- **WHEN** um cliente abre um chamado na cópia A e anexa um arquivo
- **THEN** o arquivo aparece na pasta de anexos de A e não na de B
- **AND** o chamado não aparece na lista da cópia B
- **AND** cada cópia faz a triagem dos próprios chamados

#### Scenario: derrubar uma cópia não afeta a outra

- **GIVEN** as cópias A e B no ar
- **WHEN** o operador derruba a cópia B
- **THEN** a cópia A continua respondendo em seu health endpoint
- **AND** tudo que a subida de B iniciou foi encerrado
- **AND** subir B de novo funciona sem erro

### Requirement: gates que barram as invariantes

Um único comando DEVE rodar todas as verificações (G1–G10 e as regras próprias), sem parar na
primeira falha, e terminar com uma linha por violação no formato `G<id> <arquivo>`.

#### Scenario: gate lista violação plantada

- **GIVEN** os gates passam na main
- **WHEN** uma violação é plantada (ex.: um arquivo em `api/src/http/` importa `@prisma/client`)
- **THEN** o comando de gates sai com código diferente de zero
- **AND** a lista final contém uma linha `G4 <arquivo>`
- **AND** as demais regras também rodaram (não parou na primeira falha)

#### Scenario: detecção de import só de tipo

- **GIVEN** os gates configurados
- **WHEN** um arquivo em `api/src/services/` importa `type { Request } from 'express'`
- **THEN** a regra G6 acusa a violação

### Requirement: hook de git roda gates antes do commit

O hook de Git DEVE rodar gates (no mínimo tipo e lint) antes de cada commit e bloquear o commit
quando falharem, ativo num clone novo após a subida sem passo extra.

#### Scenario: commit bloqueado por erro de tipo

- **GIVEN** um clone novo com o hook ativo após a subida
- **WHEN** o operador tenta commitar um arquivo com erro de tipo
- **THEN** o commit é bloqueado
- **AND** a configuração do hook mostra que ele roda tipo e lint

### Requirement: documentação que não mente

O `AGENTS.md` na raiz DEVE ter no máximo 60 linhas e funcionar como índice; o `CLAUDE.md` DEVE
apontar para ele; todo comando e caminho citado no `AGENTS.md` DEVE existir e funcionar.

#### Scenario: comando citado funciona

- **GIVEN** o AGENTS.md publicado
- **WHEN** o avaliador roda cada comando citado nele
- **THEN** cada comando roda sem erro
- **AND** cada caminho citado existe
- **AND** `wc -l AGENTS.md` é ≤ 60

### Requirement: registro de incidentes

Um arquivo (`docs/incidentes.md`) DEVE registrar pelo menos três erros reais de agentes, cada um
com o que aconteceu, a mudança no harness que impede a repetição e o hash do commit dessa mudança.

#### Scenario: cada incidente tem commit real

- **GIVEN** o registro de incidentes publicado
- **WHEN** o avaliador roda `git show --stat <hash>` de cada incidente
- **THEN** cada hash existe no histórico e mexe no harness (scripts, gates, hooks ou documentação)

### Requirement: API preservada

A API HTTP DEVE continuar respondendo exatamente como antes (rotas, corpos, status e códigos de
erro), com a suíte caixa-preta do repositório base passando contra as duas cópias.

#### Scenario: suíte caixa-preta contra duas cópias

- **GIVEN** as cópias A e B no ar, IA em modo fake sem chave
- **WHEN** a suíte caixa-preta do repositório base roda contra cada cópia
- **THEN** os testes passam nas duas
