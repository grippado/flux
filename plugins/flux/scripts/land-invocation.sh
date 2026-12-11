#!/usr/bin/env bash
set -euo pipefail

EX_OK=0
EX_WRITE=1
EX_DEPS=2
EX_USAGE=64

ID_RE='^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'

STATE=""
WAKE=""
WAKE_SET=0
RESTACK=0
TMP=""

usage() {
    cat >&2 <<'EOF'
uso: land-invocation.sh --state <arquivo.json> [--wake <token>] [--restack]

sem --wake: invocacao manual. Cunha um id novo e grava em lastInvocationId
  (cria o arquivo com {} se nao existe). Com --restack, grava
  restackAttemptedAt = null em todo prs[] e conta quantos estavam preenchidos.
com --wake: reentrada. Nao altera o estado. stale=true quando o token difere
  do lastInvocationId gravado (ou quando nao ha estado).

stdout (uma linha):
  mode=manual id=<id> reset=<n>
  mode=wake id=<id do estado|none> stale=<true|false> reset=0

codigos de saida:
   0  ok
   1  estado nao gravavel (diretorio, arquivo temporario ou rename)
   2  falta jq
  64  uso invalido, token invalido ou estado ilegivel (nao e objeto, ou prs nao e array)
EOF
}

cleanup() {
    if [ -n "$TMP" ]; then
        rm -f "$TMP"
    fi
}

die_write() {
    printf 'land-invocation: estado nao gravavel: %s\n' "$*" >&2
    exit "$EX_WRITE"
}

die_usage() {
    printf 'land-invocation: %s\n' "$*" >&2
    usage
    exit "$EX_USAGE"
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --state)
                [ $# -ge 2 ] || die_usage "--state exige um valor"
                STATE="$2"
                shift 2
                ;;
            --wake)
                [ $# -ge 2 ] || die_usage "--wake exige um valor"
                WAKE="$2"
                WAKE_SET=1
                shift 2
                ;;
            --restack)
                RESTACK=1
                shift
                ;;
            -h | --help)
                usage
                exit "$EX_OK"
                ;;
            *)
                die_usage "argumento desconhecido: $1"
                ;;
        esac
    done
    [ -n "$STATE" ] || die_usage "--state e obrigatorio"
    if [ "$WAKE_SET" = 1 ] && ! [[ "$WAKE" =~ $ID_RE ]]; then
        die_usage "token de --wake invalido"
    fi
}

check_deps() {
    if ! command -v jq > /dev/null 2>&1; then
        printf 'land-invocation: dependencia ausente: jq\n' >&2
        exit "$EX_DEPS"
    fi
}

read_state() {
    if [ ! -e "$STATE" ]; then
        printf '{}'
        return
    fi
    if ! jq -e 'type == "object" and ((has("prs") | not) or (.prs | type == "array"))' "$STATE" > /dev/null 2>&1; then
        die_usage "estado ilegivel: $STATE"
    fi
    cat "$STATE"
}

mint_id() {
    local id
    id="$(date +%s).$$.${RANDOM}"
    [[ "$id" =~ $ID_RE ]] || die_usage "id cunhado fora do formato: $id"
    printf '%s' "$id"
}

run_wake() {
    local current="" stale="true"
    if [ -e "$STATE" ]; then
        current=$(read_state | jq -r '.lastInvocationId // "" | tostring')
    fi
    if [ -n "$current" ] && [ "$current" = "$WAKE" ]; then
        stale="false"
    fi
    current="${current:-none}"
    printf 'mode=wake id=%s stale=%s reset=0\n' "$current" "$stale"
}

run_manual() {
    local json id reset=0 dir
    json=$(read_state)
    id=$(mint_id)
    if [ "$RESTACK" = 1 ]; then
        reset=$(printf '%s' "$json" | jq '[(.prs // [])[] | select(.restackAttemptedAt != null)] | length')
        json=$(printf '%s' "$json" | jq 'if has("prs") then .prs |= map(.restackAttemptedAt = null) else . end')
    fi
    json=$(printf '%s' "$json" | jq --arg id "$id" '.lastInvocationId = $id')
    dir=$(dirname "$STATE")
    mkdir -p "$dir" 2> /dev/null || die_write "$dir"
    TMP=$(mktemp "$dir/.land-invocation.XXXXXX" 2> /dev/null) || die_write "$dir"
    printf '%s\n' "$json" > "$TMP" || die_write "$TMP"
    chmod 644 "$TMP" || die_write "$TMP"
    mv -f "$TMP" "$STATE" 2> /dev/null || die_write "$STATE"
    TMP=""
    printf 'mode=manual id=%s reset=%s\n' "$id" "$reset"
}

main() {
    trap cleanup EXIT
    parse_args "$@"
    check_deps
    if [ "$WAKE_SET" = 1 ]; then
        run_wake
    else
        run_manual
    fi
}

main "$@"
