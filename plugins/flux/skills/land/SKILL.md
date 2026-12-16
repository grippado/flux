---
name: land
description: "Orquestrador `flux:land` — orquestra a entrega multi-PR de uma issue/feature (descobre, ordena, valida regressão com specialists por default via review-agents.md, mantém merge-ready delegando ao `flux:iterate`, emite go/no-go). Global, resolve contexto via flux-context.json. NÃO mergeia. Complementa os comandos que criam PRs; este orquestra PRs já existentes até o merge. Workspace mode."
user-invocable: true
---

# /flux:land

Comando orquestrador de **entrega**: enxerga o conjunto de PRs de uma feature espalhada por vários repos e conduz todas até ficarem prontas para merge, na ordem certa e sem regressão.

É a camada acima da família de review:

- `/flux:review` — gera review de UMA PR (read-only).
- `/flux:iterate` — fecha o loop de UMA PR (aplica + posta + resolve + commita + pusha + watch).
- `/flux:land` — orquestra VÁRIAS PRs de uma entrega: descobre, ordena, valida regressão, mantém merge-ready (delegando ao iterate), e emite go/no-go. **Este.**

Não confundir com os comandos que **planejam e criam** PRs a partir de tasks: este assume PRs que **já existem** e cuida do caminho até produção.

**Legenda canônica de badges (findings):** `${FLUX_ROOT}/shared/review-legend.md`
**Contrato de agentes (specialists + reconciliação):** `${FLUX_ROOT}/shared/review-agents.md`
**Bootstrap de specialists (repo sem suite local):** `${FLUX_ROOT}/shared/bootstrap-specialists.md`
**Resolução de contexto:** `${FLUX_ROOT}/shared/flux-context.md`
**Disciplina de worktree (o iterate de cada PR escreve sempre em worktree):** `${FLUX_ROOT}/shared/worktree-discipline.md`
**Gate de integração com a base (conflito bloqueia merge-ready):** `${FLUX_ROOT}/shared/merge-conflict-gate.md`
**Propagação em pilha (ajuste num slice levado aos de cima, numa rodada):** `${FLUX_ROOT}/shared/stack-propagation.md`
**Diagnóstico de quality gates externos via API (consultar antes de reportar go/no-go com CI vermelho):** `${FLUX_ROOT}/shared/quality-gate-api.md`
**Disciplina de fan-out (OBRIGATÓRIA: uma PR = um subagente no iterate, uma pilha = um subagente na propagação; nada pesado na main):** `${FLUX_ROOT}/shared/fanout-discipline.md`
**Orçamento de contexto (OBRIGATÓRIO — delivery é multi-repo, é o comando que mais sofre):** `${FLUX_ROOT}/shared/context-budget.md`

## Banner de perfil — gabarito (copiar VERBATIM)

Todo output deste elo **abre** com o banner. Ele não é decoração: é o que impede uma execução
degradada de se passar por uma completa. O gabarito mora aqui, no corpo do elo, porque um gabarito
que só existe num shared não chega ao contexto na hora de emitir — e o que sai é um banner
improvisado, com campos inventados e sem o `nivel`.

Copiar com as cercas, trocando só o que está entre chaves. Regras dos campos e casos de degradação
em `${FLUX_ROOT}/shared/preflight.md`, Passo 5.

````
```
perfil: {nome do manifesto | generico}{ (ancora: alvo <path>)} · nivel: {FULL|REDUCED|THIN} · holistico: {agente}
lentes: L1 {agente} · L2 {lista|ausente|inalcancavel} · L3 {lista|ausente|inalcancavel}
degradacoes: {soft ausentes e o que se perde com cada um | nenhuma}
carimbo: {harness} | flux:land@{flux_version}
```
````

Abortagem segue o gabarito do "Formato da mensagem de abortagem" do preflight, também verbatim, e o
nome do elo na primeira linha usa `${FLUX_CMD}` já substituído (`/flux:land` num harness,
`/flux-land` em outro) — nunca `flux:` literal.

## Inputs aceitos

| Forma | Significado |
|-------|-------------|
| `/flux:land <url-issue-linear>` | Descobre as PRs da issue (ex.: ticket ENG-XXXX) |
| `/flux:land ENG-4335 ENG-4262 ENG-4261` | Múltiplas issues, entrega agregada |
| `/flux:land <url-pr> <url-pr> ...` | Conjunto explícito de PRs (quando o naming não ajuda) |
| `/flux:land ... --once` | Uma passada só (desliga o watch consolidado) |
| `/flux:land ... --solo` | Pula os specialists de regressão e a consulta de conflito da propagação em pilha; roda só o holístico, e o conflito da propagação usa o fallback genérico do gate (fase 4a) |
| `/flux:land ... --board <path>` | Assume/atualiza uma nota-board existente em vez de criar nova |
| `/flux:land ... --restack` | Propaga agora, pela pilha inteira, o que mudou num slice (fase 4a) e segue o fluxo normal; com `--once`, propaga, relata e sai. Invocado à mão (sem o marcador interno `--wake`), zera a guarda de tentativa de todas as PRs da entrega, inclusive repetido na mesma sessão; a reentrada pelo watch não zera |
| `/flux:land ... --no-restack` | Desliga a propagação em pilha: a defasagem é detectada e reportada no painel, a propagação não reescreve nenhuma branch, e o iterate da PR filha roda o gate normal (seção 7 do shared). Junto com `--restack`, vence `--no-restack` |

> **Propagação em pilha é o default** (desliga com `--no-restack`): numa entrega empilhada, o land reescreve as branches de cima com `--force-with-lease` quando detecta um slice de baixo à frente delas, sem gate humano por branch (fase 4a). Invocar o land sem `--no-restack` é a autorização desse push.

> **Watch consolidado é o default** (desliga com `--once`). Após a 1ª passada, o comando fica vivo num único loop varrendo TODAS as PRs da entrega (CI + novas rodadas do bot), mantendo cada uma merge-ready e o board atualizado, até a entrega assentar. `--solo` vale em todas as rodadas.

As flags podem aparecer em qualquer posição e combinadas.

> **`--wake <id>` é marcador interno, não flag de uso.** Só o passo 7 do watch o acrescenta ao input
> que reagenda; ele diz que a passada é reentrada, e não invocação manual (fase 4a, "Respeitar a guarda
> de tentativa"). O parse o reconhece e o tira dos targets. Quem digita o land não o passa.

## Ordem de execução OBRIGATÓRIA (NÃO reordenar)

1. **Resolver contexto** (Step 0) e **validar ambiente** (gh, workspace).
2. **Descobrir** todas as PRs da entrega.
3. **Abrir o board** no vault — anunciar o caminho no chat desde o início; atualizar a cada passo relevante (não acumular updates para o final).
4. **Montar** o grafo de ordem + locks de merge → refletir no painel.
5. **Validar** regressão de subida de cada PR (contra o código real de `main`) → refletir no painel.
5a. **Propagar** cada pilha defasada (ou todas, com `--restack`) **despachando um subagente por pilha** (fase 4a), antes de iterar as PRs dela.
6. **Iterar** cada PR acionável **despachando um subagente por PR** (que roda `${FLUX_CMD}iterate --auto --once` lá dentro) para deixá-la merge-ready → atualizar a linha dela no painel com o retorno curto de cada subagente.
6b. **Aviso aos revisores no canal de PR** (fase 4c): com o retorno de cada iterate, um GATE por PR e por grupo de revisor, e só o aceito vira rascunho.
7. **Pedido de review no Slack** (fase 4b; gatilho: PR sai de draft) → perguntar ao usuário onde postar e registrar no board.
8. **Consolidar** o go/no-go no board.
9. **Watch consolidado** (default): reagendar e repetir até assentar, atualizando o board a cada tick.

## Out of scope (NUNCA faça)

- **Não mergeia** (`gh pr merge`), não aprova nem usa `REQUEST_CHANGES`. O go/no-go é recomendação; o merge é do humano.
- Não pusha `main`, não troca de branch sozinho.
- Não cria PRs nem implementa features novas — para isso, o elo é o `${FLUX_CMD}build`.
- Não resolve thread humana em `needs-discussion` (herda o guardrail do iterate).
- **Na fase 4c, não posta no Slack.** O aviso aos revisores só delega ao `${FLUX_CMD}reply`, em subagente, que rascunha, e só depois de um GATE aceito por PR e por grupo. A fase 4b (pedido de review) é outra coisa: posta, sob GATE próprio.
- Não roda escrita em repo sem checkout local: registra o bloqueio e segue.
- **Não roda o `/flux:iterate` inline** no contexto principal (fase 4): sempre via subagente. Ver `${FLUX_ROOT}/shared/context-budget.md`.
- **Não roda o `${FLUX_CMD}reply` inline** (fase 4c): o `--preview` e o `--auto` vão sempre a subagente, como o iterate. Na main ficam o GATE, o preview impresso no chat e o registro.
- **Não faz trabalho pesado na main, em fase nenhuma.** Investigar regressão (fase 3), iterar PR (fase 4) e qualquer varredura de repo vão para subagente, em paralelo. Na main ficam: descoberta via `gh` (JSON barato), grafo de ordem, board, HITL (inclusive o GATE da fase 4c, com o `reply` em subagente) e watch. Ver `${FLUX_ROOT}/shared/fanout-discipline.md` — regra pétrea da família, como o worktree.
- **Não escreve, edita nem roda comando dentro do checkout de um segundo repo** a partir do contexto principal. O contexto principal orquestra e mantém o board; quem entra em repo é subagente.
- Não relê o board inteiro a cada tick: atualiza a seção afetada (Regra 4 do orçamento de contexto).

---

## Fluxo de execução

### 0. Step 0-context: resolver perfil + sanidade + parse

**Seguir o protocolo de `${FLUX_ROOT}/shared/flux-context.md`.** Em resumo:

1. Resolver a **âncora** (alvo primeiro, `cwd` depois — ver `${FLUX_ROOT}/shared/flux-context.md`,
   seção "Qual é a âncora") e procurar `flux-context.json` subindo a árvore a partir dela, na ordem
   da seção "O manifesto" de `${FLUX_ROOT}/shared/flux-context.md` (em cada nível, `.claude/` antes de
   `.cursor/`; o nível mais fundo vence, qualquer que seja o diretório que o abriga).

2. Se encontrar (perfil declarado), extrair:
   - `HOLISTIC` = `holistic_reviewer`
   - `VAULT_ROOT` = `vault_root`
   - `VAULT_CTX` = `vault_context`
   - `NO_EMDASH` = `no_emdash`
   - `SPECIALISTS_ROOT` = `specialists_root` (template com `{repo}`)
   - `KITS_ROOT` = `kits_root` (template com `{repo}`; degrau 3 da cascata de destino, opcional)
   - `KITS` = `kits` (caminhos locais de kit; origem 1 do `KIT_ROOTS`, Passo 1d do preflight, opcional)
   - `REPOS` = `repos` (lista de repos conhecidos do contexto)
   - `LINEAR_TOKEN_ENV` = `linear_token_env` e `SECRETS_FILE` = `secrets_file` (leitura da issue por API, `${FLUX_ROOT}/shared/api-first.md`; ausentes = `LINEAR_API_KEY` e `~/.secrets`)
   - `SLACK_DIR` = `slack_directory` (diretório de alias do Slack, `${FLUX_ROOT}/shared/slack-directory.md`; só para o aviso aos revisores da fase 4c, opcional)
   - `MCP_SLACK` = `mcp.slack` (prefixo do Slack; sem o campo, procurar na sessão um servidor que ofereça as capacidades de Slack). Só a fase 4c usa, e só para saber se há Slack na sessão
   - `WORKSPACE_ROOT` = `workspace_root`; sem o campo, o pai do diretório (`.claude/` ou `.cursor/`)
     onde o manifesto foi encontrado (ex.: manifesto em `<raiz>/.cursor/` → `WORKSPACE_ROOT=<raiz>`).
     Para valores relativos, use a base definida em `flux-context.md` no campo `workspace_root`.

3. Se não encontrar (perfil genérico):
   - `HOLISTIC` = genérico da família pela cascata do preflight (Passo 3), nunca um nome fixo
   - `VAULT_ROOT` = não persiste por default; `--board <path>` ou criar em `pwd`
   - `VAULT_CTX` = `generic`
   - `NO_EMDASH` = `false`
   - `SPECIALISTS_ROOT` = o default de `specialists_root` da seção "Perfil genérico (sem manifesto)" de `${FLUX_ROOT}/shared/flux-context.md`
   - `REPOS` = [] (descoberta dinâmica a partir dos repos no workspace)
   - `SLACK_DIR` = nenhum (a fase 4c não roda)
   - `WORKSPACE_ROOT` = `pwd`

**ORG do GitHub:** inferir via `git -C <WORKSPACE_ROOT>/<repo> remote get-url origin` no primeiro repo com checkout disponível, extraindo o owner (`<ORG>/<repo>` na URL do remote).

**Sanidade:**

```bash
gh auth status   # se falhar, abortar pedindo `gh auth login`
```

Se o `pwd` não estiver sob `WORKSPACE_ROOT`, avise para `cd` no workspace antes de seguir (o iterate de cada PR precisa do checkout local de cada repo; a worktree por branch é criada pelo próprio iterate via `${FLUX_ROOT}/shared/worktree-discipline.md`).

**Parse de flags:**

```bash
ONCE=false; SOLO=false; BOARD=""; RESTACK=false; NO_RESTACK=false; WAKE=""
# separar targets (issues ou URLs de PR) das flags --once / --solo / --board / --restack / --no-restack / --wake <id>
```

### 1. Descoberta das PRs

**Regra de ouro (não pular): PR não vive só em `claude/<ticket-id>`.** Follow-ups, hotfixes e PRs abertas por outro contexto/pessoa depois da descoberta inicial usam naming totalmente diferente (`claude/<ticket-id>-2`, `fix/<ticket-id>-...`, `<username>/<ticket-id>-...`) e às vezes até base branch diferente (`release-train-terca`, não só `main`). Buscar só por `--head "claude/<ticket-id>"` PERDE essas PRs silenciosamente — já aconteceu (uma entrega teve 3 PRs adicionais descobertas só porque o usuário reparou depois). Por isso a descoberta é **por conteúdo (título/corpo), não por branch** — branch-match é só um cross-check secundário.

Para cada target:

- **Issue Linear** (`ENG-XXXX` ou URL): pegar metadados, sub-issues **e anexos/links** — API primeiro, MCP como degrau declarado (`${FLUX_ROOT}/shared/api-first.md`, canal `linear`; descida para MCP vai a `degradacoes:` como `transporte mcp (linear: <motivo>)`; a query de leitura já traz `children` e `attachments`) — a integração GitHub do Linear costuma auto-linkar PRs mencionadas na descrição/branch à issue; isso é a fonte mais confiável quando disponível. Derivar o `ticket-id` em lowercase.

- **Descoberta primária (por conteúdo, todos os repos de `REPOS`):**

  ```bash
  for repo in <REPOS>; do
    gh pr list --repo <ORG>/$repo --search "<TICKET-ID>" --state all \
      --json number,url,title,state,isDraft,headRefName,baseRefName,mergeable,reviewDecision,author,isCrossRepository,headRefOid
  done
  ```

  `--search` faz full-text em título/corpo — pega qualquer branch/naming, desde que o título/corpo mencione o ticket. Rode para CADA ticket-id da entrega (o principal e qualquer issue-irmã descoberta — ver abaixo).

  Sem manifesto (`REPOS = []`): varrer os repos detectados localmente em `WORKSPACE_ROOT` por `ls` + confirmar remote GitHub.

- **Cross-check secundário (branch-match, para o raro caso sem menção no título/corpo):**

  ```bash
  gh pr list --repo <ORG>/$repo --state all \
    --json number,url,title,state,isDraft,headRefName,baseRefName,mergeable,reviewDecision,author,isCrossRepository,headRefOid \
    --jq '.[] | select(.headRefName | test("(?i)<ticket-id>"))'
  ```

  Padrão `test` case-insensitive e SUBSTRING — cobre `claude/<ticket-id>-2`, `fix/<ticket-id>-...`, `<user>/<ticket-id>-...`, etc.

- **URLs de PR** no input: usar direto (`{owner}/{repo}/pull/{n}`), lendo os mesmos campos da
  descoberta primária, que a propagação em pilha usa para montar o grafo (seção 1 de
  `${FLUX_ROOT}/shared/stack-propagation.md`):

  ```bash
  gh pr view <url> --json number,url,title,state,isDraft,headRefName,baseRefName,mergeable,reviewDecision,author,isCrossRepository,headRefOid
  ```

- **Issues-irmãs descobertas em runtime:** se o corpo de alguma PR encontrada mencionar outro ticket que não estava nos targets originais, **não absorva silenciosamente nem ignore** — pare e pergunte ao usuário se esse ticket entra no escopo desta entrega ou fica só como referência cruzada no board.

Dedup e monte `PRS[]`. Para cada PR, confira se o **repo** tem checkout local (`<WORKSPACE_ROOT>/<repo>`):

```bash
git -C <WORKSPACE_ROOT>/<repo> worktree list   # inspecionar worktrees já existentes do repo
```

A worktree dedicada à `headRefName` de cada PR **não precisa existir agora**: quando o delivery iterar a PR (fase 4), o `/flux:iterate` a resolve/cria via `${FLUX_ROOT}/shared/worktree-discipline.md`. O que trava é faltar o **checkout do repo** em si: se o repo não estiver clonado sob `WORKSPACE_ROOT`, registre a PR no board como `sem-checkout` e siga (o iterate dela fica bloqueado até o repo existir localmente). PRs já `MERGED` entram no board como contexto (não são acionáveis) — mas ENTRAM.

**Re-descoberta a cada tick do watch (seção 6):** PRs de follow-up/hotfix podem aparecer DEPOIS da descoberta inicial, inclusive já mergeadas por outro contexto. Rode a descoberta primária de novo em todo tick; qualquer PR nova — mergeada ou não — entra no painel, gera linha `descoberta` na Timeline e é anunciada no chat.

Se nenhuma PR acionável, avise e termine.

### 2. Grafo de ordem + locks

- Classifique cada PR por **camada** (backend/api, bff, frontend, infra) e por issue.
- Detecte dependências de deploy (quem consome contrato de quem) e monte a **ordem de merge** por toposort cross-repo: ordene por camada (produtor de contrato antes de consumidor) e, dentro da camada, respeite as arestas de bloqueio que a **issue do tracker** declarar (no Linear, as relações `blocks` / `blockedBy`, que a leitura da issue devolve em `relations` e `inverseRelations` (`${FLUX_ROOT}/shared/api-first.md`; no MCP, `get_issue`); em outros trackers, a relação equivalente). Não havendo relação declarada, o grafo é só o de camadas — nunca inventar aresta a partir de prosa da descrição. Ciclo detectado não se desempata por adivinhação — reporte as PRs envolvidas e peça a ordem ao usuário.
- Fontes de **lock**:
  - **base branch empilhado**: `baseRefName != main` → a PR base entra antes (garantido pelo próprio base).
  - **acoplamento de contrato**: descoberto na fase 3 (ex.: backend gatilho por último).
  - **regra de produto**: conhecida do domínio (ex.: banner publicado antes de remover o modal legado).
- Saída: lista ordenada + locks explícitos por PR (ex.: `#4485 só após #4480`).

### 3. Validação de regressão de subida (núcleo)

Para CADA PR, responda com evidência `arquivo:linha` contra o código real de `main`:

> **Subir esta PR na sua posição da ordem, com as irmãs ainda não mergeadas, causa regressão em produção?**

**A investigação roda inteira em fan-out** (`${FLUX_ROOT}/shared/fanout-discipline.md`): o contexto principal formula a pergunta e recebe o veredito com a evidência `arquivo:linha`; quem abre o checkout e lê o código é subagente. Todos os despachos da fase vão num único bloco de Task calls.

**Agentes de investigação — seguir o contrato completo de `${FLUX_ROOT}/shared/review-agents.md`:**

- **Specialists do repo rodam por default** (via o contrato acima): `repo-owner` do repo produtor e do(s) consumidor(es), em `<SPECIALISTS_ROOT>` resolvido para o repo-slug.
- Sem suite de specialists para o repo: cai em `Explore`/`general-purpose` genérico (fallback gracioso do contrato).
- **Com `--solo`:** pula os specialists; só o holístico analisa.

Perguntas canônicas a cobrir por PR:
- O contrato mudado já é consumido em produção hoje? Por quem?
- A mudança é **aditiva/opcional** (inócua até as irmãs subirem) ou **incondicional** (muda comportamento já ao subir)?
- Há feature flag ou opt-in (query param) que isole a mudança?
- O consumidor atual tolera a transição (campo extra ignorado, fallback, param opcional)?

Veredito por PR (usar badges de `${FLUX_ROOT}/shared/review-legend.md` para findings de qualidade; o STATUS de regressão usa seus próprios rótulos abaixo):

- `safe-solo` — pode mergear a qualquer momento sem regressão.
- `needs-order (after #X)` — segura só na posição certa da fila.
- `blocked (regressão)` — subir agora quebra prod; depende de irmã(s).
- `hold (qualidade)` — pendência conhecida (bug, validação HITL) trava independentemente da ordem.

**Rigor anti-falso-positivo:** nunca declarar `safe`/`blocked` sem confirmar no código; o mesmo rigor do iterate.

### 4. Iterate consolidado (manter merge-ready) — SEMPRE via subagente

Para cada PR acionável (não `hold`, salvo o `hold` da propagação em pilha, abaixo; com checkout local), rode uma passada do iterate por tick.

**REGRA DURA — o iterate NUNCA roda inline no contexto principal do delivery.** Cada PR é
despachada para um **subagente próprio** (Task tool, `subagent_type: general-purpose`). Isto é
o coração do orçamento de contexto do delivery (`${FLUX_ROOT}/shared/context-budget.md`,
Regras 1, 2 e 3): rodar o iterate inline carrega, no contexto principal e **para sempre**, o
`CLAUDE.md` + todos os `.claude/rules/**` do repo daquela PR (10-20k tokens **por repo**) mais a
skill `flux:iterate` (~14k tokens, restaurada a cada compact). Num delivery de 3 PRs em 2 repos
isso sozinho estoura a janela e joga a sessão em thrashing de autocompact — já aconteceu
(medido numa entrega real de 3 PRs).

Dentro do subagente, o comando é o mesmo de sempre, montado com o prefixo que o Passo 1b do
preflight resolveu (**não** escrever `/flux:` literal aqui: o nome invocável é do harness, não
nosso):

```
${FLUX_CMD}iterate <url-da-pr> --auto --once --parent-board "<path-do-board-deste-delivery>"
```

Se `FLUX_CMD` veio `UNAVAILABLE` do preflight, **esta fase aborta** com a mensagem do formato padrão
("faltando: comando invocável do `iterate`"). Não rode o iterate inline como consolo: além de violar
a Regra 2 do `context-budget.md`, um delivery cujo iterate rodou inline em 3 PRs não é o mesmo
artefato que um delivery normal, e o board não teria como registrar a diferença.

O `--auto` pula confirmação (o subagente não tem canal com o usuário — sem ele o iterate trava);
o `--once` garante que o watch é do delivery (consolidado), não N watches por PR; o
`--parent-board` passa o caminho DESTE board para o iterate, que então não escreve board e devolve
o delta da PR para o escritor único deste. PRs em `hold` NÃO entram no iterate automático até serem liberadas (registre o motivo
no board). **Exceção: o `hold` da propagação em pilha** (fase 4a: `bloqueada`, `intocada`,
`base:falhou` e a `pilha defasada` do `--no-restack`) segura o `go`, não o iterate, e a PR segue elegível. A PR `retida` não segue, nem a
`bloqueada:abortado` com reescrita local: ficam com o iterate suspenso (fase 4a, "Iterate suspenso").

Numa PR filha de aresta defasada, o `--no-rebase` deste comando segue a regra da seção 7 de
`${FLUX_ROOT}/shared/stack-propagation.md` ("Iterate de PR filha: quando leva `--no-rebase`").

**PRs de repos diferentes são despachadas em paralelo** (um Task por PR, todos na mesma mensagem).
PRs do **mesmo repo** vão em série, uma por tick, para não colidirem na mesma worktree.

**Contrato de retorno do subagente (curto — alvo < 40 linhas).** O prompt do Task deve exigir
literalmente este retorno, e nada além dele:

```
- pr: <owner/repo#N>
- delta: <até 5 linhas de Timeline + resumo da rodada em até 10 linhas, com links; o escritor único grava>
- headSha: <sha após o push, ou inalterado>
- threads: <resolvidas>/<total>
- issueComments: <respondidos>/<acionáveis>   # top-level, não vêm no reviewThreads
- ci: <passing | failing | pending | n/d>
- mergeable: <MERGEABLE | CONFLICTING | UNKNOWN>
- conflito: <n/a | resolvido:<rebase|merge> | bloqueado:<semantico|terceiro|no-rebase|abortado|gate-vermelho|lease-recusado|worktree-retida>>
- headShaAntes / headShaDepois: <sha antes / depois do push da resolução>   # só com conflito: resolvido:*
- revListAntes / revListDepois: <atrás>/<à frente> de git rev-list --left-right --count "origin/$BASE...origin/$BRANCH", antes / depois   # só com conflito: resolvido:*
- arquivosResolvidos: <uma linha por arquivo: path, decisão em poucas palavras>  # com conflito: resolvido:* ou bloqueado:gate-vermelho|lease-recusado
- gates: <por gate: ok|vermelho|n/a; n/a nunca vira ok>                          # com conflito: resolvido:* ou bloqueado:gate-vermelho|lease-recusado
- isDraft: <true|false>
- pushed: <true|false>
- revisores: <n/a | uma linha por revisor pessoa com thread tratada neste turno: login, grupo enderecado|aguardando, abertos N>   # n/a em PR de terceiro ou sem thread de pessoa tratada
- bloqueios: <lista curta, ou nenhum>
```

Os campos `mergeable` e `conflito` são **o sinal estruturado** do gate de integração
(`${FLUX_ROOT}/shared/merge-conflict-gate.md`): sem eles o delivery teria que inferir conflito lendo
prosa de N relatórios, o que é frágil justamente no dado que decide o go/no-go. `conflito: bloqueado:*`
⇒ a PR entra em **`hold`** no painel com o motivo, e não recebe `go`.

Proibido no retorno: diffs, conteúdo de arquivo, log de CI cru, transcrição do que foi feito.
O contexto principal **não relê** os arquivos que o subagente tocou para conferir — confia no
retorno; se precisar de verificação, despacha outro subagente.

**Rodadas.** Ao colher o retorno de cada subagente, incrementar o `iterateRounds` daquela PR: a 1ª passada deixa `1`, alinhado com o `round` do iterate, e cada tick que despacha o iterate de novo soma um (seção 6, passo 3). Com `revisores` no retorno, seguir para a fase 4c.

**Gravar o delta do filho:** o iterate despachado com `--parent-board` não escreve board; ele devolve o delta da PR (até 5 linhas de Timeline e o resumo da rodada), que vira a seção `## 🔁 iterate · PR #N`. Quem grava é o escritor único deste board (o board-keeper com watch, a main com `--once`). Se a PR já tinha board de outro caso (achado por `case_keys`), linkar com wikilink em **🔗 Boards relacionados**; senão, `n/d`.

> Herdam do iterate: verificação contra código real, formatação markdown das réplicas, convenção de commit por repo (atenção ao commitlint: alguns repos rejeitam emoji prefix), e o guardrail de thread humana `needs-discussion`.

### 4a. Propagação em pilha (detectada, ou forçada com `--restack`)

Quando a entrega é uma pilha (PRs cujo `baseRefName` é o `headRefName` de outra PR da entrega), um
ajuste num slice de baixo **não** chega aos de cima pela fase 4: o iterate só integra a base quando a
PR fica `CONFLICTING`, e um ajuste pedido no chat não gera thread. O protocolo inteiro está em
`${FLUX_ROOT}/shared/stack-propagation.md`; o que é do land:

- **Detectar na main**, a cada passada e a cada tick: o teste de ancestralidade da seção 1 do shared,
  aresta por aresta, comparando também com o grafo guardado no estado (pai que mergeou e saiu da
  aresta). É metadado barato, não leitura de código. `--restack` trata toda pilha da entrega como
  defasada, mesmo que o teste não acuse. `--no-restack` para aqui: a aresta defasada vai para o
  painel como `pilha defasada` e a PR de cima entra em `hold`.
- **Sem despacho, só reportar.** Com `FLUX_CMD` `UNAVAILABLE` (o caso do Codex) ou sem como despachar
  subagente, esta fase só reporta `pilha defasada` e põe a PR em `hold`; nada é reescrito, e a perda
  vai em `degradacoes:` como `pilha so reportada` (seção "Quando aplicar" do shared). Assim, tudo o
  que roda antes do abort da fase 4 continua sendo leitura.
- **Manter o `stackedOn` de cada PR filha** no estado: em toda leitura em que a aresta passa no teste,
  gravar o tip atual do pai, e no retorno de cada branch publicada (abaixo). É o limite do `--onto`
  (seção 3 do shared), e é o único jeito de propagar um pai que foi reescrito ou mergeado por squash
  sem depender do reflog do clone.
- **Respeitar a guarda de tentativa** (`restackAttemptedAt`): regra, chave, reentrada e modo de
  falha estão na seção "Quando aplicar" do shared. O que é do land é a mecânica do marcador. No início
  de toda passada, antes de detectar, com `DELIVERY_STATE` = o arquivo de estado da fase 6:

  ```bash
  bash "${FLUX_ROOT}/scripts/land-invocation.sh" --state "$DELIVERY_STATE" \
    ${WAKE:+--wake "$WAKE"} $([ "$RESTACK" = true ] && [ "$NO_RESTACK" = false ] && echo --restack)
  ```

  Sem `--wake`, a passada é manual: o script cunha o `lastInvocationId` novo, grava no estado e, com
  `--restack`, zera `restackAttemptedAt` de todas as PRs da entrega (`reset=<n>` na saída). Com
  `--wake`, o estado não muda; `stale=true` é a reentrada obsoleta do shared ("Quando aplicar"): o
  land diz no chat que outra invocação assumiu o watch e encerra, sem gravar nada e sem reagendar. O
  `id` da saída é o que o passo 7 do watch põe no `--wake`. Toda escrita posterior do land no estado
  relê o `lastInvocationId` do arquivo imediatamente antes de gravar e o mantém, para não desfazer o
  id que outra invocação cunhou nesse meio tempo. Um `--once` à mão durante um watch vivo cunha id
  novo, então o próximo wake daquele watch sai obsoleto e encerra. **Saída diferente de `0`** (`2` sem
  `jq`, `64` estado ilegível, `1` estado não gravável; a causa do token segue essa ordem): o land trata a passada como reentrada (não zera nada,
  a guarda vale como está), o passo 7 reagenda sem `--wake`, e o banner leva
  `marcador do land indisponivel (<causa>)` em `degradacoes:` (token em `${FLUX_ROOT}/shared/preflight.md`).
- **Despachar um subagente por pilha**, não por PR. O prompt carrega a pilha em ordem, o `stackedOn`
  de cada PR filha, o `retainedResolutionSha` de cada branch quando houver, o quality gate do repo, o
  que a consulta de conflito da seção 4 do shared precisa para a descoberta de specialists de
  `${FLUX_ROOT}/shared/review-agents.md` (o perfil do Step 0: `SPECIALISTS_ROOT`, `KITS_ROOT`, `KITS`,
  e o checkout do repo), o `--solo` quando veio, e o contrato de retorno da seção 7 do shared, literal. Durante a propagação, o land é a fonte do
  `retainedResolutionSha` de cada PR da pilha: é o valor do estado dele que vai no prompt, e é ele
  quem o atualiza a partir do retorno.
- **Pilhas de repos diferentes vão em paralelo**, num único bloco. No tick em que uma pilha propaga,
  nenhuma PR dela recebe iterate: o subagente da propagação é o único escritor daquelas worktrees.
  Iterate das PRs da pilha volta no tick seguinte, sobre a pilha já propagada, menos nas de iterate
  suspenso (abaixo).
- **Iterate suspenso.** PR `retida` pela propagação (com `retainedResolutionSha` gravado por esta
  fase) **não** recebe iterate que escreva: o executor commitaria a correção da thread em cima do
  `HEAD` retido, divergido do remoto, e a próxima propagação cairia em `worktree-retida`. Ela fica
  fora do passo 3 do tick até a propagação publicá-la ou até a retenção ser descartada pelo descarte
  condicionado da seção 5 do `merge-conflict-gate.md`, e o painel a mostra como
  `retida (iterate suspenso)`. O sinal de saída é observável a cada tick: a suspensão vale enquanto o
  `HEAD` da worktree dela (`git -C <worktree> rev-parse HEAD`) for o `retainedResolutionSha`; quando
  deixa de ser (descarte pela propagação, descarte ou publicação à mão), o land zera o campo e a PR
  volta a ser elegível. O mesmo vale para a PR com `abortedRewriteSha` (abaixo), que aparece
  como `bloqueada:abortado (iterate suspenso)` enquanto o `HEAD` da worktree dela
  (`git -C <worktree> rev-parse HEAD`) for esse SHA: a reescrita local não publicada é a mesma
  armadilha, sem `retainedResolutionSha` para o descarte.
- **Gravar o retorno**: cada branch atualiza sua linha do painel (`publicada`, `retida`,
  `bloqueada` ou `intocada`, mais a validação: `nao-validada` aparece por nome, nunca some), e o
  estado da PR muda conforme o resultado:
  - `publicada`: `lastHeadSha = shaDepois`, `retainedResolutionSha = null`, `stackedOn` = o
    `stackedOn` do retorno (SHA do `NOVO_PAI` usado no rebase), `restackAttemptedAt = null` e
    `abortedRewriteSha = null`.
  - `retida`: `retainedResolutionSha = shaDepois` (SHA local, não publicado); `lastHeadSha` e
    `stackedOn` ficam como estavam. Entra em **`hold`**, com o iterate suspenso.
  - `bloqueada`: estado sem mudança. Entra em **`hold`** com o motivo. Com o motivo `abortado` e
    `shaDepois` diferente de `shaAntes` (outra rejeição de push, seção 6 do shared), grava
    `abortedRewriteSha = shaDepois` e o iterate fica suspenso.
  - `intocada` e ainda defasada (a propagação parou abaixo dela): entra em **`hold`**, sem `go`.
  - `base:falhou`: o push vale, mas a PR entra em **`hold`** até a base ser reapontada.
  - Linha de conflito: a consulta vai para a Timeline pela regra da seção 7 de
    `${FLUX_ROOT}/shared/merge-conflict-gate.md` (specialists ou nenhum/falha, classificação, mais o
    `baseSha` e o `prSha` da linha). Com `fallback:<causa>` em alguma linha, reemitir o banner completo
    com `fallback generico no conflito (<causa>)` em `degradacoes:`, como o `flux:iterate` faz (token em
    `${FLUX_ROOT}/shared/preflight.md`).
  - Em toda PR da pilha, `restackBlockedBy` = o bloqueio de pré-condição do retorno (`terceiro`,
    `coautorada`, `convencao-merge`, `tip-desconhecido` ou `filho-fora-da-entrega`, da lista
    `bloqueios:`), ou `null` quando o retorno não traz nenhum deles. É o que decide o `--no-rebase` do
    iterate da PR filha (seção 7 do shared).

  Se a pilha terminou com alguma aresta ainda defasada, gravar `restackAttemptedAt = {paiSha,
  filhoSha, invocationId}` na PR filha de cada uma (`invocationId` = o `id` que o `land-invocation.sh` devolveu nesta passada), com os tips remotos de **depois** da rodada (refetch). Lease
  recusado e `analise-obsoleta` não gravam o campo: não consomem a tentativa (seção "Quando aplicar" do shared). Com os
  de antes, uma publicação parcial mudaria o pai e dispararia mais uma rodada idêntica. O evento
  entra na Timeline com o tipo `push`; cada conflito, com o tipo `conflito`, pela seção 7 do
  `${FLUX_ROOT}/shared/merge-conflict-gate.md` (linha de conflito, acima).
- **Go/no-go**: uma branch `nao-validada` pode receber `go` (seção 5 de `${FLUX_ROOT}/shared/stack-propagation.md`:
  só o topo é validado), mas o go/no-go diz por nome quais branches subiram sem gate próprio. Com o topo `n/a`,
  diz também, por nome, que aquela pilha subiu sem nenhuma validação executada. Com várias folhas,
  uma folha vermelha segura só o trecho que ela valida sozinha (seção 5 do shared): o ramo irmão
  verde pode receber `go`.

### 4b. Pedido de review no Slack (gatilho: PR sai de draft)

**Gatilho:** em qualquer tick, se uma PR tinha `isDraft: true` na última leitura e agora está `isDraft: false` — seja porque o usuário tirou o draft manualmente, seja porque o `/flux:iterate` chegou nesse estado. Não dispara para PR que nasceu já `ready for review` fora de um tick observado; nesse caso, ofereça a mesma pergunta como parte da confirmação da fase 4, se o usuário não tiver pedido review ainda.

**Agrupamento:** se mais de uma PR da MESMA issue/ticket vira `ready for review` no mesmo tick, agrupe todas num ÚNICO pedido de review.

Abra um GATE (`${FLUX_ROOT}/shared/hitl.md`), single-select, com o renderer de `${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo".

- **Header:** `Pedir review?`
- **Question:** `{N} PR(s) da entrega saíram de draft e estão prontas pra review: {lista "#PR (repo)"}. Postar pedido no Slack?`
- **Options:**
  1. `Canal do time (Recomendado)` — `Posta só no canal de PRs do próprio time dono do repo. Sem cc — é o canal certo, o time já está lá.`
  2. `#code-review (escopo aberto)` — `Posta no canal geral #code-review, com "cc @<time>" para chamar atenção de fora do time.`
  3. `Nos dois canais` — `Posta a mesma mensagem no canal do time E no #code-review.`
  4. `Não postar agora` — `Só registra no board que a PR está pronta pra review; o usuário posta manualmente.`

**Formato da mensagem** (uma linha `:open-pr:` por PR, agrupadas pelo mesmo ticket):

```
:open-pr:  [ENG-4262] Ajusta visual do banner de ativação de notificações < backoffice
:open-pr:  [ENG-4262] Ajusta visual do banner de ativação de notificações < rf-monorepo
```

A linha `cc @<time>` **só aparece quando o post vai para `#code-review`** — no canal do próprio time nunca entra.

**Descobrir canal do time e handle de cc:** inferir o squad a partir do time Linear da issue ou de memória salva. Não existe mapeamento confiável automatizado repo/squad → canal/handle; se não souber com confiança, **perguntar ao usuário** antes de postar — nunca adivinhar um nome de canal Slack.

Após postar, registrar o canal usado e o link da mensagem no board (Timeline, tipo `review`). **Registro no estado:** cada PR em `prs[]` ganha os campos `wasDraft`, `reviewRequestedAt` e `reviewRequestedChannel` (para não perguntar de novo na mesma PR).

### 4c. Aviso aos revisores no canal de PR (o passo 9a do iterate, tocado pelo land)

O iterate despachado com `--parent-board` não roda o próprio 9a: devolve no campo `revisores` do
retorno da fase 4 quem foi tratado e em que grupo, e o aviso é deste elo, que é quem tem canal com o
usuário. Os grupos (`iterate-enderecado`, `iterate-aguardando`) e o `abertos` de cada revisor são os do
passo 9a de `${FLUX_CMD}iterate`, lidos do retorno, nunca recalculados aqui; o land só soma o `abertos`
dos revisores que restam no grupo (abaixo).

**Quando roda**, por PR. Três casos de não rodar, e só o terceiro vai ao banner:
- **Não aplicável:** PR de terceiro (`author.login` diferente da conta do `gh`), mesmo com `revisores`
  preenchido, ou `revisores: n/a`. Nada acontece, sem pergunta e sem token.
- **Opt-in ausente:** sem `SLACK_DIR`, ou nenhum canal do diretório com intent `iterate-*`. Nada
  acontece, sem pergunta e sem token.
- **Configurado e indisponível:** o diretório tem canal com intent `iterate-*`, mas `MCP_SLACK` não acha
  Slack na sessão. Nada é perguntado nem rascunhado, e o banner declara
  `aviso aos revisores indisponivel (sem slack na sessao)` em `degradacoes:` (tabela do
  `${FLUX_ROOT}/shared/preflight.md`, Passo 5). As duas condições são conhecidas no Step 0, então o token
  sai já no banner inicial. `FLUX_CMD` inutilizável não chega a este caso: sem ele a fase 4 aborta
  (seção 4), e a 4c depende do retorno dela.

Fora desses casos, a fase roda para cada grupo cujo intent exista em algum canal do diretório.

**Um aviso por revisor por round.** O estado é o do delivery, não o da PR: `prs[].slackNotified`
(schema na seção 6), com `round` = o `iterateRounds` daquela PR depois do incremento da rodada que
trouxe o revisor (a 1ª passada da fase 4 grava `1`, como o `round` do iterate). A chave é a PR mais o
login: o mesmo revisor em duas PRs da entrega recebe uma pergunta em cada. Revisor com entrada no
`round` corrente e sem `pendente` (rascunho salvo ou `Agora não`) sai do grupo; com `pendente`,
continua. Depois desse filtro, o `abertos` do grupo é a soma do `abertos` dos revisores que restaram (o
agrupamento em `enderecado` e `aguardando` continua vindo do iterate); grupo vazio não gera preview nem
pergunta.

**Pendente reabre, sem limite.** Revisor com `pendente` é reapresentado em **toda** rodada do land, sem
limite de tentativas e sem contador: não existe número de reaberturas depois do qual o land desiste,
descarta o pendente ou para de perguntar. Ele só deixa de ser `pendente` quando a pergunta tem resposta
(rascunho salvo ou `Agora não`), ou quando um iterate novo traz o mesmo revisor e troca a entrada pela
do round novo. Cada rodada é um ponto interativo novo, e o pendente volta a esta fase em todas, com o
`grupo` e o `abertos` gravados, refazendo o preview:
- **Com o watch:** no início de cada tick (seção 6, passo 0), mesmo sem iterate novo naquela PR.
- **Com `--once`:** não há tick seguinte nesta invocação. O pendente fica no estado do delivery e no
  relatório final, e é reapresentado no início da próxima invocação do land sobre a mesma entrega, antes
  da fase 4; cada invocação é uma rodada nova, também sem limite. Sem `VAULT_ROOT` o estado vive só na
  sessão (seção 6) e a invocação seguinte não enxerga o pendente: o relatório final diz isso.

**Preview em subagente, um por canal candidato.** O `reply` desta fase nunca roda na main
(`${FLUX_ROOT}/shared/context-budget.md`, Regra 2): cada chamada vai a um subagente, como o iterate da
fase 4 (`${FLUX_ROOT}/shared/fanout-discipline.md`). Para cada PR e grupo não vazio, e para **cada
canal** do diretório que tenha o intent do grupo, despachar um subagente que roda
`${FLUX_CMD}reply --preview "<string>"`, com a string do passo 9a do iterate (frase de `match` literal do
intent, nome do canal, URL completa da PR, revisores e, no `iterate-aguardando`, `abertos=<N>`). Os
previews são independentes e vão no mesmo bloco de Task calls. O pedido de review é achado pela URL da
PR, como manda `${FLUX_ROOT}/shared/slack-directory.md`, "Réplica na mensagem da PR".

A main passa a cada subagente o caminho do arquivo do preview daquele canal,
`<VAULT_ROOT>/.delivery/<slug>/preview-<pr>-<grupo>-<canal>.txt`, ao lado do estado da seção 6 (sem
`VAULT_ROOT`, `${TMPDIR:-/tmp}/flux-land-<slug>/preview-<pr>-<grupo>-<canal>.txt`, que vive só na
sessão). O subagente grava ali, sem reescrever, o texto exato que o `reply --preview` devolveu,
sobrescrevendo o de passada anterior. O prompt exige literalmente este retorno, e nada além dele:

```
- canal: <slug do canal>
- arquivo: <caminho onde o texto exato foi gravado>
- destino: <canal, thread do pedido, revisores>
```

ou, quando o `reply` não chegou ao preview, só `- sem-rascunho: <motivo>`. O texto viaja pelo arquivo,
não pelo retorno: o que a main imprime no GATE é lido do arquivo, e é o mesmo arquivo que o salvamento
confere. Canal em `sem-rascunho` não vira opção; com todos os canais em `sem-rascunho`, não há pergunta,
e o motivo vai ao relatório e ao board.

**Uma pergunta por rascunho, nunca agregada.** Com os previews em mãos, abrir um GATE
(`${FLUX_ROOT}/shared/hitl.md`, `GateSpec`; renderer conforme `${FLUX_ROOT}/shared/hitl.md`,
"Auto-resolução por tempo") por PR e por grupo, single-select, "Avisar {revisores} da #{PR} ({repo}) no
canal de PR?". **Antes de cada GATE, em todo harness**, imprimir no chat o preview de cada canal
candidato, lido do arquivo (destino, thread do pedido, revisores, texto exato): é o `snapshot` da
`GateSpec`. No Claude Code, preencher também o campo `preview` de cada opção de rascunhar com o preview
do canal dela:
- `Rascunhar aviso em <nome do canal>`, uma opção por canal com preview, na ordem do diretório (com um
  canal só, é a primeira e leva `(Recomendado)`; com mais de um, nenhuma é recomendada).
- `Agora não`.

GATEs em sequência estrita, uma question por GATE (`${FLUX_ROOT}/shared/hitl.md`, "Como perguntar"): o
seguinte só abre depois da resposta do anterior. A resposta de uma PR não decide a outra: recusa numa
não pula a pergunta da seguinte.

**Salvar em subagente.** Aceitar despacha um subagente que roda
`${FLUX_CMD}reply --auto --expect-preview <arquivo do canal escolhido> "<string do canal escolhido>"`. A
decisão foi tomada no GATE daqui, e o subagente leva a procuração de `${FLUX_ROOT}/shared/hitl.md`,
"Subagente não tem canal com o usuário": o `reply` salva sem novo gate, e só se o texto renderizado for
o do arquivo. O prompt exige como retorno exatamente uma das três linhas da variante `--auto` do
`${FLUX_CMD}reply`, e o land consome só elas: `salvo: <canal> <link do rascunho>`, `draft-pendente` ou
`sem-rascunho: <motivo>` (o desvio do preview aprovado chega como `sem-rascunho: preview mudou`).

**Um rascunho por canal.** Vale a regra de `${FLUX_ROOT}/shared/slack-directory.md`, "Uma PR por
pedido" (salva o primeiro, e o próximo espera o usuário enviar ou apagar o anterior). Nesta fase, isso
quer dizer: depois de um `salvo` num canal nesta passada, os avisos seguintes para o mesmo canal **não**
viram opção de rascunhar, porque já se sabe que voltariam `draft-pendente`. O canal sai das opções do
GATE seguinte; sem canal restante, o GATE não abre, os revisores daquele grupo ficam com
`pendente: "draft-pendente"`, e a main diz no chat quais PRs e revisores ficaram esperando qual canal.

**Registro.** Por revisor do grupo, em `prs[].slackNotified[<login>]`:
- `salvo` → `{grupo, abertos, round, recusado: false, pendente: null}`;
- `Agora não` → `recusado: true`, `pendente: null`;
- `draft-pendente` (do `reply`, ou do canal já usado nesta passada) e `sem-rascunho` (do preview ou do
  salvamento) → `pendente: "draft-pendente"` ou `pendente: "sem-rascunho"`, com o motivo no board, e o
  revisor reabre como em "Pendente reabre, sem limite".

A persistência de cada GATE segue `${FLUX_ROOT}/shared/hitl.md`, "Registrar antes e depois", no board da
entrega, pelo escritor único (seção 5). O estado do delivery é gravado também com `--once` (seção 6).

### 5. Board no vault (nota viva)

**Escritor único.** Com o watch ligado (default), o board é mantido por um **board-keeper** — subagente nomeado, criado junto com o board e retomado por `SendMessage` a cada tick com o delta. Ver a seção do board-keeper em `${FLUX_ROOT}/shared/fanout-discipline.md`: contrato do delta, retorno de uma linha, guardrails e fallback. O keeper é dono **só deste** board, e é ele que grava o delta que cada iterate filho devolve (o filho, com `--parent-board`, não escreve board). Com `--once`, não criar keeper.

**Resolver o board** conforme `${FLUX_ROOT}/shared/board-template.md`, "Resolver o board", **logo após a descoberta (fase 2), não no fim**: o desta sessão; senão o da entrega, pela chave própria `land:<IDs das issues>` (os boards achados pelo `pr:` ou `ticket:` de cada PR são de outros casos e entram em 🔗 Boards relacionados); senão um novo em `<VAULT_ROOT>/0-inbox/YYYY-MM-DD-HHMM-flux-land-<slug>.md`, **perfil multi-PR** (`type: flux-land`, `generator: "flux-land"`, painel com uma linha por PR). `--board <path>` pula a resolução e assume aquele board. Já na criação, escrever o painel e **anunciar o caminho no chat**. Frontmatter, seções, legendas e carimbo de data vivem no template, mais `issues: [...]` e `repos: [...]`.

**Específico do delivery (além do que o template define):**

- **Métricas por PR num tick:** GraphQL de `reviewThreads` trazendo `isResolved`, `comments(first:1){nodes{author{login} reactions(first:30){nodes{content user{login}}}}}`, agregado com `jq` (threads res/tot, 👍/👎 do flow filtrando a conta do `gh`, comentaristas por autor). Todo número do painel sai daqui ou do `gh pr checks` — nunca de estimativa; sem fonte, `n/d`.
- **Issue comments contam, e o `reviewThreads` não os traz.** Rode SEMPRE, junto, `gh api repos/<owner>/<repo>/issues/<n>/comments`, descarte ecos de bot (CI, sincronização de ticket, reviewer automático sem achado) e conte os de terceiros ainda sem réplica. O painel reporta os dois universos, `threads <res>/<tot> · comments <resp>/<acion>`, nunca só as threads. Uma PR com `12/12` threads e um comentário humano intocado **não está assentada**, e chamá-la de assentada é erro de fato no board. Isto já aconteceu (PR #238 do `technical-refining`, comentário do revisor parado dois dias enquanto o painel dizia 12/12).
- **Ao despachar o iterate de uma PR (fase 4), não diga ao subagente qual é o alvo da rodada.** Passe o estado observado como contexto, mas deixe a triagem com ele. Enunciar "as N threads abertas do bot são o alvo" faz o subagente parar exatamente ali e ignorar o que estiver fora daquela contagem — foi assim que o comentário do #238 passou batido.
- **Abaixo do painel, em prosa** (não tabelas novas): ordem de merge, grafo de bloqueio (`#B ⟵ bloqueada por #A` + motivo), contagem por repo, métricas agregadas, análise de segurança de subida (por PR, veredito da fase 3 com evidência `arquivo:linha`) e go/no-go corrente (ou `🏁 DONE`).
- **🔗 Boards relacionados**: um item por PR que já tem board de outro caso, com o wikilink dele; as rodadas desta entrega ficam na seção de cada PR, neste board.
- **Discrepância GitHub × board:** se uma PR `🔒 HITL` mergear sem o board ter registrado a validação humana, não apague o rastro — registre no veredito da linha e sinalize no Próximo Movimento como confirmação retroativa: o board não vê validações feitas fora do GitHub.

### 6. Watch consolidado (default; `--once` desliga)

**Estado do delivery** (multi-repo, fora do `.git` de um só repo):

`<VAULT_ROOT>/.delivery/<slug>.json`

```json
{
  "slug": "cpu4335-4262-4261",
  "issues": ["ENG-4335", "ENG-4262", "ENG-4261"],
  "board": "<VAULT_ROOT>/0-inbox/....md",
  "prs": [
    { "repo": "<ORG>/backoffice-bff", "number": 1054, "worktree": "...",
      "lastHeadSha": "", "lastCiConclusion": "null", "resolvedThreadIds": [], "iterateRounds": 0, "verdict": "safe-solo",
      "headRefName": "", "baseRefName": "main", "stackedOn": null, "retainedResolutionSha": null, "restackAttemptedAt": null, "restackBlockedBy": null, "abortedRewriteSha": null,
      "wasDraft": true, "reviewRequestedAt": null, "reviewRequestedChannel": null, "slackNotified": {} }
  ],
  "order": ["#1054", "#8057", "#1157"],
  "quietTicks": 0,
  "lastInvocationId": null,
  "startedAt": "<ISO>",
  "lastTickAt": "<ISO>"
}
```

O estado é gravado também com `--once`, quando há `VAULT_ROOT`. Sem `VAULT_ROOT`, ele vive só na sessão,
e o relatório final diz isso: um land seguinte não sabe, por exemplo, quem já foi avisado na fase 4c.

- **`slackNotified`**: `{"<login>": {"grupo": "enderecado|aguardando", "abertos": N, "round": N, "recusado": false, "pendente": null}}`,
  com `pendente` em `null`, `"draft-pendente"` ou `"sem-rascunho"`. É o schema do `slackNotified` do watch
  do `${FLUX_CMD}iterate`, mais o `pendente`. Só a fase 4c grava (regra lá); nasce `{}`.

Cada **tick**:
0. **Pendentes da fase 4c:** PR com revisor em `slackNotified` com `pendente` → rodar a 4c para ele antes do resto do tick, refazendo o preview e interrompendo o watch para as perguntas (exceção do `hitl.md`, "Modo watch"). Vale em todo tick, sem limite de tentativas (fase 4c, "Pendente reabre, sem limite").
1. **Re-descoberta** (seção 1, descoberta primária por conteúdo): rode de novo para cada ticket-id da entrega. Compare com `prs[]` do estado — qualquer PR nova (mergeada ou não) entra no painel, gera linha `descoberta` na Timeline e é anunciada no chat.
2. Para cada PR (incluindo recém-descobertas): mini-tick (estado da PR, CI agregado via `gh pr checks`,
   delta de threads via GraphQL `reviewThreads` filtrando `resolvedThreadIds`, **e delta de issue comments**
   via `gh api repos/<owner>/<repo>/issues/<n>/comments` filtrando os já respondidos — o `reviewThreads`
   não os retorna). Issue comment novo de terceiro dispara iterate igual a thread nova.

   **Quando CI estiver falhando:** identificar, pelo nome do check ou pelo log, se o step que falhou
   é um quality gate externo (SonarCloud/SonarQube). Se for, consultar a API conforme
   `${FLUX_ROOT}/shared/quality-gate-api.md` (Etapa 1: condições em `ERROR` com `metricKey`,
   `actualValue`, `errorThreshold`; Etapa 2 se a condição pedir detalhe). Registrar o diagnóstico
   no estado da PR (`ciFailReason`) para que o board e o go/no-go não digam apenas "CI vermelho",
   mas a condição exata: `CI vermelho: new_coverage 68.5% < 80% (3 arquivos sem cobertura)` ou
   `CI vermelho: new_vulnerabilities — githubactions:S8541 em .github/workflows/ci.yml:42`. Um
   go/no-go que diz "CI vermelho, causa desconhecida" quando a causa é consultável é um go/no-go
   pior do que precisa ser. Sem manifesto/token: degradação declarada por `quality-gate-api.md`,
   o go/no-go inclui o aviso e reporta CI vermelho com link do log.
2b. **Pilha defasada** (teste da seção 1 de `${FLUX_ROOT}/shared/stack-propagation.md`, aresta por
   aresta) → despachar o subagente de propagação daquela pilha (fase 4a) e **pular o passo 3** para as
   PRs dela neste tick. Um push num slice de baixo é o caso típico: o próximo tick já o propaga, sem
   esperar conflito nem thread. Com `--no-restack` (que vence `--restack` quando vêm juntas), nada é
   despachado: só o painel e o `hold`, que segura o `go` e não o iterate (fase 4). O mesmo vale sem despacho possível (`FLUX_CMD` `UNAVAILABLE` ou
   sem subagente): só reportar, como na fase 4a. **Guarda de tentativa**: aresta guardada por
   `restackAttemptedAt` não é redespachada (seção "Quando aplicar" do shared; como zerar, fase 4a). Enquanto a pilha estiver
   parada pela guarda, o passo 3 volta a rodar para as PRs dela: o `hold` da propagação segura o
   `go`, não o iterate. **Menos a PR `retida`**, que fica fora do passo 3 com o iterate suspenso
   (`retida (iterate suspenso)` no painel) até a propagação publicar ou a retenção ser descartada
   pela seção 5 do gate (sinal: o `HEAD` da worktree deixa de ser o `retainedResolutionSha`), e a PR com `abortedRewriteSha` nas mesmas condições (fase 4a, "Iterate
   suspenso"). Se o iterate de uma PR filha de aresta defasada leva `--no-rebase` ou roda o
   gate normal é a regra da seção 7 do shared ("Iterate de PR filha: quando leva `--no-rebase`"),
   com o bloqueio lido de `restackBlockedBy` no estado e o motivo no painel.
3. Se há delta de threads numa PR (fora das de iterate suspenso, passo 2b) → despachar **um subagente** para rodar `${FLUX_CMD}iterate <url> --auto --once --parent-board "<path deste board>"` só nela (fase 4: nunca inline, mesmo no watch, porque o tick é onde o custo se acumula tick após tick; numa PR filha de aresta defasada, o `--no-rebase` segue a seção 7 de `${FLUX_ROOT}/shared/stack-propagation.md`); atualizar `resolvedThreadIds`/`lastHeadSha` a partir do retorno curto e **incrementar `iterateRounds`** dessa PR.
3b. **Checar transição de draft** (compare `isDraft` atual com `wasDraft` salvo). Se alguma PR virou `ready for review` neste tick, dispare a pergunta do passo 4b (agrupando por ticket) antes de seguir. Atualize `wasDraft` para o valor atual de todas as PRs.
4. Se algum head/base mudou → recomputar ordem/regressão afetada (fases 2–3) só do que mudou.
5. Recomputar as métricas do painel e mandar o **delta do tick ao board-keeper** por `SendMessage` (contrato do delta em `fanout-discipline.md`); é ele que atualiza o **painel no topo do board** + próximo movimento + go/no-go. A main não relê o board nem o reescreve. **Rolar o carimbo de data em TODO tick** (mesmo tick sem mudança): frontmatter `updated:` e o `**Agora:**` do TL;DR, com a mesma leitura de `date`. Atualizar o estado (`lastTickAt`).
6. **Se este tick teve algo substantivo** (PR nova, PR mergeada, rodada fechada, conflito resolvido, mudança de CI relevante), acrescentar linha na **Timeline**, com o detalhe na seção da PR. Tick sem novidade não gera linha.
7. Reagendar com `ScheduleWakeup` (mesmo input do comando, sem um `--wake` anterior, mais
   `--wake <id>` com o `id` que o `land-invocation.sh` devolveu nesta passada; fase 4a), cadência pelo agregado:
   - Qualquer PR com **CI rodando** ou **rodada recém-fechada** → **270s**.
   - Todas verdes + zero threads (quiet) → **1200s**.
   - Propagação em pilha recém-publicada → **270s** (o CI das branches reescritas está rodando).
   - Nunca 300s. `reason` específico (ex.: `"delivery cpu4335: #1157 CI rodando, re-checo em 270s"`).

**Condições de saída (encerrar o watch):**
- Todas as PRs `MERGED`/`CLOSED`.
- **Assentou**: todas merge-ready (CI verde + zero threads + **`mergeable == MERGEABLE`** + veredito `safe`/`needs-order` resolvido) por **2 ticks** (`quietTicks >= 2`) → emitir **go/no-go final** com a ordem e encerrar.

> **Conflito com a base é `no-go` por PR, não detalhe de merge.** O `mergeable` já vem na descoberta (fase 1); uma PR `CONFLICTING` **não** é merge-ready, e o gate quem aplica é o `${FLUX_CMD}iterate` da fase 4 dentro do subagente daquela PR (passo 2b dele, protocolo em `${FLUX_ROOT}/shared/merge-conflict-gate.md`). O land não resolve conflito por conta própria; a única outra mão que reescreve branch da entrega é o subagente de propagação da fase 4a, e só para pilha defasada. O `${FLUX_CMD}iterate` despachado aqui roda sem `--no-rebase` (exceção: PR filha de aresta defasada, nas condições da seção 7 de `${FLUX_ROOT}/shared/stack-propagation.md`, "Iterate de PR filha: quando leva `--no-rebase`"), então a resolução mecânica sai publicada nas condições da seção 5 do shared, sem gate humano; o relato chega pelos campos `headShaAntes`/`headShaDepois`, `revListAntes`/`revListDepois`, `arquivosResolvidos` e `gates` do contrato da fase 4 e é gravado no board do land, que sempre existe (o Step 0 cai em `--board` ou cria o board no `pwd` quando não há `VAULT_ROOT`). O land lê esse retorno, marca a PR como `hold` no painel quando o gate ficou em modo degradado, e nunca emite `go` para PR conflitante. Numa entrega, isso é ainda mais crítico que numa PR só: a ordem de merge existe justamente porque mergear a #A muda a base da #B, então uma #B já conflitante tende a piorar a cada merge do lote.
- Limite de segurança: `>~6h` sem assentar → encerrar avisando (provável discussão humana/CI cronicamente vermelho).
- Usuário interrompe.

Em qualquer saída, **relatório final** no chat: ordem de merge recomendada, veredito por PR, PRs em `hold` (com motivo), threads humanas deixadas em `needs-discussion`, o range de commits pushados durante o watch, e os avisos da fase 4c que ficaram pendentes (`draft-pendente` ou `sem-rascunho`, com PR, canal e motivo). Pendente da 4c não segura o assentar: o go/no-go é das PRs, e o aviso sai no relatório.

---

## Convenções

- PT-BR com acentuação correta. Texto postado no GitHub (via iterate) segue as convenções do iterate (sem em-dash quando `NO_EMDASH == true`, markdown com backticks, etc.).
- O board é doc interno do vault; timeline em horário local.
- Verificação vem antes de tudo: nenhum veredito de regressão sem confirmação no código real. Vale igual dentro do watch.

## Bootstrap de specialists (repos sem suite local)

No **go/no-go final**, para cada repo da entrega, oferecer o que a lente faltante pedir. Uma oferta
por repo no máximo, e sempre depois do veredito: a entrega é o produto, a suite é consequência.

| estado do repo | oferta |
|---|---|
| **sem L2** (`ausente`) | criar a suite: `${FLUX_CMD}equip <repo> --agents-only`, seguindo `${FLUX_ROOT}/shared/bootstrap-specialists.md` |
| **L3 inalcançável por âncora** | o degrau aplicável da escada (`${FLUX_ROOT}/shared/review-agents.md`, 1b-bis) — o degrau, não um comando escolhido aqui: as condições são de lá |
| **`indice ausente` / `indice stale`** (`${FLUX_ROOT}/shared/agents-index.md`) | `${FLUX_CMD}map` |

O land não gera suite nem escreve espelho; ele descobre a falta e entrega a decisão ao verbo de
preparo, que é onde os gates de escrita na máquina do usuário vivem.

> **A oferta de L3 não é opcional quando a causa é a âncora.** Delivery é o elo que mais roda em modo
> workspace — é multi-repo por definição —, então é o que mais encontra L3 em disco e não invocável.
> Emitir go/no-go tendo revisado regressão sem a suite do repo, e sem sequer oferecer o conserto, é
> entregar um veredito mais fraco do que a máquina permitia.

A suite gerada é **L2, fora do repositório** revisado.

## Notas finais

- **Não mergeia**: o comando entrega tudo pronto e recomenda a ordem; o merge (e o deploy em prod) é decisão humana.
- Reuso: `/flux:iterate` (por PR, `--auto --once`, **sempre dentro de subagente** — ver fase 4 e `${FLUX_ROOT}/shared/context-budget.md`), specialists via `review-agents.md`, padrão de board do template compartilhado.
- Se `gh` não estiver autenticado, pedir `gh auth login` e abortar.
