# Balcão: domando um legado para agentes

## Why

O Balcão é a central de chamados da empresa. Foi construído às pressas, por várias mãos e
vários agentes, sem revisão. Hoje o time quer trabalhar nele em modo agente (vários agentes ao
mesmo tempo, cada um na sua worktree, com gates e documentação que os guiem), mas o código é um
legado frágil: duas cópias não sobem juntas, o README pede seis passos em três terminais, o
CLAUDE.md manda rodar um comando que não existe, rota fala direto com o banco e serviço conhece
o Express.

O objetivo **não é** reescrever o sistema nem criar feature. É construir um **harness**: um
conjunto de scripts, gates e documentação que permita a qualquer agente, num clone limpo, subir
o ambiente, mexer no código e provar que não quebrou nada — sem ninguém do lado.

## What

Entregar, num fork público do repositório base (`devfullcycle/mba-ia-desafio-harness-legado`):

1. Um comando que sobe o Balcão inteiro (API + worker + front + banco migrado + seed) de um clone
   limpo, e outro que derruba.
2. Duas cópias (worktrees) rodando ao mesmo tempo, sem dividir porta, banco, anexos nem worker.
3. Um comando de gates que barra as dez invariantes (G1–G10) e pelo menos duas regras próprias,
   com o código passando em todas.
4. Um hook de Git que roda gates antes de cada commit.
5. Um AGENTS.md enxuto (≤60 linhas) como porta de entrada dos agentes.
6. Um registro de incidentes mostrando o harness aprendendo com os erros do agente.
7. A API funcionando exatamente como antes (a suíte caixa-preta é o contrato).

## Non-goals

- Features novas e mudanças de comportamento na API ou no front, mesmo que algo pareça bug.
- CI, deploy e qualquer ambiente além do local.
- Trocar framework, ORM ou banco.
- Concorrência entre dois workers no mesmo banco (com um banco por cópia, ela não aparece).
- IA real: o modo openai continua compilando, mas nenhum critério usa chave.
- Qualidade visual do front.
- Os testes de integração continuam existindo, mas nenhum critério os cobra.
