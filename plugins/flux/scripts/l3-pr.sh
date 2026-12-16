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
AGENT_LIST=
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
        --agent-list) AGENT_LIST="${2:-}"; shift 2 ;;
        --execute) EXECUTE=true; shift ;;
        *) fail "argumento desconhecido: $1" ;;
    esac
done

case "$COMMAND" in
    discover)
        [ -n "$SOURCE_REPO" ] || fail "--source-repo é obrigatório"
        [ -n "$SOURCE_SLUG" ] || fail "--source-slug é obrigatório"
        [ -n "$AGENT_LIST" ] || fail "--agent-list é obrigatório"
        ;;
    preview|apply)
        [ -n "$SOURCE_REPO" ] || fail "--source-repo é obrigatório"
        [ -n "$SOURCE_SLUG" ] || fail "--source-slug é obrigatório"
        [ -n "$AGENT_LIST" ] || fail "--agent-list é obrigatório"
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
declare -a TARGET_AGENT_NAMES
declare -a CHECKOUT_AGENT_NAMES
FILE_COUNT=0
PROPOSED_COUNT=0
CONFLICT_COUNT=0
TARGET_AGENT_COUNT=0
CHECKOUT_AGENT_COUNT=0
PATH_SAFETY_REASON=
CANONICAL_PATH=

git_at() {
    local repo="$1"
    shift
    git -C "$repo" "$@"
}

resolve_repo() {
    git_at "$1" rev-parse --show-toplevel 2>/dev/null
}

agent_name() {
    local parsed status
    # Decode a deliberately bounded YAML scalar subset; ambiguous or unsupported forms fail before preview.
    if parsed="$(awk '
        function trim(value) {
            sub(/^[ \t]+/, "", value)
            sub(/[ \t]+$/, "", value)
            return value
        }
        function parse_single(value,    i, ch, tail, closed) {
            parsed = ""
            closed = 0
            for (i = 2; i <= length(value); i++) {
                ch = substr(value, i, 1)
                if (ch == quote_single) {
                    if (substr(value, i + 1, 1) == quote_single) {
                        parsed = parsed quote_single
                        i++
                        continue
                    }
                    tail = substr(value, i + 1)
                    closed = 1
                    break
                }
                if (ch == "\t") return 0
                parsed = parsed ch
            }
            if (!closed) return 0
            if (tail != "") {
                if (substr(tail, 1, 1) !~ /[ \t]/) return 0
                tail = trim(tail)
                if (substr(tail, 1, 1) != "#") return 0
            }
            return 1
        }
        function parse_double(value,    i, ch, escaped, tail, closed) {
            parsed = ""
            closed = 0
            for (i = 2; i <= length(value); i++) {
                ch = substr(value, i, 1)
                if (ch == quote_double) {
                    tail = substr(value, i + 1)
                    closed = 1
                    break
                }
                if (ch == "\t") return 0
                if (ch == "\\") {
                    escaped = substr(value, i + 1, 1)
                    if (escaped == quote_double || escaped == "\\" || escaped == "/") {
                        parsed = parsed escaped
                        i++
                        continue
                    }
                    return 0
                }
                parsed = parsed ch
            }
            if (!closed) return 0
            if (tail != "") {
                if (substr(tail, 1, 1) !~ /[ \t]/) return 0
                tail = trim(tail)
                if (substr(tail, 1, 1) != "#") return 0
            }
            return 1
        }
        function parse_plain(value,    i, ch, previous, next_char, lower) {
            if (value == "" || substr(value, 1, 1) == "[" || substr(value, 1, 1) == "{" ||
                substr(value, 1, 1) ~ /[!&*{},#|>@`\047\"]/) return 0
            if (substr(value, 1, 1) ~ /[-?:]/ && substr(value, 2, 1) ~ /[ \t]/) return 0
            for (i = 1; i <= length(value); i++) {
                ch = substr(value, i, 1)
                previous = (i > 1 ? substr(value, i - 1, 1) : "")
                next_char = substr(value, i + 1, 1)
                if (ch == "\t") return 0
                if (ch == "#" && previous ~ /[ \t]/) {
                    value = trim(substr(value, 1, i - 1))
                    break
                }
                if (ch == ":" && next_char ~ /[ \t]/) return 0
            }
            if (value == "") return 0
            lower = tolower(value)
            if (lower == "null" || lower == "~" || lower == "true" || lower == "false" ||
                lower == "yes" || lower == "no" || lower == "on" || lower == "off" ||
                lower == "y" || lower == "n") return 0
            if (value ~ /^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$/ ||
                tolower(value) ~ /^[+-]?(0x[0-9a-f]+|0o[0-7]+|0b[01]+|\.inf|\.nan)$/ ||
                value ~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}([Tt ][0-9:.+-]+Z?)?$/) return 0
            parsed = value
            return 1
        }
        function name_key_length(line,    key, position, key_i, key_quote) {
            if (substr(line, 1, 4) == "name") {
                position = 5
                while (substr(line, position, 1) == " " || substr(line, position, 1) == "\t") position++
                if (substr(line, position, 1) == ":") return position
            }
            for (key_i = 1; key_i <= 2; key_i++) {
                key_quote = (key_i == 1 ? quote_single : quote_double)
                key = key_quote "name" key_quote
                if (substr(line, 1, length(key)) != key) continue
                position = length(key) + 1
                while (substr(line, position, 1) == " " || substr(line, position, 1) == "\t") position++
                if (substr(line, position, 1) == ":") return position
            }
            return 0
        }
        BEGIN {
            quote_single = sprintf("%c", 39)
            quote_double = sprintf("%c", 34)
        }
        { sub(/\r$/, "") }
        NR == 1 && $0 == "---" { in_front = 1; frontmatter_found = 1; next }
        in_front && $0 == "---" { in_front = 0; frontmatter_closed = 1; next }
        in_front && (key_length = name_key_length($0)) > 0 {
            name_count++
            if (name_count > 1) {
                duplicate_name = 1
                next
            }
            value = substr($0, key_length + 1)
            value = trim(value)
            if (substr(value, 1, 1) == quote_single) {
                if (!parse_single(value)) parse_invalid = 1
            } else if (substr(value, 1, 1) == quote_double) {
                if (!parse_double(value)) parse_invalid = 1
            } else if (!parse_plain(value)) parse_invalid = 1
            if (!parse_invalid) parsed_name = parsed
            next
        }
        END {
            if (duplicate_name) exit 3
            if (!frontmatter_found || name_count == 0) exit 1
            if (!frontmatter_closed || parse_invalid) exit 2
            print parsed_name
        }
    ' "$1")"; then
        printf '%s' "$parsed"
    else
        status=$?
        [ "$status" -eq 1 ] && return 0
        [ "$status" -eq 3 ] && fail "frontmatter contém múltiplas chaves name em $1"
        fail "scalar YAML de name inválido ou não suportado em $1; escapes YAML fora do subconjunto suportado e scalars multilinha são recusados"
    fi
}

name_key_prefix() {
    local line="$1" base remainder
    for base in name "'name'" '"name"'; do
        if [[ "$line" == "$base"* ]]; then
            remainder="${line:${#base}}"
            if [[ "$remainder" =~ ^[[:space:]]*: ]]; then
                printf '%s%s' "$base" "${BASH_REMATCH[0]}"
                return 0
            fi
        fi
    done
    return 1
}

split_name_scalar() {
    local line="$1" prefix remainder length scalar_length i character next_character previous_character
    prefix="$(name_key_prefix "$line")" || return 1
    remainder="${line:${#prefix}}"
    while [[ "$remainder" == ' '* || "$remainder" == $'\t'* ]]; do
        prefix="$prefix${remainder:0:1}"
        remainder="${remainder:1}"
    done
    length=${#remainder}
    [ "$length" -gt 0 ] || return 1

    case "${remainder:0:1}" in
        "'")
            scalar_length=0
            for ((i = 1; i < length; i++)); do
                character="${remainder:i:1}"
                if [ "$character" = "'" ]; then
                    next_character="${remainder:i+1:1}"
                    if [ "$next_character" = "'" ]; then
                        i=$((i + 1))
                    else
                        scalar_length=$((i + 1))
                        break
                    fi
                fi
            done
            ;;
        '"')
            scalar_length=0
            i=1
            while [ "$i" -lt "$length" ]; do
                character="${remainder:i:1}"
                if [ "$character" = "\\" ]; then
                    i=$((i + 2))
                    continue
                fi
                if [ "$character" = '"' ]; then
                    scalar_length=$((i + 1))
                    break
                fi
                i=$((i + 1))
            done
            ;;
        *)
            scalar_length="$length"
            for ((i = 0; i < length; i++)); do
                character="${remainder:i:1}"
                previous_character=
                [ "$i" -eq 0 ] || previous_character="${remainder:i-1:1}"
                if [ "$character" = '#' ] && { [ "$previous_character" = ' ' ] || [ "$previous_character" = $'\t' ]; }; then
                    scalar_length="$i"
                    break
                fi
            done
            while [ "$scalar_length" -gt 0 ]; do
                character="${remainder:scalar_length-1:1}"
                if [ "$character" = ' ' ] || [ "$character" = $'\t' ]; then
                    scalar_length=$((scalar_length - 1))
                else
                    break
                fi
            done
            ;;
    esac

    [ "$scalar_length" -gt 0 ] || return 1
    NAME_PREFIX="$prefix"
    NAME_SUFFIX="${remainder:scalar_length}"
}

serialize_agent_name() {
    local value="$1" escaped
    case "$value" in
        ''|*[!A-Za-z0-9._-]*)
            escaped="$(printf '%s' "$value" | sed "s/'/''/g")"
            printf "'%s'" "$escaped"
            ;;
        *) printf '%s' "$value" ;;
    esac
}

rewrite_name() {
    local input="$1" output="$2" name="$3" serialized_name line status newline carriage found_count=0 in_front=false original_name
    original_name="$(agent_name "$input")"
    [ -n "$original_name" ] || fail "agent sem name: no frontmatter"
    serialized_name="$(serialize_agent_name "$name")"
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
        elif [ "$in_front" = true ] && prefix="$(name_key_prefix "$line")"; then
            found_count=$((found_count + 1))
            [ "$found_count" -eq 1 ] || fail "frontmatter contém múltiplas chaves name em $input"
            split_name_scalar "$line" || fail "scalar YAML de name não pode ser preservado em $input"
            line="$NAME_PREFIX$serialized_name$NAME_SUFFIX"
        fi
        printf '%s%s%s' "$line" "$carriage" "$newline" >> "$output"
        [ "$status" -ne 0 ] && break
    done
    exec 3<&-
    [ "$found_count" -eq 1 ] || fail "frontmatter deve conter exatamente uma chave name em $input"
}

load_selected_agents() {
    local relative file source_entry status name generated output
    [ -f "$AGENT_LIST" ] || fail "lista de agents aprovados ausente"
    while IFS= read -r -d '' relative; do
        case "$relative" in
            .claude/agents/*) ;;
            *) fail "path fora de .claude/agents na lista aprovada: $relative" ;;
        esac
        case "/$relative/" in
            */../*) fail "path inválido na lista aprovada: $relative" ;;
        esac
        source_entry="$relative"
        local selected_index
        for ((selected_index = 0; selected_index < FILE_COUNT; selected_index++)); do
            [ "${FILE_SOURCE[$selected_index]}" != "$source_entry" ] || fail "path duplicado na lista aprovada: $source_entry"
        done
        file="$SOURCE_ROOT/$relative"
        assert_no_symlink_in_repo_path "$SOURCE_ROOT" "$relative" "agent aprovado"
        [ -f "$file" ] || fail "agent aprovado não existe: $source_entry"
        if ! git_at "$SOURCE_ROOT" ls-files --error-unmatch -- "$source_entry" >/dev/null 2>&1; then
            fail "agent aprovado não é versionado: $source_entry"
        fi
        status="$(git_at "$SOURCE_ROOT" status --porcelain=v1 -- "$source_entry")"
        if [ -n "$status" ]; then
            fail "agent aprovado tem alteração local: $source_entry"
        fi
        output="$TEMP_ROOT/source-$FILE_COUNT.md"
        git_at "$SOURCE_ROOT" show "HEAD:$source_entry" > "$output"
        name="$(agent_name "$output")"
        if [ -z "$name" ]; then
            fail "agent aprovado sem name: $source_entry"
        fi
        case "$name" in
            "$SOURCE_SLUG"-*) generated="$name" ;;
            *) generated="$SOURCE_SLUG-$name" ;;
        esac
        FILE_SOURCE[FILE_COUNT]="$source_entry"
        FILE_DEST[FILE_COUNT]=".claude/agents/$SOURCE_SLUG-l3/${relative#.claude/agents/}"
        FILE_NAME[FILE_COUNT]="$generated"
        rewrite_name "$output" "$TEMP_ROOT/generated-$FILE_COUNT.md" "$generated"
        FILE_COUNT=$((FILE_COUNT + 1))
    done < "$AGENT_LIST"
}

load_source() {
    SOURCE_ROOT="$(resolve_repo "$SOURCE_REPO")" || fail "checkout da origem inválido"
    [[ "$SOURCE_SLUG" =~ ^[a-z0-9][a-z0-9._-]*$ ]] || fail "slug da origem inválido"
    load_selected_agents
}

assert_no_symlink_in_repo_path() {
    local root="$1" relative="$2" label="$3" current component
    local -a components
    current="$root"
    IFS='/' read -r -a components <<< "$relative"
    for component in "${components[@]}"; do
        current="$current/$component"
        [ ! -L "$current" ] || fail "$label usa symlink, não suportado para esta proposta: $relative"
    done
}

reject_base_agent_symlinks() {
    local claude_entry_file="$TEMP_ROOT/base-claude-tree.z" entries_file="$TEMP_ROOT/base-agent-tree.z" entry metadata mode path
    git_at "$TARGET_ROOT" ls-tree -z "$BASE" -- .claude > "$claude_entry_file" || fail "não foi possível inspecionar .claude na base"
    while IFS= read -r -d '' entry; do
        metadata="${entry%%$'\t'*}"
        mode="${metadata%% *}"
        if [ "$mode" = 120000 ]; then
            path="${entry#*$'\t'}"
            fail "base contém symlink não suportado no ancestral de agents: $path"
        fi
    done < "$claude_entry_file"
    git_at "$TARGET_ROOT" ls-tree -r -z "$BASE" -- .claude/agents > "$entries_file" || fail "não foi possível inspecionar agents da base"
    while IFS= read -r -d '' entry; do
        metadata="${entry%%$'\t'*}"
        mode="${metadata%% *}"
        if [ "$mode" = 120000 ]; then
            path="${entry#*$'\t'}"
            fail "base contém symlink não suportado em .claude/agents: $path"
        fi
    done < "$entries_file"
}

reject_checkout_agent_symlinks() {
    local tree_label="$1" repo_root="$2" agent_root="$2/.claude/agents" links_file="$TEMP_ROOT/$1-agent-links.z" path
    [ ! -L "$repo_root/.claude" ] || fail "$tree_label contém symlink não suportado no diretório .claude"
    [ ! -L "$agent_root" ] || fail "$tree_label contém symlink não suportado em .claude/agents"
    [ -d "$agent_root" ] || return 0
    if ! find "$agent_root" -type l -print0 > "$links_file"; then
        fail "não foi possível inspecionar symlinks de $tree_label em .claude/agents"
    fi
    while IFS= read -r -d '' path; do
        fail "$tree_label contém symlink não suportado em .claude/agents: ${path#"$repo_root"/}"
    done < "$links_file"
}

collect_agent_names() {
    local tree_label="$1" paths_file="$2" content path name
    local index=0
    while IFS= read -r -d '' path; do
        content="$TEMP_ROOT/$tree_label-agent-$index.md"
        if [ "$tree_label" = base ]; then
            git_at "$TARGET_ROOT" show "$BASE:$path" > "$content" || fail "não foi possível ler agent da base: $path"
        else
            cat "$TARGET_ROOT/$path" > "$content" || fail "não foi possível ler agent do checkout: $path"
        fi
        name="$(agent_name "$content")"
        if [ -n "$name" ]; then
            if [ "$tree_label" = base ]; then
                TARGET_AGENT_NAMES[TARGET_AGENT_COUNT]="$name"
                TARGET_AGENT_COUNT=$((TARGET_AGENT_COUNT + 1))
            else
                CHECKOUT_AGENT_NAMES[CHECKOUT_AGENT_COUNT]="$name"
                CHECKOUT_AGENT_COUNT=$((CHECKOUT_AGENT_COUNT + 1))
            fi
        fi
        index=$((index + 1))
    done < "$paths_file"
}

load_target_agents() {
    local base_paths="$TEMP_ROOT/base-agent-paths.z" checkout_paths="$TEMP_ROOT/checkout-agent-paths.z" agent_root="$TARGET_ROOT/.claude/agents" path
    reject_base_agent_symlinks
    git_at "$TARGET_ROOT" ls-tree -r -z --name-only "$BASE" -- .claude/agents > "$base_paths" || fail "não foi possível enumerar agents da base"
    : > "$TEMP_ROOT/base-agent-md-paths.z"
    while IFS= read -r -d '' path; do
        case "$path" in .claude/agents/*.md) ;; *) continue ;; esac
        printf '%s\0' "$path" >> "$TEMP_ROOT/base-agent-md-paths.z"
    done < "$base_paths"
    reject_checkout_agent_symlinks checkout "$TARGET_ROOT"
    if [ -d "$agent_root" ]; then
        if ! find "$agent_root" -maxdepth 4 -type f -name '*.md' -print0 > "$checkout_paths"; then
            fail "não foi possível enumerar agents do checkout"
        fi
        # Convert absolute paths to the repository-relative form consumed by git/cat.
        local rel_paths="$TEMP_ROOT/checkout-agent-relative-paths.z" absolute_path
        while IFS= read -r -d '' absolute_path; do
            printf '%s\0' "${absolute_path#"$TARGET_ROOT"/}" >> "$rel_paths"
        done < "$checkout_paths"
        checkout_paths="$rel_paths"
    else
        : > "$checkout_paths"
    fi
    collect_agent_names base "$TEMP_ROOT/base-agent-md-paths.z"
    collect_agent_names checkout "$checkout_paths"
}

path_exists_in_base() {
    git_at "$TARGET_ROOT" cat-file -e "$BASE:$1" 2>/dev/null
}

validate_destination_path() {
    local root="$1" relative="$2" root_real current component resolved index last
    local -a components
    PATH_SAFETY_REASON=
    CANONICAL_PATH=
    case "$relative" in
        ''|/*|.|./*|../*|*/.|*/./*|*/..|*/../*|*//* )
            PATH_SAFETY_REASON='path relativo inválido'
            return 1
            ;;
    esac
    root_real="$(cd -P -- "$root" 2>/dev/null && pwd -P)" || {
        PATH_SAFETY_REASON='raiz aprovada não pode ser resolvida'
        return 1
    }
    current="$root_real"
    IFS='/' read -r -a components <<< "$relative"
    last=$((${#components[@]} - 1))
    for index in "${!components[@]}"; do
        component="${components[$index]}"
        if [ -z "$component" ] || [ "$component" = . ] || [ "$component" = .. ]; then
            PATH_SAFETY_REASON='path relativo inválido'
            return 1
        fi
        current="$current/$component"
        if [ -L "$current" ]; then
            PATH_SAFETY_REASON="symlink no componente $component"
            return 1
        fi
        if [ -e "$current" ]; then
            if [ "$index" -lt "$last" ] && [ ! -d "$current" ]; then
                PATH_SAFETY_REASON="componente ancestral não é diretório: $component"
                return 1
            fi
            if [ -d "$current" ]; then
                resolved="$(cd -P -- "$current" 2>/dev/null && pwd -P)" || {
                    PATH_SAFETY_REASON="componente não pode ser resolvido: $component"
                    return 1
                }
                case "$resolved/" in
                    "$root_real/"*) ;;
                    *)
                        PATH_SAFETY_REASON="componente resolvido fora da raiz aprovada: $component"
                        return 1
                        ;;
                esac
                current="$resolved"
            fi
        fi
        case "$current" in
            "$root_real"/*) ;;
            *)
                PATH_SAFETY_REASON='destino resolvido fora da raiz aprovada'
                return 1
                ;;
        esac
    done
    CANONICAL_PATH="$current"
}

create_safe_directories() {
    local root="$1" relative="$2" root_real current component resolved
    local -a components
    validate_destination_path "$root" "$relative" || return 1
    root_real="$(cd -P -- "$root" && pwd -P)" || return 1
    current="$root_real"
    IFS='/' read -r -a components <<< "$relative"
    for component in "${components[@]}"; do
        current="$current/$component"
        if [ -L "$current" ]; then
            PATH_SAFETY_REASON="symlink no componente $component"
            return 1
        fi
        if [ -e "$current" ]; then
            if [ ! -d "$current" ]; then
                PATH_SAFETY_REASON="componente ancestral não é diretório: $component"
                return 1
            fi
        else
            mkdir "$current" || {
                PATH_SAFETY_REASON="não foi possível criar o diretório: $component"
                return 1
            }
        fi
        resolved="$(cd -P -- "$current" 2>/dev/null && pwd -P)" || {
            PATH_SAFETY_REASON="componente não pode ser resolvido: $component"
            return 1
        }
        case "$resolved/" in
            "$root_real/"*) current="$resolved" ;;
            *)
                PATH_SAFETY_REASON="componente resolvido fora da raiz aprovada: $component"
                return 1
                ;;
        esac
    done
    CANONICAL_PATH="$current"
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
        if ! validate_destination_path "$TARGET_ROOT" "${FILE_DEST[$index]}"; then
            reason="path inseguro: $PATH_SAFETY_REASON"
        elif path_exists_in_base "${FILE_DEST[$index]}"; then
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
    } | git_at "$TARGET_ROOT" hash-object --stdin
}

load_plan() {
    load_source
    TARGET_ROOT="$(resolve_repo "$TARGET_CHECKOUT")" || fail "checkout do destino inválido"
    [ "$SOURCE_ROOT" != "$TARGET_ROOT" ] || fail "origem e destino devem ser repos diferentes"
    [[ "$TARGET_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "repo de destino deve ser owner/name"
    git_at "$TARGET_ROOT" check-ref-format --branch "$BRANCH" >/dev/null || fail "branch de trabalho inválida"
    BASE_COMMIT="$(git_at "$TARGET_ROOT" rev-parse --verify "$BASE^{commit}")" || fail "base local não existe"
    build_conflicts
    PLAN_HASH="$(make_plan_hash)"
}

print_discovery() {
    local index
    printf 'Source: %s (%s)\n' "$SOURCE_SLUG" "$SOURCE_ROOT"
    echo 'Paths:'
    for ((index = 0; index < FILE_COUNT; index++)); do
        printf '  %s -> %s\n' "${FILE_SOURCE[$index]}" "${FILE_DEST[$index]}"
    done
    echo 'Selection and exclusions come from the canonical review-agents discovery in flux:equip.'
    echo 'No target, base, conflicts or diff were checked in discovery mode.'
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
    echo 'Conflicts:'
    for ((index = 0; index < CONFLICT_COUNT; index++)); do
        printf '  %s -> %s (%s): %s\n' "${CONFLICT_SOURCE[$index]}" "${CONFLICT_DEST[$index]}" "${CONFLICT_NAME[$index]}" "${CONFLICT_REASON[$index]}"
    done
    echo 'Selection and exclusions were classified by flux:equip using the canonical review-agents contract.'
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
    local worktree_relative=".worktrees/$BRANCH" worktree_parent expected_worktree actual_worktree parent_relative
    [ "$AUTHORIZED" = yes ] || { echo 'cancelled; no branch, worktree, file or remote action created'; return 0; }
    [ -n "$PLAN_HASH" ] || fail "--plan-hash é obrigatório"
    if [ "$PLAN_HASH" != "$EXPECTED_PLAN_HASH" ]; then
        print_preview
        fail "a prévia mudou; a autorização anterior não se aplica"
    fi
    [ "$PROPOSED_COUNT" -gt 0 ] || fail "nenhum agent sem conflito na prévia"
    [ -z "$(branch_conflicts)" ] || fail "a branch ou o path da worktree já existe"
    validate_destination_path "$TARGET_ROOT" "$worktree_relative" || fail "path da worktree inseguro: $PATH_SAFETY_REASON"
    [ ! -e "$CANONICAL_PATH" ] && [ ! -L "$CANONICAL_PATH" ] || fail "path da worktree já existe"
    worktree_parent="${worktree_relative%/*}"
    create_safe_directories "$TARGET_ROOT" "$worktree_parent" || fail "não foi possível preparar a worktree com segurança: $PATH_SAFETY_REASON"
    ensure_worktrees_excluded
    validate_destination_path "$TARGET_ROOT" "$worktree_relative" || fail "path da worktree inseguro antes da criação: $PATH_SAFETY_REASON"
    [ ! -e "$CANONICAL_PATH" ] && [ ! -L "$CANONICAL_PATH" ] || fail "path da worktree já existe"
    expected_worktree="$CANONICAL_PATH"
    git_at "$TARGET_ROOT" worktree add -b "$BRANCH" "$worktree" "$BASE" >/dev/null 2>&1
    if ! validate_destination_path "$TARGET_ROOT" "$worktree_relative"; then
        git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
        git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
        fail "path da worktree inseguro após criação: $PATH_SAFETY_REASON"
    fi
    actual_worktree="$(cd -P -- "$worktree" 2>/dev/null && pwd -P)" || actual_worktree=
    if [ "$actual_worktree" != "$expected_worktree" ]; then
        git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
        git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
        fail 'worktree resolvida fora do path aprovado; branch local removida'
    fi
    for ((index = 0; index < PROPOSED_COUNT; index++)); do
        if ! validate_destination_path "$worktree" "${PROPOSED_DEST[$index]}"; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "destino inseguro após criar a worktree: ${PROPOSED_DEST[$index]} ($PATH_SAFETY_REASON)"
        fi
        if [ -e "$CANONICAL_PATH" ] || [ -L "$CANONICAL_PATH" ]; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "path surgiu após a prévia: ${PROPOSED_DEST[$index]}"
        fi
    done
    for ((index = 0; index < PROPOSED_COUNT; index++)); do
        parent_relative="${PROPOSED_DEST[$index]%/*}"
        if ! create_safe_directories "$worktree" "$parent_relative"; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "diretório de destino inseguro antes da escrita: ${PROPOSED_DEST[$index]} ($PATH_SAFETY_REASON)"
        fi
        if ! validate_destination_path "$worktree" "${PROPOSED_DEST[$index]}"; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "destino inseguro imediatamente antes da cópia: ${PROPOSED_DEST[$index]} ($PATH_SAFETY_REASON)"
        fi
        destination="$CANONICAL_PATH"
        if [ -e "$destination" ] || [ -L "$destination" ]; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "path surgiu após a prévia: ${PROPOSED_DEST[$index]}"
        fi
        if ! cp -n "${PROPOSED_CONTENT[$index]}" "$destination" || ! cmp -s "${PROPOSED_CONTENT[$index]}" "$destination"; then
            git_at "$TARGET_ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || true
            git_at "$TARGET_ROOT" branch -D "$BRANCH" >/dev/null 2>&1 || true
            fail "cópia recusada ou conteúdo divergente: ${PROPOSED_DEST[$index]}"
        fi
        printf 'written: %s\n' "${PROPOSED_DEST[$index]}"
    done
    printf 'worktree: %s\n' "$worktree"
    printf 'base: %s (%s)\n' "$BASE" "$BASE_COMMIT"
    printf 'branch: %s\n' "$BRANCH"
}

remote_identity() {
    local url="$1" authority path host
    case "$url" in
        git@*:* )
            authority="${url%%:*}"
            host="${authority#*@}"
            path="${url#*:}"
            ;;
        ssh://*|https://*|http://*|git://*)
            url="${url#*://}"
            authority="${url%%/*}"
            path="${url#*/}"
            host="${authority##*@}"
            host="${host%%:*}"
            ;;
        *) return 1 ;;
    esac
    path="${path#/}"
    path="${path%/}"
    path="${path%.git}"
    case "$path" in
        */* ) ;;
        *) return 1 ;;
    esac
    case "$path" in
        */*/* ) return 1 ;;
    esac
    host="$(printf '%s' "$host" | tr '[:upper:]' '[:lower:]')"
    [ "$host" != ssh.github.com ] || host=github.com
    path="$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')"
    printf '%s|%s\n' "$host" "$path"
}

validate_origin() {
    local fetch_urls push_urls url identity repo host fetch_count=0 push_count=0 expected_repo
    local common_host=
    expected_repo="$(printf '%s' "$TARGET_REPO" | tr '[:upper:]' '[:lower:]')"
    fetch_urls="$(git -C "$WORKTREE" remote get-url --all origin)" || fail "remote origin não está configurado"
    push_urls="$(git -C "$WORKTREE" remote get-url --push --all origin)" || fail "URL de push do origin não está configurada"
    [ -n "$fetch_urls" ] || fail "remote origin não tem URL de fetch"
    [ -n "$push_urls" ] || fail "remote origin não tem URL de push"
    while IFS= read -r url; do
        [ -n "$url" ] || continue
        identity="$(remote_identity "$url")" || fail "URL do origin não identifica um repo GitHub: $url"
        host="${identity%%|*}"
        repo="${identity#*|}"
        [ "$repo" = "$expected_repo" ] || fail "origin aponta para $repo, mas o destino aprovado é $TARGET_REPO"
        if [ -n "$common_host" ] && [ "$host" != "$common_host" ]; then
            fail "URLs do origin apontam para hosts diferentes"
        fi
        common_host="$host"
        fetch_count=$((fetch_count + 1))
    done <<< "$fetch_urls"
    while IFS= read -r url; do
        [ -n "$url" ] || continue
        identity="$(remote_identity "$url")" || fail "URL de push do origin não identifica um repo GitHub: $url"
        host="${identity%%|*}"
        repo="${identity#*|}"
        [ "$repo" = "$expected_repo" ] || fail "push do origin aponta para $repo, mas o destino aprovado é $TARGET_REPO"
        [ "$host" = "$common_host" ] || fail "URLs de fetch e push do origin apontam para hosts diferentes"
        push_count=$((push_count + 1))
    done <<< "$push_urls"
    [ "$fetch_count" -gt 0 ] || fail "remote origin não tem URL de fetch"
    [ "$push_count" -eq 1 ] || fail "origin precisa ter exatamente uma URL de push"
    if [ -n "${GH_HOST:-}" ] && [ "$(printf '%s' "$GH_HOST" | tr '[:upper:]' '[:lower:]')" != "$common_host" ]; then
        fail "GH_HOST não corresponde ao host do origin ($common_host)"
    fi
    TARGET_HOST="$common_host"
}

preflight_github() {
    local repo_info observed_repo permission
    command -v gh >/dev/null 2>&1 || fail "gh CLI não está instalado; nenhum push foi feito"
    GH_HOST="$TARGET_HOST" gh auth status --hostname "$TARGET_HOST" >/dev/null || fail "gh não está autenticado em $TARGET_HOST; nenhum push foi feito"
    repo_info="$(GH_HOST="$TARGET_HOST" gh repo view "$TARGET_REPO" --json nameWithOwner,viewerPermission --jq '[.nameWithOwner, .viewerPermission] | @tsv')" || fail "sem acesso ao destino $TARGET_REPO via gh; nenhum push foi feito"
    IFS=$'\t' read -r observed_repo permission <<< "$repo_info" || true
    [ -n "$observed_repo" ] && [ "$(printf '%s' "$observed_repo" | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$TARGET_REPO" | tr '[:upper:]' '[:lower:]')" ] || fail "gh resolveu um destino diferente de $TARGET_REPO; nenhum push foi feito"
    case "$permission" in
        WRITE|MAINTAIN|ADMIN) ;;
        *) fail "gh não tem permissão de escrita em $TARGET_REPO (viewerPermission=$permission); nenhum push foi feito" ;;
    esac
}

publish() {
    local push_command pr_command current_branch dirty remote_branch remote_base
    if [ "$AUTHORIZED" = no ]; then
        echo 'cancelled; no push or PR action created'
        return 0
    fi
    [ "$AUTHORIZED" = yes ] || fail "--authorized yes|no é obrigatório"
    [ -r "$BODY_FILE" ] || fail "corpo da PR indisponível; nenhum push foi feito"
    current_branch="$(git -C "$WORKTREE" symbolic-ref --short HEAD 2>/dev/null)" || fail "worktree não está em uma branch"
    [ "$current_branch" = "$BRANCH" ] || fail "worktree está em $current_branch, não em $BRANCH"
    dirty="$(git -C "$WORKTREE" status --porcelain=v1)"
    [ -z "$dirty" ] || fail "worktree tem alterações sem commit; nenhum push foi feito"
    push_command="git -C $(printf '%q' "$WORKTREE") push --atomic --force-with-lease=refs/heads/$(printf '%q' "$BRANCH"): -u origin $(printf '%q' "$BRANCH:refs/heads/$BRANCH")"
    pr_command="gh pr create --draft --repo $(printf '%q' "$TARGET_REPO") --base $(printf '%q' "$BASE") --head $(printf '%q' "$BRANCH") --title $(printf '%q' "$TITLE") --body-file $(printf '%q' "$BODY_FILE")"
    printf 'Push: %s\n' "$push_command"
    printf 'Draft PR: %s\n' "$pr_command"
    if [ "$EXECUTE" = true ]; then
        validate_origin
        remote_branch="$(git -C "$WORKTREE" ls-remote --refs origin "refs/heads/$BRANCH")" || fail "não foi possível consultar a branch remota; nenhum push foi feito"
        [ -z "$remote_branch" ] || fail "branch remota já existe; nenhum push foi feito"
        remote_base="$(git -C "$WORKTREE" ls-remote --refs origin "refs/heads/$BASE")" || fail "não foi possível consultar a base remota; nenhum push foi feito"
        [ -n "$remote_base" ] || fail "base remota não existe; nenhum push foi feito"
        preflight_github
        if ! git -C "$WORKTREE" push --atomic --force-with-lease="refs/heads/$BRANCH:" -u origin "$BRANCH:refs/heads/$BRANCH"; then
            fail "push atômico recusado; a branch remota pode ter surgido após a verificação e foi preservada"
        fi
        GH_HOST="$TARGET_HOST" gh pr create --draft --repo "$TARGET_REPO" --base "$BASE" --head "$BRANCH" --title "$TITLE" --body-file "$BODY_FILE"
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
if [ "$COMMAND" = discover ]; then
    load_source
    print_discovery
    exit 0
fi

load_plan
if [ "$COMMAND" = preview ]; then
    print_preview
elif [ "$COMMAND" = apply ]; then
    apply_files
fi
