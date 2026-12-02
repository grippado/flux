#!/usr/bin/env bash
set -euo pipefail

COMMAND="${1:-}"
if [ "$#" -gt 0 ]; then shift; fi

SOURCE_REPO=
SOURCE_SLUG=
TARGET_CHECKOUT=
TARGET_REPO=
BASE=
BRANCH=
PLAN_HASH=
AUTHORIZED=
WORKTREE=
TITLE=
BODY_FILE=
EXECUTE=false

fail() {
    echo "l3-pr: $*" >&2
    exit 2
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --source-repo) SOURCE_REPO="${2:-}"; shift 2 ;;
        --source-slug) SOURCE_SLUG="${2:-}"; shift 2 ;;
        --target-checkout) TARGET_CHECKOUT="${2:-}"; shift 2 ;;
        --target-repo) TARGET_REPO="${2:-}"; shift 2 ;;
        --base) BASE="${2:-}"; shift 2 ;;
        --branch) BRANCH="${2:-}"; shift 2 ;;
        --plan-hash) PLAN_HASH="${2:-}"; shift 2 ;;
        --authorized) AUTHORIZED="${2:-}"; shift 2 ;;
        --worktree) WORKTREE="${2:-}"; shift 2 ;;
        --title) TITLE="${2:-}"; shift 2 ;;
        --body-file) BODY_FILE="${2:-}"; shift 2 ;;
        --execute) EXECUTE=true; shift ;;
        *) fail "argumento desconhecido: $1" ;;
    esac
done

case "$COMMAND" in
    preview|apply)
        [ -n "$SOURCE_REPO" ] || fail "--source-repo é obrigatório"
        [ -n "$SOURCE_SLUG" ] || fail "--source-slug é obrigatório"
        [ -n "$TARGET_CHECKOUT" ] || fail "--target-checkout é obrigatório"
        [ -n "$TARGET_REPO" ] || fail "--target-repo owner/name é obrigatório"
        [ -n "$BASE" ] || fail "--base é obrigatório"
        [ -n "$BRANCH" ] || fail "--branch é obrigatório"
        ;;
    publish)
        [ -n "$WORKTREE" ] || fail "--worktree é obrigatório"
        [ -n "$TARGET_REPO" ] || fail "--target-repo owner/name é obrigatório"
        [ -n "$BASE" ] || fail "--base é obrigatório"
        [ -n "$BRANCH" ] || fail "--branch é obrigatório"
        [ -n "$TITLE" ] || fail "--title é obrigatório"
        [ -n "$BODY_FILE" ] || fail "--body-file é obrigatório"
        ;;
    *) fail "subcomando esperado: preview, apply ou publish" ;;
esac

TEMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/flux-l3-pr.XXXXXX")"
cleanup() {
    rm -rf "$TEMP_ROOT"
}
trap cleanup EXIT

declare -a FILE_SOURCE FILE_DEST FILE_NAME
declare -a PROPOSED_SOURCE PROPOSED_DEST PROPOSED_NAME PROPOSED_CONTENT
declare -a CONFLICT_SOURCE CONFLICT_DEST CONFLICT_NAME CONFLICT_REASON
declare -a EXCLUDED_PATH EXCLUDED_REASON
declare -a TARGET_AGENT_NAMES
declare -a CHECKOUT_AGENT_NAMES
FILE_COUNT=0
PROPOSED_COUNT=0
CONFLICT_COUNT=0
EXCLUDED_COUNT=0
TARGET_AGENT_COUNT=0
CHECKOUT_AGENT_COUNT=0

git_at() {
    local repo="$1"
    shift
    git -C "$repo" "$@"
}

resolve_repo() {
    git_at "$1" rev-parse --show-toplevel 2>/dev/null
}

frontmatter() {
    awk '{ sub(/\r$/, "") }
         NR == 1 && $0 == "---" { in_front = 1; print; next }
         in_front && NR > 1 && $0 == "---" { print; exit }
         in_front { print }' "$1"
}

agent_name() {
    awk '{ sub(/\r$/, "") }
         NR == 1 && $0 == "---" { in_front = 1; next }
         in_front && $0 == "---" { exit }
         in_front && $0 ~ /^name:[[:space:]]*/ {
             sub(/^name:[[:space:]]*/, "")
             sub(/\r$/, "")
             gsub(/^\"|\"$/, "")
             print
             exit
         }' "$1"
}

rewrite_name() {
    local input="$1" output="$2" name="$3" line status newline carriage in_front=false found=false
    : > "$output"
    exec 3< "$input"
    while :; do
        line=
        status=0
        IFS= read -r line <&3 || status=$?
        if [ "$status" -ne 0 ] && [ -z "$line" ]; then break; fi
        newline=
        [ "$status" -ne 0 ] || newline=$'\n'
        carriage=
        if [ -n "$newline" ]; then
            case "$line" in *$'\r') line="${line%$'\r'}"; carriage=$'\r' ;; esac
        fi
        if [ "$in_front" = false ] && [ "$line" = '---' ]; then
            in_front=true
        elif [ "$in_front" = true ] && [ "$line" = '---' ]; then
            in_front=false
        elif [ "$in_front" = true ] && [[ "$line" =~ ^name:[[:space:]]* ]]; then
            line="name: $name"
            found=true
        fi
        printf '%s%s%s' "$line" "$carriage" "$newline" >> "$output"
        [ "$status" -ne 0 ] && break
    done
    exec 3<&-
    [ "$found" = true ] || fail "agent sem name: no frontmatter"
}

is_execution_agent() {
    case "$1 $2" in
        *implementation*|*test-runner*|*db-migrations*|*executor*|*backend-dev*) return 0 ;;
    esac
    return 1
}

is_review_agent() {
    local relative="$1" file="$2" contents="$3" stem description has_action has_context
    stem="$(basename "$file" .md)"
    if is_execution_agent "$stem" "$(agent_name "$contents")"; then
        printf '%s' 'agent de execução pelo nome'
        return 1
    fi
    if frontmatter "$contents" | grep -Eiq '(^|[^[:alnum:]_])(Edit|Write|NotebookEdit)([^[:alnum:]_]|$)'; then
        printf '%s' 'tools incluem capacidade de escrita'
        return 1
    fi
    case "/$relative/" in
        */review/*) return 0 ;;
    esac
    case "$stem" in
        *review*|*audit*|*scout*|*critic*|*repo-owner*) return 0 ;;
    esac
    description="$(awk '{ sub(/\r$/, "") }
        NR == 1 && $0 == "---" { in_front = 1; next }
        in_front && $0 == "---" { exit }
        in_front && /^description:/ { sub(/^description:[[:space:]]*/, ""); print; next }
        in_front && /^[[:space:]]+/ { print }' "$contents")"
    has_action=false
    has_context=false
    printf '%s\n' "$description" | grep -Eiq 'review|revis|audit|audita|inspect|inspec|diagnos|analys|analyz|critic|scout' && has_action=true || true
    printf '%s\n' "$description" | grep -Eiq 'code|diff|repo|codebase|código|codigo|pull request' && has_context=true || true
    if [ "$has_action" = true ] && [ "$has_context" = true ]; then
        return 0
    fi
    printf '%s' 'não corresponde ao filtro de review'
    return 1
}

add_excluded() {
    EXCLUDED_PATH[EXCLUDED_COUNT]="$1"
    EXCLUDED_REASON[EXCLUDED_COUNT]="$2"
    EXCLUDED_COUNT=$((EXCLUDED_COUNT + 1))
}

discover_files() {
    local agents_dir="$SOURCE_ROOT/.claude/agents" file relative source_entry resolved resolved_rel status name generated contents eligible reason output
    [ -d "$agents_dir" ] || { add_excluded '.claude/agents' 'diretório ausente'; return; }
    while IFS= read -r -d '' file; do
        relative="${file#"$agents_dir"/}"
        source_entry=".claude/agents/$relative"
        resolved="$(cd -P "$(dirname "$file")" && pwd)/$(basename "$file")"
        while [ -L "$resolved" ]; do
            local link_dir link_target
            link_dir="$(cd -P "$(dirname "$resolved")" && pwd)"
            link_target="$(readlink "$resolved")"
            case "$link_target" in
                /*) resolved="$link_target" ;;
                *) resolved="$link_dir/$link_target" ;;
            esac
        done
        resolved="$(cd -P "$(dirname "$resolved")" && pwd)/$(basename "$resolved")"
        case "$resolved" in
            "$SOURCE_ROOT"/*) resolved_rel="${resolved#"$SOURCE_ROOT"/}" ;;
            *) add_excluded "$source_entry" 'arquivo fora do checkout'; continue ;;
        esac
        if ! git_at "$SOURCE_ROOT" ls-files --error-unmatch -- "$source_entry" >/dev/null 2>&1 || ! git_at "$SOURCE_ROOT" ls-files --error-unmatch -- "$resolved_rel" >/dev/null 2>&1; then
            add_excluded "$source_entry" 'arquivo não versionado'
            continue
        fi
        status="$(git_at "$SOURCE_ROOT" status --porcelain=v1 -- "$source_entry" "$resolved_rel")"
        if [ -n "$status" ]; then
            add_excluded "$source_entry" 'arquivo com alteração local'
            continue
        fi
        output="$TEMP_ROOT/source-$FILE_COUNT.md"
        git_at "$SOURCE_ROOT" show "HEAD:$resolved_rel" > "$output"
        name="$(agent_name "$output")"
        if [ -z "$name" ]; then
            continue
        fi
        reason=
        if is_review_agent_wrapped "$relative" "$file" "$output"; then
            eligible=yes
        else
            eligible=no
            reason="$REPLY"
        fi
        if [ "$eligible" != yes ]; then
            [ -n "$reason" ] && add_excluded "$source_entry" "$reason"
            continue
        fi
        case "$name" in
            "$SOURCE_SLUG"-*) generated="$name" ;;
            *) generated="$SOURCE_SLUG-$name" ;;
        esac
        FILE_SOURCE[FILE_COUNT]="$source_entry"
        FILE_DEST[FILE_COUNT]=".claude/agents/$SOURCE_SLUG-l3/$relative"
        FILE_NAME[FILE_COUNT]="$generated"
        rewrite_name "$output" "$TEMP_ROOT/generated-$FILE_COUNT.md" "$generated"
        FILE_COUNT=$((FILE_COUNT + 1))
    done < <(find -L "$agents_dir" -maxdepth 4 -type f -name '*.md' -print0 2>/dev/null)
}

REPLY=
is_review_agent_wrapped() {
    REPLY=
    if reason="$(is_review_agent "$1" "$2" "$3")"; then
        REPLY=
        return 0
    fi
    REPLY="$reason"
    return 1
}

load_target_agents() {
    local path content name
    while IFS= read -r -d '' path; do
        case "$path" in
            *.md)
                content="$TEMP_ROOT/target-agent-$TARGET_AGENT_COUNT.md"
                git_at "$TARGET_ROOT" show "$BASE:$path" > "$content"
                name="$(agent_name "$content")"
                if [ -n "$name" ]; then
                    TARGET_AGENT_NAMES[TARGET_AGENT_COUNT]="$name"
                    TARGET_AGENT_COUNT=$((TARGET_AGENT_COUNT + 1))
                fi
                ;;
        esac
    done < <(git_at "$TARGET_ROOT" ls-tree -rz --name-only "$BASE" -- .claude/agents)
    if [ -d "$TARGET_ROOT/.claude/agents" ]; then
        while IFS= read -r -d '' path; do
            name="$(agent_name "$path")"
            if [ -n "$name" ]; then
                CHECKOUT_AGENT_NAMES[CHECKOUT_AGENT_COUNT]="$name"
                CHECKOUT_AGENT_COUNT=$((CHECKOUT_AGENT_COUNT + 1))
            fi
        done < <(find -L "$TARGET_ROOT/.claude/agents" -maxdepth 4 -type f -name '*.md' -print0 2>/dev/null)
    fi
}

path_exists_in_base() {
    git_at "$TARGET_ROOT" cat-file -e "$BASE:$1" 2>/dev/null
}

name_exists_in_base() {
    local wanted="$1" index
    for ((index = 0; index < TARGET_AGENT_COUNT; index++)); do
        [ "${TARGET_AGENT_NAMES[$index]}" = "$wanted" ] && return 0
    done
    return 1
}

name_exists_in_checkout() {
    local wanted="$1" index
    for ((index = 0; index < CHECKOUT_AGENT_COUNT; index++)); do
        [ "${CHECKOUT_AGENT_NAMES[$index]}" = "$wanted" ] && return 0
    done
    return 1
}

build_conflicts() {
    local index other reason
    load_target_agents
    for ((index = 0; index < FILE_COUNT; index++)); do
        reason=
        if path_exists_in_base "${FILE_DEST[$index]}"; then
            reason='path já existe na base'
        elif [ -e "$TARGET_ROOT/${FILE_DEST[$index]}" ] || [ -L "$TARGET_ROOT/${FILE_DEST[$index]}" ]; then
            reason='path já existe na árvore local do destino'
        fi
        if name_exists_in_base "${FILE_NAME[$index]}"; then
            if [ -n "$reason" ]; then reason="$reason, name: já existe na base"; else reason='name: já existe na base'; fi
        elif name_exists_in_checkout "${FILE_NAME[$index]}"; then
            if [ -n "$reason" ]; then reason="$reason, name: já existe na árvore local do destino"; else reason='name: já existe na árvore local do destino'; fi
        fi
        for ((other = 0; other < FILE_COUNT; other++)); do
            if [ "$other" -ne "$index" ] && [ "${FILE_NAME[$other]}" = "${FILE_NAME[$index]}" ]; then
                if [ -n "$reason" ]; then reason="$reason, name: duplicado entre agents da origem"; else reason='name: duplicado entre agents da origem'; fi
                break
            fi
        done
        if [ -n "$reason" ]; then
            CONFLICT_SOURCE[CONFLICT_COUNT]="${FILE_SOURCE[$index]}"
            CONFLICT_DEST[CONFLICT_COUNT]="${FILE_DEST[$index]}"
            CONFLICT_NAME[CONFLICT_COUNT]="${FILE_NAME[$index]}"
            CONFLICT_REASON[CONFLICT_COUNT]="$reason"
            CONFLICT_COUNT=$((CONFLICT_COUNT + 1))
        else
            PROPOSED_SOURCE[PROPOSED_COUNT]="${FILE_SOURCE[$index]}"
            PROPOSED_DEST[PROPOSED_COUNT]="${FILE_DEST[$index]}"
            PROPOSED_NAME[PROPOSED_COUNT]="${FILE_NAME[$index]}"
            PROPOSED_CONTENT[PROPOSED_COUNT]="$TEMP_ROOT/generated-$index.md"
            PROPOSED_COUNT=$((PROPOSED_COUNT + 1))
        fi
    done
}

branch_conflicts() {
    local path="$TARGET_ROOT/.worktrees/$BRANCH"
    if git_at "$TARGET_ROOT" show-ref --verify --quiet "refs/heads/$BRANCH"; then
        printf '%s\n' 'branch local já existe'
    fi
    if git_at "$TARGET_ROOT" show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
        printf '%s\n' 'branch remota já conhecida existe'
    fi
    if [ -e "$path" ]; then
        printf '%s\n' 'path da worktree já existe'
    fi
}

make_plan_hash() {
    local base_commit source_head index
    base_commit="$(git_at "$TARGET_ROOT" rev-parse --verify "$BASE^{commit}")"
    source_head="$(git_at "$SOURCE_ROOT" rev-parse HEAD)"
    {
        printf '%s\0%s\0%s\0%s\0%s\0%s\0' "$SOURCE_ROOT" "$SOURCE_SLUG" "$source_head" "$TARGET_ROOT" "$TARGET_REPO" "$BASE"
        printf '%s\0%s\0' "$base_commit" "$BRANCH"
        for ((index = 0; index < PROPOSED_COUNT; index++)); do
            printf '%s\0%s\0%s\0%s\0' "${PROPOSED_SOURCE[$index]}" "${PROPOSED_DEST[$index]}" "${PROPOSED_NAME[$index]}" "$(git hash-object "${PROPOSED_CONTENT[$index]}")"
        done
        for ((index = 0; index < CONFLICT_COUNT; index++)); do
            printf '%s\0%s\0%s\0' "${CONFLICT_SOURCE[$index]}" "${CONFLICT_DEST[$index]}" "${CONFLICT_REASON[$index]}"
        done
        for ((index = 0; index < EXCLUDED_COUNT; index++)); do
            printf '%s\0%s\0' "${EXCLUDED_PATH[$index]}" "${EXCLUDED_REASON[$index]}"
        done
    } | git_at "$TARGET_ROOT" hash-object --stdin
}

load_plan() {
    SOURCE_ROOT="$(resolve_repo "$SOURCE_REPO")" || fail "checkout da origem inválido"
    TARGET_ROOT="$(resolve_repo "$TARGET_CHECKOUT")" || fail "checkout do destino inválido"
    [ "$SOURCE_ROOT" != "$TARGET_ROOT" ] || fail "origem e destino devem ser repos diferentes"
    [[ "$SOURCE_SLUG" =~ ^[a-z0-9][a-z0-9._-]*$ ]] || fail "slug da origem inválido"
    [[ "$TARGET_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "repo de destino deve ser owner/name"
    git_at "$TARGET_ROOT" check-ref-format --branch "$BRANCH" >/dev/null || fail "branch de trabalho inválida"
    BASE_COMMIT="$(git_at "$TARGET_ROOT" rev-parse --verify "$BASE^{commit}")" || fail "base local não existe"
    discover_files
    build_conflicts
    PLAN_HASH="$(make_plan_hash)"
}

print_preview() {
    local index conflict empty
    printf 'Target: %s (%s)\n' "$TARGET_REPO" "$TARGET_ROOT"
    printf 'Base: %s (%s)\n' "$BASE" "$BASE_COMMIT"
    printf 'Branch: %s\n' "$BRANCH"
    printf 'Plan hash: %s\n' "$PLAN_HASH"
    echo 'Paths:'
    for ((index = 0; index < PROPOSED_COUNT; index++)); do
        printf '  %s -> %s\n' "${PROPOSED_SOURCE[$index]}" "${PROPOSED_DEST[$index]}"
    done
    echo 'Excluded:'
    for ((index = 0; index < EXCLUDED_COUNT; index++)); do
        printf '  %s: %s\n' "${EXCLUDED_PATH[$index]}" "${EXCLUDED_REASON[$index]}"
    done
    echo 'Conflicts:'
    for ((index = 0; index < CONFLICT_COUNT; index++)); do
        printf '  %s -> %s (%s): %s\n' "${CONFLICT_SOURCE[$index]}" "${CONFLICT_DEST[$index]}" "${CONFLICT_NAME[$index]}" "${CONFLICT_REASON[$index]}"
    done
    while IFS= read -r conflict; do printf '  branch: %s\n' "$conflict"; done < <(branch_conflicts)
    echo 'Full diff:'
    empty="$TEMP_ROOT/empty"
    : > "$empty"
    for ((index = 0; index < PROPOSED_COUNT; index++)); do
        diff -u --label /dev/null --label "${PROPOSED_DEST[$index]}" "$empty" "${PROPOSED_CONTENT[$index]}" || [ "$?" -eq 1 ]
    done
    echo 'Authorization A writes and commits locally. Authorization B pushes and opens a draft PR.'
}

ensure_worktrees_excluded() {
    local exclude
    exclude="$(git_at "$TARGET_ROOT" rev-parse --git-path info/exclude)"
    case "$exclude" in /*) ;; *) exclude="$TARGET_ROOT/$exclude" ;; esac
    if ! grep -qxF '.worktrees/' "$exclude" 2>/dev/null; then
        mkdir -p "$(dirname "$exclude")"
        if [ -s "$exclude" ] && [ -n "$(tail -c 1 "$exclude")" ]; then printf '\n' >> "$exclude"; fi
        printf '.worktrees/\n' >> "$exclude"
    fi
}

apply_files() {
    local index destination worktree="$TARGET_ROOT/.worktrees/$BRANCH"
    [ "$AUTHORIZED" = yes ] || { echo 'cancelled; no branch, worktree, file or remote action created'; return 0; }
    [ -n "$PLAN_HASH" ] || fail "--plan-hash é obrigatório"
    if [ "$PLAN_HASH" != "$EXPECTED_PLAN_HASH" ]; then
        print_preview
        fail "a prévia mudou; a autorização anterior não se aplica"
    fi
    [ "$PROPOSED_COUNT" -gt 0 ] || fail "nenhum agent sem conflito na prévia"
    [ -z "$(branch_conflicts)" ] || fail "a branch ou o path da worktree já existe"
    ensure_worktrees_excluded
    git_at "$TARGET_ROOT" worktree add -b "$BRANCH" "$worktree" "$BASE" >/dev/null 2>&1
    for ((index = 0; index < PROPOSED_COUNT; index++)); do
        destination="$worktree/${PROPOSED_DEST[$index]}"
        if [ -e "$destination" ]; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "path surgiu após a prévia: ${PROPOSED_DEST[$index]}"
        fi
        mkdir -p "$(dirname "$destination")"
        cp "${PROPOSED_CONTENT[$index]}" "$destination"
        printf 'written: %s\n' "${PROPOSED_DEST[$index]}"
    done
    printf 'worktree: %s\n' "$worktree"
    printf 'base: %s (%s)\n' "$BASE" "$BASE_COMMIT"
    printf 'branch: %s\n' "$BRANCH"
}

publish() {
    local push_command pr_command
    if [ "$AUTHORIZED" = no ]; then
        echo 'cancelled; no push or PR action created'
        return 0
    fi
    [ "$AUTHORIZED" = yes ] || fail "--authorized yes|no é obrigatório"
    push_command="git -C $(printf '%q' "$WORKTREE") push -u origin $(printf '%q' "$BRANCH")"
    pr_command="gh pr create --draft --repo $(printf '%q' "$TARGET_REPO") --base $(printf '%q' "$BASE") --head $(printf '%q' "$BRANCH") --title $(printf '%q' "$TITLE") --body-file $(printf '%q' "$BODY_FILE")"
    printf 'Push: %s\n' "$push_command"
    printf 'Draft PR: %s\n' "$pr_command"
    if [ "$EXECUTE" = true ]; then
        git -C "$WORKTREE" push -u origin "$BRANCH"
        gh pr create --draft --repo "$TARGET_REPO" --base "$BASE" --head "$BRANCH" --title "$TITLE" --body-file "$BODY_FILE"
    fi
}

if [ "$COMMAND" = publish ]; then
    publish
    exit 0
fi

if [ "$COMMAND" = apply ] && [ "$AUTHORIZED" = no ]; then
    echo 'cancelled; no branch, worktree, file or remote action created'
    exit 0
fi

EXPECTED_PLAN_HASH="$PLAN_HASH"
load_plan

if [ "$COMMAND" = preview ]; then
    print_preview
elif [ "$COMMAND" = apply ]; then
    apply_files
fi
