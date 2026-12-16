# Gates com o usuário (HITL) — fonte única

> Fonte única de **quando** um elo `flux:` para para perguntar, **como** ele pergunta, e o que ele
> faz quando o harness não oferece o mecanismo preferido. Todo gate da família obedece este
> contrato. **Não duplicar esta lógica** dentro dos verbos: eles descrevem o menu, este arquivo
> descreve o protocolo.
>
> **Princípio:** ação que sai da máquina do usuário, ou que altera o trabalho dele, é decisão dele.
> O elo prepara tudo, mostra o que vai fazer, e espera escolha explícita. Nunca supõe consentimento
> por contexto, por urgência, ou por a resposta parecer óbvia.

## O que é um GATE

Um **GATE** é um ponto de parada obrigatório onde o elo apresenta opções e **não segue sem escolha
positiva do usuário**. Não é uma pergunta retórica nem um aviso: se o usuário não escolheu, nada
acontece.

## Especificação canônica, estado e rastro

Todo gate nasce de uma única `GateSpec`, montada pelo elo antes de qualquer chamada ao harness. A
especificação é o contrato entre quem conhece o estado do trabalho e quem só o apresenta: Claude,
Codex, OpenCode e o fallback numerado **renderizam a mesma spec**, nunca remontam um menu abreviado
próprio.

```text
GateSpec {
  id: identificador estável do gate
  question: pergunta literal
  state: [{ fato, valor, origem }]
  options: [{ id, label, description, effect, preconditions, recommended, harmless }]
}
```

- `id` e cada `options[].id` são estáveis dentro do verbo. O rótulo é texto de interface, não a
  identidade usada para registrar ou retomar a decisão.
- `description` explica o efeito completo, inclusive o que a opção não faz. `effect` descreve a
  ação autorizada em termos verificáveis, e `preconditions` nomeia os fatos que precisam ser
  verdadeiros para a opção ser elegível.
- A primeira opção elegível recomendada tem `recommended: true` e recebe `(Recomendado)` no rótulo.
  A última é sempre a saída inócua, com `harmless: true` e sem ação externa.
- `state` é um snapshot de fatos com sua origem, não uma conclusão do modelo. Exemplo para PR:
  identidade autenticada de `gh api user`, autor e assignees de `gh pr view`, veredito do artefato
  e presença de comentários acionáveis ou threads reverificadas.

### Validar antes de renderizar

1. Coletar o snapshot uma vez, da fonte de verdade disponível, e guardar origem por fato.
2. Avaliar as pré-condições de cada opção contra esse snapshot. Só opções elegíveis entram no menu.
3. Conferir que `description` representa `effect`. Se a validação revelar fato ausente, conflitante
   ou descrição incompatível, não renderizar ação externa: abrir apenas uma spec segura para
   esclarecer o estado ou encerrar sem agir.
4. Só depois dessa validação o elo escolhe o renderer. O renderer não pode acrescentar, remover,
   reordenar, resumir ou inferir opções. Uma opção automática da interface do Codex, ou o campo de
   resposta livre que o OpenCode acrescenta, não pertence à `GateSpec` e não entra no rastro do Flux.

### Registrar antes e depois

Antes de perguntar, atualizar o artefato ou board do elo com a `GateSpec` completa: snapshot,
pergunta, opções efetivamente apresentadas (IDs, rótulos, descrições, efeitos e pré-condições) e
estado `pendente`. Depois da resposta explícita, registrar o ID e rótulo escolhidos, a ação que a
opção autorizou, seu resultado e o estado final (`concluído`, `bloqueado` ou `pendente`). Sem
resposta, o gate continua `pendente`; não há ação concluída para registrar.

O perfil que já tenha Timeline registra dois eventos: a apresentação é `pendência` e a escolha é
`decisão`. O detalhe completo fica no artefato ou board, não no resumo do chat. Onde não houver
artefato persistido, o elo imprime o mesmo bloco no chat e declara a perda de persistência no banner.

Esta seção é o contrato de todos os gates da família. Cada verbo declara somente os fatos e efeitos
do seu domínio; não copia regras de renderer, recomendação, saída segura ou persistência.

### Ações que exigem GATE, sempre

| ação | onde aparece |
|------|--------------|
| postar comentário, review, aprovação, reação ou resolver thread no GitHub | `flux:review` (8b), `flux:iterate` |
| criar ou editar issue no tracker | `flux:issue` |
| salvar rascunho, postar ou reagir no Slack | `flux:reply`, `flux:land` |
| commitar, pushar ou alterar o working tree | `flux:review` (8c), `flux:iterate` |
| abrir PR (mesmo draft) | `flux:build`, `flux:equip` (PR da suite) |
| escrever artefato gerado fora do repo alvo e fora do vault | `flux:equip`, via `${FLUX_ROOT}/shared/write-destination.md` |
| **escrever no manifesto de contexto** (`flux-context.json`) | `flux:equip`: a aprovação de destino (passo 9 do `write-destination.md`) e o `exec_fallback` do repo (Step 6) |
| escolher entre alvos ambíguos quando errar custa caro | `flux:issue` (qual board retomar), `flux-context.md` (qual perfil reivindica o slug) |

A lista é de **categorias**, não de call sites: uma ação nova que se encaixe numa dessas linhas nasce
com gate, sem precisar emendar esta tabela.

> **A linha do manifesto é a mais recente, e a única que altera a configuração da família.** Até o
> `flux:equip`, nenhum elo escrevia o `flux-context.json` — todos liam. Alterar o arquivo que governa
> os demais elos, num arquivo que costuma ser versionado nos dotfiles de alguém, é ação com
> gate, nunca consequência de ter equipado um repo.

**Exceção declarada:** o `git push --force-with-lease` que publica uma resolução mecânica de conflito
com a base, nas condições da seção 5, não abre GATE `commit-push`. O pedido de resolver é a
autorização, e o rastro vai para o board depois (`${FLUX_ROOT}/shared/merge-conflict-gate.md`, seção 5).

### O que NÃO precisa de gate

- Ler qualquer coisa (repo, PR, doc, thread).
- Escrever no vault. O vault é o caderno do usuário e o board é o que torna o trabalho auditável;
  exigir confirmação para anotar transformaria cada elo numa entrevista.
- Imprimir parecer, plano ou prévia no chat.
- Confirmações leves de fluxo, onde uma frase direta no chat basta e o custo do erro é zero
  (ex.: `flux:peek` perguntando se classificou certo um artefato desconhecido). Continua valendo a
  regra de só agir após resposta, mas sem a cerimônia do menu.

## Como perguntar

**Mecanismo preferido:** renderizar uma `GateSpec` validada como pergunta estruturada single-select,
com uma única question por GATE,
quando o round-trip estiver comprovado na sessão atual: a pergunta e as opções chegam à pessoa e a
escolha dela retorna ao mesmo contexto principal. A mera disponibilidade de uma ferramenta, a
aceitação técnica da chamada ou uma resposta sem escolha não comprovam esse round-trip.

- Use `AskUserQuestion` (Claude Code, Cursor), `request_user_input` (Codex) ou `question`
  (OpenCode) só quando esse round-trip estiver comprovado. A comprovação e as condições de queda de
  cada harness vivem em "Perguntas ao usuário" de `${FLUX_ROOT}/shared/codex-compat.md` e de
  `${FLUX_ROOT}/shared/opencode-compat.md`; no OpenCode, o estado da comprovação mora nesse arquivo.
- Menu que não cabe na ferramenta, ou chamada recusada: ver "Menu numerado (fallback e
  auto-resolução)", abaixo.
- O Codex acrescenta sozinho a opção "None of the above" com campo de notas ao menu de
  `request_user_input`. Não declará-la no menu: a saída inócua continua sendo a última opção
  declarada.
- Sem round-trip comprovado, use o menu numerado abaixo, mesmo que a ferramenta esteja
  disponível ou tenha aceitado a solicitação.
- Round-trip comprovado não basta em harness com auto-resolução: ver "Auto-resolução por tempo",
  abaixo.

- A opção **recomendada**, quando houver, **é a primeira**, e leva `(Recomendado)` no label.
- O renderer usa integralmente `question`, `label` e `description` da spec. O usuário decide pelo
  efeito, não pelo nome.
- A última opção é a saída inócua da spec (`Não fazer nada`, `Não postar`). Um gate sem porta de
  saída não é um gate, é um pedágio.
- Multi-select só quando as escolhas forem de fato independentes. Na dúvida, single-select.
- A opção que **aprova** trabalho alheio (aprovar a PR) nunca é recomendada e fica na penúltima
  posição, imediatamente antes da saída inócua. Num menu de duas opções ela é a primeira, e o menu
  fica sem recomendada.

### Auto-resolução por tempo

**Auto-resolução** é o renderer responder sozinho depois de um prazo, sem gesto da pessoa. A resposta
que ela produz pode trazer a opção em foco como se fosse escolha, e não há como distinguir depois do
fato. Por isso a defesa é não fazer a chamada:

- **Harness com auto-resolução, ou onde ela não pode ser descartada:** **nenhum GATE usa a pergunta
  estruturada**, tenha ou não opção de escrita. Todo gate vai direto ao menu numerado da seção
  seguinte, que exige resposta digitada (número ou rótulo). Sem foco, nenhuma opção é escolhida pelo
  tempo, e a recomendada continua em primeiro sem risco. Gate que chegou a ser renderizado pela
  pergunta estruturada por engano não autoriza nada, venha a resposta de onde vier: reapresentar o
  mesmo gate no menu numerado e esperar a resposta digitada. O token do banner está em
  `${FLUX_ROOT}/shared/preflight.md`, Passo 5.
- **Harness sem auto-resolução constatada:** a ordem de sempre vale, e a opção em foco só é escolhida
  por gesto explícito. Constatada auto-resolução num harness, ele passa para a primeira linha, com a
  evidência registrada na tabela abaixo.
- **Harness com round-trip não comprovado:** veja a cláusula desse harness no Passo 5 de
  `${FLUX_ROOT}/shared/preflight.md`. A comprovação da pergunta e a medição de auto-resolução acontecem fora de
  uma run do Flux; só depois de registrar o resultado a linha do harness na tabela abaixo muda.

| harness | linha | evidência |
|---|---|---|
| Codex (`HARNESS = codex`) | com auto-resolução | observada em 2026-11-25 (`${FLUX_ROOT}/shared/codex-compat.md`, "Auto-resolução no Codex (incidente de 2026-11-25)") |
| qualquer sessão que exponha `request_user_input`, inclusive `HARNESS = unknown` | onde ela não pode ser descartada | é a mesma ferramenta do caso acima |
| Claude Code e Cursor (`AskUserQuestion`) | sem auto-resolução constatada | nenhuma medição registrada até 2026-11-26; o `AskUserQuestion` espera a pessoa confirmar |
| OpenCode (`question`) | round-trip não comprovado | a tool `question` foi lida no código, não exercitada numa sessão real (`${FLUX_ROOT}/shared/opencode-compat.md`, "Perguntas ao usuário"); se ela resolve sozinha por tempo não foi medido, e a linha muda junto com o registro da comprovação |

Resultado, em qualquer harness: nenhuma opção é escolhida sem gesto humano, nem pelo foco nem pelo
tempo.

## Menu numerado (fallback e auto-resolução)

`AskUserQuestion`, `request_user_input` e `question` são tools do harness, não uma garantia da linguagem nem da interface. Quando a
sessão não oferece o mecanismo, o round-trip não está comprovado ou o harness está na linha de
auto-resolução, o gate **não desaparece**: muda de forma. O mesmo vale, em qualquer harness, quando o
menu do gate não cabe na ferramenta (a `GateSpec` validada excede o limite do renderer estruturado)
ou a chamada é recusada: a spec vai integral ao menu numerado, e nunca se trunca, remove, reordena ou
reaproveita uma opção. O menu numerado segue estes passos:

1. Imprimir imediatamente a pergunta e todas as opções aplicáveis **numeradas** no chat, com os
   mesmos rótulos e descrições, mantendo a recomendada em primeiro e a saída inócua por último.
2. **Parar e esperar uma escolha explícita e válida.** Não seguir para o passo seguinte, não escolher
   a recomendada por iniciativa própria, não interpretar silêncio, aceitação técnica da chamada ou
   retorno sem escolha como consentimento. Numa execução headless não há quem responda: antes de
   encerrar, gravar o sinal da seção "Execução headless" abaixo.
3. Declarar no banner a degradação correspondente ao motivo do fallback, conforme o contrato do
   harness e a tabela de `${FLUX_ROOT}/shared/preflight.md`, Passo 5, que é a fonte única dos tokens
   de gate e da exclusividade entre eles.

> **A degradação é de forma, nunca de rigor.** Um gate que vira "escolhi a recomendada porque não
> tinha como perguntar" é pior do que não ter gate nenhum: produz uma ação não autorizada com
> aparência de fluxo normal, e o usuário só descobre quando o comentário já está na PR.

## Execução headless: o sinal `flux-gate/1`

Um harness headless sai com código `0` mesmo quando o elo parou num gate esperando decisão humana, e
texto final não é contrato. A CLI entrega à skill um canal estruturado: a linha `gate_signal:` do bloco
`--- PREFLIGHT RESOLVIDO ---` da mensagem que invocou o elo (como `run_id`, só no bloco da invocação,
nunca no JSON de `flux preflight`; ver `${FLUX_ROOT}/shared/step0-cli.md`). O lado da CLI (caminho por
execução, exit code `10`, o que ela faz com o arquivo) está descrito em `cli/README.md`, seção "Gate
pendente em execução headless", e não se repete aqui.

**Gatilho exato.** O menu numerado foi usado, por qualquer motivo (inclusive auto-resolução do
harness), **e** o bloco traz `gate_signal: <caminho>`. Nesse ponto, e só nesse, gravar o sinal no caminho
**antes** de encerrar. A skill não tem como verificar se a sessão é headless: o critério é mecânico
(o menu numerado foi usado), e o passo seguinte cobre o caso de a resposta chegar depois.

- **Uma gravação, atômica:** escrever num arquivo temporário no mesmo diretório e renomear para o
  caminho do sinal. Nunca gravar parcial.
- **Não gravar** quando o usuário respondeu explicitamente ao gate, seja pelo mecanismo estruturado
  comprovado ou pelo menu numerado. O sinal diz "parei sem resposta", não "passei por um gate".
- **Resposta que chega depois da gravação:** se a sessão receber a resposta humana ao gate depois de
  o sinal ter sido gravado, **apagar o arquivo antes de agir**. Isso não cria recibo: continua
  valendo que só a ausência do arquivo significa que não há gate pendente.
- **Gravação que falha** (diretório ausente, sem permissão, rename recusado): dizer numa linha no chat
  que o gate ficou pendente sem sinal, declarar no banner com o token `gate signal nao gravado`
  (`${FLUX_ROOT}/shared/preflight.md`, Passo 5) e **não** fingir cobertura. O sinal é melhor esforço:
  nunca bloqueia o elo nem substitui parar no gate.
- **Limite declarado:** se um mecanismo estruturado é usado sem round-trip comprovado e a sessão
  headless não consegue apresentar o fallback numerado, este sinal não cobre o caso; não alegue que
  houve uma escolha ou que o gate foi resolvido.
- **Campo ausente, ou `gate_signal: indisponivel (<motivo>)`:** não há canal. Seguir o passo 2 como
  sempre, **não** prometer detecção mecânica de gate pendente, e declarar o motivo no banner (token
  `gate signal indisponivel`, `${FLUX_ROOT}/shared/preflight.md`, Passo 5). Campo ausente não gera
  token: é o caso comum fora da CLI, e declarar o default é ruído.

**Contrato do arquivo:**

```json
{"schema":"flux-gate/1","pending":true,"kind":"pr-open","question":"Abrir a PR draft?","options":["Abrir","Cancelar"]}
```

- `schema` (`flux-gate/1`), `pending` (sempre `true`) e `kind` são obrigatórios. Não existe recibo de
  gate resolvido: gate resolvido não grava nada, e só a **ausência** do arquivo significa que o elo
  não parou num gate. Qualquer arquivo existente que não seja um sinal pendente válido (vazio, JSON
  inválido, outro `schema`, sem `pending: true`, `kind` ausente, nulo ou fora do vocabulário) a CLI
  trata como gate pendente.
- `kind` é uma categoria de `GATE_KINDS` em `${FLUX_ROOT}/scripts/run.sh` (o vocabulário que
  `run.sh gate` valida, e que é o dono dele: a tabela abaixo o espelha, e a CLI tem teste de
  paridade), obtida da ação que pediu o gate, pela tabela "Ações que exigem GATE":

| ação da tabela | `kind` |
|---|---|
| postar comentário, review, aprovação, reação ou resolver thread no GitHub | `github-post` |
| criar ou editar issue no tracker | `issue-write` |
| salvar rascunho, postar ou reagir no Slack | `slack-write` |
| commitar, pushar ou alterar o working tree | `commit-push` |
| abrir PR (mesmo draft) | `pr-open` |
| escrever artefato fora do repo alvo e fora do vault | `write-outside` |
| escrever no manifesto de contexto | `write-manifest` |
| escolher entre alvos ambíguos | `ambiguous-target` |

- **Menu com opções de categorias diferentes** (por exemplo, "Aplicar correções" é `commit-push` e
  "Postar comentários inline" é `github-post` no mesmo gate): o `kind` é o da **opção recomendada**,
  a primeira do menu (seção "Como perguntar"); menu sem recomendada usa o da primeira opção. Num gate pendente ninguém escolheu, então o `kind`
  descreve o que a recomendada faria, e a skill não escolhe por precedência própria.
- `question` (texto) e `options` (lista de textos) são opcionais e só para exibição: a pergunta e os
  rótulos do menu numerado do passo 1. No máximo 200 caracteres cada e 8 opções; a CLI trunca e remove
  caracteres de controle. Nada de segredo, token nem trecho de código: o texto vai ao terminal e a CLI
  não o grava no run.

## Subagente não tem canal com o usuário

Regra herdada de `${FLUX_ROOT}/shared/fanout-discipline.md`: **subagente nunca abre gate.** Ele não
tem como perguntar, e uma pergunta feita lá dentro ou trava a execução ou é respondida pelo próprio
modelo — os dois desfechos são ruins.

Então:

- O gate vive no **contexto principal**, antes de despachar ou depois de colher o retorno.
- Quem despacha resolve o gate primeiro e passa a decisão já tomada ao subagente.
- Elos que rodam dentro de subagente recebem uma flag de procuração, que **pula os gates porque a
  decisão já foi tomada por quem despachou** — não porque gates sejam opcionais. São três hoje, e a
  diferença entre elas não é cosmética:

| flag | quem despacha | o que a procuração cobre | o que ela **não** cobre |
|---|---|---|---|
| `--auto` | `flux:land` → `flux:iterate`, por PR | autonomia de iteração sobre uma PR que a main já escolheu | nada fora daquela PR |
| `--from-map` | `flux:map` → `flux:equip`, por repo | escopo do conserto e destino de escrita, ambos aceitos no gate da main | **arquivo existente** e **manifesto**: o filho para e devolve, e a main abre o gate |
| `--auto --expect-preview <arquivo>` | `flux:land` → `flux:reply`, por PR, grupo e canal (fase 4c), depois de GATE aceito no land | salvar como rascunho, sem novo gate, o texto exato do preview aceito, que o arquivo guarda | texto que divergiu do arquivo (devolve `sem-rascunho: preview mudou`), postar, reagir, e qualquer intent fora de `iterate-*` |

**A segunda linha é a categoria mais forte que a família delega, e por isso ela vem com limite
explícito.** `--from-map` transfere consentimento de **escrita no disco do usuário, fora do repo
alvo** — a mesma categoria que a lista acima atribui nominalmente ao `flux:equip`. Ela só é legítima
sob as três garantias da Forma 2 do `${FLUX_ROOT}/shared/fanout-discipline.md`, e a terceira delas
existe justamente porque **consentimento dado antes não cobre fato surgido depois**: no instante do
gate, o arquivo que o filho encontrou não existia.

Uma procuração nova é **categoria**, não call site: ela nasce aqui, com a linha na tabela e o limite
declarado, antes de existir no corpo de qualquer verbo. Uma flag com semântica de gate que o contrato
de gates não conhece é um gate invisível.

`--auto` fora de subagente, pedido pelo usuário na linha de comando, é o usuário abrindo mão do gate
para aquela execução. Legítimo, e a única forma de renunciar: nenhum elo decide sozinho rodar em
modo automático.

## Modo watch

Num tick de watch (background), não há usuário assistindo. Vale a regra do subagente: o tick não abre
gate. Ele acumula o que precisa de decisão e apresenta no próximo ponto interativo, ou registra no
board como pendência explícita. Única exceção: o aviso no canal de PR do `flux:iterate` (passo 9a) salva um
rascunho do Slack sem gate, pela variante `--auto` do `flux:reply`, porque o rascunho é privado, reversível e
não notifica ninguém; ele nunca posta nem reage. Isso não vale para o iterate despachado pelo `flux:land`
(`--parent-board`): ali o aviso é da fase 4c do land, que pergunta antes de cada rascunho.

**O wake não é aprovação de gate.** O que reabre a sessão de um watch (o fim de um processo em
background, um wake agendado, uma mensagem enfileirada pelo invólucro de um adaptador) é sinal de que
há trabalho, nunca resposta a uma pergunta. Vale igual quando o wake chega com papel de mensagem de
usuário: o texto dele não é lido como decisão, gate pendente continua pendente, e só uma resposta do
usuário num ponto interativo o fecha.

Exceção já prevista: gatilho que muda o estado do trabalho de forma relevante (PR saindo de draft no
`flux:land`, ou aviso aos revisores da fase 4c do `flux:land`, por revisor de PR própria com threads
tratadas no tick ou pendente de tick anterior) pode
interromper o watch e abrir um gate, porque aí existe uma decisão nova que não
estava na mesa quando o watch começou.
