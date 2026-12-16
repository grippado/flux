---
name: reply
description: "Orquestrador `flux:reply` — acompanha um CASO de trabalho no Slack embasado no codebase; prospecção em paralelo por repo, rascunho no Slack + board vivo no vault; segue o caso quando ele muda de canal; nunca posta sozinho. Global, resolve contexto leve via flux-context.json (VAULT_ROOT, VAULT_CTX, NO_EMDASH). Prospector e answerer vêm do manifesto; sem eles, cai em general-purpose. Com `slack_directory` no manifesto, resolve \"falar com fulano no canal X\" por alias, sem permalink."
user-invocable: true
---

# /flux:reply

Skill orquestradora para **acompanhar um caso de trabalho no Slack com embasamento de codebase**, despachada por verbo. Coleta a conversa, delega a colheita de fatos a prospectors (um por repo, em paralelo), delega a redação ao answerer, mantém um **board vivo** no vault Obsidian, e só age no Slack (salvar rascunho, reagir) após escolha explícita do usuário.

A ação recomendada é sempre **salvar como rascunho** (`slack_send_message_draft`), para o usuário revisar antes de enviar. **Nunca** envia mensagem de fato sozinho.

**A unidade de trabalho é o CASO, não a thread.** Uma discussão de trabalho raramente fica onde nasceu: sai do helpdesk, vira DM para validação, e volta como thread num canal de time com mais gente. Isso é normal, não excepcional. O board acompanha o caso por todas as superfícies (ver `## Casos multi-superfície`), em vez de deixar cada mudança de canal virar uma nota órfã.

**Formato do board:** `${FLUX_ROOT}/shared/board-template.md`, **perfil conversa** (`type: thread`). As seções, a legenda de ícones e a disciplina de carimbo de data vivem lá e não são repetidas aqui. Editar o formato = editar aquele arquivo.
**Resolução de contexto:** `${FLUX_ROOT}/shared/flux-context.md`
**Disciplina de fan-out (regra pétrea da família):** `${FLUX_ROOT}/shared/fanout-discipline.md`

## Banner de perfil — gabarito (copiar VERBATIM)

Todo output deste elo **abre** com o banner. Ele não é decoração: é o que impede uma execução
degradada de se passar por uma completa. O gabarito mora aqui, no corpo do elo, porque um gabarito
que só existe num shared não chega ao contexto na hora de emitir — e o que sai é um banner
improvisado, com campos inventados e sem o `nivel`.

Copiar com as cercas, trocando só o que está entre chaves. Regras dos campos e casos de degradação
em `${FLUX_ROOT}/shared/preflight.md`, Passo 5.

````
```
perfil: {nome do manifesto | generico}{ (ancora: alvo <path>)} · nivel: {FULL|REDUCED|THIN}
prospector: {agente} · answerer: {agente}
degradacoes: {soft ausentes e o que se perde com cada um | nenhuma}
carimbo: {harness} | flux:reply@{flux_version}
```
````

Este elo **não** resolve reviewer holístico (o trabalho de agente aqui é do prospector e do
answerer), então o campo `holistico:` **não entra no banner**. Declarar um agente que o elo não
resolveu nem verificou é o oposto do que o banner existe para fazer.

Abortagem segue o gabarito do "Formato da mensagem de abortagem" do preflight, também verbatim, e o
nome do elo na primeira linha usa `${FLUX_CMD}` já substituído (`/flux:reply` num harness,
`/flux-reply` em outro) — nunca `flux:` literal.

## Step 0-context: resolver perfil (leve)

Seguir o protocolo de `${FLUX_ROOT}/shared/flux-context.md`. Neste elo a **âncora é o `cwd`**: o alvo do
reply é um permalink do Slack ou um alias do `slack_directory`, e nenhum dos dois é âncora (o que conta
como âncora está na seção "Qual é a âncora" de `${FLUX_ROOT}/shared/flux-context.md`); o alias, além
disso, só resolve depois do manifesto, porque `SLACK_DIR` vem dele. Com a âncora no `cwd`,
procurar `flux-context.json` subindo a árvore a partir dela, na ordem da seção "O manifesto" de
`${FLUX_ROOT}/shared/flux-context.md` (em cada nível, `.claude/` antes de `.cursor/`; o nível mais fundo vence, qualquer que seja o diretório que o abriga). Extrair apenas:

- `VAULT_ROOT` = `vault_root` (onde persistir o board e o sidecar de watch)
- `VAULT_CTX` = `vault_context` (campo `context:` no frontmatter do board)
- `NO_EMDASH` = `no_emdash` (regra de travessão em textos externos)
- `REPOS` = `repos` (repos conhecidos do contexto, para resolver checkouts locais)
- `WORKSPACE_ROOT` = `workspace_root`; sem o campo, o pai do diretório (`.claude/` ou `.cursor/`) onde o manifesto foi encontrado; sem manifesto: `pwd`
- `PROSPECTOR` = `slack_prospector` do manifesto; sem o campo: `general-purpose`
- `ANSWERER` = `slack_answerer` do manifesto; sem o campo: `general-purpose`
- `MCP_SLACK` = `mcp.slack` do manifesto; sem o campo: descobrir a capacidade na sessão (ver "Validar ambiente")
- `SLACK_DIR` = `slack_directory` do manifesto, resolvido relativo ao diretório do manifesto (ou `~/`); sem o campo, arquivo ausente ou JSON inválido: sem diretório. Formato e regra em `${FLUX_ROOT}/shared/slack-directory.md`

> **Nota:** `slack_prospector` e `slack_answerer` são campos **opcionais** do manifesto. Declará-los é
> o que troca o `general-purpose` genérico por agentes que conhecem os repos e o tom do time, e é a
> diferença entre uma réplica correta e uma réplica boa. Sem eles o comando roda, com prospecção mais
> rasa: declarar a perda no banner de perfil.
>
> `slack_directory` também é **opcional**. Sem ele o alvo continua exigindo permalink; quando o pedido
> trazia alias, declarar o token `alias sem diretorio` em `degradacoes:` (tabela do preflight), em vez
> de tentar achar `user_id` ou `channel_id` por busca de nome.

Sem manifesto: `VAULT_ROOT` = não persiste por default (só imprime o board no chat); `VAULT_CTX` = `generic`; `NO_EMDASH` = `false`; `PROSPECTOR`/`ANSWERER` = `general-purpose`.

## Verbos

| Verbo | Aliases | Semântica | Saída |
|-------|---------|-----------|-------|
| `responder` | `draft`, `reply` | Núcleo. Lê a conversa, colhe dados, redige resposta embasada, julga (carimbo de veredito), cria/atualiza o board, oferece rascunho. Depois fica vigiando (watch default), salvo `--once`. | board em `<VAULT_ROOT>/0-inbox/` + rascunho Slack |
| `acompanhar` | `watch` | Igual ao `responder`, forma explícita do modo watch (fica de olho nas superfícies do caso; novidades realimentam o board). | mesmo board, cresce por rodada |
| `mudou` | `migrou`, `move` | **Migração explícita de contexto.** O o usuário informa que o caso continua em outro lugar. Registra a superfície nova no board existente (sem criar board novo), lê o que já rolou lá, reconcilia o que foi levado contra o dossiê, e segue o pipeline normal a partir da superfície nova. | mesmo board + nova superfície |

`resumir` e `reagir` são fase 2 (reusam a mesma infra) — não implementados aqui.

## Step 1 — Resolução de verbo, flags e alvo (sempre primeiro)

Parse de `"$@"` num loop bash:

```bash
VERB=""; WATCH=true; ONCE=false; AUTO=false; PREVIEW=false; EXPECT_PREVIEW=""; BOARD=""
TARGETS=()                                   # pode haver MAIS DE UM permalink (ver Casos multi-superfície)
expect_board=false; expect_preview=false
for arg in "$@"; do
  if $expect_board; then BOARD="$arg"; expect_board=false; continue; fi
  if $expect_preview; then
    case "$arg" in ""|--*) printf "%s\n" "sem-rascunho: preview ilegivel"; exit 1 ;; esac
    EXPECT_PREVIEW="$arg"; expect_preview=false; continue
  fi
  case "$arg" in
    responder|draft|reply)          VERB="responder" ;;
    acompanhar|watch)               VERB="acompanhar" ;;
    mudou|migrou|move)              VERB="mudou" ;;
    --once|--no-watch)              ONCE=true ;;
    --auto)                         AUTO=true ;;
    --preview)                      PREVIEW=true ;;
    --expect-preview)               expect_preview=true ;;
    --board)                        expect_board=true ;;
    https://*.slack.com/archives/*) TARGETS+=("$arg") ;;
  esac
done
$expect_preview && { printf "%s\n" "sem-rascunho: preview ilegivel"; exit 1; }
# sem verbo + target Slack => responder (backward-compat)
[ -z "$VERB" ] && [ ${#TARGETS[@]} -gt 0 ] && VERB="responder"
# 2+ permalinks sem verbo explícito => o caso mudou de lugar
[ ${#TARGETS[@]} -gt 1 ] && [ "$VERB" = "responder" ] && VERB="mudou"
# acompanhar é a forma explícita do watch; --once desliga em qualquer verbo
[ "$ONCE" = true ] && WATCH=false
[ "$PREVIEW" = true ] && AUTO=false && EXPECT_PREVIEW=""
TARGET="${TARGETS[-1]}"                      # a superfície ATUAL é sempre a última informada
```

- Se não há permalink Slack válido em `TARGETS`, tentar **alvo por alias** (próxima subseção) quando há `SLACK_DIR` e o pedido cita pessoa ou canal. Só se isso também não resolver, **abortar** com mensagem pedindo o link (`${FLUX_CMD}reply responder <permalink>`).
- **A superfície atual é a ÚLTIMA da lista.** Quando o usuário passa dois links ("era nessa thread, agora o papo tá aqui"), o primeiro é histórico e o último é onde a conversa está viva agora.
- `--board <path>` assume um board existente em vez de procurar/criar. Atalho para quando o usuário já sabe qual é.
- `--expect-preview <arquivo>` só vale junto de `--auto`, na variante `--auto` do caminho rápido (passo 9); sem `--auto`, é ignorado e o menu de sempre vale. `--preview` com `--auto`: o `--preview` tem precedência (a linha que zera `AUTO` acima), só há preview e nada é salvo.
- **Watch é DEFAULT-ON**: depois da 1ª passada, o comando fica vigiando o caso até assentar. `--once` (alias `--no-watch`) faz uma passada só. **Exceção:** alvo por alias (próxima subseção) começa com o watch desligado.
- **Linguagem natural conta como sinal de migração.** Se o pedido do usuário descreve movimento ("moveram pra cá", "o papo continuou em", "mandei por DM e ele respondeu em", "agora tá no canal X"), tratar como `mudou` mesmo sem o verbo literal. Ele não vai lembrar de digitar o verbo; o comando é que tem que reconhecer a situação.

### Alvo por alias (sem permalink)

Pedido como "falar com o fulano no canal X", sem link. Com `SLACK_DIR`, resolver pelo contrato de
`${FLUX_ROOT}/shared/slack-directory.md` e **pular** o parse de permalink abaixo:

- `CHANNEL_ID` = `channel_id` do canal ou grupo, ou o `user_id` da pessoa quando o pedido é só "com
  fulano" (DM). `KIND` vem da **entrada resolvida** (`channel` ou `dm`), não do prefixo do id.
- `THREAD_TS` = vazio e `MSG_TS` = vazio: não há mensagem de origem, a leitura é `slack_read_channel`.
- `MENTIONS` = o `{mentions}` do contrato do diretório (pessoas e grupos de usuários citados, ou as
  `default_mentions` do canal). O answerer as recebe e as renderiza.
- `{requester}` (só em intent com `in_thread_of_pr_post`) = o `{requester}` do contrato do diretório
  (`${FLUX_ROOT}/shared/slack-directory.md`): `<@user_id>` do autor da mensagem do pedido. Autor sem `user_id`
  (bot ou app) ou que o MCP identifica como o próprio usuário: `AskUserQuestion`, campo livre aceito. Passa
  pela varredura Slack-safe como qualquer menção. O veredito `approved` vem da review da mesma sessão; fora
  dela, o gate de status segue sem opção recomendada.
- `{pr_author}` (só em intent que o usa) = o do contrato do diretório: `<@user_id>` da entrada de `people` cujo
  `github` é o `author.login` da PR resolvida; sem entrada, `AskUserQuestion`, campo livre aceito.
- `{open_comments}` (só em intent que o usa) = o do contrato do diretório, lido do token `abertos=<N>` do pedido;
  sem o token, ou com `0`, `AskUserQuestion`. Esse token não é nome de pessoa nem alias: sai do texto antes da
  resolução de alias e de menção.
- `own_post_only`: achada a mensagem do pedido, se o autor dela não é o próprio usuário (o id que o MCP de Slack
  informa como o usuário autenticado), o atalho termina **sem rascunho e sem GATE de mensagem nova**, dizendo que
  o pedido de review da PR foi postado por outra pessoa. Id do usuário indisponível: `AskUserQuestion`.
- O pedido do usuário é a **intenção** do rascunho. Passá-la ao prospector e ao answerer como
  `INTENT`: aqui o rascunho abre uma mensagem nova, não responde a uma.
- Ambiguidade, dois canais e termo sem acerto seguem os gates do contrato.
- `PURPOSE_CANAL` e `rules` do canal, quando houver, vão ao answerer.
- Pedido que casa um `intent` do canal: **caminho rápido do contrato** (`${FLUX_ROOT}/shared/slack-directory.md`,
  "Direção do canal e intents rápidos"). Ele **força `WATCH=false`** (`ONCE=true`) depois do parse acima,
  mesmo que o watch tenha ficado ligado por default, e usa o menu "Caminho rápido" do passo 9.
- Ao procurar board existente por superfície, tentar também o `dm_channel_id` da entrada.
- **Watch desligado por default em alvo por alias** (`WATCH=false`, `ONCE=true`), no caminho rápido ou fora dele, salvo o verbo `acompanhar` explícito. Sem thread nem mensagem de origem, a superfície do watch seria o canal ou a DM inteira, e o auto-save de rascunho valeria para qualquer mensagem nova de terceiros ali.
- Fora o caminho rápido, nada muda no resto do pipeline, e o rascunho continua só salvo como rascunho.

Permalink de mensagem cujo `channel_id` consta no diretório, com pedido que casa um intent do canal
marcado `in_thread_of_target`: caminho rápido com `THREAD_TS` do permalink, e o rascunho sai como
réplica nessa thread (contrato em `${FLUX_ROOT}/shared/slack-directory.md`). Também **força
`WATCH=false`**: o default de watch ligado não vale no caminho rápido, por alias ou por permalink.

Quando o usuário passa um permalink de pessoa ou canal que o diretório não tem, oferecer a linha pronta
para ele colar. Nunca gravar no diretório.

### Resolver o permalink → `channel_id` + `thread_ts`

Formato Slack: `https://<workspace>.slack.com/archives/<CHANNEL_ID>[/p<DIGITS>][?thread_ts=<TS>&cid=<CHANNEL_ID>]`.

```bash
CHANNEL_ID=$(echo "$TARGET" | sed -E 's#.*/archives/([^/?]+).*#\1#')
PTS=$(echo "$TARGET" | sed -nE 's#.*/p([0-9]+).*#\1#p')
if [ -n "$PTS" ]; then
  MSG_TS="${PTS:0:${#PTS}-6}.${PTS: -6}"                    # insere o ponto 6 casas da direita
  THREAD_TS=$(echo "$TARGET" | sed -nE 's#.*[?&]thread_ts=([0-9.]+).*#\1#p')
  [ -z "$THREAD_TS" ] && THREAD_TS="$MSG_TS"                # sem thread_ts na query => a msg apontada é a raiz
  KIND=$([ "${CHANNEL_ID:0:1}" = "D" ] && echo dm || echo thread)
else
  MSG_TS=""; THREAD_TS=""                                   # link de canal/DM inteiro, sem mensagem específica
  KIND=$([ "${CHANNEL_ID:0:1}" = "D" ] && echo dm || echo channel)
fi
```

- Se a query tem `thread_ts=`, esse é o ts da **raiz** da thread (a mensagem apontada é uma réplica); senão, o `p`-ts é a própria raiz.
- **Link sem `/p<ts>` é legítimo e comum** (é o que o Slack dá ao copiar link de uma DM ou de um canal). Nesse caso não há thread: a leitura é `slack_read_channel`, não `slack_read_thread`, e `thread_ts` fica `null` no `surfaces:` do board. Não abortar por falta de `p`-ts.
- `channel_id` que começa com `D` é DM; `C` é canal. Isso define `kind` no `surfaces:` e decide a ferramenta de leitura.

### Validar ambiente

Confirmar que as MCP tools do Slack estão disponíveis, no prefixo `${MCP_SLACK}` resolvido do manifesto (campo `mcp.slack` — ver `${FLUX_ROOT}/shared/flux-context.md`). Sem o campo, procurar na sessão um servidor que ofereça as capacidades de Slack; achando mais de um, abrir um GATE (`${FLUX_ROOT}/shared/hitl.md`) perguntando qual usar, em vez de escolher.

Sem canal de Slack nenhum, **abortar** sem gravar nada, dizendo qual prefixo foi procurado e que este elo depende de um MCP de Slack ativo na sessão. Os nomes de tool citados adiante (`slack_send_message_draft`, `slack_add_reaction`, `slack_get_reactions`) são os do servidor de referência: num servidor diferente, usar as tools equivalentes do prefixo resolvido.

## Out of scope (NUNCA faça sem escolha explícita)

- **Nunca** `slack_send_message` (enviar de fato na thread). A ação de enviar é sempre do usuário, no Slack, revisando o rascunho.
- **Nunca** `slack_add_reaction` fora da opção escolhida no menu final (passo 9) ou, no caminho rápido, no gate de status que vem depois do rascunho. Reagir é efeito externo visível.
- Salvar rascunho (`slack_send_message_draft`) é a **única** ação com efeito no Slack que pode ser automática — e só no modo watch em background (é privado, reversível, não notifica ninguém). Na passada interativa, mesmo o rascunho passa pelo menu. Única outra exceção: a variante `--auto` do caminho rápido (passo 9a do `flux:iterate`, ou, com `--expect-preview`, fase 4c do `flux:land` depois do GATE aceito lá), que salva só como rascunho, sem gate.
- Não escrever em lugar nenhum exceto: o board no vault (`<VAULT_ROOT>/0-inbox/`), o sidecar de estado do watch (`<VAULT_ROOT>/.slack-watch/`), e o rascunho no Slack quando autorizado. O chamador de `--preview` pode gravar o texto renderizado no arquivo temporário explícito da fase 4c.
- Falha graciosa: se um subagent retornar erro/output malformado, **abortar e não gravar board parcial**.

## Casos multi-superfície (migração de contexto)

Um caso vive em N superfícies ao longo do tempo. O board é do **caso**; `surfaces:` no frontmatter é a lista delas.

### Resolver o board antes de criar (SEMPRE)

Resolver conforme `${FLUX_ROOT}/shared/board-template.md`, "Resolver o board": o board desta sessão;
senão o do caso, por **qualquer** superfície (`case_key` `slack:<channel_id>/<thread_ts>`, ou as
`surfaces[]` de board antigo), por qualquer permalink que o usuário passou, ou pela thread que a
conversa cita explicitamente (`Forwarded message from`, permalink no texto); senão um board novo.
Dois candidatos: GATE (`${FLUX_ROOT}/shared/hitl.md`), nunca chute.

### Registrar a superfície nova

Ao entrar numa superfície que ainda não está no board:

1. **Ler o que já rolou lá** (`slack_read_thread` se há `thread_ts`; `slack_read_channel` se é DM/canal), incluindo as mensagens anteriores à entrada do usuário — o contexto que os outros já construíram importa.
2. **Resolver os interlocutores novos** (`slack_read_user_profile`), inclusive cargo/título: saber que quem entrou é EM, designer ou PM muda o que a resposta precisa endereçar.
3. **Acrescentar a entrada em `surfaces:`** e a linha no 🧭 Rastro do caso, com o motivo da mudança.
4. **Marcar a superfície anterior** como `migrada` (nada pendente lá) ou `parada` (ficou pendência aberta). Pendência que ficou para trás continua no painel, apontando a superfície velha.
5. **Reconciliar o que foi levado contra o dossiê** (passo obrigatório, ver abaixo).

### Reconciliação do encaminhamento (o passo que justifica tudo)

Quando alguém escala a conversa, quase sempre **encurta** o que o usuário escreveu: corta números, ressalvas, riscos. O resultado é um time novo decidindo com menos informação do que o board tem, sem ninguém perceber.

Então, ao registrar superfície nova, **comparar item a item** o que chegou lá contra os 🔬 Achados e o painel:

- O que **não** atravessou e é material (ressalva de escopo, risco, número, achado de segurança) vira **pendência no painel** ou item do 🎯 Próximo Movimento, marcado como "não chegou ao time novo".
- Se o corte muda a decisão que o time novo vai tomar, isso é `🔒 BLOQUEIA`, não `⚪ INFORMATIVA`.
- Registrar linha na Timeline, tipo `migração`, dizendo o que foi levado e o que ficou de fora.

### Rascunhos órfãos

Um draft salvo numa superfície que virou `migrada`/`parada` **precisa ser reavaliado**: ou continua válido, ou virou `⚠️ INVALIDADO`. Isso vai para a seção ✍️ Rascunhos e para o Próximo Movimento. Draft errado parado nos drafts do usuário é armadilha esperando o dia em que ele apertar enviar sem reler.

## Pipeline `responder` / `acompanhar` / `mudou`

### 2. Ler a conversa e resolver interlocutores

Na superfície atual (`CHANNEL_ID` + `THREAD_TS` resolvidos no passo 1):

```
# há thread_ts  → slack_read_thread(channel_id=CHANNEL_ID, message_ts=THREAD_TS)   # raiz + réplicas
# não há        → slack_read_channel(channel_id=CHANNEL_ID, limit=N)               # DM ou canal
slack_get_reactions(...)  na mensagem-alvo                                          # reações já existentes
```

**Atenção ao ler thread em canal:** uma mensagem postada num canal frequentemente recebe respostas **no canal**, não na thread dela. Se `slack_read_thread` voltar sem réplicas, ler também o canal em volta (`slack_read_channel` com `oldest` no ts da mensagem) antes de concluir que ninguém respondeu. Concluir "sem resposta" quando havia resposta no canal é erro de fato no board.

Para cada autor distinto, resolver nome + `user_id` (`slack_search_users` / `slack_read_user_profile`) — necessário para as menções `<@ID>` do rascunho e para o campo `participants` do board. Resolver também **cargo/título** dos interlocutores novos. Guardar o handle do canal (`#nome`) para o menu e o frontmatter.

Se o verbo é `mudou` (ou a superfície é nova), executar aqui a rotina de `## Casos multi-superfície`.

### 3. Extrair repos, tickets e claims

Do texto da thread, extrair:
- **Repos citados** — casar contra a lista de `REPOS` do contexto resolvido (ou contra repos detectados localmente em `WORKSPACE_ROOT` se sem manifesto).
- **PRs / tickets** — regex `#\d+` e `\b[A-Z]{2,10}-\d+\b` (ex.: `ENG-4122`).
- **Claims** — as afirmações que pedem embasamento de código.
- **`PERGUNTAS_ABERTAS`** — as perguntas e dúvidas dirigidas a quem responde, deixadas pelo interlocutor na mensagem que motivou esta rodada, **verbatim** ("Não sei se entendo isso aqui", "Tem alguma sugestão de como fazer?"). Cada uma exige resposta própria no rascunho. Pergunta retórica ou já respondida na thread não entra.

Mapear cada repo → checkout `<WORKSPACE_ROOT>/<repo-slug>` (confirmar com `ls`). Repo sem checkout local vira alvo cross-repo → LACUNA (o answerer degrada com tom assertivo + hedge, decisão do usuário).

Para cada PR/ticket extraído, **derivar e guardar a URL canônica** — ela é obrigatória no rascunho (ver `## Convenção de citações`).

### 3a. Convenção de citações (PADRÃO de escrita de rascunho)

Toda referência a **PR** (`#NNNN`), a **issue do Linear** (`ABC-NNNN`) e a **código** (`arquivo:linha`) no rascunho Slack **DEVE** virar hyperlink mrkdwn `<url|texto>`, nunca texto cru. O texto visível permanece a citação curta (`#1077`, `ENG-4308`, `validateUploadFiles/index.ts:62`); só o alvo do link é a URL. Aplicar em **todas** as ocorrências, inclusive repetidas.

Derivação da URL canônica:
- **PR** `#NNNN` → `https://github.com/<ORG>/<repo>/pull/NNNN`, onde `<repo>` é o repo ao qual a PR pertence (inferido do contexto; se ambíguo, resolver antes de linkar).
- **Issue Linear** `ABC-NNNN` → URL Linear canônica da issue.
- **Código** `arquivo:linha` → permalink de blob no SHA, conforme a seção "Disciplina de links / O caso do código" do `${FLUX_ROOT}/shared/board-template.md`, que é a fonte da regra e não é reescrita aqui. Em resumo operacional: resolver `CODE_SHA` uma vez (`git rev-parse origin/main` no checkout, ou o `head_sha` quando o alvo é uma PR), montar `https://github.com/<ORG>/<repo>/blob/<CODE_SHA>/<path>#L<n>` (range `#L<a>-L<b>`), e **conferir a linha contra aquele SHA** (`git show <CODE_SHA>:<path>`), nunca contra o working tree.

Se a URL não puder ser resolvida com confiança, manter o texto cru **e** registrar como incerteza no board (seção 🔬 Achados).

> **Por que código ganhou parágrafo próprio.** PR e ticket são visivelmente incompletos quando não
> linkados: `#8470` sem link é obviamente um número solto. Já `` `index.ts:145` `` **parece pronto** —
> tem o formato de uma referência exata e atravessa a revisão final sem disparar nada. Só que o
> destinatário no Slack quase nunca tem o checkout aberto, e frequentemente nem tem o repo, então a
> citação nua transfere para ele o trabalho de encontrar o que você já tinha na mão. É o deslize mais
> repetido deste elo, e é por isso que ele virou item de verificação (passo 8a) em vez de ficar só
> escrito aqui.

### 4. Fan-out: colher fatos de codebase (paralelo)

**Antes de disparar, consultar o dossiê.** Se o board já existe, ler a seção 🔬 Achados de codebase e **descontar dos claims** o que já está verificado. Reprospectar fato já ancorado (`arquivo:linha`) é desperdício de tempo e de contexto, e ainda arrisca produzir uma segunda versão divergente do mesmo achado. O que sobra depois do desconto é o escopo real desta rodada.

Um investigador **por repo com checkout**, disparados **em paralelo** via Task tool:

- **Se o repo tem suite nativa de agents** no ambiente (`<SPECIALISTS_ROOT>` resolvido para o repo existir): delegar ao `repo-owner` do repo, passando os claims daquele repo como escopo.
- **Senão**: usar `subagent_type: <PROSPECTOR>`, passando `{repo-slug, checkout, claims}`.

**Passar ao investigador o que já é sabido**, marcado como base a não re-verificar. Isso muda a qualidade do retorno: o prospector gasta o esforço na fronteira do desconhecido, não reconfirmando o que já está no board.

Cada investigador retorna `ACHADOS` (claim → `confirma|refuta|parcial|sem-evidência` + `arquivo:linha`/PR#) + `LACUNAS`. **Pedir no prompt o SHA que ele leu** (`git rev-parse` do que foi de fato lido): sem ele a main não monta permalink e cai em citação nua no passo 8a. Repos sem checkout não disparam agent: entram direto como LACUNA.

**Achado novo que contradiz achado antigo:** não sobrescrever em silêncio. O antigo vai para `~~riscado~~` com o motivo e a rodada da queda; o novo entra vivo. Se o achado derrubado sustentava um rascunho já salvo, esse rascunho vira `⚠️ INVALIDADO` (ver `## Casos multi-superfície`).

### 5. Fan-in: redigir + julgar

Delegar ao `<ANSWERER>` (um só) via Task tool, passando:
- A thread na íntegra (mensagens + autores + ts).
- Os `ACHADOS` de todos os investigadores.
- Os perfis dos interlocutores (nomes + `user_id`).
- Quando o alvo veio de alias: `INTENT`, `MENTIONS` e `PURPOSE_CANAL` (Step 1, "Alvo por alias").
- As reações existentes na mensagem-alvo.
- Contexto: canal, se a raiz é do próprio usuário, e qual mensagem motivou esta rodada.
- `PERGUNTAS_ABERTAS` (passo 3), com a regra de formato inteira, que é a única definição dela neste elo: cada pergunta sai como `> pergunta`, verbatim (pergunta de várias linhas leva `>` em cada linha), seguida da resposta, que **começa respondendo** e fica em 1 a 3 frases, com o embasamento e o contexto depois. Sem inventário de achados que ninguém pediu. Com `PERGUNTAS_ABERTAS` não vazia, o `JULGAMENTO` esperado é `responder`. Sem pergunta aberta, o rascunho segue o formato normal.

Passar também, quando o board já existe: as **pendências em aberto** do painel (para o rascunho não repetir pergunta já feita nem ignorar pergunta que ficou sem resposta) e o **dossiê acumulado** (para o rascunho poder citar fato de rodada anterior sem reprospecção).

O answerer retorna `JULGAMENTO` (`responder|reagir|nada` + emoji se `reagir`), `RASCUNHO` (Slack-safe), `PONTO_DE_ATENCAO` e `ATA` (a matéria-prima da Timeline e do delta do painel). Guardar como `ANSWER`.

### 6. Carimbo de veredito

Carimbar uma vez, no chat, o veredito de 1 linha e fazer o sanity-check do corte `responder/reagir/nada`. É a voz de fechamento; não duplica a lógica (que já vive no answerer), só confirma e dá o tom.

### 7. Criar / atualizar o board

Resolver o board conforme `## Casos multi-superfície` (procurar antes de criar). Path e naming em `## Board no vault`.

- **Caso novo**: criar o arquivo já com o painel montado (mesmo que várias pendências comecem `🟡 ABERTA`) e **anunciar o caminho no chat**. O board nasce cedo, não no fim.
- **Caso existente**: atualizar **as seções afetadas** — painel (delta de pendências), 🧭 Rastro (se houve migração), 🔬 Achados (fatos novos + riscados), ✍️ Rascunhos, Timeline (append), TL;DR e Próximo movimento (reescritos, não anexados), e `provenance.runs` quando a sessão é nova no caso. Nunca criar arquivo novo para um caso que já tem board.
- **Todo tick rola o carimbo de data** (frontmatter `updated:` e TL;DR), mesmo tick sem novidade.

Usar Write/Edit. Se `ANSWER` veio malformado, abortar sem gravar.

**Escritor único no watch.** Com o watch ligado, o board é mantido por um **board-keeper** (se a sessão já tem um keeper vivo neste board, retomá-lo por `SendMessage` em vez de criar outro; subagente nomeado, criado junto com o board e retomado por `SendMessage` a cada tick com o delta) — contrato em `${FLUX_ROOT}/shared/fanout-discipline.md`. Assim o `board-template.md` e o `CLAUDE.md` do vault nunca entram no contexto principal, e a main nunca relê o board. Com `--once`, não criar keeper: é uma escrita só, a main grava direto.

### 8. Resposta minimalista no chat

Depois de gravar:

```
Board em {caminho-completo}.

Veredito: {responder|reagir|nada} — {1 frase do racional}.
{se houve migração: linha dizendo o que NÃO atravessou para a superfície nova}
```

Não repetir o rascunho inteiro no chat. O board é a fonte de verdade. Em seguida, ir ao passo 9 (passada interativa) ou entrar no watch (tick de background).

### 8a. Verificação de citações (mecânica, antes de qualquer draft)

**Antes** de oferecer o menu do passo 9 (e, no watch, antes de auto-salvar o draft), varrer o texto do
rascunho e conferir, uma a uma, que **nenhuma** destas formas aparece fora de um hyperlink:

- `` `<algo>.<ext>:<numero>` `` — citação de código nua.
- `` `#<numero>` `` ou `#<numero>` solto — PR nua.
- `\b[A-Z]{2,10}-\d+\b` fora de link — ticket nu.

Achou alguma: **resolver o link e reescrever antes de salvar**. Não resolveu (repo sem checkout, SHA
indisponível): tirar os backticks de citação daquele trecho, dizer em uma frase por que não há link, e
registrar a lacuna nos 🔬 Achados. Um rascunho não vai para o Slack com citação nua silenciosa.

Esta verificação é da main e não vai para subagente: quem escreveu o texto é quem sabe o que cada
citação estava tentando provar.

**Também conferir as perguntas abertas.** Cada item de `PERGUNTAS_ABERTAS` tem que estar no rascunho no formato definido no passo 5. Rascunho com pergunta aberta que virou lista genérica de pontos é o defeito que esta checagem existe para pegar. Falhou (pergunta sem citação, sem resposta clara, ou `JULGAMENTO` diferente de `responder` com a lista não vazia, caso em que nem há rascunho para varrer): volta ao answerer **uma vez**, com a pergunta que faltou nomeada. Falhou de novo: não insistir. O rascunho segue marcado, cada pergunta sem resposta vira pendência `🟡 ABERTA` no painel do board, nomeada, e o relatório do chat declara isso. No watch vale o mesmo, antes de auto-salvar o draft.

### 9. Menu de ação (GATE — `${FLUX_ROOT}/shared/hitl.md` —, só na passada interativa)

Single-select, recomendada na posição 1, **condicionada ao `JULGAMENTO`**. Nunca agir sem escolha positiva (a variante `--auto` do caminho rápido é a única exceção).

O renderer dos menus deste passo, nos dois caminhos e no segundo GATE de status, segue `${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo". A variante `--auto` é exceção declarada em `${FLUX_ROOT}/shared/hitl.md`, não auto-resolução do harness: sem `--expect-preview` (passo 9a do iterate), a do "Modo watch"; com ele (fase 4c do land), a procuração da tabela de "Subagente não tem canal com o usuário".

**Preview antes de gravar (vale para as opções 1 e 2, nos dois caminhos, e para as que herdam o fluxo de responder, como `Rascunhar resposta mesmo assim` e `Forçar rascunho de resposta`).** Antes de abrir o GATE, imprimir no
chat o que será gravado, num bloco: o destino (`#canal` ou DM com a pessoa, e `réplica na thread de <autor>,
<data e hora>` quando houver `THREAD_TS`) e o **texto exato**, depois de todas as varreduras. É o próprio
argumento de `slack_send_message_draft`: o que o usuário lê é o que vai para o draft. Abaixo do texto, a linha
da assinatura que a opção 2 acrescenta (`## Assinatura do rascunho`), para que a revisão cubra as duas
opções. No Claude Code, preencher também o campo `preview` das opções 1 e 2 do `AskUserQuestion` (a 2 com a
assinatura). Nada é salvo antes da escolha. Pedido de ajuste ao ver o preview volta à redação e mostra um novo
preview, em vez de salvar. Se algo mudar depois de aprovado (`THREAD_TS`, menção), mostrar de novo antes de
gravar. Vale só para a passada interativa: o auto-save do watch em background continua indo para o board.

**`JULGAMENTO = responder`** — "Rascunho pronto para a thread em `#{canal}`. O que fazer?":
1. `💬 Salvar como rascunho no Slack (Recomendado)` — `slack_send_message_draft(channel_id, texto, thread_ts=THREAD_TS)`. Fica nos drafts do usuário para revisar e enviar. **Nunca** `slack_send_message`.
2. `Salvar rascunho assinado` — igual à 1, com a assinatura da `## Assinatura do rascunho` no fim, para divulgação da família.
3. `Só documentar (não rascunhar agora)` — o board já está atualizado, encerra.
4. `Reagir com emoji em vez de responder` — mostra emoji sugerido, confirma, `slack_add_reaction`.
5. `Não fazer nada`.

**Caminho rápido (intent do diretório)** — não há `JULGAMENTO` nem board, mas valem **as mesmas regras de
escrita e o mesmo gate** do caminho normal. Este caminho, por alias ou por permalink, roda com
`WATCH=false`: a exceção do watch em background (auto-save sem menu) **não** vale aqui, salvo a variante `--auto` abaixo. Nada é salvo nem
reagido sem escolha positiva do usuário.

*Antes do menu*, a main varre o texto **final**, com todos os placeholders já preenchidos, e esta varredura é
dela, não de subagente:
1. **Dados externos escapados:** `{pr_title}`, `{repo}` e o rótulo de `{pr_title_link}` vêm do GitHub; `&`, `<` e
   `>` viram `&amp;`, `&lt;` e `&gt;` antes de entrar no texto, o que também neutraliza `<!channel>`, `<!here>`
   e `<!everyone>` num título. No rótulo do link, `|` vira `¦`, para não quebrar `<url|rótulo>`.
2. **Convenção de citações (3a) e verificação (8a)** sobre o texto final: `{pr_title_link}` e `{pr_link}` já
   saem como hyperlink; qualquer outra citação de PR, issue ou código, inclusive a que vier dentro de um
   `{pr_title}` solto (título como "ENG-4308: ..." ou "fix #123"), passa pela 8a e não pode ficar nua
   fora de link.
3. **Regra Slack-safe** (seção "Regra Slack-safe" abaixo, a mesma do caminho normal, com `<!subteam^ID>` além do `<@ID>`).
4. **`NO_EMDASH`:** travessão no texto vira vírgula ou dois-pontos.
5. **Sem lacuna:** placeholder sem valor, PR não resolvida ou status indeterminado viram **pergunta ao
   usuário** (`AskUserQuestion`, com o campo livre "Other" aceitando o valor), nunca texto literal nem
   chute; sem resposta, abandonar o atalho e seguir o caminho normal (contrato do diretório). Mensagem
   do pedido não achada (`in_thread_of_pr_post`) segue o GATE do contrato, sem repetir as opções aqui.

*Antes do menu*, imprimir o **preview** definido no passo 9 (destino, réplica na thread quando houver, texto
final e a assinatura da opção 2); ele é o snapshot da `GateSpec`, sem repetir o texto.

*O menu é um GATE* (`${FLUX_ROOT}/shared/hitl.md`, `GateSpec`; renderer conforme `${FLUX_ROOT}/shared/hitl.md`,
"Auto-resolução por tempo"), single-select, recomendada na posição 1, saída inócua por último. "Rascunho do intent `{slug}`
pronto para `#{canal}`{, como réplica na thread}. O que fazer?":
1. `💬 Salvar como rascunho no Slack (Recomendado)` — `slack_send_message_draft(channel_id, texto, thread_ts=THREAD_TS)`, com `THREAD_TS` vazio quando não há réplica. **Nunca** `slack_send_message`: "postar" aqui é salvar o rascunho no canal, e enviar é do usuário no Slack.
2. `Salvar rascunho assinado` — igual à 1, com a assinatura da `## Assinatura do rascunho` no fim.
3. `Não fazer nada` — nada é escrito: sem board para atualizar.

Sem o menu respondido, não há rascunho: este caminho **nunca auto-salva**, com uma única exceção, a variante `--auto`.

**Variante `--auto` (só despachada pelo passo 9a do `flux:iterate` em `--auto` e nos ticks do watch, ou, com `--expect-preview`, pela fase 4c do `flux:land` depois do GATE aceito lá).** Sem usuário
para responder: não há GATE de salvar nem de status. Imprime o preview no chat (o relatório do tick ou o retorno ao
land) e salva o rascunho como a opção 1 (sem assinatura), com as mesmas varreduras. Nunca posta e nunca reage. Toda
pergunta que o caminho rápido abriria vira lacuna, inclusive a escolha entre servidores de Slack de "Validar
ambiente": placeholder sem valor, pessoa não resolvida, mensagem do pedido não achada, id do usuário
indisponível, `own_post_only` não satisfeito, mais de um servidor de Slack. Lacuna **não grava**. `AUTO` só vale
quando o pedido é de intent do diretório `iterate-*`; em qualquer outro pedido, `--auto` é ignorado e o gate de
sempre vale.

Quem chamou se distingue pelo argumento, nunca pelo intent:
- **Sem `--expect-preview`** (passo 9a do iterate): salva o texto renderizado.
- **Com `--expect-preview <arquivo>`** (fase 4c do land): `<arquivo>` traz o texto do preview aprovado no GATE do
  land. Antes de salvar, comparar o texto renderizado, depois de todas as varreduras, com o conteúdo do arquivo,
  ignorando só a quebra de linha final. Divergiu: não salva e devolve `sem-rascunho: preview mudou`. Arquivo
  ausente ou ilegível: não salva e devolve `sem-rascunho: preview ilegivel`.

Devolve exatamente uma destas três linhas, e quem despacha consome só elas:
- `salvo: <canal> <link do rascunho>`: rascunho salvo; o link é o que a ferramenta de rascunho devolver, e sem
  link, o permalink da mensagem do pedido.
- `draft-pendente`: rascunho já anexado no canal (`attached_draft_exists`); não sobrescreve nem apaga.
- `sem-rascunho: <motivo>`: lacuna, ou desvio do preview esperado; nada foi gravado.

**Variante `--preview` (só despachada pela fase 4c do `flux:land`, intents `iterate-*`).** Roda o caminho rápido até o
preview, com as mesmas varreduras e a mesma busca do pedido pela URL da PR, e para: devolve o preview (destino,
thread do pedido, revisores, texto exato) para o GATE do land, sem menu, sem salvar e sem reagir. Lacuna que pediria
pergunta devolve `sem-rascunho: <motivo>`, como na variante `--auto`; rascunho já anexado no canal só aparece ao
salvar, então `draft-pendente` é resposta do `--auto`, não deste. Fora do caso previsto, falha fechada: pedido que
não é de intent `iterate-*` devolve `sem-rascunho: preview fora de intent iterate-*`, sem menu e sem seguir o
caminho normal. Com `--auto` junto, `--preview` tem precedência: só o preview, nada é salvo.

**Rastro sem board.** O `hitl.md` pede registrar a `GateSpec` antes e o resultado depois. Aqui não há board
nem Timeline: o elo imprime no chat o bloco da `GateSpec` (snapshot, pergunta, opções) antes de perguntar e,
depois da resposta, o ID e rótulo escolhidos, a ação autorizada, o resultado e o estado final, e declara
no banner o token `rastro de gate so no chat`.

*Segundo GATE, depois de salvar*, só quando o canal tem `status_reactions` e o intent é sobre uma PR. O
`state` da `GateSpec` traz: veredito (`approved`, `commented` ou `desconhecido`, com origem: review da
sessão ou ausente); a mensagem do pedido (`ts`, com origem: busca no canal pela URL da PR, a mesma do
`in_thread_of_pr_post`, quando o intent não é de réplica em thread); e o estado da PR (`state` e
`mergedAt`, com origem: `gh pr view <url> --json state,mergedAt`, como o `flux:iterate`). `gh`
indisponível ou comando falho: `AskUserQuestion` "A PR já foi mergeada?", sem opção recomendada, e a
resposta entra como estado da PR. Mensagem do pedido não achada: o mesmo GATE do contrato. Antes de
montar o gate, aplicar a autoria da mensagem do pedido (`${FLUX_ROOT}/shared/slack-directory.md`,
"Autoria da mensagem do pedido no gate de status"), que define cada caso. Quando suprime o gate, o
relatório declara `status-reacao: suprimido (pr-propria)`. Gate reduzido a `merged` tem só
`Adicionar :{emoji}: (merged) (Recomendado)` e `Não reagir`, a forma de "Com veredito conhecido" sem
`Escolher outro status`. "Atualizar o status da PR na mensagem do pedido?":

*Com veredito conhecido* (o status vem da review da sessão: `approved` para aprovar, `commented` para comentários):
1. `Adicionar :{emoji}: ({status}) (Recomendado)` — `slack_get_reactions` antes; se a reação já está lá, não adiciona e diz isso; senão `slack_add_reaction`.
2. `Escolher outro status` — lista os três status restantes com o emoji de cada.
3. `Não reagir`.

*Sem veredito:* **não há opção recomendada.** Duas perguntas em sequência, para respeitar o limite de
4 opções do `AskUserQuestion`: primeiro `Escolher o status` e `Não reagir` (saída inócua por último);
escolhido `Escolher o status`, uma segunda pergunta lista `merged`, `reviewing`, `approved` e `commented`
com o emoji de cada.

A ferramenta só adiciona: a reação de status anterior fica, e dizer isso na pergunta.

**`JULGAMENTO = reagir`** — "A thread não pede resposta nova, só um aceno. Reagir?":
1. `👍 Reagir com {emoji sugerido} (Recomendado)` — `slack_get_reactions` (evita duplicar) → `slack_add_reaction`.
2. `Escolher outro emoji`.
3. `Rascunhar resposta mesmo assim` — cai no fluxo de `responder`.
4. `Não fazer nada`.

**`JULGAMENTO = nada`** — "Veredito: essa thread não pede sua interação agora. Confirmar?":
1. `Só documentar e encerrar (Recomendado)`.
2. `Acompanhar mesmo assim` (entra no watch, caso espere desdobramento).
3. `Forçar rascunho de resposta`.

**Heurística de PR própria:** se a mensagem **raiz** da thread é do próprio usuário e o que falta é resposta de terceiros, o watch segue ligado (default-on) e acompanha a resposta dos outros (o próximo movimento é deles, não dele); a recomendada continua sendo a 1.

Se a thread é só ruído (nada acionável e `JULGAMENTO = nada` sem desdobramento esperado), pular o passo 9 e encerrar.

### 10. Watch (se `WATCH = true`)

Entrar no loop de polling (ver `## Modo watch`).

## Board no vault

**O formato é fonte única compartilhada:** `${FLUX_ROOT}/shared/board-template.md`, **perfil conversa** (`type: thread`, `generator: "flux-reply"`, `tags: [board, slack, orchestration]`). Frontmatter (com `provenance.runs`, `case_keys` e `provenance`), seções, legendas e carimbo de data vivem lá e **não são repetidos aqui**.

Parâmetros específicos deste comando:

- **Path**: `<VAULT_ROOT>/0-inbox/`. Sem manifesto: imprimir o board no chat em vez de gravar.
- **Nome**: `AAAA-MM-DD-HHMM-flux-reply-<slug-do-caso>.md`, com a data/hora da **criação** do board (não muda quando o caso migra). Slug em kebab-case ASCII (sem acento) descrevendo **o caso**, não a superfície: tema + ticket ou escola/produto. Ex.: `2026-07-30-1723-flux-reply-canal-institucional-read-only.md`. O infixo `flux-reply` nomeia o comando que gerou o board, distinguindo-o das atas legadas na listagem do 0-inbox; o slug não carrega o nome do canal, justamente porque o canal muda.
- **Colisão** de path com caso **diferente** → sufixo `-2`, `-3` (template). Mesmo caso → mesmo arquivo, sempre (ver `## Casos multi-superfície`).
- **Painel**: lista **pendências** (pergunta em aberto / decisão travada / compromisso assumido), não superfícies. As superfícies vão no 🧭 Rastro do caso.
- **`execution_status`**: `active` enquanto o caso roda, `open` quando parado à espera de alguém; `done` quando resolve; `dropped` se morre sem desfecho.

### Regra Slack-safe (vale para os blocos de rascunho dentro do board)

Dentro de qualquer bloco de rascunho: nada de headers `#` nem tabelas markdown. Só `*bold*`, `_italic_`, bullets, crase tripla, `>`, `<@ID>` e hyperlinks `<url|texto>`. Toda citação de PR, issue **e código** linkada conforme `## Convenção de citações`, e verificada pelo passo 8a. O resto do board é markdown normal (é doc interno do vault).

### Assinatura do rascunho

Só na opção `Salvar rascunho assinado`. Última linha do texto, separada por uma linha em branco, em
blockquote:

```
> Análise gerada com {emoji} {MODEL} | {EFFORT} - flux:reply@{FLUX_VERSION}
```

- `{emoji}` = `:claude:` quando `HARNESS = claude-code`, `:codex:` quando `HARNESS = codex`; qualquer outro harness: omitir o emoji.
- `MODEL`, `EFFORT` e `FLUX_VERSION` vêm do `1a-harness` do `${FLUX_ROOT}/shared/preflight.md`. Campo `unknown` é omitido junto com o separador dele; nunca inventar.
- Hífen simples, nunca travessão. A assinatura entra só no rascunho enviado ao Slack, não é regravada no board.
- No watch em background (auto-save) o rascunho sai sem assinatura: assinar é escolha do usuário na passada interativa.

## Modo watch (default-on)

- **Ferramenta**: `ScheduleWakeup` (não `Monitor`, não `Bash sleep`). Cada wake processa **um tick**; ao fim, agenda o próximo reentrando com `${FLUX_CMD}reply acompanhar <permalink-da-superfície-atual>`. Omite o `ScheduleWakeup` só nas condições de saída.
  (montar com o `FLUX_CMD` resolvido no preflight, nunca com `/flux:` literal: o prompt do wake é reinvocação de máquina, e um comando que não existe naquele harness faz o watch morrer em silêncio)
- **O watch é do CASO, não de uma thread.** Cada tick varre **todas as superfícies com `status: ativa`** do board (tipicamente uma, às vezes duas durante uma migração). Uma superfície `migrada` sai da varredura; uma `parada` continua sendo checada de vez em quando, porque pendência aberta lá pode ser respondida a qualquer momento.
- **Estado por caso** (sidecar, fora do git): `<VAULT_ROOT>/.slack-watch/<slug-do-caso>.json`:
  ```json
  {
    "case_slug": "canal-institucional-read-only",
    "board_path": "<VAULT_ROOT>/0-inbox/AAAA-MM-DD-HHMM-slack-....md",
    "surfaces": [
      { "channel_id": "CXXXXXXXX", "thread_ts": "1720012800.123456",
        "kind": "thread", "status": "parada", "lastSeenTs": "1720016400.000200" },
      { "channel_id": "CYYYYYYYY", "thread_ts": "1720100000.000100",
        "kind": "thread", "status": "ativa",  "lastSeenTs": "1720100500.000300" }
    ],
    "round": 1,
    "quietTicks": 0,
    "startedAt": "<ISO>",
    "lastTickAt": "<ISO>"
  }
  ```
  Sidecar antigo no formato por-thread (`<channel_id>-<thread_ts>.json`) continua sendo lido: migrar para o formato por-caso na primeira oportunidade, preservando `lastSeenTs`. Se o sidecar sumir, reconstruir do `surfaces:` do board e do maior `ts` registrado na Timeline (o board é a fonte durável).
- **Cadência do `delaySeconds`** (Slack é mais lento que CI): caso quente (mensagem nova nos últimos ~15min) → **600s**; caso morno (aguardando, sem novidade) → **1800s**. `reason` específico, ex.: `"watch caso canal-read-only: aguardando Torres em #agenda-e-conversas-ptd, re-checo em 1800s"`.
- **Detecção de delta**: cada tick lê cada superfície ativa (`slack_read_thread` se há `thread_ts`, senão `slack_read_channel`) e computa o delta = mensagens com `ts > lastSeenTs` **daquela superfície**, excluindo as do próprio usuário e as triviais (só emoji / "valeu" / 👍 / LGTM). Numa superfície de canal, checar também respostas **no canal** à mensagem-raiz, não só na thread.
- **Ação por tick (background, o usuário ausente):**
  - Delta não vazio → roda passos 2-7 com escopo no delta. Para cada mensagem nova, o answerer julga:
    - `responder` → **auto-salvar o rascunho** (`slack_send_message_draft` na superfície certa, privado e reversível) + registrar em ✍️ Rascunhos e na Timeline. **Nunca** enviar.
    - `reagir` → registrar o emoji sugerido como **pendência** no board. Não reagir sozinho.
    - `nada` → registrar "sem ação: {motivo}" na Timeline.
    - `round++`, atualizar `lastSeenTs` **da superfície**, zerar `quietTicks`.
  - **Delta que revela superfície nova** (alguém encaminhou o caso para outro canal, ou o usuário foi marcado em outro lugar sobre o mesmo assunto) → rodar `## Casos multi-superfície`: registrar em `surfaces:`, reconciliar o encaminhamento, e passar a varrer a nova. **Não abrir board novo.**
  - Delta vazio em todas as superfícies ativas → `quietTicks++`.
  - **Toda pendência do painel envelhece**: um tick que encontra pendência `🔒 BLOQUEIA` parada há mais de ~2 dias promove ela no 🎯 Próximo Movimento e diz isso no relatório de saída.
- **Condição de parada ("assentou"):**
  - Caso resolvido (desfecho detectado ou o usuário encerrou) → `execution_status: done` e todas as pendências fechadas ou explicitamente transferidas (para uma issue, um board de delivery, ou o backlog).
  - `quietTicks >= 3` (sem novidade por ~1h30 morno) → encerra avisando.
  - Guardrails: `round > 8` ou watch ativo > ~8h → para e pede olhada manual.
  - Usuário interrompe a sessão.

Em toda saída normal (não a interrupção pelo usuário), antes do relatório: se `FLUX_SESSION_ID`
estiver definida no ambiente (sessão disparada via `flux reply`), rodar
`flux session end "$FLUX_SESSION_ID"` para marcar `status: "ended"` no arquivo de estado do CLI
(`~/.flux/sessions/<id>.json`). Sem a variável, pular silenciosamente. Se o comando falhar ou
`flux` não estiver no PATH, ignorar o erro e seguir para o relatório final normalmente — é
best-effort, nunca bloqueante.

Em qualquer saída: relatório no chat (rodadas, superfícies varridas, **rascunhos salvos pendentes de envio**, **rascunhos invalidados**, reações sugeridas pendentes, pendências `🔒 BLOQUEIA` em aberto e de quem é a bola).

## Notas finais

- **PT-BR com acentuação correta** em todo o conteúdo. Termos técnicos em inglês quando natural.
- **Sem em-dashes** (—) em qualquer texto que possa ir para o Slack (rascunho, reação) quando `NO_EMDASH == true`. Vírgula, dois-pontos, parênteses no lugar.
- **Citações viram hyperlink**: toda menção a PR (`#NNNN`), issue do Linear (`ABC-NNNN`) **e código** (`arquivo:linha`, permalink de blob no SHA) no rascunho é renderizada como link mrkdwn `<url|texto>` (ver `## Convenção de citações` e o passo 8a). Texto cru só quando a URL não puder ser resolvida com confiança, e sempre com a lacuna declarada.
- **Pergunta aberta é respondida citando-a**: `> pergunta` verbatim e, logo abaixo, a resposta direta. Formato no passo 5, verificação no passo 8a.
- **Resposta no chat é minimalista**: path do board + veredito de 1 linha. Não repetir o rascunho no chat.
- **Um caso, um board.** Antes de criar, procurar (`## Casos multi-superfície`). Caso espalhado em várias notas é o problema que o board existe para resolver.
- **O dossiê é o ativo.** Os 🔬 Achados sobrevivem às rodadas e são o insumo direto de `/flux:issue` quando o caso vira issue. Reprospectar o que já está ancorado é desperdício; contradizer sem riscar o antigo é perda de rastro.
- Se a leitura do Slack falhar (canal sem acesso, permalink inválido), avisar e abortar sem gravar parcial.
- **Elo com o resto da família:** caso que amadurece vira issue por `/flux:issue` (que consome o dossiê), e entrega multi-PR vira `/flux:land`. Registrar o link forward na seção ✅ Ação / Continuidade quando isso acontecer. O cross-link fecha dos dois lados: o board de exploração do `/flux:issue` grava o path deste board em `origin_board:` (perfil exploração do `board-template.md`).
- O comando roda em **workspace mode**, com o plugin `slack@claude-plugins-official` e os agents `<PROSPECTOR>`/`<ANSWERER>` disponíveis.
