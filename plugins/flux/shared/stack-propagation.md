# Propagação em pilha — levar um ajuste do slice N para os slices de cima

> Fonte única do protocolo "um slice de uma pilha de PRs mudou; levar a mudança para todos os que
> estão empilhados em cima dele, numa rodada só". Referenciada pelo `flux:land` (modo `--restack` e
> detecção no watch). **Não duplicar esta lógica** nos verbos: apontar para cá.
>
> Complementa `${FLUX_ROOT}/shared/merge-conflict-gate.md`, de onde herda a classificação de
> conflito (seção 2), a disciplina de push com lease e o tratamento de resolução retida (seção 5), com uma exceção
> declarada na seção 6 (quem faz o push), e
> `${FLUX_ROOT}/shared/worktree-discipline.md`, que diz onde cada branch é reescrita.

## Princípio

**A pilha é a unidade, não a PR.** Um ajuste no slice 1 de uma pilha de M PRs é **um** evento, e
propagá-lo é **uma** operação: reescrever a cadeia de baixo para cima, validar uma vez no topo e
publicar. Tratá-lo como M eventos independentes (um iterate por PR, um tick por PR, um quality gate
por PR) é o que transforma uma operação de segundos numa de dezenas de minutos.

> **Medição que originou este shared** (LAB-438, 2026-11-25): em três propagações reais, rebase e
> push ocuparam menos de 5% do tempo. O que custou foi revalidar cada branch, em série, depois de
> cada rebase (48%), mais a geração do modelo entre as chamadas (26%). E em nenhuma das três a
> propagação passou pelo `flux:land`: ele só traz a base para uma PR quando ela fica `CONFLICTING` ou
> quando chega thread nova, e um ajuste pedido no chat não produz nenhum dos dois.

## Quando aplicar

- **Gatilho explícito:** `${FLUX_CMD}land ... --restack`.
- **Gatilho detectado:** no `flux:land`, a cada passada e a cada tick do watch, uma aresta pai → filho
  da pilha defasada (abaixo) dispara a propagação daquela pilha.
- **Uma tentativa por par de SHAs.** Se a propagação de uma aresta terminou sem publicá-la (bloqueio,
  abort, folha vermelha), o elo guarda os tips remotos de pai e filho de depois da
  rodada, e não redespacha aquela aresta enquanto os dois forem os mesmos. A reentrada do watch, que
  repete o mesmo input (inclusive o gatilho explícito), não libera nada: o elo a reconhece como
  reentrada (abaixo). É a regra "uma tentativa por SHA da base" da seção 5 do
  `merge-conflict-gate.md`, aplicada à aresta, mas a chave é o par `{paiSha, filhoSha}`, não o SHA
  da base. Lease recusado e análise obsoleta (seção 4) **não** consomem a
  tentativa, como no gate: quem andou foi a branch, e a próxima rodada tenta de novo depois do
  refetch. No `flux:land`, o campo é `restackAttemptedAt`.
- **Zerar a guarda: só uma invocação manual com o gatilho explícito.** O elo distingue as duas
  origens por um marcador próprio, sem depender de id de sessão do harness: ao reagendar o watch, ele
  acrescenta ao input repetido um marcador interno com o id da invocação que o agendou. Invocação
  **sem** o marcador é manual (do usuário ou de outro elo): ganha id novo, gravado no estado do elo, e,
  se traz o gatilho explícito, zera a guarda de todas as PRs da entrega antes de detectar. Invocação
  **com** o marcador é reentrada e nunca zera; se o id do marcador não é o último gravado, outra
  invocação assumiu o watch, e a reentrada é obsoleta: não escreve nada e encerra sem reagendar.
  Zerar é o caminho para pedir nova tentativa depois de um destravamento manual que não muda tip
  remoto (limpar `worktree-retida`, publicar à mão), sem empurrar commit artificial, e vale em
  qualquer harness em que o elo roda e na mesma sessão: repetir o gatilho explícito à mão zera de novo. Modo de falha
  conhecido: se o marcador se perder na reentrada, ela parece manual; só zera se trouxer o gatilho
  explícito, e aí repropaga a pilha uma vez antes de a guarda voltar a valer. A mecânica (nome do
  marcador, script que cunha o id e grava o estado) é do elo; no `flux:land`, fase 4a.
- **Sem despacho possível**, porque o `FLUX_CMD` não é utilizável (`UNAVAILABLE`, o caso do Codex)
  ou porque não há como despachar subagente: a defasagem é só **reportada** como `pilha defasada`, a
  PR de cima entra em `hold` e nada é reescrito. Nunca propagar na main como consolo (seção 7). O elo
  declara a perda no banner, em `degradacoes:`, com o token `pilha so reportada`
  (`${FLUX_ROOT}/shared/preflight.md`, "Tokens canônicos de `degradacoes:`").
- **Nunca** em fluxo read-only (`flux:peek`, `flux:review`, `--dry`): lá a defasagem é **reportada**,
  nada é reescrito.

## 1. Detectar a pilha e a defasagem

A pilha é a árvore formada pelas PRs da entrega cujo `baseRefName` é o `headRefName` de outra PR da
entrega. A raiz de cada árvore tem como base a branch default do repo. A fonte é a descoberta do
próprio elo, em qualquer caminho por onde a PR entrou (busca por ticket, cross-check por branch, PR
passada por URL), sem depender de haver um ticket: o que importa é que toda PR da entrega traga
estes campos, e que a listagem cubra **todos** os estados, porque um pai já mergeado continua no
grafo, e é ele que denuncia o caso do squash abaixo. Por exemplo:

```bash
gh pr list --repo "$REPO_FULL" --state all --search "$TICKET" \
  --json number,state,headRefName,baseRefName,headRefOid,isCrossRepository,author
gh pr view "$PR_URL" --json number,state,headRefName,baseRefName,headRefOid,isCrossRepository,author
```

Depois que o GitHub reaponta a base do filho de um pai mergeado, a aresta some da leitura atual. Por
isso o elo **guarda o grafo** (a aresta e o `baseRefName` de cada PR) no estado dele, e a detecção
compara com o grafo da leitura anterior, não só com a atual.

Uma aresta pai → filho está **defasada** quando o tip do pai não é ancestral do filho:

```bash
git -C "$REPO_PATH" fetch origin -q
git -C "$REPO_PATH" merge-base --is-ancestor "origin/$PAI" "origin/$FILHO" || echo defasada
```

Esse é o sinal que faltava: ele não depende de `mergeable`, de thread, nem de o GitHub ter
recomputado nada. Barato, local, determinístico, e roda na main (é metadado, não leitura de código).

Um pai **mergeado** tem regra própria, e o sinal é o `state: MERGED` da PR do pai, não a
ancestralidade: sem `fetch --prune`, o `origin/$PAI` velho continua no clone e o `--is-ancestor`
passa. O jeito do merge decide o que fazer, e o `headRefOid` do pai (que a descoberta traz) é o que
distingue:

- **Squash ou rebase-merge** (`git merge-base --is-ancestor "$HEAD_OID_PAI" "origin/$DEFAULT"`
  falha): a base recebeu commits reescritos e o filho ainda carrega os originais. Conta como
  defasagem: o filho é reescrito sobre a branch default (seção 4) e a base dele passa a ser ela.
- **Merge commit** (o mesmo teste passa): o filho já contém o pai, nada é reescrito. Só a base é
  reapontada (seção 6), sem rebase e sem push.

## 2. Pré-condições (bloqueiam a pilha antes de qualquer escrita)

Conferir para **toda** branch da pilha que seria reescrita, antes de reescrever a primeira. `ME` é o
login de quem roda o elo, `gh api user -q .login`, resolvido uma vez por rodada. A checagem de
coautoria usa o `STACKED` da seção 3, que só lê: por isso a seção 3 roda antes desta conferência, e
nada é escrito até as duas passarem.

| condição | efeito |
|---|---|
| PR de terceiro (`author.login != ME`) ou `isCrossRepository` | **bloqueia a pilha**: `bloqueado:terceiro` |
| branch coautorada (mais de um autor em `git log --format='%ae' "${STACKED[$FILHO]}..origin/$FILHO" \| sort -u`) | **bloqueia a pilha**: `bloqueado:coautorada` |
| repo declara merge como convenção (passo 1 da seção 3 do gate) | **bloqueia a pilha**: `bloqueado:convencao-merge`, e o elo a põe em `hold` com o motivo |
| PR aberta com base numa branch reescrita e fora da pilha (`gh pr list --repo "$REPO_FULL" --base "$BRANCH" --state open --json number`) | **bloqueia a pilha**: `bloqueado:filho-fora-da-entrega` |
| worktree local atrás do remoto | **não bloqueia**: sincronizar com `--ff-only` na sincronização abaixo, nunca reescrever o estado velho |
| worktree à frente do remoto, divergida ou suja | segue só se o descarte condicionado da seção 5 do `merge-conflict-gate.md` se aplica (`HEAD == retainedResolutionSha` **e** `status --porcelain` vazio), e o descarte roda na sincronização abaixo, antes do `pull`. Qualquer outra situação: **bloqueia a pilha**, `bloqueado:worktree-retida` |
| threads abertas ancoradas em linha | **não bloqueia** (exceção da seção 3 do gate: o custo das threads virarem `isOutdated` é aceito) |
| a branch é base de outra PR | **não bloqueia**: é a definição de pilha |

Uma pilha com um único bloqueio não é propagada em parte. Reescrever a metade de baixo e parar no
meio deixa a pilha num estado que nenhum dos dois lados reconhece.

**Sincronizar todas as worktrees antes da primeira reescrita.** Passada a tabela, e com os SHAs da
seção 3 já registrados, cada branch da pilha que seria reescrita tem a worktree dela sincronizada com
o remoto exatamente como no item 2 da seção 4 do `merge-conflict-gate.md`: primeiro o descarte
condicionado, quando a tabela acima o liberou, depois `git -C "$WORKTREE" pull --ff-only`. Em
seguida, `HEAD` de cada uma tem que ser igual a `LEASE[$BRANCH]`. A sincronização só descarta o que
a tabela liberou e avança: nenhuma branch é reescrita aqui. Qualquer falha (pull recusado, `HEAD`
diferente do lease) **bloqueia a pilha** como `bloqueado:sincronia`, antes de a primeira branch ser
reescrita, e consome a tentativa (seção "Quando aplicar"). Sem isso, rebasear a branch local
reescreve um estado velho, e o lease da seção 6, que vem de `origin/$BRANCH`, aceita o push que apaga
os commits remotos.

## 3. Registrar os dois SHAs de cada aresta

Antes de reescrever qualquer coisa, guardar, para **cada** branch da pilha, dois SHAs completos
(nunca curtos):

- **`LEASE[$BRANCH]`**: o tip remoto atual da branch, `git rev-parse "origin/$BRANCH"`. É o lease do
  push (seção 6).
- **`STACKED[$FILHO]`**: o tip do pai **sobre o qual o filho foi empilhado**, que é o limite de baixo
  do `--onto` (seção 4). Não é o tip atual do pai: quando o ajuste reescreveu o pai (`--amend`,
  rebase, squash), o tip atual já não tem nada em comum com o que o filho carrega.

`STACKED` se resolve nesta ordem, parando no primeiro candidato que existir **e** for ancestral do
filho (`git -C "$REPO_PATH" merge-base --is-ancestor "$CANDIDATO" "origin/$FILHO"`). Candidato que
não é ancestral passa ao próximo degrau:

1. O `stackedOn` daquela aresta no estado do elo. O elo o grava em dois momentos: em toda leitura em
   que a aresta **não** está defasada (o tip do pai), e no retorno de toda branch `publicada` (o SHA
   completo do `NOVO_PAI` usado no rebase dela, contrato da seção 7). Sem o segundo, um novo ajuste
   no pai antes da próxima leitura limpa faria a cascata escolher o tip de antes da propagação.
2. `git -C "$REPO_PATH" merge-base --fork-point "origin/$PAI" "origin/$FILHO"`, que usa o reflog do
   ref remoto do pai no clone local. Funciona quando o clone já tinha buscado o pai antes do ajuste.
3. Nenhum dos dois: `bloqueado:tip-desconhecido` para aquela aresta e para tudo acima dela.

**Nunca** o `merge-base` simples. Num pai reescrito ele devolve o ponto anterior ao pai inteiro, e o
rebase reaplica os commits antigos do pai por cima dos novos. Ensaio (pilha de três branches, remoto
bare, ajuste no slice 1 por `--amend` na mesma linha): com o tip atual do pai como limite, o commit
antigo voltou e conflitou exatamente na linha ajustada, e "resolver" esse conflito como mecânico
reverteria o ajuste. Com o `--fork-point`, o rebase passou limpo e o slice 2 ficou com o ajuste.

Pai mergeado por squash ou rebase-merge e branch apagada: vale a mesma cascata, e o `stackedOn`
costuma ser a única fonte, porque o ref remoto sumiu.

## 4. Reescrever a cadeia, de baixo para cima

Em ordem topológica (pai antes de filho), cada filho é reescrito **na worktree dele**, resolvida por
`${FLUX_ROOT}/shared/worktree-discipline.md`.

As worktrees já chegam aqui sincronizadas e conferidas contra o lease (seção 2, "Sincronizar todas
as worktrees antes da primeira reescrita").

```bash
git -C "$WORKTREE_FILHO" rebase --onto "$NOVO_PAI" "${STACKED[$FILHO]}" "$FILHO"
```

- `NOVO_PAI` é `refs/heads/$PAI` quando o pai foi reescrito nesta mesma rodada (os refs são
  compartilhados entre as worktrees do repo), `origin/$PAI` quando não foi, e `origin/$DEFAULT`
  quando o pai foi mergeado por squash ou rebase-merge. O SHA completo dele
  (`git rev-parse "$NOVO_PAI"`, no momento do rebase) vai no retorno como `stackedOn` (seção 7).
- Conflito durante o rebase: o executor é o consumidor da seção 2 do `merge-conflict-gate.md`, sem
  regra própria. Consulta os specialists read-only pelo "Modo de assessoria de conflito" de
  `${FLUX_ROOT}/shared/review-agents.md` (`purpose: merge-conflict`), com `CONFLICT_FILES`, o contexto
  dos dois lados e, por aresta, `BASE_SHA` = `git rev-parse "$NOVO_PAI"` no momento do rebase (pode
  ser ref local reescrita nesta rodada) e `PR_SHA` = `LEASE[$FILHO]` (seção 3). Pareceres, fallback
  genérico e quando cair nele são os da seção 2 do gate; a pilha só acrescenta duas causas de
  fallback, o `--solo` do elo e não ter como despachar specialist, e o retorno diz a causa (seção 7). Antes de aplicar a síntese, a conferência de SHAs do item 3 da seção 4 do gate, com
  `origin/$FILHO` no papel da branch e `NOVO_PAI` no da base: se algum dos dois mudou, não aplica,
  `rebase --abort` naquela branch, e o motivo é `analise-obsoleta`, que não consome a tentativa
  (como o lease recusado). Classificação final mecânica, resolver e `rebase --continue`. Semântica
  (inclusive o fallback que continua incerto) ou maior que o previsto: `rebase --abort` **naquela**
  branch, e a propagação para ali. As branches de baixo, já reescritas localmente, ficam `retida`: o topo não foi
  reescrito nem validado, então nada passou pela validação da seção 5 e nada pode ser publicado (é a
  seção 5 que as segura, não a 6, que trata de lease recusado depois de validar). Depois de um abort,
  nem a seção 5 nem a seção 6 rodam; as de cima não são tocadas.

> **Por que não `git rebase --update-refs`.** Ele faria a cadeia inteira num comando, mas **pula em
> silêncio** toda branch que esteja em checkout em outra worktree, e a disciplina de worktree da
> família cria exatamente uma worktree por branch. Ensaio numa pilha de três branches com a do meio
> em outra worktree: o topo recebeu o ajuste, a do meio não, e o comando reportou sucesso. A cadeia
> de `--onto` funciona com ou sem worktree e em qualquer git, então não há caminho de ausência a
> declarar.

## 5. Validar só o topo

O quality gate real do repo (o mesmo da seção 4 do `merge-conflict-gate.md`)
roda **uma vez por folha** da árvore, na worktree da folha. O topo contém todos os slices abaixo dele,
então é onde a combinação é verificada.

- As branches intermediárias **não** são validadas, e o relato diz isso por nome: `nao-validada`.
  Nunca `ok`, nunca `n/a`: `n/a` quer dizer "não executável aqui", e aqui é "não executado por
  decisão".
- O risco aceito é um slice intermediário que quebre sozinho e só apareça quando for mergeado sozinho.
  Quem precisar fechar esse risco valida a branch à mão antes do merge dela; a propagação não o faz.
- **Folha vermelha segura o trecho que só ela valida.** Com uma folha, é a pilha inteira daquela
  árvore. Com várias, são as branches do caminho raiz → folha vermelha que não estão no caminho de
  nenhuma folha verde, ou seja, o trecho acima da bifurcação. Os ancestrais comuns, validados pela
  folha verde, e o ramo irmão verde publicam normalmente, de baixo para cima (seção 6). As reescritas
  seguradas ficam nas worktrees como resolução retida (seção 5 do `merge-conflict-gate.md`), com
  `retainedResolutionSha` por branch.
- **Topo `n/a` não segura o push**, como no gate. Mas, se as branches de baixo são `nao-validada`, a
  pilha sobe sem nenhuma validação executada, e o go/no-go do elo diz isso por nome.

## 6. Publicar, de baixo para cima

Uma branch por vez, na ordem topológica, com o lease amarrado ao tip antigo registrado na seção 3:

```bash
git -C "$WORKTREE" push --force-with-lease="$BRANCH:${LEASE[$BRANCH]}" origin "$BRANCH"
```

O lease leva o SHA explícito, mais estrito que o lease nu da seção 5 do gate, porque a cadeia lê
todos os tips antes de reescrever o primeiro. Fora isso, rejeição e retenção seguem a seção 5 do
`merge-conflict-gate.md`, sem regra própria:

- **Lease recusado ou outra rejeição: parar ali.** As de baixo já publicadas ficam (cada uma contém o
  ajuste e é consistente sozinha). Publicar de baixo para cima é o que garante que o estado remoto é
  sempre um prefixo coerente da pilha, nunca um topo novo sobre um meio velho. O que acontece com a
  recusada e com as de cima é a distinção do gate:
  - **Lease recusado**: a recusada e as de cima ficam `retida`, com o tratamento de resolução retida
    do gate (`retainedResolutionSha` por branch), e a tentativa **não** é consumida.
  - **Outra rejeição** (branch protegida, hook do servidor, permissão): a recusada e as de cima ficam
    `bloqueada` com o motivo `abortado`, e a tentativa é consumida, como no gate. A reescrita local
    delas não vira resolução retida: a próxima tentativa encontra a worktree divergida, sem
    `retainedResolutionSha` para conferir, e cai em `bloqueado:worktree-retida` até o humano
    destravar pelas duas saídas da seção 5 do gate.
- **Reapontar a base**, só depois do push bem-sucedido daquela branch, quando o pai dela está
  `MERGED` e o `baseRefName` ainda aponta para a branch do pai:
  `gh pr edit "$FILHO_PR" --repo "$REPO_FULL" --base "$DEFAULT"`. No pai mergeado por merge commit
  (seção 1) não há rebase nem push, e o reapontamento é a única escrita. Falha do `gh pr edit` não
  desfaz o push: vai no retorno como `base:falhou`, e o elo põe a PR em `hold`.
- Reexecutar é seguro: a próxima rodada relê os tips (seção 3), e o que já foi publicado não está
  mais defasado (seção 1).
- A autorização do push é a mesma da seção 5 do `merge-conflict-gate.md`: invocar o elo que
  propaga, sem a flag dele que desliga a propagação, **é** a autorização, sem gate humano por branch.
  O nome dessa flag é do elo (no `flux:land`, `--no-restack`); com ela, a defasagem é só reportada.

> **Exceção ao item 6 da seção 4 do gate** ("para sem pushar"). Aqui o push em cadeia é do
> executor, não do elo: a ordem de baixo para cima e a parada no primeiro lease recusado precisam
> acontecer dentro da mesma unidade, entre um push e o seguinte. Devolver o push ao elo exigiria um
> ida e volta por branch e abriria a janela de um topo publicado sobre um meio que não subiu.

## 7. Quem executa e o contrato de retorno

**Um subagente executor para a pilha inteira**, nunca a main e nunca um por PR
(`${FLUX_ROOT}/shared/fanout-discipline.md`). Ele é o único escritor de todas as worktrees da pilha
naquela rodada; por isso, no tick em que a propagação roda, nenhum iterate é despachado para PRs
daquela pilha. Com isso, a regra do land "mesmo repo em série, uma por tick" continua valendo: a
propagação é **uma** unidade daquele repo naquele tick.

Retorno (< 40 linhas, sem diff colado):

```
- pilha: <owner/repo> #A -> #B -> #C (ordem topológica)
- gatilho: <restack | defasada:<pai>-><filho> | mergeado:<pai>>
- por branch, uma linha: <branch> · <publicada|retida|bloqueada|intocada> · <shaAntes>-><shaDepois> · stackedOn:<sha completo do NOVO_PAI, só em publicada | n/a> · base:<n/a|reapontada:<base>|falhou> · validacao:<ok|vermelho|nao-validada> · conflitos:<n/a|arquivo: decisão>
- por branch com conflito, uma linha: <branch> · specialists:<lista|nenhum|falha> · classificacao:<mecanico|semantico|n/a> · baseSha:<sha completo|n/a> · prSha:<sha completo|n/a> · fallback:<n/a|<causa>>
- topo: <branch> · gates <por gate: ok|vermelho|n/a>
- bloqueios: <lista curta com o motivo em grafia fixa (terceiro, coautorada, filho-fora-da-entrega, worktree-retida, tip-desconhecido, convencao-merge, sincronia, lease-recusado, analise-obsoleta, abortado, semantico), ou nenhum>
```

O relato substitui a pergunta, como no gate de conflito: SHA antes e depois, a validação de cada
branch e, em cada conflito, a consulta aos specialists (pela regra de Timeline da seção 7 do
`merge-conflict-gate.md`, com `baseSha` e `prSha` da linha de conflito), vão para o board pelo
escritor único. Aqui o registro da consulta sai depois do retorno do executor, não antes do despacho
como no gate, porque é o executor quem consulta. Force-push em cadeia sem esse rastro é o que torna a
autorização perigosa.

**Iterate de PR filha: quando leva `--no-rebase`.** Fonte única desta regra; o
`merge-conflict-gate.md` e o elo que propaga apontam para cá. O iterate de uma PR filha de aresta
defasada leva `--no-rebase` **só quando a propagação é dona da aresta**, ou seja, quando as duas
condições valem juntas:

- a pilha não tem bloqueio de pré-condição: nenhum `terceiro`, `coautorada`, `convencao-merge`,
  `tip-desconhecido` ou `filho-fora-da-entrega` no último retorno da propagação daquela pilha;
- a propagação não foi desligada pela flag do elo (no `flux:land`, `--no-restack`).

Aí o iterate fecha a conversa (seção 6 do gate) e não integra a base, que é da propagação. Nos outros
casos ninguém mais vai integrar a base daquele filho, então o iterate roda **sem** `--no-rebase`: o
gate normal integra por **merge** da base, pela condição de filho de pilha bloqueada da seção 3 dele:
o pai pode ter sido reescrito, e rebasear sem o limite da seção 3 deste shared reaplicaria os
commits antigos do pai. O painel do elo registra o motivo:
`iterate com gate normal: <bloqueio | --no-restack>`.

## Segurança (resumo do que nunca se faz)

- Nunca publicar parte de uma pilha que tem uma branch bloqueada (seção 2).
- Nunca `--force` sem lease, nunca lease com SHA curto, nunca push em `main` nem na branch default.
- Nunca publicar um topo vermelho, nem uma branch de cima antes da de baixo.
- Nunca chamar de validada uma branch intermediária que não rodou gate.
- Nunca reapontar um filho de pai mergeado sem o tip antigo do pai.
- Nunca usar o tip atual do pai, nem o `merge-base` simples, como limite do `--onto` (seção 3).
