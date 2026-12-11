# Adaptador OpenCode

Este arquivo é a ponte entre os contratos compartilhados do Flux e o runtime do OpenCode V2. As
skills, agents e templates continuam sendo uma única fonte; o harness só troca a forma de
descobrir recursos, delegar trabalho e anunciar limitações. Onde o comportamento é o mesmo do
Codex, este arquivo aponta para [`codex-compat.md`](codex-compat.md) em vez de repetir.

Parte do que está aqui foi lida no código do OpenCode V2 e parte foi exercitada numa sessão real,
registrada com data e versão em "Comprovações em sessão real". O que depende de execução e ainda não
foi comprovado está marcado como não apurado, com o caminho de degradação.

## Recursos

A instalação é feita por `scripts/install-opencode.sh`, no destino
`${FLUX_OPENCODE_DIR:-${XDG_CONFIG_HOME:-~/.config}/opencode}`, o mesmo diretório de configuração
global que o OpenCode resolve (`XDG_CONFIG_HOME`, com `~/.config` quando ela falta ou está vazia):

- `skills/flux-<verbo>/` é um **symlink** para `plugins/flux/skills/<verbo>/` do checkout. O
  OpenCode usa o nome do diretório pai como ID da skill, sem namespace de plugin, e por isso o
  prefixo `flux-` está no diretório. O `name:` do frontmatter não é reescrito.
- `commands/flux/<verbo>.md` é gerado: o OpenCode nomeia o command pelo caminho relativo, então o
  verbo é invocado como `/flux/<verbo>`. O corpo manda carregar a skill `flux-<verbo>` pela tool
  `skill` e repassa `$ARGUMENTS`; um command não referencia skill por frontmatter.
- `agents/flux-<agent>.md` é gerado a partir de `plugins/flux/agents/`, com frontmatter V2.

Resolver `${FLUX_ROOT}` pelo candidato 5 do Passo 1a do [`preflight.md`](preflight.md). A tool
`skill` entrega `Base directory for this skill: <dir>` com o caminho do link, sem realpath; o
`readlink -f` do `SKILL.md` leva ao checkout, e dois níveis acima está `plugins/flux`, com `shared/`,
`agents/` e `scripts/` como irmãos. O candidato 6 (`${FLUX_HOME}`) fica de fallback: o instalador
imprime o `export`, não grava em arquivo de shell. Não copiar nem duplicar os contratos
compartilhados: uma cópia da skill quebraria o candidato 5, porque dois níveis acima dela é o
diretório de configuração do OpenCode.

**Kits.** Como no Codex, a raiz não vem dos candidatos 1 a 3, então o degrau 3 do `KIT_ROOTS`
(Passo 1d do [`preflight.md`](preflight.md)) não é consultado, e o elo declara
`kit origem nao consultada`. A remediação é declarar `kits` no manifesto
([`codex-compat.md`](codex-compat.md), "Recursos").

**Manifesto de instalação.** O instalador grava em `$DEST/.flux-install.json` a lista dos caminhos
que gerou (`skills`, `commands`, `agents`, relativos ao destino) e `source`, o caminho absoluto de
`plugins/flux` no checkout de origem. Esses quatro campos são contrato (o quinto, `generated_by`, é
informativo): `source` é lido pela CLI como
candidato 7 da cascata de `FLUX_ROOT` (Passo 1a do [`preflight.md`](preflight.md)), e mudar o nome
ou o formato dele exige mudar a CLI junto. Numa rodada seguinte, ele só
sobrescreve ou remove o que estiver listado ali, e por isso um verbo ou agent que saiu da família
também sai do destino. O que existe nos mesmos lugares (`skills/flux-*`, `commands/flux/*.md`,
`agents/flux-*.md`) e não está no manifesto fica, com aviso: um specialist L2 registrado como
`agents/flux-repo-owner.md` ou um command de terceiro em `commands/flux/` sobrevivem a qualquer
reinstalação. Sem manifesto no destino, nada do que já existe ali é tratado como gerado: o que é
idêntico ao que o instalador produziria fica como está e passa a constar do manifesto novo, e todo o
resto fica como de terceiro, com aviso, inclusive restos de uma instalação anterior. O aviso diz o
remédio: se esses arquivos vieram do flux, apagá-los e rodar o instalador de novo.

Antes de tocar no destino, o instalador lê os frontmatters da fonte e o manifesto, e recusa com
erro, sem alterar nada, o que não passa por um parser de um subconjunto do YAML. O que ele valida:
arquivo em UTF-8; apenas caracteres imprimíveis do YAML no frontmatter (controles e NEL/LS/PS são
recusados, inclusive em comentários); estrutura de bloco aninhado (como `requires:`) com o tipo de cada
nível, então item `- ` em nível de mapa, chave ou escalar solto em nível de lista e indentação que não
casa com nível aberto são recusados; cada escalar, inclusive de chave que o instalador não lê, com
aspas bem fechadas, escape válido e sem caractere que não seja UTF-8 válido (como um surrogate
`\ud800` isolado); `name`, `description`, `user-invocable` e `readonly` como o instalador os usa.
Para `name` e `description`, um valor sem aspas que o YAML resolveria implicitamente como nulo,
booleano, inteiro, float ou timestamp é recusado; ponha esse valor entre aspas. Aceita chave aninhada
vazia seguida de irmã, `-` sozinho com o conteúdo do item na linha de baixo, lista na mesma coluna da
chave dona (inclusive `requires:` seguida de `- x` na coluna 0) e escalar na linha seguinte à chave
(menos `name`, `description`, `user-invocable` e `readonly`, que o instalador lê na mesma linha).
`chave: # comentário` vale como chave vazia, e abre bloco aninhado quando a linha seguinte é mais
indentada, como no YAML.

Recusa de propósito, mesmo quando o YAML carregaria: comentário inline num valor (inclusive depois
de lista entre colchetes); valor sem aspas com dois-pontos seguido de espaço; valor em bloco `>` ou `|`,
escalar que continua em outra linha e lista entre colchetes que não fecha na mesma linha ou que se
aninha; tab fora de aspas; chaves ou colchetes em qualquer posição de um item de lista entre
colchetes, item dessa lista com `?` sem aspas ou começando por `:`, e indicadores YAML soltos no começo de um valor;
e YAML válido raro: mapa entre chaves, âncora, tag, chave complexa `?`, valor sem aspas que começa
com `-` ou `?`, lista entre colchetes com item vazio, com vírgula final ou com item entre aspas que
contém vírgula ou colchete, escape que só o YAML tem (`\x41`, `\e`) e tab literal entre aspas duplas,
chave entre aspas ou com espaço, `user-invocable` ou `readonly` fora de `true` e `false`, e escalares
tipados sem aspas em `name` ou `description`. Cada `SKILL.md` precisa de `name` igual ao diretório do
verbo e de `user-invocable: true`.
Cada arquivo é gerado num diretório temporário dentro do destino e trocado no lugar por rename, e o
manifesto é o último a ser gravado.

**Colisão de ID.** Na colisão de ID de skill o último carregado vence, e o OpenCode também lê
`~/.claude/skills` e `~/.agents/skills`. O instalador avisa quando encontra `flux-<verbo>` nesses
lugares. No destino, um `skills/flux-<verbo>` que não é dele fica, e o command `/flux/<verbo>`
daquele verbo não é instalado. A mensagem final lista só os commands que de fato ficaram instalados.

## Delegação

Onde um contrato Claude/Cursor disser `Task tool`, o adaptador OpenCode usa a tool `subagent`. O
resto do protocolo não muda: vale [`fanout-discipline.md`](fanout-discipline.md) como está escrito.
O agent `general` do OpenCode tem `question` e `subagent` negados. Para os agents `flux-*` gerados
sem `permissions`, o default não foi apurado; vale de qualquer forma a regra da família de que
subagente não abre gate com o usuário.

Os agents da família ficam registrados como `flux-<nome>` (`flux-pr-reviewer`,
`flux-issue-creator`, `flux-sentry-prospector`, `flux-datadog-prospector`). É a segunda forma do
genérico no Passo 3 do [`preflight.md`](preflight.md), que já a tenta; nenhuma forma nova é
necessária. O `flux-pr-reviewer` sai read-only por `permissions`: nega `*` e libera `read`, `grep`,
`glob`, `shell` e `external_directory`, no padrão do agent `explore` do próprio OpenCode. Nenhum
agent gerado declara `model`: `opus` e `sonnet` não têm tradução para `provider/model`, e sem o
campo o agent herda o model da sessão.

### Perguntas ao usuário

No OpenCode, a pergunta estruturada é a tool `question`. A main renderiza a `GateSpec` validada de
[`hitl.md`](hitl.md) com **uma** entrada em `questions`:

- `question`: o texto da pergunta da spec, literal.
- `header`: rótulo curto do gate, com até 30 caracteres. É o único campo que admite encurtar, e
  encurtar o header nunca encurta pergunta nem opção.
- `options`: uma entrada `{label, description}` por opção da spec, na ordem dela, com a recomendada
  primeiro e a saída inócua por último.
- `multiple`: `false`, salvo quando a spec declara multi-select.

O gate continua na main: o agent primário `build` tem `question` liberado; o `general` não. A resposta
volta como `answers` (uma lista de escolhas por pergunta) na mesma sessão. O OpenCode acrescenta
sozinho um campo de resposta livre; ele não é opção do Flux e uma resposta livre não é escolha de
opção: tratá-la como mensagem do usuário e reapresentar o gate, sem agir.

**Estado atual: round-trip não comprovado.** O caminho acima foi lido no código do OpenCode, não
exercitado numa sessão real, e [`hitl.md`](hitl.md) só admite a pergunta estruturada com round-trip
comprovado. Até que a comprovação seja registrada nesta seção, com data, versão do OpenCode e o que
se observou (como faz "Perguntas ao usuário" do [`codex-compat.md`](codex-compat.md)), o OpenCode
**não usa a tool `question`**: é o estado "round-trip não comprovado" de [`hitl.md`](hitl.md),
"Auto-resolução por tempo". Para todo GATE:

- **Sessão sem `gate_signal:` no bloco de preflight** (o caso de toda sessão OpenCode hoje): fallback
  numerado de [`hitl.md`](hitl.md). Vale também para um menu que não caberia na tool: ela nem é
  tentada. Vale ainda para `opencode run`: a CLI só entrega `gate_signal:` quando ela mesma lança o
  harness, e ela não lança o OpenCode, então a sessão não tem como se reconhecer headless e segue
  este caso.
- **Sessão com `gate_signal:` no bloco de preflight** (headless reconhecido, hoje inalcançável no
  OpenCode): vale o sinal `flux-gate/1` de [`hitl.md`](hitl.md), "Execução headless".

Registrada a comprovação, a tool passa a valer com o mapeamento acima e as condições abaixo, e cai no
fallback numerado de [`hitl.md`](hitl.md), com as opções e descrições completas e espera de escolha
explícita no chat, quando qualquer destas condições valer:

- a tool `question` não está disponível para o agent da sessão;
- a chamada é aceita e volta sem escolha nenhuma: isso não comprova round-trip; a partir daquele gate e nos gates seguintes da sessão, a tool não é chamada;
- a chamada é recusada ou dispensada pela pessoa (no OpenCode, dispensar conta como recusa e encerra o turno; não é consentimento);
- o menu do gate não cabe na tool: nunca truncar opção em silêncio;
- a sessão é headless (o bloco de preflight traz `gate_signal:`): vale o sinal `flux-gate/1` de
  [`hitl.md`](hitl.md), "Execução headless";
- a tabela de [`hitl.md`](hitl.md), "Auto-resolução por tempo", põe o OpenCode na linha de
  auto-resolução ou onde ela não pode ser descartada: a tool não é chamada e todo gate vai ao menu
  numerado, como manda essa linha.

O registro da comprovação também mede se a tool `question` se resolve sozinha por tempo; a linha
que o OpenCode passa a ocupar é registrada na tabela de [`hitl.md`](hitl.md), "Auto-resolução por
tempo".

O token de cada queda, antes e depois da comprovação, vive só no [`preflight.md`](preflight.md),
Passo 5.

### Adaptador de instruções de agente

Para os agents da família, vale o nome registrado `flux-<nome>`, verificado pela lista de agents da
sessão como manda o Passo 3-bis do [`preflight.md`](preflight.md). O OpenCode não registra os agents
de L1 de override, L2 e L3 que moram nos diretórios do Claude e do Cursor (`.claude/agents/`,
`.cursor/agents/`) e nas raízes do manifesto. Quando o nome não estiver na lista da sessão, vale a
exceção do adaptador de instruções estendida ao OpenCode no Passo 3 do
[`preflight.md`](preflight.md) e no [`review-agents.md`](review-agents.md): aplicar
"Adaptador de instruções de agente" do [`codex-compat.md`](codex-compat.md), com o subagente
`general` no papel do subagente nativo genérico, e com uma diferença no último degrau de L1: o
genérico da família está registrado como `flux-pr-reviewer`, então ele é invocado por esse nome, como
diz o Passo 3 do [`preflight.md`](preflight.md), e não como `${FLUX_ROOT}/agents/pr-reviewer.md` lido
pelo `general`. Um `holistic_reviewer` só de nome que a sessão não lista declara `fonte L1 por nome`
e cai nesse `flux-pr-reviewer`. Não criar agents no diretório do OpenCode para simular registro.

## Capacidades ausentes

O perfil genérico continua válido sem MCP, vault, Linear, Slack ou specialists, nas mesmas
condições de "Capacidades ausentes" do [`codex-compat.md`](codex-compat.md). Além delas, o OpenCode
não tem `ScheduleWakeup` nem `SendMessage`. O que degrada, por verbo:

- **`land`** e **`chain`**: abortam a fase de despacho porque `FLUX_CMD` fica `UNAVAILABLE` (abaixo),
  antes de chegar ao board-keeper por `SendMessage` ou à re-checagem agendada.
- **`map`**: testa `FLUX_CMD` e degrada em vez de abortar: só a fase de conserto cai, como descrito em
  "Elos que despacham irmãos no Codex" do [`codex-compat.md`](codex-compat.md), para onde aponta
  "Elos que despacham irmãos no OpenCode", abaixo.
- **`iterate`**: a passada roda inteira; o watch segue "Watch do iterate", abaixo.
- **Board-keeper do `iterate` e do `reply`**: a
  perda é conhecida por potencial apenas quando a invocação mantém o watch ligado. Nessas
  invocações, sem `SendMessage` não há como mandar o delta ao keeper;
  vale o fallback declarado em [`fanout-discipline.md`](fanout-discipline.md),
  "Guardrails": a main escreve o board direto e avisa no chat, declarando
  `board-keeper indisponivel (sem SendMessage; main escreve o board)`.
  Invocações com `--once`, `--parent-board` no iterate e reply cujo alias resulta em `WATCH=false` não iniciam keeper e não declaram essa degradação.
- **`reply`**: o modo watch reagenda o próximo tick por `ScheduleWakeup` reinvocando
  `${FLUX_CMD}reply`, e aqui não há nenhum dos dois. O verbo roda a passada, e a próxima é uma
  invocação manual. O [`codex-compat.md`](codex-compat.md) não dá a essa ausência um tratamento
  próprio no Codex, que tem o mesmo limite, e o Passo 5 do [`preflight.md`](preflight.md) não tem
  token para ela. O elo declara a perda em `degradacoes:` do banner com texto livre, como o gabarito
  do `reply` permite: `watch indisponivel (sem reagendamento; proxima passada e manual)`. Não há
  token canônico novo.

### Alcance da L3 e índice de agents

Não há `/add-dir` verificado no OpenCode: `ADDDIR_CMD` fica `UNAVAILABLE` e o degrau 0 sai da escada,
como descrito em "Alcance da L3 e índice de agents" do [`codex-compat.md`](codex-compat.md). O
`flux-agents.json` segue a mesma regra de lá: nasce na raiz de agents que o harness declara, e sem
raiz declarada o `flux:map` diz que não tem destino.

### Elos que despacham irmãos no OpenCode

No OpenCode, `FLUX_CMD` fica `UNAVAILABLE`, como no Codex, e o Passo 1b do
[`preflight.md`](preflight.md) diz isso. O instalador expõe os verbos como commands `/flux/<verbo>`,
mas o que **não foi apurado** é o despacho: um subagente, ou a própria main dentro de um elo,
invocar `/flux/<verbo>` e receber o verbo de verdade, em vez de improvisar. Nenhuma das formas do
Passo 1b conta aqui: os IDs de skill `flux-<verbo>` não são command, e o Passo 1b só aceita command
invocável que a sessão lista.

Com `FLUX_CMD` indisponível, cada elo que despacha irmão reage como descrito em "Elos que despacham
irmãos no Codex" do [`codex-compat.md`](codex-compat.md), inclusive a oferta de aviso pelo `reply`,
a oferta de Bootstrap e o encadeamento do `refine`, e as ofertas de `equip --expose-l3` e `map` de
"Alcance da L3 e índice de agents" de lá. Este arquivo não repete esse comportamento.

**Texto impresso para o usuário.** Vale a regra do Passo 1b para `FLUX_CMD` indisponível: nomear o
verbo. Quando o texto disser a forma que a sessão expõe para o usuário digitar, no OpenCode ela é
`/flux/<verbo>`, que é a que o instalador registra, e só quando a sessão lista o command
`flux/<verbo>`: com colisão de skill o instalador não o cria, e sem a lista à vista o texto fica só
no nome do verbo. Essa forma vale só para o usuário digitar; nunca
entra em prompt de subagente nem no `prompt` de um wake. Quando uma sessão real comprovar o despacho,
o registro com data entra nesta seção e o Passo 1b passa a aceitar `/flux/`.

## Watch do iterate

Não foi medido se o fim de um processo em background acorda uma sessão do OpenCode, e o modo
`agendado` depende de `ScheduleWakeup`, que não existe aqui. Hoje, no OpenCode, o watch do `iterate`
está indisponível: o verbo faz a passada inteira, declara a degradação e diz ao usuário que o
reinvoque para a próxima rodada. O caminho de ausência é do verbo, em "`WATCH_WAKE`" do `SKILL.md`
do `iterate`.

## Comprovações em sessão real

**2026-11-23, OpenCode v2.3.2, `opencode run` headless, modelo `opencode-go/kimi-k3`, verbo
`peek` sobre um working tree descartável.** Comprovado:

- o command `/flux/peek` carrega a skill instalada e segue o corpo dela;
- `FLUX_ROOT` resolve para o checkout do instalador: numa sessão OpenCode (`OPENCODE_SESSION_ID`),
  a CLI lê o `source` do `.flux-install.json` antes da heurística (`flux_root_source:
  "opencode-install-manifest"`). Antes disso, a heurística escolheu o plugin do Claude Code
  instalado na mesma máquina, de outra versão, em quatro sessões seguidas, e instruir o modelo a
  passar `FLUX_HOME` (pelo Step 0-cli ou pelo command gerado) não resolveu. Uma CLI anterior a esta
  versão não conhece o manifesto: com ela, exportar o `FLUX_HOME` que o instalador imprime;
- `HARNESS=opencode`, com o banner saindo `carimbo: opencode | flux:peek@<versão>`;
- o despacho do holístico pela tool `subagent`, pelo nome `flux-pr-reviewer`, e o retorno do
  parecer para a sessão principal;
- o texto impresso para o usuário com a forma `/flux/<verbo>`.

Não comprovado nesta sessão: o round-trip da tool `question` (headless não abre gate), o despacho
de irmão por `/flux/<verbo>` de dentro de subagente e o comportamento interativo.

## Limites

Worktrees, aprovação humana e verificação externa continuam obrigatórios. Suporte só ao OpenCode V2:
o instalador recusa a 1.x. Mover o checkout quebra os symlinks em silêncio; reinstalar conserta.
Instalador e CLI resolvem o destino cada um no seu ambiente: o instalador no shell da instalação, a
CLI de novo na sessão OpenCode. `FLUX_OPENCODE_DIR` fora do default, ou `XDG_CONFIG_HOME` diferente
entre os dois ambientes (OpenCode aberto por um launcher, por exemplo), precisa valer também na
sessão, com o mesmo valor; senão a CLI não acha o manifesto e segue sem erro para os candidatos
seguintes, até a `heuristica-cli`, que pode achar o cache de outra versão. A saída é exportar a mesma variável na sessão, ou `FLUX_HOME`. Valor relativo é
resolvido contra cwds diferentes nos dois lados, então use caminho absoluto. O OpenCode troca o diretório de configuração global por `OPENCODE_CONFIG_DIR` quando ela está
definida (comportamento lido no código 698800f, não contrato: `packages/util/src/global.ts` e
`packages/cli/src/index.ts`), e nem o instalador nem a CLI consultam essa
variável: quem a usa exporta `FLUX_OPENCODE_DIR` com o mesmo valor na instalação e na sessão.
O instalador avisa quando `DEST` veio de `FLUX_OPENCODE_DIR` ou de
`XDG_CONFIG_HOME` e difere de `$HOME/.config/opencode`, quando o destino é relativo e quando
`OPENCODE_CONFIG_DIR` está definida e difere de `DEST`.
A detecção de `HARNESS` depende de variáveis que o OpenCode injeta na tool de shell
(`OPENCODE_SESSION_ID`, `OPENCODE`, `AI_AGENT`), lidas no código e não documentadas como contrato:
se mudarem, `HARNESS` cai para `unknown`, degradação honesta. Um Claude Code (ou `flux <verbo>`)
disparado de dentro de uma sessão OpenCode herda `OPENCODE_SESSION_ID` pela tool de shell e sai
carimbado `opencode`, inclusive no rótulo público de atribuição. Pelo mesmo motivo, quando a CLI
desse processo não acha `CLAUDE_PLUGIN_ROOT` nem os candidatos anteriores, ela resolve `FLUX_ROOT`
pelo manifesto do OpenCode e o elo roda os contratos do checkout que o OpenCode instalou, não os do
plugin do Claude Code. A CLI não bloqueia essa leitura por `CLAUDECODE`, porque o Passo 1a-harness
faz `OPENCODE_SESSION_ID` vencer esse marcador (ele pode ter sido herdado do terminal que abriu o
OpenCode); ela só deixa de ler o manifesto com `CODEX_THREAD_ID` presente, o marcador que o
Passo 1a-harness põe na frente de todos os do OpenCode. O remédio, quando importa, é exportar `FLUX_HOME` para a
raiz certa. É limitação conhecida, da mesma classe da regra do `CODEX_THREAD_ID` no Passo 1a do
preflight, e não bug. Claude Code, Cursor e Codex continuam
usando seus próprios adaptadores, com `${FLUX_ROOT}` e `${FLUX_CMD}` preservados.
