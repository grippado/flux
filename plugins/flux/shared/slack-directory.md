# Diretório do Slack — alias de pessoa e canal resolvido pelo manifesto

> Fonte única do formato do diretório e da regra que transforma "falar com o fulano no canal tal" em
> alvo Slack resolvido. Consumido pelo `flux:reply` e oferecido pelo `flux:equip` (`--slack-directory`);
> os intents dele são oferecidos pelo `flux:build`, `flux:review`, `flux:iterate` e `flux:land`, sempre
> via `flux:reply` (ver "Efeitos no resto do pipeline").
> **Não duplicar esta lógica** nos verbos: apontar para cá.
>
> **Aqui só vive o formato.** Nome, `user_id` e `channel_id` reais são dado do time e moram no arquivo
> que o manifesto aponta, nunca no flux. Exemplo sanitizado: `examples/slack-directory.example.json`.

## Por que existe

Sem ele, cada "responde o fulano no canal X" começa com o usuário abrindo o Slack, copiando um
permalink e colando. O alvo é sempre o mesmo para as mesmas pessoas e canais, então a cópia é trabalho
que a família pode fazer uma vez.

## Como é achado

Campo opcional `slack_directory` do `flux-context.json` (ver `${FLUX_ROOT}/shared/flux-context.md`):
caminho de um arquivo JSON, **relativo ao diretório do manifesto** ou com `~/`. Relativo é o que
funciona em mais de uma máquina sem path hardcoded. Campo ausente, arquivo ausente ou JSON inválido
é o mesmo estado: **sem diretório**, caminho de degradação abaixo.

## Formato

```json
{
  "version": 1,
  "workspace": "acme",
  "people": {
    "maria": {
      "user_id": "U0AAAAAAA",
      "name": "Maria Souza",
      "github": "msouza",
      "aliases": ["maria souza", "msouza"]
    }
  },
  "usergroups": {
    "time-plataforma": {
      "usergroup_id": "S0EEEEEEE",
      "name": "@time-plataforma",
      "aliases": ["time de plataforma", "o time"]
    }
  },
  "channels": {
    "plataforma": {
      "channel_id": "C0BBBBBBB",
      "name": "#plataforma",
      "aliases": ["plataforma", "canal de plataforma"],
      "purpose": "Dúvidas e avisos do time de plataforma. Mensagem curta, direta.",
      "intents": {
        "triagem-recebida": {
          "match": ["triagem", "recebi o ticket"],
          "in_thread_of_target": true,
          "use_default_mentions": false,
          "template": "Recebi, obrigado! Vamos analisar e aviso por aqui."
        }
      }
    },
    "pull-requests": {
      "channel_id": "C0DDDDDDD",
      "name": "#pull-requests",
      "aliases": ["prs", "canal de pr"],
      "purpose": "Só pedido de review e aviso de review feita. Uma linha, com o link da PR.",
      "rules": ["Uma PR por pedido de review.", "Manter o status da PR atualizado pela legenda de reações."],
      "default_mentions": ["time-plataforma"],
      "status_reactions": {
        "merged": "merged",
        "reviewing": "eyes",
        "approved": "white_check_mark",
        "commented": "speech_balloon"
      },
      "intents": {
        "pedir-review": {
          "match": ["pedir review", "review pra", "olhar a pr"],
          "max_prs": 1,
          "template": "{pr_title_link} {mentions}"
        },
        "review-feita": {
          "match": ["review feita", "terminei a review", "avisar review"],
          "in_thread_of_pr_post": true,
          "use_default_mentions": false,
          "template": "Terminei a review por aqui."
        },
        "review-aprovada": {
          "match": ["avisar aprovação", "aprovei a pr"],
          "in_thread_of_pr_post": true,
          "use_default_mentions": false,
          "template": "{requester} :white_check_mark:"
        },
        "review-aprovada-com-comentarios": {
          "match": ["aprovei com comentários", "aprovada com ressalvas"],
          "in_thread_of_pr_post": true,
          "use_default_mentions": false,
          "template": "{requester} :speech_balloon: e :white_check_mark:"
        },
        "review-comentada": {
          "match": ["comentei a pr", "avisar comentários"],
          "in_thread_of_pr_post": true,
          "use_default_mentions": false,
          "template": "{requester} :speech_balloon:"
        },
        "review-novos-pontos": {
          "match": ["adicionei mais pontos", "novos pontos na pr"],
          "in_thread_of_pr_post": true,
          "use_default_mentions": false,
          "template": "{pr_author} adicionei mais alguns pontos :speech_balloon:"
        },
        "iterate-enderecado": {
          "match": ["comentários endereçados", "pedir novo check"],
          "in_thread_of_pr_post": true,
          "own_post_only": true,
          "use_default_mentions": false,
          "template": "{mentions} comentários endereçados, pode dar outro check? :pray:"
        },
        "iterate-aguardando": {
          "match": ["aguardando réplica", "avisar threads abertas"],
          "in_thread_of_pr_post": true,
          "own_post_only": true,
          "use_default_mentions": false,
          "template": "{mentions} obrigado pelo review, deixei {open_comments} em aberto para uma réplica sua :pray:"
        }
      }
    }
  },
  "groups": {
    "sre": {
      "channel_id": "G0CCCCCCC",
      "name": "grupo-sre",
      "aliases": ["sre", "plantão"]
    }
  }
}
```

- `version` é `1`. Ausente, menor ou maior que o conhecido: tratar como sem diretório e declarar.
- Chaves de `people`, `channels` e `groups` são o **slug** da entrada: minúsculas, sem acento, sem
  espaço. É o que aparece nos gates de ambiguidade.
- `people.<slug>.github` (opcional) é o login do GitHub da pessoa. O `flux:iterate` o usa para achar quem
  mencionar no aviso aos revisores de uma PR.
- `people.<slug>.user_id` é obrigatório (`U…` ou `W…`). `dm_channel_id` (`D…`) é opcional, e só vale
  guardar quando o usuário já colou um link de DM: serve para o board reencontrar a superfície pelo
  mesmo id que o permalink traria.
- `channels.<slug>.channel_id` é obrigatório (`C…`); `groups.<slug>.channel_id` é `G…` (canal privado
  ou grupo antigo).
- `name` é só rótulo para exibir. `aliases` é opcional e aceita qualquer forma como a pessoa fala.
- `purpose` (canal e grupo, opcional) é a **direção do canal** em uma ou duas frases: para que ele
  serve e que tipo de mensagem cabe ali. É contexto de redação, não regra de roteamento.
- `intents` (canal e grupo, opcional) são os **pedidos rápidos** daquele canal. Cada chave é o slug do
  intent; `match` lista as frases que o usuário usa para pedi-lo; `template` é o texto do rascunho,
  com os placeholders da tabela em "Intents rápidos". Campos opcionais do intent: `max_prs` (inteiro,
  quantas PRs cabem num pedido), `in_thread_of_pr_post` (o rascunho é réplica na mensagem do canal que
  contém a PR, ver abaixo), `in_thread_of_target` (o rascunho é réplica na thread do permalink que o
  usuário passou, ver abaixo), `own_post_only` (com `in_thread_of_pr_post`: só vale se a mensagem do pedido foi
  postada pelo próprio usuário; de outra pessoa, o atalho termina sem rascunho e diz isso) e
  `use_default_mentions` (padrão `true`; `false` não adiciona as menções padrão do canal).
- `rules` (canal e grupo, opcional) é uma lista de regras do canal em texto. Vão ao answerer junto do
  `PURPOSE_CANAL` e valem também no caminho normal. Regra que o flux sabe aplicar mecanicamente tem
  campo próprio (`max_prs`); o resto é contexto de redação.
- `default_mentions` (canal e grupo, opcional) é a lista de slugs (de `people` ou `usergroups`)
  mencionados por padrão nos intents do canal, quando o pedido não cita ninguém.
- `status_reactions` (canal e grupo, opcional) mapeia o status de uma PR (`merged`, `reviewing`,
  `approved`, `commented`) ao **nome** da reação, sem os dois-pontos. É a legenda do canal.
- `usergroups.<slug>.usergroup_id` (`S…`) é um grupo de usuários do Slack (`@time`). A menção é
  `<!subteam^ID>`. Grupo de usuários não tem DM.
- Chave que o flux não conhece é preservada e ignorada. Chave que começa com `_` é comentário.
- **Nenhum conteúdo de mensagem, transcrição ou dado de DM entra aqui.** O arquivo guarda quem e onde,
  não o que foi dito.

## Resolução

Entrada: o pedido do usuário em linguagem natural ("falar com o maria no plataforma") ou tokens soltos.

1. **Normalizar** o texto do pedido e cada chave e alias: minúsculas, sem acento, hífen e sublinhado contam como espaço, espaços colapsados.
   Antes disso, **URL de PR no pedido sai do texto**: ela só alimenta `{pr_link}` e não participa do
   casamento de alias, de intent nem de menção (o nome do repo na URL viraria palavras soltas que podem
   coincidir com um alias).
2. **Casar** cada candidato a entidade contra os slugs e aliases, nas quatro tabelas. Casamento é o alias
   normalizado aparecer no pedido normalizado delimitado por início, fim ou espaço; **nunca por prefixo
   parcial** ("mat" não casa "matta"). Só slugs e aliases casam: o `name` (com `#` ou `@`) é rótulo e
   não participa.
   **O casamento mais longo vence:** alias que está contido, no mesmo trecho do pedido, num alias maior
   que também casou é descartado ("ai productivity" não disputa com "ai productivity interno"). Só
   empate real, dois acertos distintos no mesmo trecho, vira gate.
3. **Classificar cada acerto** como pessoa, grupo de usuários, canal ou grupo (`groups`).
4. **Compor o alvo**, e é aqui que a regra vive:

| pedido contém | superfície | menção |
|---|---|---|
| pessoa **e** canal ou grupo ("com X em Y") | o canal ou grupo (`kind: channel`) | `<@user_id>` da pessoa |
| só pessoa ("com X") | DM, `channel_id = user_id` (`kind: dm`) | nenhuma |
| só grupo de usuários | **gate**: grupo não tem DM, perguntar em que canal | |
| grupo de usuários **e** canal ou grupo | o canal ou grupo | `<!subteam^ID>` do grupo de usuários |
| pessoa **e** grupo de usuários, sem canal | **gate**: perguntar em que canal | |
| duas ou mais pessoas, sem canal | **gate**: uma DM por rascunho ou outro canal | |
| só canal ou grupo ("em Y") | o canal ou grupo | nenhuma |
| mais de uma pessoa e um canal | o canal | uma menção por pessoa, na ordem dita |
| mais de um canal | **gate**, nunca escolher | |

5. **Ambiguidade vira gate** (`${FLUX_ROOT}/shared/hitl.md`): termo que casa mais de uma entrada, ou
   dois canais no mesmo pedido. Opções são as entradas candidatas, com `name` e slug. Escolher por
   conta própria é o erro que este contrato existe para evitar, porque o rascunho vai para o lugar
   errado sem aviso.
6. **Termo sem acerto** nunca é inventado: dizer qual termo não casou e pedir um permalink. O
   permalink que o usuário passar é sugestão de linha nova para o diretório (ver abaixo), nunca uma
   escrita automática.

### Por que `channel_id = user_id` para DM

`slack_send_message_draft` e `slack_read_channel` aceitam o `user_id` no lugar do `channel_id` para
DM. A entrada de pessoa precisa só do `user_id`, e o usuário não precisa colar link de DM nenhum.

O prefixo `U`/`W` não é `D`, então **o `kind` vem da entrada resolvida**, não do prefixo do id (o
Step 1 do `flux:reply` deriva `kind` do prefixo só quando o alvo veio de permalink).

`dm_channel_id`, quando a entrada o traz, é o que o `flux:reply` usa para reencontrar um board
existente por superfície: o board de uma DM aberta por permalink guarda o `D…`, e o de uma DM aberta
por alias guarda o `user_id`. A busca tenta os dois.

## Direção do canal e intents rápidos

O que o canal é muda o que uma boa resposta é. Canal de PR pede uma linha com o link; canal de dúvida
técnica pede resposta embasada. Duas coisas do diretório servem a isso:

1. **`purpose` como contexto.** Quando o alvo foi resolvido por alias e a entrada tem `purpose`, ele
   vai para o answerer como `PURPOSE_CANAL`. O answerer ajusta tamanho e tom: canal que declara
   mensagem curta recebe rascunho curto, sem inventário de achados.
2. **`intents` como atalho.** Se o pedido do usuário casa com um `match` de um intent do canal
   resolvido (mesma normalização da resolução, termo inteiro), o rascunho nasce do `template`: **sem
   prospecção, sem board, sem watch**. É o caminho curto, e é por design: pedir review ou avisar que
   a review acabou não tem codebase para prospectar nem caso para acompanhar.

| placeholder | de onde vem |
|---|---|
| `{mentions}` | menção de cada pessoa (`<@user_id>`) ou grupo de usuários (`<!subteam^ID>`) citado no pedido, na ordem dita; sem ninguém citado, as `default_mentions` do canal (salvo `use_default_mentions: false`); senão vazio |
| `{pr_title_link}` | `<url|título>` mrkdwn: o título da PR como link direto para o GitHub, com o título escapado e `|` trocado por `¦` no rótulo |
| `{pr_link}` | `<url|#N>` mrkdwn da PR citada no pedido (URL ou `#N` com repo resolvível) ou da PR da branch atual; sem PR resolvida, **perguntar** |
| `{pr_title}` | título da PR resolvida |
| `{repo}` | repo da PR resolvida |
| `{pr_author}` | menção `<@user_id>` do autor da PR: a entrada de `people` cujo `github` é o `author.login` da PR resolvida. Sem entrada: **perguntar**, nunca chutar |
| `{open_comments}` | `um comentário` quando o pedido traz `abertos=1`, `N comentários` com `abertos=N`. Sem `abertos`, ou com `0`: **perguntar** |
| `{requester}` | menção `<@user_id>` do autor da mensagem do pedido de review, achada pela busca de `in_thread_of_pr_post`; só existe em intent com esse campo. Autor sem `user_id` (bot ou app) ou que é o próprio usuário: **perguntar**, nunca chutar. Mensagem do pedido não achada é o GATE de `in_thread_of_pr_post` (abaixo), não uma pergunta solta |

Placeholder que não pôde ser preenchido nunca sai literal no rascunho: perguntar ao usuário
(`AskUserQuestion`, campo livre aceito) ou, sem resposta, abandonar o atalho e seguir o caminho normal.
`{pr_title}`, `{repo}` e o rótulo de `{pr_title_link}` são dados externos e entram com `&`, `<` e `>` escapados, o que neutraliza menção em massa (`<!channel>`, `<!here>`) num título. A varredura do reply
(escape, convenção de citações, verificação 8a, Slack-safe e `NO_EMDASH`) vale sobre o texto **final**,
já preenchido, antes do gate de salvar do `flux:reply`, que mostra o preview do texto exato. Mais de um intent casando
no mesmo pedido abre gate. O caminho rápido nunca roda em watch: por alias ou por permalink, ele força
`WATCH=false`.

**Uma PR por pedido.** Intent com `max_prs: 1` e pedido que cita mais de uma PR: um rascunho por PR, em
sequência. O Slack aceita um rascunho anexado por canal (`attached_draft_exists`), então salvar o
primeiro, dizer que o próximo espera o usuário enviar ou apagar o anterior, e **não** juntar as PRs
numa mensagem.

**Réplica na mensagem da PR (`in_thread_of_pr_post`).** O rascunho vira réplica na thread da mensagem
do canal que contém a PR: buscar no canal pela URL da PR (`slack_search_public_and_private` com
`in:<canal>`), pegar o `ts` e o autor da mensagem do pedido e usar o `ts` como `thread_ts` (o autor alimenta `{requester}`). O pedido é achado só por essa busca
pela URL da PR, conferido pelo `own_post_only` quando o intent o declara, nunca por janela de datas. Não achou: GATE com `Rascunhar mensagem nova no
canal`, `Informar o link da mensagem` e `Não fazer nada`.

**Réplica na thread do permalink (`in_thread_of_target`).** Vale quando o usuário passa o permalink de
uma mensagem **e** o `channel_id` dele consta no diretório: o canal é resolvido pelo id, o pedido é
casado com os intents desse canal, e o rascunho do `template` sai como réplica na thread do
permalink (`thread_ts` do alvo). É o caminho do aviso de triagem ("recebi, vou analisar") sobre um
ticket já postado. Intent sem esse campo não muda o comportamento de quem passou permalink.

**Status por reação.** Com `status_reactions` no canal e o intent resolvido sobre uma PR, oferecer em
**GATE** (`${FLUX_ROOT}/shared/hitl.md`, `AskUserQuestion` no Claude Code) **depois** de o rascunho estar
salvo: adicionar a reação do status (`approved`, `commented`, `merged`, `reviewing`) na mensagem do
pedido, conferindo antes com `slack_get_reactions` para não duplicar (reação já presente: não
adicionar e dizer ao usuário). É escolha explícita do usuário, nunca automática, e sem veredito
conhecido não há opção recomendada. A mensagem do pedido é achada pela mesma busca de
`in_thread_of_pr_post`, mesmo quando o intent não é de réplica em thread. A ferramenta só **adiciona**:
a reação de status anterior fica, e retirá-la é do usuário, o que deve ser dito na oferta.

**Autoria da mensagem do pedido no gate de status.** Antes de abrir o gate, comparar o autor da mensagem
do pedido com o usuário autenticado no MCP de Slack, a mesma checagem do `own_post_only`. `approved` e
`reviewing` são reações de quem revisa a PR de outra pessoa, então não se oferecem na mensagem do próprio
usuário:

| autor da mensagem do pedido | PR não mergeada | PR mergeada |
|---|---|---|
| o próprio usuário | sem gate de status | gate reduzido ao que o estado já sabe: `Adicionar :{emoji}: (merged) (Recomendado)` e `Não reagir`; a opção `Escolher outro status` não aparece |
| outra pessoa | gate com os quatro status, como acima | gate com os quatro status, como acima |
| autor sem `user_id` (bot ou app) | certamente não é o usuário: tratar como mensagem de outra pessoa, com os quatro status e as regras de sem veredito e de veredito conhecido, como acima | idem |
| id do usuário no Slack indisponível | `AskUserQuestion` "A mensagem do pedido é sua?" com `Sim` e `Não`, sem opção recomendada; depois, seguir a linha da resposta | idem |

Mensagem mergeada é fato conhecido, não veredito a escolher: por isso o gate do usuário com a própria
mensagem tem só `merged` e a saída inócua. O estado da PR vem de `gh pr view <url> --json state,mergedAt`
(origem declarada no `state` da `GateSpec` do "Segundo GATE" do `flux:reply`).

Com a mensagem do próprio usuário, o aviso aos revisores de que os pontos foram endereçados continua
sendo o passo 9a do `flux:iterate`, sem mudança. Gate suprimido por ser PR própria **não é omitido em
silêncio**: o elo declara o token `status-reacao: suprimido (pr-propria)` (registrado em
`${FLUX_ROOT}/shared/preflight.md`, "Tokens canônicos de `degradacoes:`"). Ele sai no relatório do
caminho rápido do `flux:reply`, e vai a `degradacoes:` do banner reemitido depois do gate, pela regra
dessa tabela.

Intent que não casa não é erro: segue o pipeline normal, só com o `PURPOSE_CANAL` como contexto.

## Efeitos no resto do pipeline

- O alvo resolvido entra no pipeline como se fosse permalink de canal ou DM **sem `/p<ts>`**: sem
  `thread_ts`, leitura por `slack_read_channel`. O pipeline não ganha um caminho novo.
- Alvo por alias começa com o watch **desligado**, no caminho rápido ou fora dele, salvo o verbo
  `acompanhar` explícito: sem thread nem mensagem de origem, o watch cobriria o canal ou a DM inteira e
  auto-salvaria rascunho para qualquer mensagem nova de terceiros.
- Falar com alguém por iniciativa própria não tem mensagem de origem. O pedido do usuário é a
  intenção, e o rascunho é uma mensagem nova, não uma réplica.
- Menção `<@user_id>` entra no rascunho como as demais menções do Slack (mrkdwn, ver o answerer).
- O rascunho continua só salvo como rascunho. **Resolver o alvo não autoriza enviar.**
- O `flux:build` oferece o intent `pedir-review` num GATE depois que a PR nasce (Step 4, item 7),
  quando o diretório está declarado, algum canal tem o intent e há capacidade de Slack na sessão.
  Aceitar delega ao caminho rápido do `flux:reply`, que só rascunha; o build não posta nem salva
  rascunho.
- O `flux:review` oferece, num GATE depois de postar (passo 8d), o intent do desfecho: `review-aprovada`,
  `review-aprovada-com-comentarios`, `review-comentada` ou, da rodada 2 em diante com comentário inline (além de `praise`) sem aprovar, `review-novos-pontos`. O `flux:iterate` oferece (passo 9a), em PR do
  próprio usuário, `iterate-enderecado` e `iterate-aguardando`; despachado pelo `flux:land`
  (`--parent-board`), ele só devolve os grupos, e quem oferece é a fase 4c do land, uma pergunta por PR e
  por grupo, com o preview da variante `--preview` do reply. Em todos, a condição é diretório declarado,
  algum canal com o intent e capacidade de Slack na sessão. Aceitar delega ao caminho rápido do
  `flux:reply`, que acha o pedido, mostra o preview e só rascunha (no `--auto` e nos ticks do watch do
  iterate, e na fase 4c do land depois do GATE aceito lá, a variante `--auto` do reply salva o rascunho
  sem gate). Review e iterate não leem o Slack, não postam e não salvam rascunho; o land lê o Slack só
  pelo `reply --preview`, em subagente, e também não posta nem salva rascunho por conta própria. Sem o intent do desfecho, o review só sugere o `review-feita` numa linha.

## Aviso no canal de PR: elegibilidade e declaração

Fonte única de quando o `flux:review` (passo 8d), o `flux:iterate` (passo 9a) e o `flux:land` (fase 4c) abrem o aviso no canal
de PR e de como a ausência dele é declarada. Os elos apontam para cá e só acrescentam as condições
que são deles.

**Resolver antes de agir, nunca de cabeça.** O estado do diretório vem do campo `slack.directory_status`
do `flux preflight --json` (`${FLUX_ROOT}/shared/step0-cli.md`) ou, sem a CLI, de ler o manifesto e
tentar abrir o arquivo. Os valores são `ok`, `undeclared`, `absent` e `invalid`. A capacidade de Slack
na sessão não é da CLI: a sessão a confere (`slack_capability` em `session_revalidation_required`).
Declarar que o diretório não existe exige ter feito essa leitura. Afirmar que o manifesto não declara
`slack_directory` sem tê-lo lido é falha do elo, não degradação.

**Todo elo declara o resultado** numa linha própria, a última da resposta final e de cada relatório de
tick, nunca no banner de perfil (o gabarito dele é fechado):

```
aviso-slack: oferecido ({intent})
aviso-slack: nao-aplicavel ({motivo})
```

`oferecido` vale quando o gate abriu, qualquer que tenha sido a escolha. O `{motivo}` é o **primeiro**
que falha, nesta ordem, e só estes:

| motivo | quando |
|---|---|
| `fora-de-escopo-do-elo` | condição própria do elo que não é de Slack (iterate: PR de terceiro, `--dry`, nenhum turno com pessoa) |
| `sem-postagem` | review: nada foi postado (`Não postar`, falha na postagem ou gate cancelado) |
| `sem-diretorio` | `directory_status` diferente de `ok` |
| `sem-slack-na-sessao` | nenhum servidor Slack utilizável na sessão, incluindo descoberta ambígua sem prefixo configurado |
| `flux-cmd-indisponivel` | `FLUX_CMD` não utilizável no harness |
| `sem-intent-no-canal` | diretório `ok`, mas nenhum canal tem o intent do desfecho |
| `sem-preview-aprovavel` | land: a fase 4c é elegível, mas nenhum preview utilizável chegou ao gate ou o canal já tem rascunho pendente |

Recusar o gate (`Agora não`) não é motivo de não aplicabilidade: o gate abriu, a linha é `oferecido`.

Elo que encerra sem a linha `aviso-slack:` violou este contrato, e a resposta final fica incompleta.

## Degradação

Sem diretório, o `flux:reply` segue pedindo o permalink como sempre e **declara no banner**, no campo
`degradacoes:`, com o token canônico `alias sem diretorio` (tabela do `${FLUX_ROOT}/shared/preflight.md`,
Passo 5). O token sai só quando o pedido trazia alias (sem permalink, citando pessoa ou canal por
nome); quem passou permalink não gera token. `in_thread_of_pr_post` e `status_reactions` herdam a
dependência do MCP do Slack, que o `flux:reply` já exige. Nunca tenta adivinhar
`user_id` ou `channel_id` por busca quando o pedido era um alias: busca por nome devolve homônimo, e
o diretório existe justamente para não depender disso.

## Como o diretório cresce

Quem escreve é o usuário. O `flux:equip --slack-directory` cria o esqueleto vazio sob gate; nenhum elo
acrescenta linha sozinho. Quando o usuário passa um permalink de um canal ou pessoa que não está no
diretório, o `flux:reply` **oferece** a linha pronta para colar, e para por aí.

O `channel_id` de um permalink é o segmento depois de `/archives/`; o do usuário, quando o link é de
perfil, é o segmento depois de `/team/`.
