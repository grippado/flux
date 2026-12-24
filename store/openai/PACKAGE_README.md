# Flux (desktop package)

Thirteen workflows for Git repositories: prospect, probe, refine, issue, build,
peek, review, iterate, land, reply, chain, map and equip.

This package is generated from the public repository
[grippado/flux](https://github.com/grippado/flux). It contains the skills, the
shared contracts they read, the agent instructions and four local Bash scripts. It
does not contain the `flux` command line, hooks, an MCP server or an app.

## Requirements

A desktop session with access to a local shell and filesystem.

| tool | needed for |
|---|---|
| `git`, `bash`, `awk` | every workflow that looks at a repository |
| `jq` | watch, land and pull request scripts |
| `gh`, authenticated | anything about pull requests |
| `python3`, `curl` | quality gate and tracker or telemetry APIs |
| `sentry` | `probe` |
| Slack, Linear or document connectors | `reply`, issue creation, document review |

A missing tool is either reported and degrades the workflow or stops it.

## Limits

- On the Codex runtime `land` is unavailable, `chain` stops before executing and the
  `iterate` watch does not run.
- Approval gates appear as numbered choices you answer in the chat.
- The package asks for no extra permissions. Your sandbox and approval settings
  apply; do not turn them off to use it.
- With your credentials, `build` pushes a branch and opens a draft pull request,
  and `iterate` commits, pushes and resolves review threads without asking before
  each write. Use `iterate --dry` for a read-only draft.

## Examples

All names below are invented.

1. "Use flux peek on my uncommitted changes."
2. "Use flux refine: the fictional Acme Todo app should let users archive finished
   tasks."
3. "Use flux issue to draft an issue for that archive feature. Do not create it."

## Legal

[Privacy](https://github.com/grippado/flux/blob/main/PRIVACY.md),
[Terms](https://github.com/grippado/flux/blob/main/TERMS.md),
[Support](https://github.com/grippado/flux/blob/main/SUPPORT.md), MIT license.

---

# Flux (pacote desktop)

Treze fluxos de trabalho para repositórios Git: prospect, probe, refine, issue,
build, peek, review, iterate, land, reply, chain, map e equip.

O pacote é gerado a partir do repositório público. Contém as skills, os contratos
compartilhados, as instruções dos agentes e quatro scripts Bash locais. Não contém
a CLI `flux`, hooks, servidor MCP nem app.

## Requisitos

Sessão desktop com shell e sistema de arquivos locais. Ferramentas na tabela acima.

## Limites

- No runtime do Codex o `land` é indisponível, o `chain` para antes de executar e o
  watch do `iterate` não roda.
- Os gates de aprovação aparecem como opções numeradas, respondidas no chat.
- O pacote não pede permissão extra. Valem o seu sandbox e as suas aprovações.
- Com as suas credenciais, o `build` faz push de uma branch e abre PR draft, e o
  `iterate` commita, faz push e resolve threads sem perguntar antes de cada
  escrita. Use `iterate --dry` para um rascunho somente leitura.

## Exemplos

Todos os nomes são inventados.

1. "Use o flux peek nas minhas mudanças não commitadas."
2. "Use o flux refine: o app fictício Acme Todo deve permitir arquivar tarefas
   concluídas."
3. "Use o flux issue para rascunhar uma issue dessa funcionalidade. Não crie."
