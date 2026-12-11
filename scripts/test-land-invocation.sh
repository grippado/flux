#!/usr/bin/env bash
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../plugins/flux/scripts/land-invocation.sh"

if ! command -v jq > /dev/null 2>&1; then
    echo "test-land-invocation: jq não encontrado no PATH." >&2
    exit 2
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAIL=0
OUT=""
RC=0

ok() {
    PASS=$((PASS + 1))
    printf 'ok   - %s\n' "$1"
}

bad() {
    FAIL=$((FAIL + 1))
    printf 'FAIL - %s (%s)\n' "$1" "$2"
}

t_eq() {
    if [ "$2" = "$3" ]; then
        ok "$1"
    else
        bad "$1" "esperado [$2] obtido [$3]"
    fi
}

run() {
    OUT=$(env -u CLAUDE_CODE_SESSION_ID -u FLUX_SESSION_ID -u LAUNCHER_RUN_ID -u SESSION_ID \
        bash "$SCRIPT" "$@" 2> "$WORK/stderr")
    RC=$?
}

field() {
    printf '%s\n' "$OUT" | tr ' ' '\n' | sed -n "s/^$1=//p"
}

seed() {
    cat > "$1" <<'EOF'
{"slug":"t","lastInvocationId":"old-id","prs":[
 {"number":1,"restackAttemptedAt":{"paiSha":"a","filhoSha":"b","invocationId":"old-id"}},
 {"number":2,"restackAttemptedAt":null},
 {"number":3,"restackAttemptedAt":{"paiSha":"c","filhoSha":"d","invocationId":"old-id"}}]}
EOF
}

guards() {
    jq -c '[.prs[].restackAttemptedAt]' "$1"
}

S="$WORK/a.json"
seed "$S"
run --state "$S" --restack
t_eq "a: manual + --restack sem id de sessão sai 0" 0 "$RC"
t_eq "a: modo manual" manual "$(field mode)"
t_eq "a: zera as duas guardas gravadas" 2 "$(field reset)"
t_eq "a: guarda gravada fica nula" '[null,null,null]' "$(guards "$S")"
t_eq "a: id novo gravado no estado" "$(field id)" "$(jq -r .lastInvocationId "$S")"
t_eq "a: outros campos preservados" t "$(jq -r .slug "$S")"
ID_A=$(field id)

S="$WORK/b.json"
seed "$S"
cp "$S" "$WORK/b.before"
run --state "$S" --wake old-id --restack
t_eq "b: wake com token atual sai 0" 0 "$RC"
t_eq "b: modo wake" wake "$(field mode)"
t_eq "b: token atual não é obsoleto" false "$(field stale)"
t_eq "b: wake não zera" 0 "$(field reset)"
if cmp -s "$S" "$WORK/b.before"; then ok "b: estado intocado"; else bad "b: estado intocado" "arquivo mudou"; fi

S="$WORK/c.json"
seed "$S"
cp "$S" "$WORK/c.before"
run --state "$S" --wake outro-id --restack
t_eq "c: wake obsoleto sai 0" 0 "$RC"
t_eq "c: wake obsoleto reporta stale=true" true "$(field stale)"
t_eq "c: wake obsoleto devolve o id do estado" old-id "$(field id)"
if cmp -s "$S" "$WORK/c.before"; then ok "c: estado intocado"; else bad "c: estado intocado" "arquivo mudou"; fi

S="$WORK/d.json"
seed "$S"
run --state "$S" --restack
ID_D1=$(field id)
jq --arg id "$ID_D1" '.prs[0].restackAttemptedAt = {paiSha:"e",filhoSha:"f",invocationId:$id}' "$S" > "$WORK/d.tmp" && mv "$WORK/d.tmp" "$S"
run --state "$S" --restack
t_eq "d: segundo manual + --restack zera de novo" 1 "$(field reset)"
t_eq "d: guarda nula depois do segundo manual" '[null,null,null]' "$(guards "$S")"
if [ "$(field id)" != "$ID_D1" ] && [ "$(jq -r .lastInvocationId "$S")" = "$(field id)" ]; then
    ok "d: segundo manual troca o id"
else
    bad "d: segundo manual troca o id" "$ID_D1 -> $(field id)"
fi

S="$WORK/e.json"
seed "$S"
run --state "$S"
t_eq "e: manual sem --restack não zera" 0 "$(field reset)"
t_eq "e: guardas preservadas" "$(jq -c '[.prs[].restackAttemptedAt]' <(seed /dev/stdout))" "$(guards "$S")"
if [ "$(field id)" != old-id ] && [ "$(jq -r .lastInvocationId "$S")" = "$(field id)" ]; then
    ok "e: manual sem --restack troca o id"
else
    bad "e: manual sem --restack troca o id" "$(field id)"
fi

S="$WORK/novo/f.json"
run --state "$S" --restack
t_eq "f: estado inexistente sai 0" 0 "$RC"
t_eq "f: estado criado com o id" "$(field id)" "$(jq -r .lastInvocationId "$S" 2> /dev/null)"
t_eq "f: sem prs, nada zerado" 0 "$(field reset)"
t_eq "f: sem prs, chave não inventada" false "$(jq 'has("prs")' "$S")"

S="$WORK/f2.json"
run --state "$S" --wake qualquer
t_eq "f2: wake sem estado é obsoleto" true "$(field stale)"
if [ -e "$S" ]; then bad "f2: wake não cria estado" "arquivo criado"; else ok "f2: wake não cria estado"; fi

run
t_eq "g: sem --state sai 64" 64 "$RC"
run --state "$WORK/g.json" --bogus
t_eq "g: flag desconhecida sai 64" 64 "$RC"
run --state "$WORK/g.json" --wake
t_eq "g: --wake sem valor sai 64" 64 "$RC"
run --state "$WORK/g.json" --wake 'a b;c'
t_eq "g: token fora do formato sai 64" 64 "$RC"
printf 'nao e json' > "$WORK/g-bad.json"
run --state "$WORK/g-bad.json" --restack
t_eq "g: estado ilegível sai 64" 64 "$RC"
t_eq "g: estado ilegível não é reescrito" 'nao e json' "$(cat "$WORK/g-bad.json")"

S="$WORK/h.json"
printf '{"lastInvocationId":null}' > "$S"
run --state "$S" --wake none
t_eq "h: --wake none sem id gravado é obsoleto" true "$(field stale)"
S="$WORK/h-missing.json"
run --state "$S" --wake none
t_eq "h: --wake none sem estado é obsoleto" true "$(field stale)"
run --state "$WORK/h.json" --wake --restack
t_eq "h: --wake seguido de flag sai 64" 64 "$RC"
printf '{"prs":{"a":1}}' > "$WORK/h-prs.json"
run --state "$WORK/h-prs.json" --restack
t_eq "h: prs que não é array sai 64" 64 "$RC"
printf '{"prs":null}' > "$WORK/h-prs-null.json"
cp "$WORK/h-prs-null.json" "$WORK/h-prs-null.before"
run --state "$WORK/h-prs-null.json" --restack
t_eq "h: prs nulo sai 64" 64 "$RC"
if cmp -s "$WORK/h-prs-null.json" "$WORK/h-prs-null.before"; then ok "h: prs nulo não é reescrito"; else bad "h: prs nulo não é reescrito" "arquivo mudou"; fi
mkdir -p "$WORK/ro"
chmod 500 "$WORK/ro"
run --state "$WORK/ro/x.json" --restack
t_eq "h: diretório não gravável sai 1" 1 "$RC"
if [ -z "$(find "$WORK/ro" -mindepth 1 -print -quit)" ]; then ok "h: sem temporário órfão"; else bad "h: sem temporário órfão" "diretório não vazio"; fi
chmod 700 "$WORK/ro"
seed "$WORK/h-mode.json"
chmod 644 "$WORK/h-mode.json"
run --state "$WORK/h-mode.json"
t_eq "h: modo do estado continua 644" 644 "$(stat -c %a "$WORK/h-mode.json" 2> /dev/null || stat -f %Lp "$WORK/h-mode.json")"

if [[ "$ID_A" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]]; then ok "id cunhado casa o formato"; else bad "id cunhado casa o formato" "$ID_A"; fi

echo "resultado: $PASS ok, $FAIL falhas"
[ "$FAIL" -eq 0 ]
