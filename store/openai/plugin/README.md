# Flux Desktop

Seven workflows for one Git repository at a time, for a local desktop session:
`prospect`, `refine`, `issue`, `peek`, `review`, `build` and `iterate`. A reduced
edition of the open source [Flux](https://github.com/grippado/flux) plugin, which
has more commands and is installed separately.

## You need

- a local session that can run commands, and `git`;
- only for pull requests and GitHub issues: the `gh` CLI, already signed in.

## Examples

- "Use Flux Desktop peek on my uncommitted changes."
- "Use Flux Desktop refine: add a `--count` flag to the `list` command."
- "Use Flux Desktop issue: the due date shows one day early west of UTC."

## What gets written

Nothing until you approve it. Editing, committing, pushing or opening a draft pull
request, creating an issue, posting a review and replying to threads are separate
gates: the workflow shows what it will do, ends its turn and waits for your answer.

These are instructions to the model, not a technical barrier. Keep your sandbox and
approval prompts on.

## It does not

Read your home directory, other repositories, session logs or secret files; merge,
force push or delete branches; watch pull requests in the background; send chat
messages.

## Português

Sete fluxos para um repositório Git por vez, numa sessão desktop local. Precisa de
`git` e, só para PRs e issues do GitHub, da CLI `gh` já autenticada. Nada é escrito
sem a sua aprovação: editar, commitar, fazer push, abrir PR draft, criar issue,
publicar review e responder threads são etapas separadas. São instruções ao modelo,
não uma barreira técnica: mantenha o sandbox e as aprovações ligados.
