# Preflight da família `flux:` — falhar bem em vez de rodar mal

> Fonte única do protocolo de verificação de pré-requisitos. Todo elo `flux:*` abre chamando este
> shared, **antes** de qualquer trabalho. Não duplicar esta lógica dentro dos comandos.
>
> **Princípio:** um elo só roda se o resultado for confiável. Quando não for, ele para e diz
> exatamente o que falta. Rodar em modo degradado silencioso é pior do que não rodar, porque produz
> um artefato que parece válido e não é.

> **Codex:** carregar [`codex-compat.md`](codex-compat.md) junto deste contrato. Onde os
> adaptadores Claude/Cursor dizem `Task tool`, o Codex usa sua delegação nativa de subagentes;
> nenhum nome de ferramenta é simulado.

> **OpenCode:** carregar [`opencode-compat.md`](opencode-compat.md) junto deste contrato. Onde os
> adaptadores Claude/Cursor dizem `Task tool`, o OpenCode usa a tool `subagent`; onde dizem
> `AskUserQuestion`, a tool `question` só vale nas condições de "Perguntas ao usuário" daquele
> arquivo. Nenhum nome de ferramenta é simulado.

> **Este passo roda depois da âncora.** O parse do alvo e a resolução do manifesto vêm antes, porque
> o agente holístico que o Passo 3 verifica vem do perfil. Ver `${FLUX_ROOT}/shared/flux-context.md`,
> seção "Ordem obrigatória". Verificar o holístico antes de saber o perfil valida o agente errado.

## Passo 1 — Resolver `FLUX_ROOT` e `FLUX_CMD`

### 1a — `FLUX_ROOT`

Todo path para `shared/` e `agents/` da família é escrito como `${FLUX_ROOT}/...`. Resolver nesta
ordem, parando no primeiro que existir:

1. `${CLAUDE_PLUGIN_ROOT}` — instalado como plugin no Claude Code.
2. `${CURSOR_PLUGIN_ROOT}` — instalado como plugin no Cursor.
3. `${CODEX_PLUGIN_ROOT}` — instalado como plugin no Codex, **quando a sessão expõe a variável**.
   Ela não é garantida: o Codex resolve plugin por caminho relativo ao marketplace, e a única
   variável que ele documenta é `CODEX_HOME`, que aponta para as *skills* e não para a raiz de um
   plugin. Por isso o candidato seguinte existe.
4. **A raiz do plugin Codex por marcador de manifesto**: subindo a partir do arquivo do verbo em
   execução, o primeiro diretório que contiver `.codex-plugin/plugin.json`. É determinístico e não
   depende de variável nenhuma, que é o que torna o Codex resolvível hoje.
5. O diretório dois níveis acima do arquivo do verbo em execução (de `skills/<verbo>/SKILL.md`
   sobe para a raiz da instalação). Se o arquivo foi carregado por symlink, resolver o alvo real
   antes de subir (`readlink -f`) — é o caminho da instalação local do Cursor, que é um symlink
   para o checkout, e o do OpenCode ([`opencode-compat.md`](opencode-compat.md), "Recursos").
6. `${FLUX_HOME}` — raiz declarada no ambiente, quando o instalador exporta a variável. Só conta
   se o diretório tiver `shared/`; um `FLUX_HOME` sem ele é ignorado (a CLI avisa em `warnings[]`).
7. **Só na CLI** (`flux preflight`), numa sessão OpenCode (`OPENCODE_SESSION_ID` presente e
   `CODEX_THREAD_ID` ausente): o campo `source` do manifesto de instalação do OpenCode
   (`${FLUX_OPENCODE_DIR:-${XDG_CONFIG_HOME:-~/.config}/opencode}/.flux-install.json`), quando é
   caminho absoluto com `shared/`. Sai com `flux_root_source: "opencode-install-manifest"`. Vem
   depois de `FLUX_HOME` e antes da heurística da CLI (`heuristica-cli`), que escolhe o cache de
   plugin de maior versão da máquina. Manifesto ilegível, ou legível com `source` que não vale, gera
   aviso em `warnings[]` com o remédio (rodar `scripts/install-opencode.sh` de novo); o formato do
   manifesto está em [`opencode-compat.md`](opencode-compat.md), "Manifesto de instalação".

Se nenhum resolver, é `UNAVAILABLE`: abortar informando que a instalação da família não foi
localizada.

> **A família não sabe em qual harness roda, e não deve saber.** Os candidatos nomeados acima são a
> única menção a harness específico em todo o flux, com exceção das seções 1a-harness e 1a-run abaixo
> (esta lê o id de sessão que cada harness expõe), e a 1a-harness
> resolve `HARNESS` pelos marcadores de execução ativos, `HARNESS_LABEL` a partir de `HARNESS`, e
> `FLUX_VERSION` pelo manifesto; `MODEL` vem do autorrelato e `EFFORT` de `CLAUDE_EFFORT` ou do
> autorrelato de fallback (mecanismo diferente, ver abaixo; os dois não vêm do candidato que
> resolveu `FLUX_ROOT`). Nomear um harness aqui só é legítimo quando o sinal da execução ativa é
> **verificável**. Um marcador de manifesto pode resolver
> `FLUX_ROOT`, mas não identifica o harness quando todas as instalações carregam os mesmos manifests.
> Tudo abaixo deste passo é escrito contra `${FLUX_ROOT}` e `${FLUX_CMD}`, nunca contra o nome de um
> produto.

> **Um kit não entra nesta cascata.** Um kit é um plugin com raiz própria
> (`${FLUX_ROOT}/shared/kit-format.md`), e a raiz dele é resolvida à parte, no Passo 1d. Acrescentá-lo
> aqui faria um plugin instalado poder virar a raiz da família e redefinir `shared/` calado — e faria o
> `${FLUX_ROOT}` de cada elo depender de qual plugin foi instalado por último. `FLUX_ROOT` continua
> sendo uma raiz só, a do flux, e parando na primeira que existir.

### 1a-harness — `HARNESS`, `FLUX_VERSION`, `MODEL` e `EFFORT`

Derivados no mesmo passo, para que o bloco `provenance` dos artefatos e o carimbo do banner
incluam o contexto de execução verificável.

Precedência de `HARNESS`: quando a invocação traz o bloco `PREFLIGHT RESOLVIDO` da CLI, `HARNESS`
é o `harness:` do bloco, e os marcadores de sessão abaixo não são consultados para o harness (ver
`step0-cli.md`, Passo 0). Sem bloco, valem os itens abaixo.

**`HARNESS`** — avaliar os marcadores de execução no ambiente do shell desta execução:

1. Se `CODEX_THREAD_ID` estiver presente e não vazio, `HARNESS` é `codex`. O Codex injeta esse
   identificador nas execuções de ferramentas de shell; ele identifica a sessão ativa mesmo quando
   a CLI encontrou `FLUX_ROOT` por uma heurística que escolheu o cache de outro harness. Este é o marcador mais
   específico da derivação a partir dos marcadores da sessão e vence qualquer outro marcador
   presente, inclusive `OPENCODE_SESSION_ID` e os marcadores do OpenCode da tabela. Usar somente a
   presença, nunca gravar o valor do identificador. Isso não muda a resolução de `FLUX_ROOT`.
2. Sem `CODEX_THREAD_ID`, se `OPENCODE_SESSION_ID` estiver presente e não vazio, `HARNESS` é
   `opencode`. O OpenCode injeta esse identificador no ambiente da tool de shell, e ele vence os
   marcadores da tabela pelo mesmo motivo do anterior: identifica a sessão ativa, enquanto
   `CLAUDECODE` ou uma variável de raiz de plugin podem ter sido herdados do terminal que abriu o
   OpenCode. Só a presença conta, nunca o valor.
3. Sem nenhum dos dois, aplicar a tabela aos marcadores presentes. A presença de `CLAUDECODE`
   basta; `CLAUDE_CODE_ENTRYPOINT` e as variáveis de raiz de plugin precisam estar não vazias.

| marcador de execução | `HARNESS` |
|---|---|
| `CLAUDECODE` presente ou `CLAUDE_CODE_ENTRYPOINT` não vazio | `claude-code` |
| `${CLAUDE_PLUGIN_ROOT}` não vazio | `claude-code` |
| `${CURSOR_PLUGIN_ROOT}` não vazio | `cursor` |
| `${CODEX_PLUGIN_ROOT}` não vazio | `codex` |
| `OPENCODE` igual a `1` | `opencode` |
| `AI_AGENT` igual a `opencode` | `opencode` |

Se os marcadores presentes apontarem para um único harness, usar esse valor. Se apontarem para
harnesses diferentes e nenhum marcador de maior precedência resolver o conflito, `HARNESS = unknown`.
`CLAUDECODE` e `CLAUDE_CODE_ENTRYPOINT` são suficientes para reconhecer o Claude Code; não é
necessário depender de `${CLAUDE_PLUGIN_ROOT}`. O Cursor continua `unknown` quando nenhum marcador
verificável do Cursor está presente. `AGENT=1`, que o OpenCode também injeta, não identifica produto
nenhum e não entra na tabela.

O candidato 4 da resolução de `FLUX_ROOT` (marcador `.codex-plugin/plugin.json`) sozinho não
identifica o harness com confiança: toda instalação da família inclui os três manifests
(`.claude-plugin/`, `.cursor-plugin/`, `.codex-plugin/`), portanto a presença do arquivo não confirma
Codex. Os candidatos 4 a 7 não identificam um harness; sem os marcadores acima, `HARNESS` é
`unknown`.

**`HARNESS_LABEL`** — nome legível do harness para uso em texto público (corpo de PR, rodapé de
atribuição):

| `HARNESS` | `HARNESS_LABEL` |
|---|---|
| `claude-code` | `Claude Code` |
| `cursor` | `Cursor` |
| `codex` | `Codex` |
| `opencode` | `OpenCode` |
| `unknown` | `AI agent` |

Com `HARNESS = unknown`, o label é `AI agent`: nomear produto não verificado num texto público seria
incorreto, e o valor `unknown` cru se lê como defeito em vez de degradação declarada. `AI agent` é
verdade em qualquer harness.

**`FLUX_VERSION`** — ler o campo `version` do primeiro arquivo que existir entre
`${FLUX_ROOT}/.claude-plugin/plugin.json`, `${FLUX_ROOT}/.cursor-plugin/plugin.json` e
`${FLUX_ROOT}/.codex-plugin/plugin.json` (os três declaram a mesma versão, verificado por CI).
Se nenhum existir, estiver ilegível ou o campo `version` estiver ausente:
`FLUX_VERSION = unknown`.

**`MODEL`** — resolver somente por uma **afirmação explícita e inequívoca** do harness sobre si
mesmo no contexto que ele injeta na sessão, como a linha em que declara o model em execução. Nunca
inferir o model pelo comportamento. Sem a afirmação, `MODEL = unknown`.

**`EFFORT`** — se `CLAUDE_EFFORT` estiver presente e não vazio no ambiente do shell desta execução,
usar seu valor verbatim. Sem essa variável, aplicar a regra de autorrelato do system prompt abaixo;
sem afirmação explícita, `EFFORT = unknown`. Nunca inferir o esforço pelo comportamento.

**Fonte válida do autorrelato: só o system prompt do harness.** Para `MODEL` e para `EFFORT` quando
`CLAUDE_EFFORT` estiver ausente, "o contexto que a sessão injeta" não é qualquer coisa que apareça
na conversa — CLAUDE.md, mensagem do usuário, prompt de um orquestrador ou saída de tool podem conter
uma afirmação sem que isso seja o harness falando de si mesmo. Ela só conta quando vem do próprio
system prompt/system-reminder que o harness injeta na sessão, nunca de conteúdo de usuário, de repo
ou de tool.

**Formato do valor: verbatim do harness, preferindo o identificador exato ao nome de exibição.**
Quando o harness declarar os dois (ex.: "Sonnet 5" e o ID `claude-sonnet-5`), gravar o ID — é o que
permite agrupar `provenance->>'model'` entre artefatos sem normalização. Sem ID declarado, gravar o
nome de exibição verbatim. `EFFORT` também é verbatim: primeiro o valor de `CLAUDE_EFFORT`, quando
presente; senão, o que o harness afirmar no system prompt. Não existe enum canônico entre harnesses
hoje.

**São os de quem grava o artefato, nunca os de um subagente despachado.** Num elo que despacha
holístico e specialists como subagentes (`${FLUX_ROOT}/shared/review-agents.md`), cada um pode rodar
com model/effort diferente do orquestrador — a config de roteamento de quem invoca pode mandar review
para um tier diferente, por exemplo. `MODEL`/`EFFORT` descrevem a **sessão que resolveu o Step 0 e
gravou o `provenance`**, não a mistura de subagentes que produziu o conteúdo. Um campo que tentasse
descrever "todos os models envolvidos" precisaria de uma lista, não um valor escalar, e esse não é o
problema que este passo resolve — fica para quem, no futuro, quiser rastrear proveniência por
subagente.

Quando `CLAUDE_EFFORT` está ausente e o system prompt não afirma o esforço da sessão principal,
`EFFORT` continua `unknown` (**não** vira token de banner: ver "Tokens canônicos de `degradacoes:`"
no Passo 5, abaixo).

Os dois campos **não entram** na cascata de resolução de `FLUX_ROOT` nem afetam `HARNESS` ou
`FLUX_CMD` — são metadado adicional do mesmo passo, não uma nova cascata.

### 1a-run — `LAUNCHER_RUN_ID` e `SESSION_ID`

Identificam **esta sessão** no board (`provenance.runs` e passo 1 de "Resolver o board" em
`${FLUX_ROOT}/shared/board-template.md`). Lidos do ambiente do shell desta execução, sem inferir:

- **`LAUNCHER_RUN_ID`**: só com `launcher_run_env` e `launcher_run_key` no manifesto
  (`flux-context.md`). É o valor da variável que `launcher_run_env` nomeia, quando presente e casando
  com `^[A-Za-z0-9._-]{1,64}$`, gravado literal sob a chave `launcher_run_key`. Sem o par no manifesto,
  ou sem a variável, ou fora do formato: `null`, e a chave não é gravada.
- **`SESSION_ID`**, nesta ordem: com `HARNESS = claude-code`, `CLAUDE_CODE_SESSION_ID` em formato UUID;
  senão `FLUX_SESSION_ID`, que a CLI do flux exporta ao lançar a sessão em qualquer harness, quando
  casar com `^[A-Za-z0-9._-]{1,64}$`; senão `null`. O valor de `CODEX_THREAD_ID` continua proibido
  (Passo 1a-harness).

Um dos dois `null` não gera token. Os **dois** `null` geram `sessao nao identificavel` no banner de
todo elo que grava board: a sessão só é reconhecida pelo path do board que ela anunciou no chat, e uma
compactação de contexto que o perca faz o verbo seguinte abrir um segundo board. Nesse caso a sessão
também não reconhece a própria linha em `provenance.runs`: acrescenta uma linha nova na primeira
escrita e, nas seguintes, só atualiza a última linha cujo `harness` e `machine` são os seus e cujo
`started_at` é desta sessão; na dúvida, acrescenta outra, nunca reescreve a de outra run.

### 1b — `FLUX_CMD`

Um elo `flux:` que despacha outro elo (o `flux:land`, que roda o iterate por PR e o `reply` da fase 4c
dentro de subagente; o `flux:build`, o `flux:review` e o `flux:iterate`, que oferecem o aviso no canal de
PR pelo `reply`, o iterate só fora de `--parent-board`, porque com a flag ele devolve os grupos ao land;
o `flux:chain`, que roda os elos do chain em sequência na main;
o `flux:map`, que despacha o equip por repo; os elos com watch, que
reinvocam a si mesmos pelo `prompt` do `ScheduleWakeup`: o `flux:reply` em todo wake, e o
`flux:iterate` só no fallback agendado, porque o watch dele espera a PR pelo gate mecânico
(`WATCH_WAKE`, no `SKILL.md` dele); e o `flux:refine`, que reinvoca a si mesmo,
sequencial e sem subagente, no encadeamento fatia-por-fatia do Caminho vermelho — mesmo mecanismo e
mesmo risco dos dois anteriores) precisa escrever o **nome invocável** do irmão. Esse nome é montado pelo harness a partir
do nome do plugin e do verbo, não por nós: o mesmo `skills/iterate/SKILL.md` vira `/flux:iterate`
num harness e pode virar outra coisa em outro.

`FLUX_CMD` é o prefixo de invocação da família. Resolver **verificando qual forma a sessão de fato
expõe**, nesta ordem, parando na primeira que existir:

1. `/flux:` — plugin com namespace por `:` (Claude Code).
2. `/flux-` — plugin com namespace achatado por hífen.
3. `/` — skills registradas sem namespace de plugin.

**Só conta como forma um command invocável que a sessão lista.** A forma existe quando a sessão
lista um command com aquele nome, isto é, um nome que ela aceita digitado depois de `/`. Um ID de
skill que só existe para ser carregado por tool nunca conta, mesmo quando tem o mesmo formato de uma
das formas acima, e um nome que a sessão não lista não conta por dedução. Uma skill conta como
command para esta regra só quando o nome dela aparece na lista de commands (slash commands) que a
sessão expõe, e não apenas na lista de skills: é o caso das skills de plugin do Claude Code e do
Cursor, que aparecem ali como slash commands listados, e por isso `/flux:` e `/flux-` continuam
resolvendo nesses harnesses como antes. Na dúvida, não conta: sem nenhuma forma valendo, `FLUX_CMD` fica
`UNAVAILABLE`. A regra não depende de
`HARNESS`: vale igual com `HARNESS = unknown`, com marcadores em conflito ou com variáveis que
mudaram de nome.

**O caso do OpenCode.** É o exemplo que motiva a regra. A lista de skills do OpenCode mostra os IDs
`flux-<verbo>`, que têm o formato de `/flux-` sem que exista command com esse nome, e por isso não
contam. Os commands que o instalador registra são `/flux/<verbo>`, forma que não está na lista acima
porque o despacho de um irmão por eles não foi comprovado. Com nenhuma forma valendo, `FLUX_CMD` fica
`UNAVAILABLE`, como no Codex. A forma `/flux/<verbo>` só aparece em texto impresso para o usuário
digitar, nas condições de [`opencode-compat.md`](opencode-compat.md), "Elos que despacham irmãos no
OpenCode".

Vale aqui o mesmo rigor do Passo 3: **resolver não é verificar**. Escrever `/flux:iterate` num
prompt de subagente sem confirmar que essa forma existe produz a pior falha possível — o subagente
não encontra o comando e improvisa uma iteração inline, fora do contrato de saída e sem nenhuma das
garantias do elo (worktree, verificação contra código real, disciplina de resposta).

Se **nenhuma** forma resolver, `FLUX_CMD` é `UNAVAILABLE`. Isso não derruba os elos que não
despacham irmãos; derruba só a fase que depende de despacho, e ela aborta com a mensagem do formato
padrão em vez de degradar para inline.

**E o texto que não é despacho?** A regra acima cobre a fase que despacha. Depois que a "Regra de
escrita" abaixo passou a valer também para mensagem de abortagem, sugestão de verbo e linha de board,
existe uma segunda pergunta que o contrato não respondia: o que sai impresso quando `FLUX_CMD` é
`UNAVAILABLE` e o texto não despacha nada?

Não é o placeholder cru, e não é o literal de um harness. Os dois são piores que o problema: o
primeiro imprime `${FLUX_CMD}review 790`, que não é comando em lugar nenhum; o segundo manda digitar
uma forma que naquela máquina não existe, que é exatamente o defeito que esta regra veio corrigir.

**Nomear o verbo, não a invocação.** Sem `FLUX_CMD`, o texto cita o elo pelo nome (`o verbo `review`
da família`) e, quando útil, diz que ele é invocado pela forma que aquela sessão expõe. É a mesma
disciplina de `${FLUX_ROOT}/shared/bootstrap-specialists.md`, que já manda oferecer o preparo sem
nomear uma forma que não pôde verificar.

Isso vale inclusive para o gabarito de abortagem do "Formato da mensagem de abortagem", onde a
circularidade é mais aguda: a mensagem que existe para dizer o que falta não pode depender da
resolução que faltou.

**Regra de escrita:** toda menção a um verbo irmão que sai **impressa para o usuário** — linha de
fechamento, sugestão de próximo elo, texto ao lado de um menu — usa `${FLUX_CMD}`. O `/flux:` literal
só é aceitável em prosa interna que o usuário nunca lê (comentário de arquitetura, tabela de
referência entre shareds).

**Exceção: `stamp` e a linha `carimbo:` do banner usam `flux:` literal**, porque o stamp é um
identificador para consulta e indexação (ex.: `claude-code | flux:review@1.34.0`), não um comando
para digitar. A regra de escrita com `${FLUX_CMD}` governa comandos; o stamp governa rastros de
auditoria — os dois têm propósitos diferentes e formatos diferentes.

> **Por que a distinção importa.** A linha de fechamento não é decoração: ela existe para o usuário
> digitar o próximo comando. Escrever ali a forma de outro harness manda alguém digitar um comando
> que não existe na máquina dele, e o erro chega no formato mais confuso possível — o elo funcionou
> perfeitamente e ainda assim entregou uma instrução quebrada.

### 1c — `ADDDIR_CMD`

O degrau 0 da escada de alcance da L3 (`${FLUX_ROOT}/shared/review-agents.md`, 1b-bis) depende de uma
capacidade que **nem todo harness tem**: acrescentar um diretório ao escopo da sessão, fazendo o
`.claude/agents/` dele ser varrido junto. Onde ela existe, é o único caminho que alcança a suite do
repo **sem criar cópia**, e por isso ela é o primeiro degrau.

Vale aqui o mesmo rigor dos Passos 1b e 3, e pela mesma razão: **resolver não é verificar**. Um
contrato que imprime o comando sem confirmar que a sessão o expõe manda o usuário digitar algo que
não existe na máquina dele — a falha que o Passo 1b nomeia, com um comando de harness no lugar do
verbo irmão.

Resolver `ADDDIR_CMD` **verificando qual forma a sessão de fato expõe**, parando na primeira:

1. `/add-dir` — comando de sessão.
2. A flag equivalente de invocação do harness, quando ele documenta uma.

**Com o que se verifica.** Vale o 3-bis abaixo, pela mesma razão: não há `command -v` para comando de
sessão. A fonte é o que a sessão expõe a este processo — a lista de comandos disponíveis —, e por isso
esta resolução é **introspecção, e privilégio da main**, feita uma vez e descida como fato dado a
quem precisar. Ler a documentação de um harness **não é** verificar: uma flag documentada e ausente
nesta sessão resolve para `UNAVAILABLE` como qualquer outra.

Nenhuma forma resolveu → `ADDDIR_CMD` é `UNAVAILABLE`. Isso **não** derruba elo nenhum: o degrau 0
simplesmente sai da escada, que segue para o degrau 1 (espelho namespaceado), e a ausência é
declarada como qualquer outra degradação.

> **Por que isto não é hardcode de produto.** A regra do Passo 1a é que nomear um harness só é
> legítimo quando o candidato é **verificável** e tem caminho de ausência. `ADDDIR_CMD` tem os dois,
> e é por tê-los que ele pode existir; a versão anterior deste contrato imprimia `/add-dir` cru, sem
> teste e sem ausência, e isso era hardcode.

### 1d — `KIT_ROOTS`

Um **kit** é um plugin com um `flux-kit.json` na raiz, e o contrato dele é
`${FLUX_ROOT}/shared/kit-format.md`. Este passo resolve **onde procurá-los**, e só isso: o que se faz
com o que for achado é de lá.

`KIT_ROOTS` é um **conjunto, não uma cascata**. Todas as origens abaixo são consultadas, a união é
deduplicada por path canônico, e nenhuma cancela a seguinte — duas origens podem apontar para o mesmo
kit, e um kit pode existir numa e não na outra:

1. `kits` do manifesto, quando há (`${FLUX_ROOT}/shared/flux-context.md`). Cada entrada é um caminho
   local: a raiz de um kit, ou um diretório de kits.
2. O **prefixo invariante** de `kits_root` — o trecho antes do primeiro `{repo}`. O campo é um template
   por repo, e o que interessa aqui é a raiz onde os kits daquela máquina vivem.
3. Os **irmãos de `${FLUX_ROOT}`**: o diretório pai da raiz da família — **só quando `FLUX_ROOT` veio
   dos candidatos 1 a 3 do Passo 1a**. Instalado como plugin, o flux é vizinho dos outros plugins, e é
   este degrau que enxerga um kit instalado do jeito recomendado.

   > **A guarda não é detalhe.** O degrau presume que o pai de `${FLUX_ROOT}` é um diretório de plugins,
   > e só os candidatos 1 a 3 garantem isso — eles são variáveis que **o harness só define quando ele
   > mesmo instalou o plugin**. No candidato 5 (checkout local) o pai é o `plugins/` do próprio repo do
   > flux, onde irmão não é plugin de ninguém; no 6 (`${FLUX_HOME}`) o pai é arbitrário, e um
   > `FLUX_HOME=~/flux` transformaria esta origem numa varredura de dois níveis do home inteiro, no
   > Step 0 de **todo** elo. O custo de errar não é só tempo: candidato que ninguém instalou vira
   > `kit ambiguo` no banner, ou seja, ruído vindo de layout de disco.

   > **Por que o candidato 4 também está fora, embora ele resolva uma instalação.** Ele resolve pelo
   > marcador `.codex-plugin/plugin.json` subindo a partir do arquivo do verbo — e esse marcador existe
   > tanto no plugin instalado quanto no **checkout de trabalho do próprio flux**, onde o pai é o
   > `plugins/` do repositório. Como o marcador não distingue os dois casos, incluí-lo aqui daria à
   > guarda uma garantia que ela não tem.
   >
   > **A perda não é uma borda: no Codex ela é o estado ordinário.** O `${FLUX_ROOT}/shared/codex-compat.md`
   > registra que o candidato 4 é "o caminho que de fato funciona hoje" ali, porque o Codex não documenta
   > variável de raiz de plugin. Então, no Codex, esta origem simplesmente não é consultada, e um kit
   > irmão só é achado pelas origens 1 e 2 (`kits` do manifesto ou `kits_root`) — **declarar `kits` no
   > manifesto é a remediação, e ela é completa**. Reabrir o degrau depende de um marcador que separe
   > instalação de checkout, e isso é [LAB-107](https://linear.app/g-lab-s/issue/LAB-107).
   >
   > **E ela é declarada em runtime, não só aqui.** Uma origem que a guarda barra é o caso que o Passo 5
   > proíbe confundir: "eu não procurei" saindo como "não tem". Quando este degrau é barrado, o token
   > `kit origem nao consultada` vai a `degradacoes:` — ver a tabela do Passo 5. É o único token de kit
   > que sai deste passo, e ele não contradiz o "1d localiza e não lê": dizer que uma origem não foi
   > consultada não exige abrir arquivo nenhum.

Em cada raiz, procurar `flux-kit.json` com profundidade máxima de 2 níveis. Nada além do nome do arquivo
é lido nesta fase, e este passo **localiza, não valida**: quem abre o `flux-kit.json` é quem vai usá-lo,
e é lá que os três tokens de kit **sobre um kit** são emitidos (`${FLUX_ROOT}/shared/kit-format.md`,
"Kit inválido" e "Degradação"). O quarto, `kit origem nao consultada`, é sobre uma **origem** e sai
daqui, pelo motivo do bloco da guarda acima. O motivo de não validar aqui é que este passo roda no Step 0 de todo elo,
inclusive dos que nunca resolvem kit, e que o matcher precisa do `REPO_SLUG` e do checkout, que ainda
não existem nesta fase.

Nenhuma origem produziu raiz, ou nenhuma raiz tem kit: `KIT_ROOTS` é **vazio**. Isso **não é
degradação e não vai ao banner** — é o caso comum, e uma máquina sem kit se comporta como se comportava
antes de kits existirem. Só os estados acionáveis da tabela de tokens abaixo são declarados.

> **Por que a busca é por marcador em disco.** Vale aqui o mesmo rigor do Passo 1a: enumerar os
> diretórios de plugin de cada harness nomearia produtos sem poder confirmar nada. O `flux-kit.json` é
> verificável — ou o arquivo está lá, ou não está —, e por isso este passo funciona no harness que ainda
> não existe.

## Passo 2 — Verificar os requisitos declarados

Cada elo declara no frontmatter:

```yaml
requires:
  hard:                          # ausente => UNAVAILABLE, aborta antes de trabalhar
    - file: shared/review-legend.md
    - bin: git
    - agent: ${HOLISTIC}
  soft:                          # ausente => degrada e DECLARA no output
    - bin: gh
    - checkout_local
    - vault
```

Tipos de requisito:

| tipo | como verificar |
|------|----------------|
| `file: <path>` | existe em `${FLUX_ROOT}/<path>` |
| `bin: <nome>` | `command -v <nome>` retorna zero |
| `agent: <nome>` | ver Passo 3 |
| `checkout_local` | o alvo tem checkout local acessível para leitura de contexto |
| `vault` | `VAULT_ROOT` resolvido e o diretório existe |
| `index` | o `flux-agents.json` existe e o `generated_by` é compatível. **Só isso**: o teste de frescor por repo é do elo, no momento em que ele sabe quais repos vai usar, e está em `${FLUX_ROOT}/shared/agents-index.md`. **Sempre `soft`, em elo nenhum `hard`** — nem nos que o escrevem, que abortariam na máquina onde são indispensáveis |
| `mcp: <prefixo>` | as tools daquele prefixo estão disponíveis na sessão |
| `web` | a sessão tem ferramenta do harness que lê a página de uma URL informada (ferramenta de busca e shell, como `curl`, não contam). **Sempre `soft`**, e só vai a `degradacoes:` quando havia URL a ler, com o token `leitura web ausente` |

**Regra de fronteira:**

- Faltou um `hard` → **abortar**. Não produzir artefato parcial, não gravar nada, não postar nada.
- Faltou um `soft` → **seguir**, e declarar a perda no banner do Passo 5.

## Passo 3 — Resolver e VERIFICAR o agente holístico

> **Exceção Codex.** Quando a sessão é Codex, este passo resolve e verifica uma fonte de instruções
> legível, não um nome no registry. Aplicar literalmente "Adaptador de instruções de agente" em
> [`codex-compat.md`](codex-compat.md): `holistic_reviewer` do manifesto (somente se for path
> explícito e legível), override do checkout (`.claude/agents/reviewer.md`, depois
> `.cursor/agents/reviewer.md`), depois `${FLUX_ROOT}/agents/pr-reviewer.md`. Um
> `holistic_reviewer` que seja apenas nome (como `acme-pr-reviewer`) não prova que há arquivo nem
> agente registrado. Declarar essa tentativa como degradação e só anunciar/invocar a fonte que foi
> realmente lida pelo subagente nativo. As regras abaixo, sobre `subagent_type`, continuam para
> Claude Code e Cursor.
>
> **Exceção OpenCode.** A mesma exceção vale no OpenCode, pelo mesmo motivo: ele não registra os
> agents que moram em `.claude/agents/`, `.cursor/agents/` e nas raízes do manifesto. O genérico da
> família é registrado como `flux-pr-reviewer` e segue as regras de `subagent_type` abaixo; um
> `holistic_reviewer` ou override cujo nome não esteja na lista de agents da sessão segue o
> adaptador do Codex, com o subagente `general` no papel do subagente nativo. No último degrau de
> L1, o genérico continua sendo o `flux-pr-reviewer` por nome, não o arquivo lido pelo `general`
> ([`opencode-compat.md`](opencode-compat.md), "Adaptador de instruções de agente").

Este passo existe porque a falha mais perigosa da família é resolver um nome de agente e invocá-lo
sem checar se ele existe. Quando isso acontece, ou a invocação falha no meio do trabalho, ou o
modelo improvisa um parecer inline fora do contrato de saída.

Resolver `HOLISTIC` **nesta ordem**, parando no primeiro que existir:

1. `holistic_reviewer` do `flux-context.json`, quando há manifesto.
2. Override local do repositório: `<repo-checkout>/.claude/agents/reviewer.md`, e depois
   `<repo-checkout>/.cursor/agents/reviewer.md`.
3. Genérico da família, **tentando as formas nesta ordem**: `flux:pr-reviewer`, `flux-pr-reviewer`,
   `pr-reviewer`.

> **Por que várias formas do genérico.** Instalado via marketplace, o agent do plugin é registrado
> **com o prefixo do plugin** (`flux:pr-reviewer`, ou `flux-pr-reviewer` num harness que achata o
> namespace). Num checkout direto (ou com o agent copiado para `~/.claude/agents/` ou
> `~/.cursor/agents/`), ele é `pr-reviewer`, sem prefixo. Todas as instalações são legítimas, então o
> preflight aceita todas e para na primeira que existir. Resolver só a forma sem prefixo faria a
> família abortar em toda instalação por plugin, que é o caminho recomendado do README.

Depois de resolver, **verificar que o agente existe** antes de invocar.

- Existe → seguir.
- Não existe → `UNAVAILABLE`. Abortar nomeando **qual** agente foi procurado e **onde**. Quando o
  que falhou foi o genérico, dizer todas as formas tentadas (`flux:pr-reviewer`, `flux-pr-reviewer`,
  `pr-reviewer`), para que quem instalou de um jeito diferente saiba o que declarar no manifesto.

> **Nunca improvisar um reviewer inline.** Um parecer produzido fora do contrato de saída não é
> comparável com os demais e contamina qualquer métrica de qualidade agregada sobre os artefatos.

### 3-bis — Com o que se verifica, e quem tem direito de verificar

Este passo e o `1a-bis` de `${FLUX_ROOT}/shared/review-agents.md` mandam "verificar que o agente
existe" sem nunca dizer com o quê. A omissão não é inocente: **não há primitiva de shell que responda
se um `subagent_type` está registrado**. Não existe `command -v` para agente. A única fonte é a lista
de agentes que o harness injeta no contexto da sessão, o que faz desta verificação uma
**introspecção**, não uma medição. Duas consequências, e todo o resto do contrato depende das duas.

**Achar o arquivo responde outra pergunta.** Listar `.claude/agents/` (pelo comando canônico de
descoberta de agents, no 1b de `${FLUX_ROOT}/shared/review-agents.md`, que segue symlink) diz que
alguém escreveu um agente, não que este processo consegue invocá-lo. Quem confunde as duas produz a
falha do `1a-bis`: lente listada no banner e nunca executada.

**A lista é da sessão, e a sessão do subagente não é a sua.** Um subagente pode receber um conjunto
diferente de agentes registrados, então uma verificação feita lá dentro não é comparável com a feita
aqui — e nada no output denuncia a divergência.

**O índice não substitui esta introspecção, e não pode ser lido como se substituísse.** O
`flux-agents.json` (`${FLUX_ROOT}/shared/agents-index.md`) diz o que existe em disco e onde — é com
ele que se decide **o que oferecer** quando falta lente. Quem decide **o que rodou** continua sendo a
lista da sessão. Inverter os dois troca uma degradação declarada por um arquivo com cara de
autoridade afirmando cobertura que não houve.

Por isso a verificação é **privilégio da main e acontece uma vez**. A main resolve o holístico,
resolve as lentes, registra as degradações e **desce o resultado já resolvido** dentro do prompt de
cada subagente que despacha, como fato dado. Nenhum subagente re-resolve lente, reconfere registro,
nem decide por conta própria que uma camada está ausente. Um fan-out em que cada braço chega à sua
própria conclusão sobre quais lentes existem emite um banner que não corresponde a execução nenhuma:
nem à da main, nem à de qualquer um dos braços.

Vale para todo despacho da família, inclusive os do
`${FLUX_ROOT}/shared/fanout-discipline.md` que não são de review.

> **Caminhos canônicos do override local:** `<repo-checkout>/.claude/agents/reviewer.md` e
> `<repo-checkout>/.cursor/agents/reviewer.md`, nessa ordem. São os únicos procurados; qualquer outro
> nome de arquivo é ignorado. `.claude/agents/` continua sendo o preferido por ser lido pelos dois
> harnesses — um repo que ponha o override só em `.cursor/agents/` fica sem reviewer contextual no
> Claude Code, e o Passo 3 vai detectar isso (o arquivo existe, o agente não está registrado) e cair
> para o genérico em vez de invocar um agente fantasma.

## Passo 4 — Classificar o nível de capacidade

| nível | condição | comportamento |
|-------|----------|---------------|
| `FULL` | manifesto + specialists disponíveis + checkout local | pipeline completo |
| `REDUCED` | holístico + checkout local, sem specialists | roda; marca o parecer como reduzido |
| `THIN` | só o diff, sem checkout local | roda; **viés obrigatório para `question`** em vez de `request-change` quando o veredito depender de contexto não verificável |
| `UNAVAILABLE` | falta requisito `hard` | **aborta** com instrução acionável |

O nível `THIN` não é licença para adivinhar. Ele existe para tornar explícito um estado que já
ocorre na prática, e a contrapartida é que o elo passa a preferir perguntar a afirmar.

## Passo 5 — Banner de perfil (obrigatório em todo output)

Todo elo abre seu output com o banner. Ele não é decoração: é o que impede um parecer degradado de
se passar por um parecer completo.

**Copiar o gabarito abaixo VERBATIM, cercas incluídas**, trocando só o que está entre chaves. As
cercas ```` ``` ```` fazem parte do que se emite, não são formatação deste documento.

````
```
perfil: {nome do manifesto | generico}{ (ancora: alvo <path>)} · nivel: {FULL|REDUCED|THIN} · holistico: {agente}
lentes: L1 {agente} · L2 {lista|ausente|inalcancavel} · L3 {lista|ausente|inalcancavel}
degradacoes: {lista dos soft ausentes e o que se perde com cada um | nenhuma}
carimbo: {harness} | flux:{verbo}@{flux_version}
```
````

### Tokens canônicos de `degradacoes:`

A linha `lentes:` tem enum fechado (`{lista|ausente|inalcancavel}`). Tudo que qualifica uma lente sem
ser um desses três estados vai para `degradacoes:`, e **com a grafia desta tabela** — um token de
banner escrito de três jeitos em quatro arquivos deixa de ser legível de relance, que é a única coisa
que o banner precisa ser.

| token | quando | quem emite |
|-------|--------|-----------|
| `gh ausente` | o elo declara `bin: gh` como soft e o binário não está no `PATH`; é ausência do executável, não falha de autenticação nem de acesso a um repo | o elo que declarou o soft, no banner inicial; em `flux:equip`, o Step 4e também o reemite se o binário sumir antes da publicação |
| `gh nao autenticado` | `gh auth status` falha para o host do destino aprovado; o repo pode continuar acessível após autenticação | `flux:equip`, Step 4e, quando o preflight de publicação falhar |
| `destino GitHub inacessivel` | autenticação passou, mas `gh repo view` não consegue ler o destino `owner/name` aprovado | `flux:equip`, Step 4e, quando o preflight de publicação falhar |
| `sem permissao de escrita GitHub` | `gh repo view` identifica o destino aprovado, mas `viewerPermission` não permite criar a branch e PR | `flux:equip`, Step 4e, quando o preflight de publicação falhar |
| `destino sem checkout local` | no modo `--l3-pr`, o `owner/name` escolhido não tem checkout local utilizável para criar uma worktree; reemitir o banner após a escolha, com `destino: nao resolvido`, e parar antes da prévia | `flux:equip`, Step 4e, após o Gate A |
| `L3 stale` | a lente L3 roda por espelho (degrau 1 da escada) e a origem mudou desde `synced_from_sha256`, com o hash atual da origem recalculado pela receita do hash do conjunto (1b do `${FLUX_ROOT}/shared/review-agents.md`) | o elo que resolveu as lentes |
| `indice ausente` | não há `flux-agents.json` na raiz de agents | idem |
| `indice stale` | há índice, e ele não passou o teste de frescor | idem |
| `kit ambiguo` | N kits, **já filtrados por `provides`** (a contagem é sempre depois do filtro), casaram com o mesmo repo, **e o degrau que ia escolher entre eles foi de fato alcançado** — ambiguidade só é acionável para quem ia escolher, e a cascata de L2 para no primeiro degrau que existir. Sai com a lista dos candidatos (`${FLUX_ROOT}/shared/kit-format.md`) | o elo que **consome** `KIT_ROOTS`: hoje, só o degrau 4 da cascata de L2 (`${FLUX_ROOT}/shared/review-agents.md`), na leitura. **Na escrita: não implementado** (LAB-71) |
| `kit invalido` | há `flux-kit.json` e ele não vale pela seção "Kit inválido" de `${FLUX_ROOT}/shared/kit-format.md`, que é a fonte única do que invalida — sai com o path e o motivo | o sub-passo **1a-kit** (`${FLUX_ROOT}/shared/review-agents.md`), que roda mesmo quando a cascata de L2 não chega ao degrau do kit. **Na escrita: não implementado** (LAB-71) |
| `kit nao avaliado` | o casamento daquele kit **dependeria** de `files`/`any_of` — ele não declara `repos`, ou declara e não casou por ele — e não há checkout local para testar. Nunca "casa por arquivo": o que não pôde ser testado não passou nem falhou | idem |
| `kit origem nao consultada` | o degrau 3 do Passo 1d (irmãos de `${FLUX_ROOT}`) foi barrado pela guarda, porque `FLUX_ROOT` veio dos candidatos 4 a 7 — sai com a remediação (`kits` no manifesto), nunca sozinho | o **Passo 1d**, e é o único token de kit que sai de lá: afirmar que uma origem não foi consultada não exige ler arquivo nenhum |
| `fonte L1 por nome` | `holistic_reviewer` do manifesto é apenas um nome (sem arquivo correspondente legível), logo a fonte de instruções não pôde ser resolvida por ele e L1 caiu para o genérico da família — sai com o nome configurado e o path da fonte que de fato rodou | o Passo 3 do preflight, no runtime Codex (`${FLUX_ROOT}/shared/codex-compat.md`) e no OpenCode quando o nome não está registrado na sessão (`${FLUX_ROOT}/shared/opencode-compat.md`) |
| `harness nao verificavel` | `HARNESS = unknown`: sem o bloco `PREFLIGHT RESOLVIDO`, nenhum marcador identifica um único harness depois da precedência (marcadores ausentes ou em conflito); a linha `carimbo:` exibe `unknown` | o Passo 1a-harness |
| `transporte mcp` | um canal com dois caminhos (`${FLUX_ROOT}/shared/api-first.md`) foi servido pelo MCP em vez da API — sai com o canal e o motivo em grafia fixa: `transporte mcp (linear: sem token \| token nao autentica \| token mal formatado \| alvo nao enxergado \| canario falhou \| leitura falhou \| opt-out)`. `token mal formatado` substitui `token nao autentica` quando a conferência de "Ler o token" acusa aspas ou espaço em volta do valor. Caminho por API não gera token: é o default, e declarar o default é ruído | o elo que aplicou o contrato (`issue`, `build`, `land`) |
| `versao ilegivel` | `FLUX_VERSION = unknown`: nenhum dos três manifests (`plugin.json`) existe, ou o primeiro que existe está ilegível ou sem o campo `version` — a linha `carimbo:` exibe `unknown` | o Passo 1a-harness |
| `threads indisponiveis` | numa review de PR, a conexão externa `reviewThreads` ou qualquer conexão interna `comments` falhou, não pôde ser paginada integralmente, ou não foi coletada; os dados parciais são descartados, os bloqueios de rodadas anteriores ficam desconhecidos e a aprovação fica indisponível | `flux:review` no Step 3 e `flux gather pr --threads` |
| `chain interrompido` | um elo do chain parou por falha, ou deixou decisão sem resposta, e os elos seguintes **não rodaram** — sai com o elo e o motivo, e acompanha o bloco de estado do chain. Usuário que escolhe a saída inócua de um gate **não** gera este token: é decisão, não interrupção | o `flux:chain` (`${FLUX_ROOT}/shared/chain.md`, "Falha no meio") |
| `pergunta estruturada ausente` | a sessão não oferece pergunta estruturada ou a chamada foi recusada, então a `GateSpec` vai ao menu numerado. Ausência conhecida sai por potencial no banner inicial. No Codex e no OpenCode fora da linha de auto-resolução, inclui a pergunta estruturada aceita sem devolver escolha (`request_user_input` no Codex; `question` no OpenCode) e o que voltou vazio três vezes seguidas para o mesmo gate. A recusa — inclusive quando a pessoa dispensa a pergunta no OpenCode — e as três respostas vazias valem para o gate em que ocorreram, não para a run, e reemitem o banner depois desse gate. A pergunta estruturada aceita sem escolha (`request_user_input` no Codex; `question` no OpenCode) mostra que a sessão não tem round-trip: daquele gate em diante nenhum gate chama a ferramenta, o token vale para o resto da run e o banner é reemitido uma vez, depois desse gate. Na linha de auto-resolução, só a ferramenta indisponível gera este token por potencial; com ela disponível, sai só `gate digitado`. Menu acima do limite da ferramenta e sessão headless não geram token: o numerado ali é o contrato, não ausência. No OpenCode, enquanto o round-trip da tool `question` não estiver comprovado, a tool não é chamada e toda sessão sem `gate_signal:` gera este token por potencial, inclusive menu que não caberia na tool; registrada a comprovação, vale a regra da linha que `${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo", registrar para o OpenCode | o elo que apresenta o GATE; no Codex, conforme `${FLUX_ROOT}/shared/codex-compat.md`, "Perguntas ao usuário"; no OpenCode, conforme `${FLUX_ROOT}/shared/opencode-compat.md`, "Perguntas ao usuário" |
| `gate digitado` | por potencial: o harness está na linha de auto-resolução (`${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo"), a pergunta estruturada está disponível na sessão, e o elo pode apresentar GATE, que então vai ao menu numerado com resposta digitada, sem chamar a ferramenta. Declarado no banner inicial, antes de qualquer gate. Sai sem motivo adicional. Exclusividade com `pergunta estruturada ausente`, que vale só aqui: na linha de auto-resolução a ferramenta nunca é chamada, então a presença dela na sessão decide o token da run inteira (disponível, `gate digitado`; ausente, só `pergunta estruturada ausente`), e os dois nunca saem juntos. Gate reapresentado no numerado depois de renderizado pela ferramenta por engano gera `gate digitado`. Sessão headless (o bloco traz `gate_signal:`) não gera o token; vale o sinal de `${FLUX_ROOT}/shared/hitl.md`, "Execução headless" | o elo que apresenta o gate (`${FLUX_ROOT}/shared/hitl.md`, "Auto-resolução por tempo") |
| `gate signal indisponivel` | o bloco `PREFLIGHT RESOLVIDO` da invocação traz `gate_signal: indisponivel (<motivo>)`: a CLI não tem como receber o sinal de gate pendente nesta execução; sai com o motivo que o bloco trouxe, sem reescrever. Campo ausente **não** gera token | ainda não implementado por nenhum elo: quem passar a **ler** o bloco da invocação e puder parar num gate (`${FLUX_ROOT}/shared/hitl.md`, "Execução headless") |
| `gate signal nao gravado` | o bloco traz `gate_signal: <caminho>` e a gravação do sinal falhou (diretório ausente, sem permissão, rename recusado): sai com o motivo literal do erro, e o gate ficou pendente sem sinal. Não bloqueia o elo | ainda não implementado por nenhum elo: o mesmo que lê `gate_signal` (`${FLUX_ROOT}/shared/hitl.md`, "Execução headless") |
| `rastro de force-push so no chat` | o elo pode publicar resolução de conflito com `--force-with-lease` (`${FLUX_ROOT}/shared/merge-conflict-gate.md`, seção 5) e roda sem board, então o relato do push sai só no resumo da rodada. Declarado no banner inicial, antes de qualquer push. `--dry` e `--no-rebase` não geram o token: não publicam resolução | o `flux:iterate` em perfil sem `VAULT_ROOT` e sem `--parent-board` |
| `fallback generico no conflito (<causa>)` | a tentativa de resolução do `flux:iterate`, ou o executor da propagação em pilha do `flux:land`, usa o executor genérico por falta de orientação aplicável dos specialists; `<causa>` identifica o caso real. Depois de conhecido o resultado, reemitir o banner completo, preservando as lentes disponíveis e anexando o token a `degradacoes:` | o `flux:iterate`, em runtime, conforme `${FLUX_ROOT}/shared/merge-conflict-gate.md`; o `flux:land` (propagação em pilha, fase 4a), a partir do `fallback:<causa>` do retorno (`${FLUX_ROOT}/shared/stack-propagation.md`, seção 7) |
| `marcador do land indisponivel (<causa>)` | o `land-invocation.sh` saiu com código diferente de `0`, e o `flux:land` não distingue invocação manual de reentrada do watch: `--restack` não zera a guarda de tentativa e o wake obsoleto não é detectado, então dois watches da mesma entrega podem seguir vivos. `<causa>` em grafia fixa: `jq ausente`, `estado ilegivel` ou `estado nao gravavel`. Com `jq` ausente, declarado no banner inicial pela capacidade; nas outras causas, reemitir o banner completo quando a passada a encontra | o `flux:land` (fase 4a, "Respeitar a guarda de tentativa") |
| `pilha so reportada` | o `flux:land` não tem como despachar a propagação em pilha (`${FLUX_ROOT}/shared/stack-propagation.md`), porque `FLUX_CMD` é `UNAVAILABLE` (o caso do Codex) ou não há como despachar subagente. Declarado no banner inicial pela capacidade, antes de saber se a entrega tem pilha: se tiver, a defasagem sai só no painel, a PR de cima fica em `hold` e nada é reescrito. Sai sem motivo adicional. `--no-restack` **não** gera o token: é escolha, não perda | o `flux:land` (fase 4a e passo 2b do watch) |
| `alias sem diretorio` | o pedido ao `flux:reply` não traz permalink do Slack e nomeia pessoa ou canal por nome ("com X", "no Y"), e o manifesto não declara `slack_directory` (ou o arquivo não abre, ou `version` não é a conhecida). Permalink informado **não** gera o token: não havia alias a resolver. Sai sem motivo adicional | o `flux:reply` (`${FLUX_ROOT}/shared/slack-directory.md`, "Degradação") |
| `rastro de gate so no chat` | o `flux:reply` rodou o caminho rápido do diretório (sem board, sem Timeline) e apresentou GATE: o bloco da `GateSpec` e o resultado da escolha saem só no chat, como pede `${FLUX_ROOT}/shared/hitl.md`, "Registrar antes e depois". Sai sem motivo adicional | o `flux:reply`, no caminho rápido |
| `status-reacao: suprimido (pr-propria)` | o `flux:reply` suprimiu o gate de status porque a mensagem do pedido é do próprio usuário e a PR não está mergeada (`${FLUX_ROOT}/shared/slack-directory.md`, "Autoria da mensagem do pedido no gate de status"). Sai sem motivo adicional | o `flux:reply`, no caminho rápido, no relatório e no banner reemitido depois do gate |
| `leitura web ausente` | o pedido traz URL de web aberta e a leitura não pôde ser feita (sem ferramenta na sessão ou no subagente, sem subagente, falha no despacho ou leitura negada): os links viram lacuna. Pedido sem URL não gera o token | o `flux:prospect` |
| `sem vault` | o elo grava board, mas `VAULT_ROOT` não está resolvido: o board sai só no chat (ou em `--save <dir>`). Pode levar motivo entre parênteses, ex.: `sem vault (parecer nao persiste)` | todo elo que grava board (`${FLUX_ROOT}/shared/board-template.md`, "Resolver o board") |
| `sessao nao identificavel` | `LAUNCHER_RUN_ID` e `SESSION_ID` são `null` (Passo 1a-run): a regra de um board por sessão depende do path anunciado no chat. Sai sem motivo adicional | todo elo que grava board |

**Kit ausente ou não aplicável não é degradação e não vai ao banner.** É o caso comum, e declará-lo
encheria de ruído o banner de toda máquina que não usa kit. Só os quatro estados de kit acima são
acionáveis, e só o que é acionável se declara.

**`MODEL = unknown` e `EFFORT = unknown` não geram token e não vão a `degradacoes:`**, pelo mesmo
critério do kit ausente: são ausências de metadado, não sinal acionável. `EFFORT` fica `unknown` se
`CLAUDE_EFFORT` e o autorrelato explícito estiverem ausentes; `MODEL` fica `unknown` sem autorrelato
explícito. A honestidade-de-ausência dos dois campos vive só no valor `unknown` gravado no
`provenance` do artefato (Passo 1a-harness acima), não no banner. Diferente de `harness nao
verificavel`/`versao ilegivel`, que **são** token:
`HARNESS`/`FLUX_VERSION` têm candidato verificável por variável/arquivo, então `unknown` ali é sinal
de que a cascata falhou — informação rara e acionável, que vale aparecer de relance.

Os três tokens de índice (`L3 stale`, `indice ausente`, `indice stale`) acompanham a oferta
correspondente (`${FLUX_CMD}equip <repo> --expose-l3`, `${FLUX_CMD}map`) e **nenhum deles aborta**: os
elos caem para a varredura direta, que é o comportamento que existia antes do índice. Os três de kit não
acompanham oferta e também não abortam.

> **O emissor dos três de kit é um só, e é da leitura.** No caminho de escrita, o verbo de preparo
> resolve `<ref>` como caminho: ele não roda matcher (logo não alcança `kit ambiguo` nem
> `kit nao avaliado`) e **aborta** diante de kit inválido em vez de declará-lo. Por isso a coluna diz
> "não implementado" em vez de nomeá-lo: creditar emissor a quem não emite é o mesmo defeito que este
> parágrafo existe para evitar.

> **Um estado que só existe no shared não é emitido.** Os três tokens de índice nasceram descritos em
> `${FLUX_ROOT}/shared/agents-index.md` e em `${FLUX_ROOT}/shared/review-agents.md`, e sem esta tabela
> nenhum elo teria de onde copiá-los na hora de emitir — o mesmo motivo pelo qual o gabarito do banner
> é repetido no corpo de cada verbo.

> **`ausente` e `inalcancavel` não são sinônimos**, e a distinção está no contrato de
> `${FLUX_ROOT}/shared/review-agents.md` (passo 1a-bis). `ausente` é não existir suite para o repo.
> `inalcancavel` é a suite existir em disco e não ser invocável, tipicamente porque o `name:` do
> frontmatter não está registrado como `subagent_type` nesta instalação. Só entra em `lentes:` como
> nome de agente o que foi de fato **invocado**; achado e não invocado vai para `degradacoes`, com o
> motivo. Um banner que lista uma lente que não rodou é pior que um banner sem a lente, porque
> promete cobertura que não houve.

> **O gabarito também mora no corpo de cada elo, e isso não é duplicação por descuido.** Este passo
> rege as **regras** (quais campos, quando degradar, o que cada nível significa); o gabarito repetido
> no elo é o que garante que o template esteja em contexto **na hora de emitir**. Um elo que só
> referencia este arquivo improvisa: inventa campos, omite o `nivel`, e o banner deixa de cumprir a
> função. Foi observado nos elos — o único que acertava era o único que carregava o gabarito.
> Ao mudar o formato aqui, propagar para **todos** os verbos de `skills/`.

> **Por que a cerca é obrigatória, e não estilo.** As quatro linhas são separadas por quebra simples.
> Em markdown, quebra simples não quebra linha: as quatro viram um parágrafo corrido, `perfil` e
> `degradacoes` grudam numa frase só, e o banner perde exatamente o que o justifica, que é ser lido
> de relance. Já aconteceu em produção. Emitir as linhas soltas e confiar no renderizador **não
> funciona** — em nenhum dos harnesses.

O trecho `(ancora: alvo <path>)` sai **só quando a âncora não é o `cwd`**, ou seja, quando o perfil
veio do alvo. É o que torna auditável a pergunta "por que este elo rodou no contexto X se eu o chamei
de Y", que sem isso é indistinguível de um bug.

A linha `lentes` sai em todo elo que reconcilia review (`flux:review`, `flux:iterate`, `flux:land`, `flux:chain`)
**e também no `flux:build`**, com as três camadas de `${FLUX_ROOT}/shared/review-agents.md`. O build
não usa as lentes para executar, mas é frequentemente o primeiro elo a tocar um repo novo, e é onde
se descobre que ele está sem cobertura: sem a linha, a oferta de `${FLUX_CMD}equip` no fim chegaria
sem contexto nenhum. Ela sai também no **`flux:equip`**, onde o inventário das camadas é o próprio
produto do diagnóstico (e onde o campo `holistico:` não entra, porque o verbo não revisa).
**Camada ausente é
declarada, nunca omitida**: é a diferença entre "o repo não tem specialists" e "eu não procurei".

### Campos que não são de todos os elos

O gabarito acima é o **mínimo comum**. Três campos existem só onde há o que declarar, e estão listados
aqui para que nenhum elo os invente e nenhum elo com direito a eles os omita:

| campo | quem emite | o que declara |
|-------|-----------|---------------|
| `holistico:` | todos, **menos** `flux:build`, `flux:equip`, `flux:map`, `flux:prospect`, `flux:refine` e `flux:reply` | o agente da lente L1, quando o elo resolve um |
| `motor:` | `flux:build` e `flux:equip` | `{nativo <cmd> \| exec_fallback <cmd> \| autonomo \| ausente}` |
| `destino:` | `flux:equip` e `flux:map` | `{path canonico aprovado \| nao resolvido}` |

`motor:` existe nesses dois porque são os únicos que têm relação com o motor de execução: o `build` o
**escolhe** (`${FLUX_ROOT}/skills/build/SKILL.md`, Step 2), o `equip` o **produz**. Nos dois casos,
qual motor rodou (ou faltou) é a informação que muda como se lê o resultado — um build em modo
autônomo rodou sem os gates do repo, e quem lê precisa saber disso de relance.

`destino:` existe nesses dois porque são os únicos cujo entregável é **um caminho no disco de alguém**
— a suite ou o motor, no `equip`; o índice, no `map`. Um elo que escreve fora do repo e não diz onde obriga o usuário a caçar o que apareceu;
enquanto o gate de destino não tiver acontecido, o campo sai como `nao resolvido`, que é a verdade
naquele instante e não uma omissão.

A regra do parágrafo abaixo vale para estes campos com a mesma força: um elo que só referencia este
arquivo inventa campos. Ao acrescentar, remover ou renomear qualquer um deles, propagar para **todos**
os verbos que o emitem — e esta tabela é a lista de quem são.

Exemplo em máquina sem configuração alguma:

```
perfil: generico · nivel: THIN · holistico: pr-reviewer
lentes: L1 pr-reviewer · L2 ausente (perfil sem specialists_root) · L3 ausente (repo sem agents de review)
degradacoes: sem checkout local (contexto arquitetural nao verificavel; findings dependentes de
contexto saem como question); sem vault (parecer nao persiste)
carimbo: claude-code | flux:review@1.34.0
```

Exemplo num repo que tem suite própria mas nenhuma suite curada:

```
perfil: pessoal · nivel: REDUCED · holistico: pr-reviewer
lentes: L1 pr-reviewer · L2 ausente (sem suite curada para 'aiterm') · L3 ausente (repo sem agents de review)
degradacoes: sem specialists (scouters e auditors de dominio nao rodam; a review cobre o
cross-cutting mas nao os padroes especificos do repo) — rode /flux:equip --agents-only
carimbo: claude-code | flux:review@1.34.0
```

> **Os dois blocos acima são output renderizado, não gabarito.** Por isso o comando neles aparece
> **já resolvido** (`/flux:equip --agents-only`), e não como `${FLUX_CMD}equip`: é exatamente o que o
> usuário leria na tela daquela máquina. Um exemplo que mostrasse o placeholder ensinaria a emitir o
> placeholder, que é o defeito que a "Regra de escrita" do Passo 1b existe para evitar. Nos gabaritos
> — os blocos que se copiam verbatim —, `${FLUX_CMD}` continua sendo o certo.

Quando o nível for `FULL` e não houver degradação, o banner ainda assim é impresso. A consistência é
o que permite comparar execuções.

## Formato da mensagem de abortagem

Ao abortar, dizer o que falta, onde foi procurado e o que fazer. Nunca abortar com mensagem genérica.

**Copiar o gabarito VERBATIM, cercas incluídas** (mesmo motivo do banner, no Passo 5): as cercas
```` ``` ```` fazem parte do que se emite. Uma lista de requisitos faltando, colada num parágrafo só,
é ilegível justo no momento em que o usuário mais precisa ler rápido.

A primeira linha **nomeia o elo com `${FLUX_CMD}` já substituído** — `/flux:reply` num harness,
`/flux-reply` em outro. Nunca escrever `flux:` literal aqui: quem lê um abort é quem vai reinvocar o
comando.

````
```
${FLUX_CMD}{verbo} nao pode rodar de forma confiavel.

Faltando (hard):
  - agent: pr-reviewer          procurado em ~/.claude/agents/, ~/.cursor/agents/ e no plugin
  - file: shared/review-legend.md   procurado em {FLUX_ROOT}/shared/

Como resolver:
  - instale a familia flux: (ver README do repo)

Nada foi lido, gravado ou postado.
```
````

A última linha importa: quem recebeu um abort precisa saber que nenhum efeito colateral ocorreu.
