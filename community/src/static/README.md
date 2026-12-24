# Flux Drafts

Five writing workflows for developers, built from the material you hand to Claude:
`prospect`, `refine`, `peek`, `review` and `issue`.

This is a reduced edition of [Flux](https://github.com/grippado/flux). It is made of
Markdown instructions and one icon. It has no scripts, hooks, servers or connectors,
and everything it produces is a reply in your conversation.

| skill | you provide | you get |
|---|---|---|
| `prospect` | an idea, thread or ticket | a pre-briefing with open decisions and gaps |
| `refine` | a request, and code if you have it | a scope check, then PRD, TRD and slice plan, or a proposed cut |
| `peek` | a diff, snippet or document | a quick summary and comments |
| `review` | a pasted diff or attached files | comments by severity, a checklist and a status |
| `issue` | a description or notes | an issue draft to copy into your tracker |

## Examples

All names are invented.

**Quick look.** "Use flux-drafts peek on this:" followed by
`def add(a, b): return a - b`. You should get a comment that the function subtracts.

**Refinement.** "Use flux-drafts refine: add a `--count` flag to `todo list` that
prints only the number of tasks. This is the whole command, in `cli/list.py`:"
followed by
`def list_tasks(tasks): print("\n".join(t.title for t in tasks))`.
You should get a scope band, then the problem, the technical outline citing that
file, and the slices. Without any code, expect a shallow fit or a request to cut.

**Issue draft.** "Use flux-drafts issue: on Acme Todo, the due date shows one day
early for users west of UTC." You should get a bug draft whose code points are
marked without evidence, because no code was shared, and nothing created anywhere.

## What it does not do

It does not read your repository on its own, run tests, open links, create tickets,
post reviews, commit or merge. It does not have the thirteen verbs of the full Flux
plugin. These limits are instructions to the model, not a sandbox: your own
permission settings are what enforce access.

## Troubleshooting

- It asks for material: paste the text or diff, or attach the file. It does not
  open paths or links.
- A review says context is missing: share the neighbouring file it names.
- The answer comes in the wrong language: say which one you want.

[Privacy](PRIVACY.md), [Terms](TERMS.md), [Support](SUPPORT.md), MIT license.

## Em português

Cinco fluxos de escrita para quem desenvolve, a partir do material que você entrega:
pré-briefing, refinamento, relance, review e rascunho de issue. É uma edição
reduzida do Flux: só instruções em Markdown e um ícone. Não executa comandos, não
grava arquivos, não abre links e não publica nada. Exemplo: "Use o flux-drafts issue:
no Acme Todo, a data de vencimento aparece um dia antes para quem está a oeste do
UTC." Os limites são instruções ao modelo, não um sandbox.
