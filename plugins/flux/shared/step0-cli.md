# Step 0 mecânico via CLI — atalho determinístico do preflight

> Fonte única do atalho mecânico do Step 0. Um elo que importa este shared tenta resolver o
> pré-work por CLI **antes** de executar `preflight.md` e `flux-context.md` agenticamente. O
> contrato dos dois documentos continua normativo: este shared só muda **quem** executa a parte
> determinística, nunca o que ela significa.

## Passo 0 — ler o bloco da invocação

Se a mensagem que invocou o elo traz o bloco `--- PREFLIGHT RESOLVIDO (flux-cli ...) ---` (o
`flux <verbo>` o prepende ao comando), ele foi resolvido pela CLI **antes** da sessão, com o repo e o
harness já conhecidos. Guardar dele, como fatos: `perfil`, `manifesto`, `ancora`, `flux_root`,
`flux_root_source`, `exec_command`, `exec_fallback`, `lentes` (`l2_paths`, `l3_paths`), `avisos`,
`harness`, `harness_source`, `run_id`, `run_stage`, `run_root` e `gate_signal`. Guardar também o slug da linha de invocação (`--repo <slug>`), que
a CLI acrescenta sempre que resolveu o repo.

Sem o bloco (execução direta, sem CLI), este passo não faz nada e o Passo único segue como antes.

## Passo único — tentar o CLI

```bash
flux preflight <VERBO> [ALVO] [--repo <slug>] --json 2>/dev/null
```

**Passar `--repo <slug>` sempre que a invocação o trouxer.** Sem ele o CLI não sabe de qual repo se
trata: ancora no cwd, pode tomar o próprio alvo (`87`) por slug, e devolve `exec_fallback: null`,
lentes vazias e `capability_level_hint: THIN`, uma resolução mais pobre que a do bloco.

**O bloco vence o JSON.** Com bloco, o `flux preflight` só complementa o que o bloco não traz
(`holistic`, `kit_roots`, `degradations[]`, `capability_level_hint`, `requirements`). Em campo que os
dois trazem, valem os valores do bloco, e uma divergência não é refeita por tool call. Isso inclui
`harness`: o bloco o declara, então `HARNESS` vem dele e não da derivação do `preflight.md §1a-harness`.

**A raiz do verbo vai junto quando a sessão a conhece.** Se `FLUX_HOME` não está definido e a
sessão sabe onde está o arquivo do verbo (o `Base directory for this skill` do OpenCode, ou o path
do `SKILL.md` lido), derivar a raiz pelo candidato 5 da cascata de `FLUX_ROOT` do
`${FLUX_ROOT}/shared/preflight.md` (dois níveis acima do `SKILL.md`, com `readlink -f`) e chamar
`FLUX_HOME=<raiz derivada> flux preflight <VERBO> [ALVO] [--repo <slug>] --json`. Sem isso, a heurística da CLI
(`flux_root_source: "heuristica-cli"`) escolhe a instalação de maior versão que encontrar na
máquina, que pode ser outra cópia da família, e o elo roda contratos que não são os dele. Pelo mesmo
motivo, um JSON com `flux_root_source: "heuristica-cli"` cujo `flux_root` difere da raiz derivada
do verbo não vale: rodar de novo com `FLUX_HOME=<raiz do verbo>`, em vez de trocar só o `flux_root`,
porque `requirements`, `kit_roots` e `degradations` foram calculados contra a outra raiz. A CLI só
aceita `FLUX_HOME` que tenha `shared/`.

Três resultados possíveis, e só três:

**1. JSON com `status: "abort"`** — exibir `abort_message` no chat e encerrar sem efeito
colateral. Não prosseguir para nenhum step. É a mesma abortagem do Passo 2 do preflight, com a
mensagem já montada.

**2. JSON com `status: "ok"` ou `"degraded"`** — o Step 0-preflight e o Step 0-context estão
**materialmente resolvidos** pelos campos do JSON. Usar direto, sem refazer por tool call:

- `flux_root`, `manifest_path`, `anchor`, `profile`, `exec_command`, `exec_fallback` → fatos.
- `lenses.l2_paths` / `lenses.l3_paths` → caminhos descobertos em disco (a verificação de
  registro na sessão continua sendo do 1a-bis de `review-agents.md`).
- `kit_roots` → resultado do Passo 1d, já com a guarda de origem aplicada.
- `holistic.candidate` + `holistic.source` → candidato resolvido em disco; a **verificação** é
  introspecção e continua obrigatória (Passo 3).
- `degradations[]` → entram verbatim na linha `degradacoes:` do banner (Passo 5), somadas às
  degradações que só a sessão enxerga.
- `capability_level_hint` → provisório; o nível definitivo sai da revalidação abaixo.
- `warnings[]` → avisos da resolução (por exemplo, `FLUX_HOME` ignorado ou manifesto do OpenCode
  apontando para um checkout que não existe mais). Não bloqueiam; mostrar cada um no chat, com o
  remédio que ele traz, antes do banner.
- `HARNESS` e `FLUX_VERSION` (campos do banner e do bloco `provenance`) **não chegam prontos no
  JSON** e são derivados localmente conforme o contrato normativo em
  `${FLUX_ROOT}/shared/preflight.md`, seção `1a-harness`. Obter `FLUX_VERSION` pela cascata de
  manifestos definida ali. Derivar `HARNESS_LABEL` da tabela desse mesmo passo após resolver
  `HARNESS`; não passar o valor cru
  de `HARNESS` onde o texto público espera o label legível. Precedência: com o bloco
  `PREFLIGHT RESOLVIDO` na invocação, `HARNESS` é o `harness:` dele (Passo 0); sem bloco, vale a
  regra do §1a-harness.
- `gate_signal` **também não vem no JSON** de `flux preflight`: a CLI sorteia o caminho por execução (também com
  `--dry`; o diretório só é criado ao lançar o harness) e o entrega **somente** no bloco `--- PREFLIGHT RESOLVIDO ---` da mensagem que
  invocou o elo (como `run_id`, `run_stage` e `run_root`). A ausência dele no JSON não desliga nada. O
  que fazer com o campo está em `${FLUX_ROOT}/shared/hitl.md`, seção "Execução headless".
- `MODEL` e `EFFORT` não vêm no JSON; a sessão resolve esses valores pelas regras de
  `preflight.md §1a-harness`, sem usar o resultado da CLI. `MODEL` vem de uma afirmação explícita do
  system prompt. `EFFORT` vem de `CLAUDE_EFFORT` quando presente e não vazio; sem essa variável, vem
  da afirmação explícita do system prompt, e fica `unknown` sem nenhum dos dois sinais. Nunca inferir
  valores.

Revalidar **apenas** o que `session_revalidation_required` lista — tipicamente 5 itens, todos
introspecção de sessão que nenhum processo externo pode fazer (preflight.md, 3-bis):

1. `flux_cmd` — resolvido pelo Passo 1b de `${FLUX_ROOT}/shared/preflight.md`, com a cascata e a
   regra de que só conta command invocável que a sessão lista; nenhuma forma → `UNAVAILABLE`.
2. `adddir_cmd` — se a sessão expõe `/add-dir` ou equivalente, senão `UNAVAILABLE`.
3. `holistic_verification` — o candidato está registrado na sessão? Não → seguir a cascata do
   Passo 3 com as formas de `holistic.generic_forms`; nenhuma → abortar como o Passo 3 manda.
4. `capability_level` — classificar FULL/REDUCED/THIN definitivo com os agents confirmados.
5. `slack_capability` — a sessão expõe as ferramentas do MCP de Slack? A CLI não enxerga isso. Sem
   elas, o aviso no canal não pode ser enviado, e o elo declara a ausência em vez de pular o gate
   em silêncio.

O JSON traz ainda o objeto `slack`, sempre presente, resolvido pela CLI a partir do
`slack_directory` do manifesto (contrato em `${FLUX_ROOT}/shared/slack-directory.md`):

- `directory_status`: `ok` (lido e válido), `absent` (declarado, arquivo inexistente), `invalid`
  (JSON inválido ou `version` diferente de 1) ou `undeclared` (manifesto sem o campo, ou sem
  manifesto).
- `channels_with_intent`: lista de `{ channel, intents }` só com os slugs dos canais e grupos que
  têm intents, vazia quando o status não é `ok`. Nunca traz ids, nomes, aliases nem templates; o
  conteúdo do diretório continua sendo lido pela sessão quando o gate precisar dele.

Com `directory_status: "ok"` e um canal com intent aplicável ao elo, o gate de aviso no Slack é
avaliado por este campo, não de cabeça.

**3. CLI ausente (exit 127) ou saída que não parseia como JSON** — fallback integral: executar
`${FLUX_ROOT}/shared/preflight.md` e o Step 0-context como sempre. Nada muda, nenhum elo quebra
numa máquina sem o binário.

## Coleta de PR (elos que leem PR: review, peek, iterate)

Quando o Step 0 resolveu via CLI e o alvo é uma PR, a coleta mecânica também sai por uma chamada:

```bash
flux gather pr <N|URL> [--repo owner/repo] [--threads] --json 2>/dev/null
```

- `--threads` só nos elos que consomem threads (review, iterate); o peek não paga esse custo.
- O diff chega em `diff_path` (arquivo) e só vem inline (`diff`) até 32KB. **Ler o arquivo é
  decisão de quem analisa**: diff grande não entra inteiro no contexto por acidente.
- `is_own_pr`, `ticket`, `author`, contagens de threads/comments → fatos, sem re-coleta, exceto
  quando o elo requer prova de completude além de contagens.
- `--threads` retorna `threads` apenas quando toda a conexão externa `reviewThreads` e todas as
  conexões internas `comments` foram paginadas até `hasNextPage == false`. Em falha de qualquer
  página, a CLI descarta os dados parciais, retorna `threads: null`, zera as contagens para `null` e
  inclui `threads indisponiveis` em `degradations[]`. Uma lista vazia só prova que não há threads
  quando `threads` é `[]` sem esse token.
- `status: "degraded"` → as `degradations[]` nomeiam o que faltou; declarar no banner e seguir a
  regra do elo para aquela perda (ex.: threads indisponíveis no iterate é hard na prática).
- Falha do CLI (exit 127 / não-JSON) → fallback para a sequência `gh` que o pipeline do elo já
  descreve.

## O que este shared NÃO muda

- Nenhum julgamento migra para o CLI: triagem de thread, escolha de specialist, classificação de
  diff, redação — tudo continua no elo (fronteira em `${FLUX_ROOT}/shared/review-agents.md` e nos
  pipelines).
- O banner do Passo 5 continua obrigatório e com o gabarito verbatim — o JSON alimenta os campos,
  não substitui o banner.
- A disciplina de introspecção do 3-bis continua: main resolve uma vez, desce como fato aos
  subagentes.
