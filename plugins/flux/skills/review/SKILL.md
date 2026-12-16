---
name: review
description: "Orquestrador `flux:review` — revisão formal de PR ou doc; reviewer holístico + specialists do repo reconciliados conforme `review-agents.md`; badges textuais conforme `review-legend.md`; persiste no vault. Global, resolve contexto via `flux-context.md`. Para relance rápido e read-only, use o verbo `peek` da família."
user-invocable: true
requires:
  hard:
    - file: shared/review-legend.md
    - file: shared/review-artifact-template.md
    - file: shared/board-template.md
    - file: shared/flux-context.md
    - bin: git
    - agent: ${HOLISTIC}
  soft:
    - bin: gh
    - file: shared/review-body-template.md
    - vault
    - checkout_local
    - index
---

# /flux:review

Review **formal** de PR ou doc: o reviewer holístico do perfil e os specialists do repo, reconciliados, com o resultado gravado como rodada no board da sessão.

**Legenda canônica de badges:** `${FLUX_ROOT}/shared/review-legend.md`
**Corpo da review postada no GitHub:** `${FLUX_ROOT}/shared/review-body-template.md`
**Contrato de agentes (descoberta + reconciliação):** `${FLUX_ROOT}/shared/review-agents.md`
**Resolução de contexto:** `${FLUX_ROOT}/shared/flux-context.md`
**Disciplina de fan-out (o contexto principal orquestra, os agentes trabalham):** `${FLUX_ROOT}/shared/fanout-discipline.md`
**Preflight:** `${FLUX_ROOT}/shared/preflight.md`
**Bootstrap de specialists:** `${FLUX_ROOT}/shared/bootstrap-specialists.md`

## Banner de perfil — gabarito (copiar VERBATIM)

Todo output deste elo **abre** com o banner, copiado com as cercas, trocando só o que está entre
chaves (regras e degradações: `${FLUX_ROOT}/shared/preflight.md`, Passo 5). O gabarito mora no corpo
do elo de propósito: num shared, ele não chega ao contexto na hora de emitir.

Na pipeline `pr`, resolva o perfil e as degradações de preflight no Step 0, mas só emita o banner
depois da coleta do Step 3. A completude de `reviewThreads` só fica conhecida ali. Não emita banner
provisório com `nenhuma` nem omita uma degradação que a coleta acabou de revelar. Quando a coleta
estiver ausente ou incompleta, inclua o token canônico `threads indisponiveis` em `degradacoes:` e
repita-o no artefato e na resposta do Step 7. Na pipeline `doc`, sem coleta de threads, emita o
banner após o preflight como antes.

````
```
perfil: {nome do manifesto | generico}{ (ancora: alvo <path>)} · nivel: {FULL|REDUCED|THIN} · holistico: {agente}
lentes: L1 {agente} · L2 {lista|ausente|inalcancavel} · L3 {lista|ausente|inalcancavel}
degradacoes: {soft ausentes e o que se perde com cada um | nenhuma}
carimbo: {harness} | flux:review@{flux_version}
```
````

Abortagem segue o gabarito do "Formato da mensagem de abortagem" do preflight, também verbatim, e o
nome do elo na primeira linha usa `${FLUX_CMD}` já substituído (`/flux:review` num harness,
`/flux-review` em outro) — nunca `flux:` literal.

## Step 0-cli: atalho mecânico (tentar primeiro)

Seguir `${FLUX_ROOT}/shared/step0-cli.md`: tentar `flux preflight review [alvo] [--repo <slug>] --json` antes de
qualquer resolução agentica. JSON válido resolve o Step 0-preflight e o Step 0-context abaixo —
revalidar só o que `session_revalidation_required` lista, e usar `flux gather pr <n> --threads --json`
na coleta do pipeline `pr` (`--threads` traz review threads + issue comments, insumo obrigatório
deste elo). A CLI só retorna `threads` quando todas as páginas externas e internas foram coletadas;
`threads: null` ou a degradação `threads indisponiveis` significa coleção incompleta, nunca zero
threads. Definir `PR_THREADS_COMPLETE = true` somente quando `threads` for um array e não houver
`threads indisponiveis`; caso contrário, definir `false`. Uma degradação por outra causa não muda
essa flag. CLI ausente ou saída inválida → seguir os dois steps abaixo como sempre.

## Step 0-preflight: verificar pré-requisitos

Seguir `${FLUX_ROOT}/shared/preflight.md` **antes de coletar o alvo**. Ele resolve `FLUX_ROOT`, verifica
os `requires` do frontmatter, confere a existência do agente holístico e classifica o nível de
capacidade. Faltou um `hard` → abortar sem efeito colateral. Faltou um `soft` → seguir e declarar a
perda no banner de perfil, que abre todo output. Na pipeline `pr`, o preflight prepara os campos do
banner, mas a emissão espera a coleta do Step 3 para incluir qualquer degradação descoberta ali.

## Step 0-context: resolver perfil de contexto

Seguir o protocolo descrito em `${FLUX_ROOT}/shared/flux-context.md`. Em resumo:

1. Resolver a **âncora** (alvo primeiro, `cwd` depois — ver `${FLUX_ROOT}/shared/flux-context.md`,
   seção "Qual é a âncora") e procurar `flux-context.json` subindo a árvore a partir dela, na ordem
   da seção "O manifesto" de `${FLUX_ROOT}/shared/flux-context.md` (em cada nível, `.claude/` antes de
   `.cursor/`; o nível mais fundo vence, qualquer que seja o diretório que o abriga).

2. Se encontrar (perfil declarado), extrair as variáveis de sessão:
   - `HOLISTIC` = `holistic_reviewer` (campo ausente → cascata genérica do preflight, Passo 3)
   - `DOC_REVIEWER` = `doc_reviewer` (campo ausente → mesma cascata, em modo doc)
   - `MCP_DOCS` = `mcp.docs` (prefixo do MCP de documentos; ausente → descoberta na sessão)
   - `VAULT_ROOT` = `vault_root` (raiz compartilhada: é onde fica o `0-inbox/`, e toda escrita nova vai para lá)
   - `VAULT_CTX` = `vault_context`
   - `VAULT_CTX_ROOT` = `vault_context_root` (raiz do contexto, onde o eixo por tipo vive; só leitura. Ausente → `VAULT_ROOT`)
   - `NO_EMDASH` = `no_emdash`
   - `REPOS` = `repos` (lista de repos conhecidos do contexto)
   - `SPECIALISTS_ROOT` = `specialists_root` (template de path com `{repo}`)
   - `KITS_ROOT` = `kits_root` (template de path com `{repo}`; degrau 3 da cascata de destino, opcional)
   - `KITS` = `kits` (caminhos locais de kit; origem 1 do `KIT_ROOTS`, Passo 1d do preflight, opcional)
   - `SPECIALISTS_SPEC` = `specialists_spec` (espec que rege a autoria da suite; opcional)
   - `SPECIALISTS_REPO` = `specialists_repo` (repo onde a suite versionada vive, para PR; opcional)
   - `WORKSPACE_ROOT` = `workspace_root` (raiz dos checkouts; sem o campo, o pai do `.claude/` ou `.cursor/` achado)
   - `LINEAR_ORG` = `linear_org` (org do Linear, para montar URLs de ticket; opcional)
   - `SLACK_DIR` = `slack_directory` (diretório de alias do Slack, `${FLUX_ROOT}/shared/slack-directory.md`; só para o aviso no canal do passo 8d, opcional; o estado vem do campo `slack.directory_status` da CLI ou da leitura do arquivo, nunca de memória)

3. Se não encontrar (perfil genérico):
   - `HOLISTIC` = genérico da família pela cascata do preflight (Passo 3): `flux:pr-reviewer` →
     `flux-pr-reviewer` → `pr-reviewer`, parando no primeiro que **existir**
   - `DOC_REVIEWER` = o mesmo agente resolvido acima, em modo doc
   - `MCP_DOCS` = descoberto na sessão; ambíguo ou ausente → o modo doc degrada e declara

   > Nunca hardcodar `pr-reviewer`: o nome registrado depende da instalação.
   - `VAULT_ROOT` = não persiste por default; aceita `--save <dir>` para gravar
   - `VAULT_CTX` = `generic`
   - `VAULT_CTX_ROOT` = nenhum (sem vault não há rodada anterior para procurar)
   - `NO_EMDASH` = `false`
   - `REPOS` = [] (detecção de stack dinâmica a partir do checkout local)
   - `SPECIALISTS_ROOT` = o default de `specialists_root` da seção "Perfil genérico (sem manifesto)" de `${FLUX_ROOT}/shared/flux-context.md`
   - `SPECIALISTS_SPEC` = nenhum (a autoria segue o checklist embutido no Bootstrap)
   - `SPECIALISTS_REPO` = nenhum (a suite é escrita no próprio checkout, sem PR)
   - `WORKSPACE_ROOT` = `cwd`
   - `LINEAR_ORG` = nenhum (sem `LINEAR_ORG`, `TICKET_URL` fica `null`)
   - `SLACK_DIR` = nenhum (sem diretório, nenhum aviso no canal)

Após resolver o perfil, seguir para a resolução de verbo abaixo.

## Verbos

| Verbo | Target | Reviewer | Saída no vault |
|-------|--------|----------|----------------|
| `pr` | PR number / URL de PR / branch atual | `<HOLISTIC>` + specialists reconciliados | `<VAULT_ROOT>/0-inbox/` |
| `doc` | URL do Google Docs / Drive | `<DOC_REVIEWER>` + specialists reconciliados | `<VAULT_ROOT>/0-inbox/` |

**Resolução de verbo (após Step 0-context, sempre antes de qualquer coleta):**

1. Se o 1º token não-flag ∈ {`pr`, `doc`}, consome como verbo; o resto é o target.
2. Sem verbo explícito → **inferir** (backward-compat, não quebra o uso antigo):
   - vazio / numérico / URL `github.com/.../pull/...` → `pr`
   - URL `docs.google.com` ou `drive.google.com` → `doc`
   - qualquer outra coisa → propor ao usuário qual verbo usar, ou sugerir `${FLUX_CMD}peek` para relance rápido sem cerimônia.
3. A flag `--solo` pode aparecer em qualquer posição: desliga os specialists e roda só `<HOLISTIC>`.

Depois de resolver o verbo, saltar para o pipeline correspondente:
- `pr` → **Pipeline `pr`** (Steps 1 a 8)
- `doc` → **Pipeline `doc`**

**Out of scope (NUNCA faça sem confirmação explícita):**

- Não rodar suite de testes, typecheck nem lint, exceto no modo "aplicar correções" do Step 8 (PR própria), onde a verificação dos arquivos tocados é obrigatória
- Não fazer commit, push, nem modificar arquivos do repo sob review — EXCETO no modo "aplicar correções" do Step 8 (PR própria), e mesmo aí só após o usuário escolher essa opção
- Não mergear (`gh pr merge`). Aprovar a PR só acontece pela opção explícita `Postar e aprovar` do Step 8b, que só aparece com as pré-condições dela na `GateSpec` (`!is_own_pr` e `approve_eligible`, conforme o Passo 4c), escolhida pelo usuário no gate; em nenhum outro caminho
- Não postar no Slack nem salvar rascunho aqui. O aviso no canal (passo 8d) é um GATE que só delega ao `${FLUX_CMD}reply` quando o usuário aceita, e o `reply` só rascunha.
- Não escrever em lugar nenhum exceto: o board no vault; e (opcionalmente) a review da PR via `gh api` no Step 8; e, no modo "aplicar correções", os arquivos de código + commit na branch da PR própria.

Quando o Step 8 se aplica (Step 7 diz quando), a ação pós-review é um GATE no mesmo encerramento do review, com o menu completo, sem esperar que a pessoa peça as opções; o menu depende de a PR ser própria ou de terceiros, e nada age sem uma escolha positiva do usuário.

## Inputs aceitos

| Forma | Verbo resolvido | Significado |
|-------|-----------------|-------------|
| `/flux:review` (sem arg) | `pr` (inferido) | Branch atual do `pwd` vs `main` |
| `/flux:review 790` | `pr` (inferido) | PR #790 do repo do `pwd` atual |
| `/flux:review pr 790` | `pr` (explícito) | idem |
| `/flux:review https://github.com/acme/api-gateway/pull/790` | `pr` (inferido) | PR do URL (qualquer repo de `REPOS`) |
| `/flux:review doc https://docs.google.com/document/d/.../edit` | `doc` (explícito) | Review de documento/RFC |
| `/flux:review https://docs.google.com/document/d/.../edit` | `doc` (inferido) | idem |

**Flag opcional:** `--solo` pode aparecer em qualquer posição (antes ou depois do verbo/target), em qualquer verbo. Quando ausente: roda holístico + specialists reconciliados (conforme `review-agents.md`). Quando presente: pula os specialists e roda só `<HOLISTIC>`.

**`--record`** é consumido pela CLI (`flux review <PR> --record`), que abre o run. Se aparecer nos argumentos que este elo recebe (execução direta, sem CLI), ignore-o: o run só é aberto pela CLI.

## Registro do run (só quando a mensagem de invocação traz `run_id:`)

A fonte é **a mensagem que invocou este elo**: o bloco `--- PREFLIGHT RESOLVIDO (flux-cli ...) ---` que a CLI prepende ao comando. Se ele traz as linhas `run_id:`, `run_stage:` e `run_root:`, o `flux review --record` já abriu o run e a stage, e a própria CLI as fecha quando este elo terminar. O JSON de `flux preflight` (Step 0-cli) **não** traz esses campos e não é a fonte: a ausência de `run_id` nele não desliga esta seção. Leia o bloco da invocação antes de qualquer outro passo e guarde os três valores.

Aqui o elo só **informa** três coisas ao writer, `${FLUX_ROOT}/scripts/run.sh` (contrato em `${FLUX_ROOT}/shared/run.md`). Sem as linhas `run_id:` na invocação, nada desta seção roda. Vale só para o pipeline `pr`; o `doc` não registra nada.

Nunca bloqueante: se o `run.sh` falhar, avisar numa linha no chat (`Registro do run indisponível: {erro do run.sh}`) e seguir o review. O banner já foi emitido e não carrega essa falha, e não ganha token novo; a falha de abrir ou fechar o run é declarada pela CLI, no terminal. Só o `run.sh` escreve no run; nunca grave arquivo dele por conta própria. Em todos os comandos abaixo, `{run_id}`, `{run_stage}` e `{run_root}` são os valores do bloco, passados como `--run`, `--seq` e `--root` (o `--root` sempre entre aspas, porque o caminho pode ter espaço).

1. **Output** (Step 6, logo depois de gravar o artefato no vault):
   `bash "${FLUX_ROOT}/scripts/run.sh" output --run {run_id} --seq {run_stage} --root "{run_root}" --kind review --ref "vault:{path do artefato relativo a VAULT_ROOT}" --head-sha {HEAD_SHA}`.
   Omitir `--head-sha` quando `HEAD_SHA` for desconhecido ou não for um SHA hexadecimal. Sem vault (review impresso no chat), não há o que apontar: não registrar output.
2. **Gate** (Step 8, logo depois que o usuário escolher): `... gate --run {run_id} --seq {run_stage} --root "{run_root}" --kind {kind} --decision {decision} --via {via} --option "{rótulo da opção escolhida}"`.
   - `kind`: `github-post` quando o menu foi o 8b (ou a opção `Postar comentários inline` do 8a); `commit-push` quando o 8a foi respondido com `Aplicar correções em commits semânticos` ou `Aplicar e dar push`.
   - `decision`: `approved` para qualquer opção que age (aplicar, postar, postar e aprovar); `dismissed` para `Não fazer nada`, `Não postar` ou cancelar o gate; `rejected` só quando o usuário recusa explicitamente pelo campo livre.
   - `via`: `askuser` quando o gate foi `AskUserQuestion`, `numbered-menu` quando virou lista numerada.
   - O gate `review-slack-notice` do 8d é registrado com `kind` `slack-write`: `decision` `approved` para `draft-notice` e `dismissed` para `skip-notice` ou gate cancelado. `declared` sem gate (qualquer `nao-aplicavel`) não gera registro.
   - Um registro por pergunta feita: a segunda pergunta do 8b (threads reverificadas) é outro gate, também `github-post`. Sem Step 8 (nada acionável), não há gate para registrar.
3. **Fim do elo:** se `MODEL` ou `EFFORT` tiverem valor conhecido pelas regras de fonte do harness
   (`MODEL` por afirmação explícita do system prompt; `EFFORT` por `CLAUDE_EFFORT` ou autorrelato
   explícito de fallback; ver `${FLUX_ROOT}/shared/preflight.md`), registrar com
   `... stage-set --run {run_id} --seq {run_stage} --root "{run_root}" --model {MODEL} --effort {EFFORT}`
   (omitir flags para valores `unknown`). Depois,
   `... stage-summary --run {run_id} --seq {run_stage} --root "{run_root}"` com 2 a 4 linhas no stdin:
   PR, `STATUS`, contagem por badge e o gate escolhido. Sem caminhos de arquivo nem trechos do código;
   o writer recusa o resumo se houver. O conteúdo completo do review fica só no artefato do vault;
   **não copiar findings para o run**.

## Pipeline `pr` (review de PR/branch)

### 1. Resolver o target

```bash
# Detectar e remover a flag --solo antes de resolver o target
SOLO=false
for arg in "$@"; do
  case "$arg" in --solo) SOLO=true ;; esac
done
# ARGS = argumentos sem a flag (usados abaixo como PR_NUMBER / URL)

# se arg numérico (após remover a flag):
PR_NUMBER=<primeiro arg que não seja a flag>
REPO_FULL=$(gh repo view --json nameWithOwner -q .nameWithOwner)

# se arg é URL:
# parse {owner}/{repo}/pull/{number}

# se sem arg:
# branch atual vs main, REPO_FULL = $(gh repo view --json nameWithOwner -q .nameWithOwner)
# PR_NUMBER = null
```

### 2. Decidir cross-repo vs local

Se o `pwd` é o checkout do repo alvo (ou não há arg), trabalhe direto. Se for cross-repo:

1. Tente buscar diff via `gh pr diff <n> --repo {owner}/{repo}` — se funcionar, segue só com diff
2. Se falhar (auth, repo privado sem acesso), **aborte** com mensagem:
   > `Não consegui acessar o diff de {owner}/{repo}#{n} a partir daqui. Faça \`cd\` no checkout local de {repo} e rode ${FLUX_CMD}review {n} novamente.`
3. Não tente trocar de pwd automaticamente

### 3. Coletar contexto

Para PR existente:

```bash
gh pr view $PR_NUMBER --repo $REPO_FULL --json number,title,body,author,headRefName,baseRefName,headRefOid,url,state,additions,deletions,changedFiles,commits
gh pr diff $PR_NUMBER --repo $REPO_FULL
```

Guardar `HEAD_SHA = .headRefOid` (branch local sem PR: `git rev-parse HEAD`) — é a base dos permalinks.

Buscar nome humano do autor:

```bash
gh api users/{login} --jq .name
# se vier null/vazio, usa só o login
```

Detectar se a PR é **do próprio usuário** (decide o menu do Step 8). Autoria e atribuição são fatos
distintos: buscar ambos, mas nunca usar assignee para inferir autoria.

```bash
ME=$(gh api user -q .login)
gh pr view $PR_NUMBER --repo $REPO_FULL --json author,assignees \
  -q '{author: .author.login, assignees: [.assignees[].login]}'
# IS_OWN_PR = true somente se ME == author.login
# IS_ASSIGNED_PR = true se ME estiver em assignees
```

Guardar `ME`, `PR_AUTHOR`, `PR_ASSIGNEES`, `IS_OWN_PR` e `IS_ASSIGNED_PR` como snapshot, com a
origem `gh api user` ou `gh pr view` de cada fato. Para branch local sem PR aberta, tratar como
própria (`IS_OWN_PR = true`) e registrar que não há autoria remota a comparar.

Para branch local (sem PR):

```bash
git branch --show-current
git log main..HEAD --oneline
git diff main..HEAD
git diff main..HEAD --stat
```

Extrair ticket Linear do título da PR ou nome da branch (regex `\b[A-Z]{2,10}-\d+\b`).

Se tiver checkout local do repo alvo, também leia:

- `AGENTS.md` e `CLAUDE.md` (as que existirem, não só a primeira)
- `.github/PULL_REQUEST_TEMPLATE.md`

**Montar as URLs (disciplina de links do `review-artifact-template.md`).** O artefato exige link em
toda citação — montar e guardar:

- `PR_URL` = `.url` do `gh pr view`.
- `COMMIT_URL` = `https://github.com/{owner}/{repo}/commit/{HEAD_SHA}`.
- `TICKET_URL` = `https://linear.app/{LINEAR_ORG}/issue/{TICKET}`. Sem `LINEAR_ORG` no perfil ou sem ticket: `null`.
- **Permalink de código** (função, aplicada a cada `arquivo:linha` citado nos findings):
  `https://github.com/{owner}/{repo}/blob/{HEAD_SHA}/{path}#L{n}` (range → `#L{a}-L{b}`). O `HEAD_SHA`
  no path deixa o link estável a novos pushes. Os `url` das threads (GraphQL, passo 3b) já são
  permalinks; reusar.

### 3b. Histórico de rodadas anteriores e threads existentes

**Rodadas anteriores da mesma PR (vault):**

Resolver o board no Passo 0 conforme `${FLUX_ROOT}/shared/board-template.md`, "Resolver o board",
com a `case_key` `pr:<owner>/<repo>#<n>` (ou `doc:<file_id>` no perfil doc): o board desta sessão;
senão o do caso, no inbox ou já promovido (o do build que abriu a PR, o do iterate dela, ou o de uma
review anterior). A rodada anterior é a última `### Rodada` da seção `## 🔎 Review · PR #N` desse
board.

Review legada em nota própria também conta, para não perder histórico:

```bash
ls <VAULT_ROOT>/0-inbox/ <VAULT_CTX_ROOT>/pr-reviews/ 2>/dev/null \
  | grep -E "^[0-9]{4}-[0-9]{2}-[0-9]{2}(-[0-9]{4})?-{repo-slug}-PR{number}(-v[0-9]+)?\.md$" | sort
```

Da rodada mais recente (seção do board, ou nota legada), extrair só os comentários de review e o
`status`, como `PREV_REVIEW_COMMENTS`. Nenhuma: `PREV_REVIEW_COMMENTS = null`.

**Threads já postadas na PR (abertas e resolvidas):**

```bash
gh api graphql -f query='
query($cursor: String) {
  repository(owner: "OWNER", name: "REPO") {
    pullRequest(number: PR) {
      reviewThreads(first: 100, after: $cursor) {
        nodes {
          id
          isResolved
          isOutdated
          path
          line
          comments(first: 100) {
            nodes { databaseId url author { login } createdAt body }
            pageInfo { hasNextPage endCursor }
          }
        }
        pageInfo { hasNextPage endCursor }
      }
    }
  }
}'
```

**Páginas completas, não só a primeira.** A conexão externa `reviewThreads` e cada conexão interna
`comments` precisam terminar em `hasNextPage == false`. Paginar `reviewThreads` pelo cursor externo
até não haver próxima página. Para cada thread cujo `comments.pageInfo.hasNextPage` seja `true`,
consultar a conexão pelo `id` da thread, passar o `endCursor` como `after`, e repetir até terminar;
concatenar os comentários em ordem cronológica. Só então a coleta pode ser marcada como completa.
Se qualquer consulta falhar, `pageInfo` estiver ausente/inválido ou não houver cursor para uma próxima
página, descartar a coleção parcial: definir `PR_THREADS = null`, `PR_THREADS_COMPLETE = false`,
contagens de threads como desconhecidas, e declarar `threads indisponiveis`. Não interpretar `null`
como lista vazia nem usar dados parciais para afirmar que não há bloqueadores.

Para continuar uma conexão `comments` cujo `pageInfo.hasNextPage` seja `true`, consultar pelo id da
thread e pelo cursor retornado:

```bash
gh api graphql -f query='
query($threadId: ID!, $cursor: String) {
  node(id: $threadId) {
    ... on PullRequestReviewThread {
      comments(first: 100, after: $cursor) {
        nodes { databaseId url author { login } createdAt body }
        pageInfo { hasNextPage endCursor }
      }
    }
  }
}' -f threadId="$THREAD_ID" -f cursor="$CURSOR"
```

Na conexão externa, repetir a query anterior com `-f cursor="$CURSOR"` após cada página. Na
conexão interna, usar `-f threadId="$THREAD_ID" -f cursor="$CURSOR"`. Em ambos os casos, validar
`pageInfo` a cada chamada e só parar quando `hasNextPage == false`.

Quando todas as páginas externas e internas terminarem sem erro, definir `PR_THREADS_COMPLETE = true`
e guardar `PR_THREADS` (dois conjuntos: `open` + `resolved`) com as listas completas de comentários.

Para comentários com body truncado (> 200 chars), buscar o body completo via REST:

```bash
gh api repos/$REPO_FULL/pulls/comments/<databaseId> -q '.body'
```

**Top-level PR comments — COLETA OBRIGATÓRIA.** O `reviewThreads` acima **não retorna** comentários top-level (os sem `path:line`). Rode sempre, na mesma passada:

```bash
gh api repos/$REPO_FULL/issues/$PR_NUMBER/comments \
  --jq '.[] | {id, author: .user.login, createdAt: .created_at, body}'
```

Descarte os ecos de bot (CI, sincronização de ticket, reviewer automático sem achado) e trate o restante como material de review, no mesmo pé das threads.

Guardar como `PR_THREADS` (dois conjuntos: `open` + `resolved`), com a lista `comments` inteira de
cada thread (não só o primeiro). Se o caminho CLI foi usado, `threads: []` com status de coleta
completa significa nenhuma thread; `threads: null` ou `threads indisponiveis` significa coleta
incompleta. `status: degraded` por outra causa não invalida threads quando a coleção está presente
e completa. Se o caminho GraphQL falhar em qualquer página, continuar a análise sem threads, com
`PR_THREADS = null` e `PR_THREADS_COMPLETE = false`; o Passo 4b fica pulado e a elegibilidade do
Passo 4c falha fechada. Emitir o banner só agora, já com o token de degradação quando necessário.

### 4. Análise: holístico + specialists reconciliados

Seguir o contrato completo de `${FLUX_ROOT}/shared/review-agents.md`.

Resumo do contrato:

- **Inputs base** (comuns a todas as lentes): diff completo, lista de commits, título + ticket, metadados (repo, autor, branches), caminho do checkout local se disponível, `PREV_REVIEW_COMMENTS` (instrução: não repetir findings já cobertos), `PR_THREADS` (instrução: se um finding cobrir o mesmo ponto de thread existente, classificar como `resolved` ou referenciar a URL da thread irmã).

- **Passo 1 (review-agents.md):** descobrir specialists do repo a partir de `SPECIALISTS_ROOT`. Fallback gracioso se não houver. Com `--solo`, pular este passo.

- **Passo 2 (review-agents.md):** rodar em paralelo via Task tool (ou delegação nativa com fonte de
  instruções validada no Codex, conforme `codex-compat.md`):
  - **2a — Holístico:** Task com `subagent_type: <HOLISTIC>` com os inputs base. Guardar como `HOLISTIC_REPORT`.
  - **2b — Specialists:** Task com o orquestrador de specialists (repo-owner ou reviewer local) com diff + metadados + threads. Guardar como `AGENT_REPORT`. (Pulado se `--solo` ou se não houver specialists.)

- **Passo 3 (review-agents.md):** reconciliar `HOLISTIC_REPORT` + `AGENT_REPORT` num único `FINAL_REPORT` (união, dedup por chave `(arquivo, linha/bloco, tema)`, precedência por domínio, mapeamento de severidade para badges conforme `review-legend.md`).

O `FINAL_REPORT` segue o formato `SUMARIO / COMENTARIOS / CHECKLIST / VEREDITO / STATUS / PRIORIDADE`, já com badges textuais.

### 4b. Reverificar threads próprias com réplica pendente (rodada 2+)

Roda **na mesma passada** do Passo 4, sem substituí-lo: o Passo 4 continua achando findings novos
introduzidos desde a rodada anterior, e este passo é adicional, cobrindo o que a rodada anterior já
apontou. Pular quando `PR_THREADS_COMPLETE != true`, `PR_THREADS == null`, ou quando não há threads
abertas. A ausência de uma coleção completa não significa que não há threads.

**1. Selecionar `SELF_THREADS`.** Filtrar `PR_THREADS.open` pelas duas condições, ambas necessárias:

- o `author.login` do **primeiro comentário** é `ME` (o 8b posta sob a conta autenticada; um login de
  bot próprio declarado no perfil também conta);
- a thread tem comentário do **autor da PR** com `createdAt` **posterior** ao último comentário de
  `ME` (sem essa réplica, a thread só aguarda o autor).

Threads que não passam nas duas condições seguem no fluxo normal (podem ainda virar contexto para o
Passo 3b do cross-reference, mas não entram neste passo). `SELF_THREADS` vazio → pular o resto deste
passo, seguir para o Passo 5.

**2. Verificar cada `SELF_THREADS` contra o HEAD atual**, pelo mesmo fan-out do Passo 4
(`${FLUX_ROOT}/shared/review-agents.md`). Muda só o pedido: verificar se a alegação original **ainda
procede** no código atual, em vez de achar findings novos:

- **2a — Holístico:** Task com `subagent_type: <HOLISTIC>`, passando o lote inteiro de `SELF_THREADS`
  (incluindo `thread_id`, comentário original + réplica do autor da PR + `databaseId` + `url`) junto
  com o diff atual, o checkout e `HEAD_SHA`. Pedir o veredito estruturado definido pelo modo de
  reverificação por thread do Passo 3 de `review-agents.md`. Guardar como `SELF_HOLISTIC_REPORT`.
- **2b — Specialists:** mesma descoberta e mesmo fan-out do Passo 4 (pulado com `--solo` ou sem
  specialists), com o mesmo pedido de veredito. Guardar como `SELF_AGENT_REPORT`.
- Reconciliar os dois em `REVERIFICATION_REPORT` pelo modo de reverificação por thread do Passo 3 de
  `review-agents.md`.

**3. Gerar um achado por thread verificada.** Cada entrada de `REVERIFICATION_REPORT` vira um finding
normal em `## 🔎 Findings` (Passo 6), numerado na mesma sequência dos findings do Passo 4 — não uma
lista à parte. Mapeamento de veredito para badge (vocabulário fechado de
`${FLUX_ROOT}/shared/review-legend.md`, nenhum badge novo é criado):

| veredito | badge do finding | por quê |
|---|---|---|
| `PROCEDE` (correção confirmada) | `praise` | boa prática: o apontamento foi endereçado e a correção se sustenta no código atual |
| `PROCEDE_PARCIALMENTE` | `question` | falta algo; trava até o autor completar ou esclarecer |
| `NAO_PROCEDE` | `note` | registra a divergência sem virar bloqueio; a justificativa é o que embasa manter a thread aberta |

O corpo do finding cita `arquivo:linha` do estado atual (permalink no `HEAD_SHA`, mesma disciplina do
Passo 6), linka a **thread original** pelo `url` já coletado em `PR_THREADS`, e, quando houver commit
que corrigiu, linka `https://github.com/{owner}/{repo}/commit/{sha}`. Guardar a lista consolidada
como `REOPEN_CANDIDATES` = `[{thread_id, databaseId, url, veredito, commit_url|null, justificativa|null,
autor_pr}]`, consumida pelo Step 8b.

**4. Recapitulação.** No começo da rodada (Passo 6), logo após a contagem por badge, acrescentar a lista (não uma
tabela nova — a regra de ouro do painel permanece valendo) `## 🔁 Threads reverificadas`, um item por
`REOPEN_CANDIDATES`:

```markdown
## 🔁 Threads reverificadas

> Threads próprias, abertas na rodada anterior, com réplica do autor desde então. Reverificadas
> contra o HEAD atual nesta rodada.

- [[#f{n} · {rótulo}|f{n}]] — [thread original]({url}) → **{PROCEDE|PROCEDE PARCIALMENTE|NAO PROCEDE}**{, corrigido em [`{sha:0:7}`]({commit_url})}.
```

`SELF_THREADS` vazio → omitir a seção inteira (não escrever "nenhuma", ela só existe quando há o que
recapitular).

### 4c. Elegibilidade de aprovação (`APPROVE_ELIGIBLE`)

O `STATUS` do Step 7 é calculado só com os findings **desta rodada**. Este passo decide se a PR é aprovável sem deixar um bloqueio antigo passar despercebido. O resultado é o fato `approve_eligible` do snapshot do Step 8 e a pré-condição da opção `post-and-approve`.

Se `PR_THREADS_COMPLETE != true`, para qualquer PR, definir `OPEN_BLOCKERS = unknown` e
`APPROVE_ELIGIBLE = false`; não calcular uma lista vazia a partir de `PR_THREADS = null` ou de dados
parciais, nem executar a reverificação de threads como se a coleta estivesse completa. Nesse caso,
a aprovação está indisponível porque bloqueios anteriores não puderam ser verificados. Com a coleta
completa, `IS_OWN_PR == true` também define `APPROVE_ELIGIBLE = false` (o GitHub não permite aprovar
a própria PR) e pula o cálculo abaixo.

Com `PR_THREADS_COMPLETE == true` e `IS_OWN_PR == false`, calcular `OPEN_BLOCKERS` como a união de:

- **Desta rodada:** todo finding `request-change` ou `breaking-change` do `FINAL_REPORT`.
- **Threads abertas (`PR_THREADS.open`) de rodadas anteriores, de qualquer autor, inclusive bot,** cujo primeiro comentário seja bloqueante: banner `request-change` ou `breaking-change` (`badge/request--change` ou `badge/breaking--change` no corpo), ou, para bot, severidade crítica (corpo abrindo com `🔴`, ou tag de severidade `critical`, `high` ou `blocker`). Severidade média ou baixa (`🟡`, `🟢`, `medium`, `low`) de bot **não** bloqueia.
- **Do vault:** finding `request-change` ou `breaking-change` de `PREV_REVIEW_COMMENTS` cuja thread de origem ainda esteja em `PR_THREADS.open` (já coberto pelo item anterior; só vale como pista quando o `url` bate).

**Reverificar antes de contar.** Thread bloqueante que não é própria (`SELF_THREADS` do Passo 4b) também passa pela reverificação do Passo 4b, com a mesma mecânica de fan-out, perguntando se o ponto foi endereçado no `HEAD_SHA`. Só continua em `OPEN_BLOCKERS` a thread cujo veredito não foi `PROCEDE` (`PROCEDE_PARCIALMENTE`, `NAO_PROCEDE`, ou sem como verificar). Isso evita que um alerta de bot já corrigido no código, mas ainda não resolvido na UI, trave a aprovação. Para thread de terceiro essa reverificação só alimenta o `OPEN_BLOCKERS` e o vault: **não** posta réplica, reação nem resolve (isso continua exclusivo do 8b-bis, sobre threads próprias).

`APPROVE_ELIGIBLE` é verdadeiro somente quando a coleção está completa, `IS_OWN_PR == false`, o
`STATUS` é `approved`, `approved-with-suggestions` ou `approved-with-questions` e `OPEN_BLOCKERS`
está vazio. `question`,
`suggestion`, `praise` e `note` nunca entram em `OPEN_BLOCKERS`: pergunta aberta não impede a
aprovação, só ganha o aviso do 8b. Esta é a regra normativa de elegibilidade; o `review-legend.md`
apenas aponta para este passo.

Com `OPEN_BLOCKERS` não vazio, o Step 7 imprime uma linha a mais depois do veredito: `Aprovação
indisponível: {n} bloqueio(s) aberto(s) ({lista curta de f{n} ou thread url}).` Com
`OPEN_BLOCKERS = unknown`, imprimir `Aprovação indisponível: threads indisponiveis (bloqueios
anteriores não verificados).` A mesma frase e o token vão no início de `## 🎯 Veredito & prioridades`
do artefato. Em ambos os casos, `post-and-approve` não entra no menu do 8b.

### 5. Onde gravar

A review **não tem nota própria**: é a seção `## 🔎 Review · PR #N` do board resolvido no 3b, com um
rodada por execução, sem apagar as anteriores (heading e níveis no `review-artifact-template.md`). Sem board resolvido,
nasce um, **perfil review** do template: `<VAULT_ROOT>/0-inbox/YYYY-MM-DD-HHMM-flux-review-pr<N>-<repo-slug>.md`
(sem PR: `flux-review-<repo-slug>-<branch-slug>.md`, com a `case_key` `branch:<owner>/<repo>@<branch>`), `type: pr-review`, com `repo`, `pr_number`,
`context`, `pending_organize: true` e `case_keys` no frontmatter: é o sinal com que a triagem do vault
roteia a nota.

### 6. Renderizar template e gravar

Montar a rodada seguindo o **perfil PR** de `${FLUX_ROOT}/shared/review-artifact-template.md`,
que é o dono do heading da rodada, dos níveis de heading, do painel de findings (que vai para o
`## 📊 Painel` do board), do header de finding por rodada, da disciplina de links, das regras de
escrita, da tradução de STATUS e do cálculo de `size_*`. Nada disso é redefinido aqui.

Preencher com os dados coletados (`PR_URL`, `COMMIT_URL`, `TICKET_URL`, `HEAD_SHA`, `IS_OWN_PR`, tabela
de arquivos, threads/reviews anteriores) + o `FINAL_REPORT` (SUMARIO, COMENTARIOS, CHECKLIST, VEREDITO,
STATUS, PRIORIDADE) + `REOPEN_CANDIDATES` do Passo 4b (findings de reverificação, já incorporados ao
`FINAL_REPORT` pelo Passo 4b-3, mais a recapitulação do 4b-4). Além do template:

- Todo `arquivo:linha` citado (no painel, nos findings, nas prioridades) vira **permalink no
  `HEAD_SHA`**.
- Quando a rodada abrir gate, preencher os Gates com a `GateSpec` validada antes de perguntar e
  atualizar a mesma entrada após a escolha. Sem escolha, preservar `pendente` e não registrar ação.
- Frontmatter do board: os campos do bloco "review" de `board-template.md`, com os valores desta
  rodada, e a `case_key` da PR; a linha desta sessão em `provenance.runs` ganha `review` em `verbs` e,
  com `run_id:` na invocação, `run_id: "{run_id}"`. Board novo grava o `provenance` pelo contrato do
  template (`generator: "flux-review"`), com o checklist antes do Write; board existente não o reescreve.
- Linha na Timeline do board, tipo `review`, com a contagem por badge e o link da seção.

Gravar com Write (board novo) ou Edit (board existente). Sem `VAULT_ROOT` e sem `--save`: imprimir no
chat; com `--save <dir>`, gravar o board em `<dir>/` (`board-template.md`, "Resolver o board"). Com `run_id:` na invocação, registrar o output (item 1 de "Registro do run").

### 7. Resposta no chat

Depois de gravar com sucesso, responda com:

```
Review gravada no board {caminho-completo}, seção 🔎 Review · PR #{n}.

Veredito: {STATUS} — {1 frase do veredito}.
{Se PR_THREADS_COMPLETE != true: Aprovação indisponível: threads indisponiveis (bloqueios anteriores não verificados).}
```

**Não** repita o conteúdo do review no chat. O board é a fonte de verdade.

Em seguida, vá direto para o Step 8 e apresente o GATE no mesmo encerramento do review, sem esperar input adicional do usuário. Se o review **não tem PR number** (branch local sem PR aberta) ou se o `FINAL_REPORT` não retornou nenhum comentário acionável (`request-change`, `breaking-change`, `question`, `suggestion`, `praise`), **pule o Step 8** e termine com a linha `aviso-slack: nao-aplicavel (sem-postagem)`. Exceção: em PR de terceiros (`IS_OWN_PR` falso) com `APPROVE_ELIGIBLE` verdadeiro no Passo 4c, o 8b abre mesmo sem comentário acionável (a PR continua precisando de number). Como `APPROVE_ELIGIBLE` exige `PR_THREADS_COMPLETE == true`, coleta ausente ou incompleta nunca abre o 8b por esta exceção.

### 8. Oferecer ação pós-review (aplicar ou publicar)

Se há PR aberta e comentários acionáveis no review (ou a exceção do Step 7 para veredito aprovar em PR de terceiros), apresentar imediatamente o **GATE** definido em `${FLUX_ROOT}/shared/hitl.md`, junto do encerramento do review. **O conjunto de opções depende de `IS_OWN_PR`** (Step 3): em PR própria, o padrão é aplicar as correções; em PR de terceiros, o padrão é postar inline. Se `REOPEN_CANDIDATES` não estiver vazio no ramo de aprovação, apresentar também a pergunta sobre threads no mesmo encerramento, como GATE separado. Para o protocolo de apresentação, coleta da escolha e fallback do Codex, seguir `${FLUX_ROOT}/shared/hitl.md` e `${FLUX_ROOT}/shared/codex-compat.md`. Com `run_id:` na invocação, registrar cada decisão assim que o usuário escolher (item 2 de "Registro do run").

Antes de apresentar, montar e validar a `GateSpec` de `${FLUX_ROOT}/shared/hitl.md` com o snapshot
do Step 3 e os fatos desta rodada: `STATUS`, comentários acionáveis e `REOPEN_CANDIDATES`. A
propriedade vem **somente** de `ME == PR_AUTHOR`; `IS_ASSIGNED_PR` pode orientar a atribuição da PR,
mas não altera o ramo do menu. Toda opção declara suas pré-condições e só entra se elas forem
verdadeiras. Em especial, `Postar e aprovar` exige PR de terceiro e `approve_eligible` (Passo 4c);
as opções de aplicar, commitar e pushar exigem PR própria. Persistir a spec antes da pergunta e a
escolha, ação e resultado depois, conforme o contrato compartilhado. Se o snapshot faltar ou entrar
em conflito, parar com as opções seguras de esclarecer ou não agir.

Todo caminho do Step 8 termina pelo **passo 8d** (aviso no canal) antes da resposta final: a postagem do 8b, o 8c, `do-nothing`, `do-not-post` e o gate cancelado. A resposta de postagem do 8b é parcial, e a final fecha sempre com a linha `aviso-slack:`.

#### GateSpec do Step 8

O `id` deste gate é `review-post-action`. O snapshot é `{me, pr_author, pr_assignees,
is_own_pr, is_assigned_pr, status, approve_eligible, actionable_findings, reopen_candidates}`, com a origem de cada
fato preservada. O renderer recebe somente as opções elegíveis, na ordem do ramo (8a ou 8b), com o
`label` e a `description` desta tabela; o `effect` é o que se persiste e o que a description tem que
representar (`${FLUX_ROOT}/shared/hitl.md`).

| id | label | description | effect | preconditions |
|---|---|---|---|---|
| `apply-commits` | Aplicar correções em commits semânticos | Aplica os request-change + breaking-change + suggestion acionáveis no working tree, roda a verificação dos arquivos tocados, e commita semanticamente. Não posta nada. Sem push automático. | aplica correções e commita localmente, sem push | `is_own_pr`, há finding acionável |
| `apply-and-push` | Aplicar e dar push | Igual acima, e ao final dá push na branch da PR. | aplica correções, verifica e publica na branch da PR | `is_own_pr`, há finding acionável |
| `post-inline` | Postar comentários inline | Em vez de aplicar, posta o review na PR (mesmo menu de PR de terceiros, sem a opção de aprovar). Útil pra registrar sem mexer no código agora. | publica o subset escolhido como review `COMMENT`, sem aprovar | há comentário acionável |
| `post-and-approve` | Postar e aprovar | Posta a revisão (prioridades + praise inline, event COMMENT) e, só depois de a postagem dar certo e o commit revisado continuar sendo o head da PR, aprova em chamada separada, sem corpo. Aprovar é decisão sua: só acontece se você escolher esta opção. | publica prioridades e praise, confere o HEAD e aprova em chamada separada | `!is_own_pr`, `approve_eligible` |
| `post-priorities-praise` | Prioridades + praise | Posta request-change + breaking-change + itens da lista PRIORIDADE + todos os praise inline, sem aprovar a PR. Padrão histórico do usuário. | publica prioridades e praise como `COMMENT`, sem aprovar | há comentário acionável |
| `post-priorities` | Só prioridades | Posta request-change + breaking-change + itens da lista PRIORIDADE inline. Sem praise. | publica só prioridades como `COMMENT`, sem aprovar | há comentário acionável |
| `post-all` | Tudo | Posta todos os comentários do review (request-change, breaking-change, question, suggestion, praise) inline. note nunca vai. | publica todos os comentários permitidos como `COMMENT`, sem aprovar | há comentário acionável |
| `answer-reverified-threads` | Responder threads reverificadas | Para cada thread própria reaberta com réplica pendente (Passo 4b): posta réplica + reação 👍/👎 + resolve via GraphQL a que procedeu; mantém aberta, com a justificativa, a que não procedeu. Independente de postar review nova. | responde, reage e resolve somente threads que procedem | `reopen_candidates` não vazio |
| `do-nothing` | Não fazer nada | Review fica só no board. Você decide depois. | encerra sem alterar working tree ou GitHub | sempre |
| `do-not-post` | Não postar | Review fica só no board. Eu reviso antes de decidir. | encerra sem publicar no GitHub | sempre |

A recomendada, quando o ramo tem uma, leva `(Recomendado)` no label, nunca é inferida pelo renderer e
é a primeira do ramo. `post-and-approve` nunca é recomendada e fica na penúltima posição, antes da
saída inócua (`${FLUX_ROOT}/shared/hitl.md`, "Como perguntar"). O renderer de cada gate segue
`${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo".

**Segundo gate** (`id: review-reverified-threads`), só no ramo aprovar e com `reopen_candidates` não
vazio, depois do primeiro: "Responder também as threads reverificadas?"

| id | label | description | effect | preconditions |
|---|---|---|---|---|
| `answer-reverified-threads` | Sim (Recomendado) | Executa o 8b-bis para cada thread reverificada: posta a réplica e a reação definidas pelo veredito do Passo 4b; resolve as que procedem e mantém abertas, com a justificativa, as que procedem parcialmente ou não procedem. É independente da publicação de uma review nova e não aprova a PR. | responde, reage e resolve somente threads que procedem | `reopen_candidates` não vazio |
| `keep-reverified-threads` | Não | Não posta réplicas, não reage e não altera o estado das threads reverificadas nesta rodada. | encerra sem tocar nas threads reverificadas | sempre |

**Gate pendente sem resposta:** se o gate cair no fallback numerado e ninguém responder, vale o contrato de `${FLUX_ROOT}/shared/hitl.md`, seção "Execução headless": gravar o sinal antes de encerrar, sem reescrever o schema aqui. O `kind` é o da opção recomendada: `kind` `commit-push` no 8a, `kind` `github-post` no 8b e na segunda pergunta do 8b-bis.

#### 8a. PR do próprio usuário (`IS_OWN_PR == true`)

Postar comentário pra si mesmo não agrega; o valor é aplicar a correção. Antes de perguntar, se a PR ainda não tiver o usuário como assignee, atribuir:

```bash
gh pr edit $PR_NUMBER --repo $REPO_FULL --add-assignee "$ME"
```

Header `Ação na PR?`, question `A PR #{number} é sua. O que fazer com as recomendações do review?`,
opções `apply-commits` (recomendada), `apply-and-push`, `post-inline`, `do-nothing`. As duas primeiras
levam ao **8c**; `post-inline` abre o menu "demais vereditos" do **8b**, com qualquer `STATUS` (o
GitHub não deixa aprovar a própria PR); `do-nothing` segue para o 8d, que declara `sem-postagem`.

#### 8b. PR de terceiros (`IS_OWN_PR == false`) — publicar inline

Header `Postar na PR?`, question `Quer postar algum subset dos comentários direto na PR #{number}?`.
A ordem depende do `STATUS` do Step 7, lido como já impresso, sem reanalisar. Menu que não cabe na
ferramenta, nos dois ramos, segue `${FLUX_ROOT}/shared/hitl.md`, "Menu numerado (fallback e
auto-resolução)":

- **Veredito aprovar** (`approved`, `approved-with-suggestions`, `approved-with-questions`):
  `post-priorities-praise` (recomendada), `post-priorities`, `post-all`, `post-and-approve`,
  `do-not-post`, com as três primeiras na ordem do ramo "Demais vereditos". Em
  `approved-with-questions`, a description de `post-and-approve` acrescenta `Atenção: aprovar libera
  o merge com perguntas ainda abertas.` Sem comentário acionável (exceção do Step 7): só
  `post-and-approve` (posta o corpo e o placar, sem comentários inline, e aprova) e
  `do-not-post`, sem recomendada. Com `reopen_candidates`, o segundo gate, depois deste.
- **Demais vereditos** (`request-changes`, ausente ou não reconhecido) e o `post-inline` do 8a:
  `post-priorities-praise` (recomendada), `post-priorities`, `post-all`, `answer-reverified-threads`
  (só com `reopen_candidates`), `do-not-post`.

> Para rascunhar réplicas às threads abertas da PR, use `${FLUX_CMD}iterate <pr> --dry`.

Se o usuário escolher uma opção de postar (`Postar e aprovar`, `Prioridades + praise`, `Só prioridades` ou `Tudo`), montar a review e postar via `gh api`:

```bash
gh api -X POST repos/{owner}/{repo}/pulls/{number}/reviews --input <json-file>
```

JSON shape esperado:

```json
{
  "event": "COMMENT",
  "body": "<corpo da review — formato canônico em shared/review-body-template.md>",
  "comments": [
    { "path": "...", "line": N, "side": "RIGHT", "body": "[![request-change](https://img.shields.io/badge/request--change-D73A49)](https://pullpo.io/cc?l=request-change) **título** — corpo do comentário em PT-BR." },
    { "path": "...", "start_line": N, "line": M, "side": "RIGHT", "body": "[![praise](https://img.shields.io/badge/praise-22C55E)](https://pullpo.io/cc?l=praise) **título** — ..." }
  ]
}
```

Regras para montar o payload (conforme `review-legend.md` — Banner do badge):

- `event` **sempre** `COMMENT` na postagem, inclusive em `Postar e aprovar`. Nunca `REQUEST_CHANGES` sem pedido explícito separado, e nunca `APPROVE` dentro deste payload: a aprovação de `Postar e aprovar` é uma chamada separada, descrita abaixo.
- Cada comentário usa `side: "RIGHT"`. Range multi-linha → `start_line` + `line`. Linha única → só `line`.
- **Validar os números de linha contra o diff real** antes de postar — os números no markdown do vault podem estar relativos a hunks ou desatualizados. Buscar a linha no novo arquivo (RIGHT side) procurando pelo trecho citado.
- **O `body` da review segue `${FLUX_ROOT}/shared/review-body-template.md`** (fonte única): veredito em negrito no topo, `### Placar dos findings` com a tabela de badges (incluindo os zeros), a linha da legenda, e as seções opcionais de destaque. **Não escrever o corpo em prosa solta.** O placar é **contado a partir do payload que você está postando**, nunca de memória.
- **O rodapé de proveniência do template é obrigatório e fica por último no `body` da review.** Usar
  apenas os valores conhecidos desta sessão (`HARNESS_LABEL`, `FLUX_VERSION`, `MODEL`, `EFFORT`), com
  a apresentação definida em `review-body-template.md`. Omitir `unknown`; nunca inferir valores nem
  usar model/effort de specialists.
- `praise` sobre arquivo inteiro novo (ex: `.changeset/*`) vai no `body` da review (não dá pra inline em "arquivo todo"), como seção com banner próprio, e entra no placar marcado como "no corpo".
- O `body` de cada comentário É o corpo do finding correspondente, que **já abre com o banner-imagem**
  (`[![{badge}]({img-url})]({link-url}) **título** — corpo`). **Confira que cada body começa com `[![`
  (imagem colorida), NUNCA com `[` sozinho (link de texto azul, sem cor — foi a regressão).** Banners
  prontos por badge em `review-legend.md`.
- **Sem em-dashes** nos textos publicados quando `NO_EMDASH == true` (regra global — usar vírgula, dois-pontos, parênteses).
- Se a PR está em repo cross-org sem acesso de escrita, capturar o erro do `gh api` e reportar ao usuário sem retentar.

Após `gh api` retornar sucesso (com `html_url` da review), a resposta de postagem é esta, e a resposta final só sai depois do 8d, que acrescenta a linha `aviso-slack:`:

```
Review postada: {html_url}

{n} inline + {m} praise no corpo. Submetida como COMMENTED (não-bloqueante).
```

**Opção `Postar e aprovar`: aprovação depois da postagem.** A ordem é fixa e a aprovação é uma chamada separada, nunca parte do payload acima:

1. Postar a revisão como descrito acima (`event: COMMENT`), com o mesmo subset da opção `Prioridades + praise` (prioridades + praise); sem comentário acionável, só o corpo e o placar, sem comentários inline.
2. Só se o `gh api` da postagem retornou sucesso, reler o head da PR e comparar com o `HEAD_SHA` guardado no Step 3:

```bash
gh pr view {number} --json headRefOid -q .headRefOid
```

   - Se divergir: **não aprovar**, avisar que a PR mudou desde a revisão e que a revisão postada permanece.
   - Se for igual **e `PR_THREADS_COMPLETE == true`**, aprovar fixando o commit, com corpo vazio (a revisão já foi postada no `COMMENT` anterior):

```bash
gh api -X POST repos/{owner}/{repo}/pulls/{number}/reviews -f event=APPROVE -f commit_id=$HEAD_SHA
```

3. Se a postagem falhou: **não aprovar**, não retentar, e avisar o usuário do erro e de que a PR não foi aprovada.
4. Se a postagem deu certo e a aprovação falhou: **manter a revisão postada**, não desfazer nada, e informar a falha da aprovação (com o erro do `gh api`) e que a PR segue sem aprovação.

   Se `PR_THREADS_COMPLETE != true` em qualquer ponto, bloquear a chamada de aprovação mesmo que
   uma opção antiga ou uma instrução malformada tente acioná-la; manter a postagem `COMMENT` se ela
   já ocorreu e reportar `Aprovação indisponível: threads indisponiveis`.

Resposta no chat de `Postar e aprovar`, em vez da acima: a mesma, acrescida de `PR #{number} aprovada.` quando a aprovação deu certo, `Aprovação falhou: {erro}. A revisão continua postada; a PR não foi aprovada.` quando falhou, ou `A PR mudou desde a revisão; não aprovei. A revisão continua postada.` quando o head divergiu.

Se o usuário escolher "Não postar" ou cancelar a question, nada é postado: seguir para o 8d, que fecha com `aviso-slack: nao-aplicavel (sem-postagem)`.

Depois de uma postagem que deu certo, seguir para o **8d** antes de responder.

Se o usuário escolher `Responder threads reverificadas` (ou `Sim` na segunda pergunta), seguir para
**8b-bis**; é independente da postagem de uma review nova.

#### 8b-bis. Fechar as threads reverificadas do Passo 4b

Só existe quando `REOPEN_CANDIDATES` não está vazio (Passo 4b). **Usa exatamente os três comandos do
Passo 7 de `${FLUX_ROOT}/skills/iterate/SKILL.md` — reply via `pulls/{n}/comments/<databaseId>/replies`,
reação via `pulls/comments/<databaseId>/reactions`, resolve via a mutation GraphQL
`resolveReviewThread` (usar `thread_id`, o NODE id `PRRT_...`, não o `databaseId`) — inclusive a mesma cautela de zsh
(processar um id por vez; passar a lista inteira concatenada devolve `NOT_FOUND`). Não redigitar os
comandos aqui: o que este passo acrescenta é só a decisão de QUANDO usar cada um**, conforme o veredito
do Passo 4b:

| veredito | réplica | reação | resolve? |
|---|---|---|---|
| `PROCEDE` | confirma a correção, cita `arquivo:linha` do estado atual e o commit (`commit_url`, se houver) | 👍 (`+1`) | **sim** |
| `PROCEDE_PARCIALMENTE` | reconhece o que foi corrigido e nomeia o que falta, sem fechar o assunto | 👍 (`+1`) | **não** — fica aberta, pendente do restante |
| `NAO_PROCEDE` | defende por que a thread segue aberta, com a `justificativa` do Passo 4b | 👎 (`-1`) | **não** — fica aberta, com a justificativa registrada |

Réplica sempre em PT-BR, com acentuação correta, sem em-dash quando `NO_EMDASH == true`. Ao final,
responder no chat:

```
Threads reverificadas: {n} procedem (resolvidas) · {n} parciais (mantidas abertas) · {n} não procedem (mantidas abertas, com justificativa).
```

#### 8c. Aplicar correções (modo PR própria)

Aplicar no working tree as correções **acionáveis** do review: `request-change` (obrigatórias), `breaking-change` (obrigatórias) e `suggestion`/`question` acionáveis (mudança concreta de código). **Pular** `praise` (elogios), `note` (notas internas) e itens que sejam só "considerar/avaliar" sem ação definida.

Regras:

- **Verificar antes de aplicar:** cada finding deve ser confirmado contra o código real. Se um item for improcedente na verificação, NÃO aplicar, e registrar no resumo final por que foi pulado. Se for uma decisão de design genuinamente ambígua (trade-off real), perguntar ao usuário em vez de chutar.
- **3-file gate:** se as correções tocarem **mais de 3 arquivos**, NÃO edite direto — delegue a um agente de implementação (`general-purpose` ou específico) com instruções precisas: arquivos, edições exatas, comandos de verificação e mensagem(ns) de commit. Para <= 3 arquivos, pode aplicar direto.
- **Verificação obrigatória** nos arquivos tocados, antes de commitar: typecheck + lint + os testes unitários afetados. Respeitar a versão de Node pinada do repo (`.nvmrc` via fnm/nvm) quando houver. Se algum gate falhar por motivo ambiental (registry/auth/deps faltando), confirmar que é idêntico ao baseline `main` e registrar; se falhar por causa da mudança, corrigir antes de commitar.
- **Commits semânticos:** Conventional Commits + emoji, PT-BR com acentuação correta. Agrupar por tema (um commit por finding ou por grupo coerente, a critério). Trailer **obrigatório** `Co-Authored-By: Claude <noreply@anthropic.com>` via HEREDOC. Se o repo tiver hook (husky/lint-staged) quebrado por ambiente, usar `--no-verify` e registrar o motivo.
- **Push:** só na opção 2 (Aplicar e dar push), e só na branch `headRefName` da PR (nunca `main`). Opção 1 deixa os commits locais.
- **Nunca** postar comentário, aprovar nem mergear neste modo (aprovar só existe na opção `Postar e aprovar` do 8b, em PR de terceiros com `APPROVE_ELIGIBLE`).
- **Atualizar a descrição da PR** quando a correção mudar materialmente o que a PR faz (ex.: removeu/alterou algo descrito no corpo): editar via `gh pr edit $PR_NUMBER --repo $REPO_FULL --body-file <arquivo>`. Sem em-dashes quando `NO_EMDASH == true` (texto externo).

Resposta no chat ao final: tabela curta `{finding | aplicado/pulado | arquivos}`, depois `{commit(s) SHA, resultado da verificação, e range de push se houve}`. Sinalizar findings pulados (improcedentes/ambíguos) e o que precisa de decisão do usuário.

#### 8d. Aviso no canal de PR (nunca posta)

Roda em **todo** caminho que passou pelo Step 8, antes da resposta final: depois da postagem do 8b (com ou
sem aprovação), e também quando o usuário escolheu `do-not-post` ou `do-nothing`, cancelou o gate ou o 8c
aplicou correções. Elegibilidade e declaração têm fonte única em `${FLUX_ROOT}/shared/slack-directory.md`,
seção "Aviso no canal de PR: elegibilidade e declaração"; a lista de motivos não se repete aqui.

1. Resolver `directory_status` (campo `slack` do `flux preflight --json`, ou a leitura do manifesto e do
   arquivo). Afirmar que o diretório não existe sem essa leitura é falha do elo.
2. Aplicar a ordem de motivos do shared. Nada foi postado nesta execução (`do-not-post`, `do-nothing`,
   falha na postagem, 8c): `sem-postagem`, sem gate.
3. Elegível: o desfecho escolhe o intent do canal.

| desfecho | intent |
|---|---|
| `Postar e aprovar` com a aprovação feita, sem comentário inline além de `praise` | `review-aprovada` |
| `Postar e aprovar` com a aprovação feita e ao menos um comentário inline que não seja `praise` | `review-aprovada-com-comentarios` |
| postagem sem aprovar, **rodada 2 em diante**, com ao menos um comentário inline que não seja `praise` | `review-novos-pontos` |
| postagem sem aprovar na 1ª rodada, ou rodada 2+ sem comentário além de `praise` (inclui aprovação que falhou ou com head divergente) | `review-comentada` |

Rodada 2 em diante = há rodada anterior desta PR no vault (Passo 3b) **ou** review anterior da própria
conta (`ME`) na PR, ambos lidos **antes** da postagem (Step 3 e 3b), nunca depois: a review recém-postada
não conta. Os dois sinais só contam rodadas, nunca mudam o conteúdo do review.

4. Algum canal do diretório com o intent do desfecho: abrir o gate `review-slack-notice` (`GateSpec` de
   `${FLUX_ROOT}/shared/hitl.md`; renderer conforme "Auto-resolução por tempo" do mesmo arquivo),
   single-select, "Avisar no canal de PR ({desfecho})?". O `snapshot` é `{directory_status, intent,
   canais_com_o_intent, rodada, desfecho}`.

| id | label | description | effect | preconditions |
|---|---|---|---|---|
| `draft-notice` | Rascunhar aviso em `<nome do canal>` | Roda o `${FLUX_CMD}reply` com o intent do desfecho: acha o pedido de review no canal, rascunha a réplica na thread dele, mostra o preview e só então salva o rascunho. Nunca posta. | delega ao `reply`, que salva rascunho no Slack | canal com o intent do desfecho |
| `skip-notice` | Agora não | Não avisa no canal. | encerra sem tocar no Slack | sempre |

   Uma opção `draft-notice` por canal, na ordem do diretório. Com um canal só, ela leva `(Recomendado)`;
   com mais de um, nenhuma é recomendada.
5. Aceitar roda `${FLUX_CMD}reply` com uma frase de `match` literal do intent do desfecho (a primeira da
   lista), o nome do canal (primeiro alias; sem `aliases`, o slug) e a URL completa da PR
   (`https://github.com/<REPO_FULL>/pull/<PR_NUMBER>`), tudo numa string entre aspas. O `reply` acha a
   mensagem do pedido no canal, rascunha a réplica na thread dela marcando quem pediu, **mostra o preview**
   e só então salva o rascunho. O review não lê o Slack, não posta e não salva rascunho. O veredito
   (`approved` ou `commented`) é conhecido pela sessão e alimenta o gate de status do `reply`.
6. Canal sem o intent do desfecho, mas com `review-feita`: sem gate, e a resposta ganha uma linha antes da
   do `aviso-slack:`: `Para avisar no canal: ${FLUX_CMD}reply avisar review feita na PR #{number} em <alias do
   canal>` (com mais de um canal, o alias de cada um; com `FLUX_CMD` indisponível, omitir a linha). O motivo
   declarado é `sem-intent-no-canal`.

A resposta final do review termina **sempre** com a linha de declaração do shared, uma por execução:
`aviso-slack: oferecido ({intent})` quando o gate abriu (qualquer escolha) ou
`aviso-slack: nao-aplicavel ({motivo})`. Com `run_id:` na invocação, registrar o gate do 8d (item 2 de
"Registro do run").

## Pipeline `doc` (review de documento / RFC)

Espelha o pipeline `pr` em estrutura (coletar → delegar → gravar → ofertar ação), mas o artefato é
um documento de prosa, não um diff. Out of scope (mesma disciplina do `pr`): nunca postar/editar no
Google Doc, nunca commitar/mexer em repo, exceto a etapa Bootstrap (que é opt-in e mira só o
repositório de suites do perfil, nunca o repo revisado). Escreve **apenas** o arquivo no vault.

### d1. Resolver o target e buscar o doc

Extrair o `docId` do URL (`docs.google.com/document/d/{docId}/...` ou `drive.google.com/.../d/{docId}`).

Buscar metadados e conteúdo via MCP de documentos, usando o prefixo `${MCP_DOCS}` resolvido do
manifesto (campo `mcp.docs` — ver `${FLUX_ROOT}/shared/flux-context.md`). Os nomes abaixo são os do
servidor de referência; num servidor diferente, localizar as tools daquele prefixo que atendem às
mesmas capacidades (metadados, conteúdo com comentários):

```
${MCP_DOCS}__get_file_metadata  { fileId: docId }
${MCP_DOCS}__read_file_content  { fileId: docId, includeComments: true }
```

Guardar: `DOC_TITLE`, `DOC_AUTHOR` (responsável, se aparecer no corpo/metadata), `DOC_UPDATED`
(última atualização), `DOC_TEXT` (conteúdo), `DOC_COMMENTS` (comentários já existentes — análogo às
threads de PR). Se a leitura falhar (sem acesso / mime não suportado), abortar com mensagem clara e
**não** gravar arquivo parcial.

**Detectar autoria (decide a seção de respostas e o menu do d8).** Guardar `IS_OWN_DOC` (bool):
`true` quando o e-mail/nome do usuário aparece como autor no corpo do doc (linhas do tipo "escrito
por", "autor", "responsável") **ou** quando ele é owner/writer do arquivo no Drive. Quando o corpo
não deixar claro, confirmar com:

```
${MCP_DOCS}__get_file_permissions  { fileId: docId }
```

Co-autoria conta como própria. Na dúvida irredutível, `IS_OWN_DOC = true` (respostas a mais custam
menos que respostas a menos).

**Guardar `OPEN_THREADS`** = os `commentThreads` com `status: OPEN`, cada um com `{n, autor, texto
verbatim, trecho ancorado, commentId}`. O trecho ancorado sai dos marcadores
`<comment_start id=...>...<comment_end id=...>` do `DOC_TEXT`: casar o `id` com o `commentId` da
thread. Threads `RESOLVED` viram contexto (não repetir o ponto), não entram em `OPEN_THREADS`.

### d2. Rodadas anteriores (vault)

Mesma resolução do 3b com a `case_key` `doc:<file_id>`; nota legada `flux-review-doc-*` com o mesmo
`source_url` também conta. Da rodada mais recente, os comentários de review viram
`PREV_REVIEW_COMMENTS` (o subagente não repete o que já foi coberto). Nenhuma: `null`.

### d3. Detectar repos referenciados + checkouts locais

Varrer `DOC_TEXT` por sinais de repo: nomes de repo de `REPOS`, nomes de pacote correspondentes, e paths de arquivo reconhecíveis. Para cada repo detectado, resolver o checkout local (confirmar com `ls`). Guardar `REFERENCED_REPOS` = lista de `{slug, checkout_path|null}`.

Para cada repo com suite de specialists no ambiente e sem `--solo`, invocar o orquestrador de specialists correspondente (mesma mecânica do Step 4 do pipeline `pr`), passando os trechos do doc que falam daquele repo como `scope`, e guardar os `AGENT_REPORT`(s). Repos sem suite → sem enrichment; o subagent lê o checkout direto.

### d4. Delegar ao `<DOC_REVIEWER>`

Use a Task tool com `subagent_type: <DOC_REVIEWER>`, passando:
- `DOC_TEXT`, metadados (`DOC_TITLE`, `DOC_AUTHOR`, `DOC_UPDATED`, URL)
- `DOC_COMMENTS` (comentários existentes — não repetir pontos já levantados)
- `OPEN_THREADS` + `IS_OWN_DOC`
- `PREV_REVIEW_COMMENTS`
- `REFERENCED_REPOS` com os checkout paths (instrução: verificar toda afirmação de código contra o arquivo real)
- `AGENT_REPORT`(s) quando houver (como evidência, não verdade cega)

O subagent retorna `SUMARIO`, `COMENTARIOS` (cada um com **Trecho no doc** + **Comentário**, ancorado
em `§seção "trecho verbatim"`), `CHECKLIST`, `VEREDITO`, `STATUS`, `PRIORIDADE`, `RESUMO` e `RESUMO_EXEC` (que viram o `Resumo` e o `Resumo executivo` da rodada, nunca um heading `TL;DR`).
Guardar como `FINAL_REPORT`. Se o output vier mal formatado, mostrar o erro e não gravar.

**Instruções obrigatórias ao subagent (as três vêm das disciplinas de amarração e ações do template):**

1. **Amarrar todo finding ao trecho**, conforme a seção "Amarração de trechos" do
   `review-artifact-template.md`: trecho verbatim curto no header, trecho completo no campo
   `Trecho no doc:`, verbatim de verdade (inclusive erros de grafia, que é o que torna o ponto
   localizável por Ctrl+F no Doc). Finding sem trecho amarrado é output mal formatado, rejeitar.
2. **Findings enxutos:** cada finding carrega o problema, a evidência e o link para a ação que o
   resolve (campo `Achado:` na ação correspondente). Não incluir ficha de edição nem texto de resposta
   dentro do finding — isso vai nas ações.
3. **Quando `IS_OWN_DOC == true`, retornar `ACOES`** no formato exato da seção
   `## ⚡ Ações no documento` do `review-artifact-template.md` (vocabulário fechado `SUBSTITUIR` /
   `ACRESCENTAR` / `DELETAR` / `RESPONDER` / `PERGUNTAR`; numeração contínua; ordem de execução:
   edições antes das respostas que elas sustentam; `Depende de` em toda `RESPONDER`; `Inserir` sempre
   em texto final colável, nunca em forma de instrução; cobertura total: toda thread de `OPEN_THREADS`
   tem sua `RESPONDER`, inclusive as sem resposta boa ainda — essas viram `Veredito: precisa de dado
   que não tenho`). Ação sem campo `Achado:`, finding acionável sem ação correspondente, thread `OPEN`
   sem `RESPONDER`, ou `Inserir` em forma de instrução são output mal formatado: rejeitar e pedir de
   novo. Se `IS_OWN_DOC == false`, não gerar `ACOES`.

### d5. Onde gravar

Seção `## 🔎 Review · doc <título>` do board resolvido no d2, uma rodada por execução (heading no template). Sem
board, nasce um no perfil review: `<VAULT_ROOT>/0-inbox/YYYY-MM-DD-HHMM-flux-review-doc-{slug}.md`,
`type: doc-review`.

### d6. Renderizar template e gravar

Montar o artefato seguindo o **perfil doc** de `${FLUX_ROOT}/shared/review-artifact-template.md`
— mesma espinha visual do perfil PR (metadados linkados, 🎯 Veredito → 📊 Painel de findings →
⚡ Ações no documento (quando `IS_OWN_DOC == true`) → 🔎 Findings → 📎 Escopo → ✅ Ação → 🔗 Cobertura),
adaptada a documento:

- Âncora de cada finding é `§seção "trecho verbatim"` (não `arquivo:linha`), nos **três** lugares que
  a seção "Amarração de trechos" do template exige (header, campo `Trecho no doc:`, coluna `local` do
  painel). Sem `head_sha`/permalink de código; quando o doc afirmar algo sobre um repo, linkar o
  permalink no branch default do repo citado.
- Frontmatter do board: `source_url`, `own_doc`, `counts`, `actions: {N}` (quando
  `IS_OWN_DOC == true`) e `status` da rodada mais recente, mais `case_keys` e a linha desta sessão em `provenance.runs`.
- `📎 Escopo` vira "Repos referenciados" (lista linkada). `Resumo` e `Resumo executivo` ao final da
  rodada, conforme o perfil doc do template (sem heading `TL;DR`).
- **Quando `IS_OWN_DOC == true`: gravar `## ⚡ Ações no documento`** logo após o painel e antes de
  `## 🔎 Findings`, preenchida com o `ACOES` retornado pelo subagent (seção d4). É obrigatória, não
  opt-in. Se `OPEN_THREADS` estiver vazio e não houver ação de edição, a seção entra com a linha
  "Nenhuma ação pendente." (para o leitor saber que foi verificado, não esquecido). Findings ficam
  enxutos: problema + evidência + link `[[#fN · rótulo|fN]]` para a ação que resolve. Sem ficha de
  edição nem texto de resposta dentro do finding.
- Quando `IS_OWN_DOC == false`: sem seção `⚡ Ações no documento`. Sugestões ficam em prosa nos findings.
- Disciplina de links, regra de ouro do painel, regras de escrita e tradução de STATUS: todas no template.

Gravar com Write (board novo) ou Edit (board existente), no board do Step d5.

### d7. Resposta no chat

```
Review do doc gravada no board {caminho-completo}.

Veredito: {STATUS} — {1 frase do veredito}.
```

Não repetir o conteúdo do review no chat. O arquivo é a fonte de verdade.

### d8. Ação pós-review (doc)

Documentos não aceitam comentário inline via API neste fluxo. Após gravar, oferecer via GATE
(`${FLUX_ROOT}/shared/hitl.md`), single-select, com o menu conforme `IS_OWN_DOC` (em doc próprio as
ações e réplicas já estão na rodada).

#### d8a. Doc próprio (`IS_OWN_DOC == true`)

Gate pendente sem resposta: `kind` `issue-write` (a opção recomendada cria issues), conforme `${FLUX_ROOT}/shared/hitl.md`, seção "Execução headless".

- **Header:** `Ação no doc?`
- **Question:** `O review de "{DOC_TITLE}" está no vault com as ações prontas. O que fazer a seguir?`
- **Options (nessa ordem):**
  1. `Criar issues no Linear a partir dos blockers (Recomendado)` — para cada `request-change` e
     `breaking-change` com ação correspondente, abre uma issue no Linear (projeto/time do perfil
     resolvido) com o título do finding, a ação exata como descrição e o link do vault. Não altera o
     doc. **Só é oferecida quando `LINEAR_ORG` está declarado no perfil**; sem ele, cai direto na
     opção 2.
  2. `Não fazer nada agora` — o artefato fica no vault; as ações e réplicas estão lá quando precisar.

#### d8b. Doc de terceiros (`IS_OWN_DOC == false`)

- **Header:** `Ação no doc?`
- **Question:** `O que fazer com os comentários do review de "{DOC_TITLE}"?`
- **Options (nessa ordem):**
  1. `Gerar bloco "comentários para colar no Doc" (Recomendado)` — anexa ao final do arquivo do
     vault um bloco com os `request-change` + `breaking-change` + `question` + `praise` formatados
     para colar manualmente no Google Doc (cada um com o trecho a marcar). Não posta nada.
  2. `Não fazer nada` — review fica só no board.

Em seguida (independente da escolha), seguir para a etapa **Bootstrap de repo-owner** se algum repo
referenciado não tiver suite no ambiente.

## Bootstrap de specialists (repo sem suite local)

Acionada em **qualquer verbo**, depois de gravar o artefato, quando **L2 está ausente** para o repo.

Contrato completo (quando oferecer, como a oferta é redigida, o que a suite contém):
`${FLUX_ROOT}/shared/bootstrap-specialists.md`. **Não duplicar a lógica aqui.**

**Aceitar dispara `${FLUX_CMD}equip <repo> --agents-only`**, que gera e tem os gates de escrita; o
review só oferece. A suite gerada é **L2, fora do repositório**; agents de review do próprio repo são
L3, já entraram por descoberta, e o `equip` não os toca.

## Notas finais

- Sem em-dashes (—) em qualquer texto que o usuário possa colar ou postar (review, commit, issue, bloco para o Doc) quando `NO_EMDASH == true`
- Sempre PT-BR com acentuação correta no conteúdo do review (frontmatter pode ficar em inglês onde já era padrão: `type`, `status`)
- Se o subagent retornar erro ou output mal formatado, mostre o erro e **não** grave arquivo parcial
- Se faltar `gh` autenticado (pipelines `pr` e Bootstrap), peça ao usuário pra rodar `gh auth login` e aborte
- Se o Drive MCP não estiver disponível/autenticado (pipeline `doc`), avise e aborte sem gravar parcial
