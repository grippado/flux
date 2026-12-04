#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
L3_PR="$ROOT/plugins/flux/scripts/l3-pr.sh"
SKILL="$ROOT/plugins/flux/skills/equip/SKILL.md"
PREFLIGHT="$ROOT/plugins/flux/shared/preflight.md"
HELPER="$(cat "$L3_PR")"
TMP="$(mktemp -d)"
PASS=0
TOTAL=0
trap 'rm -rf "$TMP"' EXIT

ok() {
    PASS=$((PASS + 1))
    printf 'ok   - %s\n' "$1"
}

bad() {
    printf 'FAIL - %s (%s)\n' "$1" "$2" >&2
}

expect_true() {
    local label="$1"
    shift
    TOTAL=$((TOTAL + 1))
    if "$@"; then ok "$label"; else bad "$label" "$*"; return 1; fi
}

expect_has() {
    local label="$1" needle="$2" haystack="$3"
    TOTAL=$((TOTAL + 1))
    case "$haystack" in
        *"$needle"*) ok "$label" ;;
        *) bad "$label" "[$needle] ausente"; return 1 ;;
    esac
}

expect_not_has() {
    local label="$1" needle="$2" haystack="$3"
    TOTAL=$((TOTAL + 1))
    case "$haystack" in
        *"$needle"*) bad "$label" "[$needle] presente"; return 1 ;;
        *) ok "$label" ;;
    esac
}

init_repo() {
    local path="$1"
    mkdir -p "$path"
    git init -q -b main "$path"
    git -C "$path" config user.name "Flux L3 test"
    git -C "$path" config user.email "flux-l3-test@example.invalid"
}

commit_repo() {
    local path="$1" message="$2"
    git -C "$path" add -A
    git -C "$path" commit -q -m "$message"
}

write_agent() {
    local root="$1" path="$2" name="$3" tools="$4" description="$5" body="$6"
    mkdir -p "$(dirname "$root/$path")"
    {
        printf '%s\n' '---' "name: $name" "description: \"$description\""
        if [ "$tools" != none ]; then printf 'tools: %s\n' "$tools"; fi
        printf '%s\n' '---' "$body"
    } > "$root/$path"
}

write_agent_list() {
    local destination="$1"
    shift
    printf '%s\0' "$@" > "$destination"
}

expect_failure() {
    local label="$1"
    shift
    TOTAL=$((TOTAL + 1))
    if "$@" > "$TMP/expected-failure.out" 2>&1; then
        bad "$label" 'command unexpectedly succeeded'
        return 1
    else
        ok "$label"
    fi
}

STEP1="$(sed -n '/^## Step 1 —/,/^## Step 2 —/p' "$SKILL")"
STEP4E="$(sed -n '/^## Step 4e —/,/^## Step 5 —/p' "$SKILL")"
L3_ROUTE_LINE="$(printf '%s\n' "$STEP1" | grep -n -F 'inclusive sob' | cut -d: -f1)"
GENERIC_DRY_LINE="$(printf '%s\n' "$STEP1" | grep -n -F 'plano de equipagem (o que seria escrito' | cut -d: -f1)"
SELECTION_LINE="$(printf '%s\n' "$STEP4E" | grep -n -F 'Seleção read-only antes do Gate A' | cut -d: -f1)"
GATE_A_LINE="$(printf '%s\n' "$STEP4E" | grep -n -F '**Gate A: destino explícito**' | cut -d: -f1)"
expect_true 'equip has a specific --l3-pr route' test -n "$L3_ROUTE_LINE"
expect_true 'equip has a generic --dry route' test -n "$GENERIC_DRY_LINE"
expect_true 'equip routes --l3-pr before generic --dry return' test "$L3_ROUTE_LINE" -lt "$GENERIC_DRY_LINE"
expect_true 'read-only selection dispatch precedes Gate A' test "$SELECTION_LINE" -lt "$GATE_A_LINE"
expect_has 'Step 1 delegates L3 discovery and content classification in --l3-pr' 'descoberta, leitura e classificação do passo 1b são delegadas ao subagente read-only do Step 4e' "$STEP1"
expect_has 'equip --l3-pr does not read or classify agents inline' 'A main não lê nem classifica conteúdo de agents inline' "$STEP1"
expect_has 'equip --l3-pr --dry uses source-only discovery' 'scripts/l3-pr.sh" discover' "$STEP4E"
expect_has 'equip --l3-pr --dry avoids target, conflicts and diff' 'Não há destino, base, conflitos nem diff' "$STEP4E"
expect_has 'equip dry builds the approved list from the prior Task result' 'somente a partir de' "$STEP4E"
expect_has 'equip dry does not classify agents inline' 'classificação na main' "$STEP4E"
expect_has 'equip delegates the pre-gate source selection read-only' 'de exploração read-only' "$STEP4E"
expect_has 'equip uses the Codex native delegation adapter' 'shared/codex-compat.md' "$STEP4E"
expect_has 'selection task follows canonical review-agents discovery' 'review-agents.md` passo 1b' "$STEP4E"
expect_has 'selection result returns canonical membership separately' 'canonical_l3_members' "$STEP4E"
expect_has 'selection result returns only export-eligible paths' 'export_eligible_paths' "$STEP4E"
expect_has 'selection task reports exclusions and preview metadata' 'preview_metadata' "$STEP4E"
expect_has 'selection task cannot open gates or write' 'Não abre gate, não escreve em disco' "$STEP4E"
expect_has 'main does not reread or reclassify agent content' 'Ela não lê os arquivos para conferir ou refazer a classificação' "$STEP4E"
expect_has 'helper receives only the approved export selection' 'Somente essa seleção aprovada' "$STEP4E"
expect_has 'equip preserves canonical L3 membership before export filtering' 'um candidate pertence a L3 se satisfaz qualquer critério compartilhado' "$STEP4E"
expect_has 'equip applies a separate read-only export eligibility filter' 'somente o subconjunto L3 cuja intenção' "$STEP4E"
expect_has 'equip records why canonical L3 members are excluded from export' 'o motivo correspondente' "$STEP4E"
expect_has 'equip requires a declared tools allowlist for export' 'declare tools explicitamente' "$STEP4E"
expect_has 'equip export tool allowlist is closed to Read Grep and Glob' 'Read, Grep e Glob' "$(printf '%s\n' "$STEP4E" | tr -d '`')"
expect_has 'equip excludes missing tools as unsafe by default' 'omissão não significa read-only' "$STEP4E"
expect_has 'equip excludes unknown and MCP tools' 'ferramenta desconhecida, ferramenta MCP' "$STEP4E"
expect_has 'equip documents fail-closed symlink limitation' 'o helper não segue links simbólicos para esta proposta' "$STEP4E"
expect_has 'equip delegates gate validation and state to the shared GateSpec' 'cada gate usa a GateSpec de' "$(printf '%s\n' "$STEP4E" | tr -d '`')"
expect_has 'helper checks base tree symlink modes without snapshotting' "ls-tree -r -z \"\$BASE\" -- .claude/agents" "$HELPER"
expect_has 'helper checks the base .claude entry' "ls-tree -z \"\$BASE\" -- .claude" "$HELPER"
expect_has 'helper rejects Git symlink mode 120000' "[ \"\$mode\" = 120000 ]" "$HELPER"
expect_has 'helper scans checkout links without following them' "find \"\$agent_root\" -type l -print0" "$HELPER"
expect_has 'helper rejects symlink components in approved source paths' "assert_no_symlink_in_repo_path \"\$SOURCE_ROOT\" \"\$relative\" \"agent aprovado\"" "$HELPER"
expect_not_has 'helper does not snapshot or extract target base' "git_at \"\$TARGET_ROOT\" archive" "$HELPER"
BASE_CLAUDE_SYMLINK_LINE="$(printf '%s\n' "$HELPER" | grep -n -F "ls-tree -z \"\$BASE\" -- .claude" | head -n 1 | cut -d: -f1)"
BASE_AGENTS_SYMLINK_LINE="$(printf '%s\n' "$HELPER" | grep -n -F "ls-tree -r -z \"\$BASE\" -- .claude/agents" | head -n 1 | cut -d: -f1)"
expect_true 'helper checks .claude symlink before .claude/agents' test "$BASE_CLAUDE_SYMLINK_LINE" -lt "$BASE_AGENTS_SYMLINK_LINE"
expect_has 'equip hard-requires the Codex compatibility contract' 'file: shared/codex-compat.md' "$(sed -n '/^  hard:/,/^  soft:/p' "$SKILL")"
expect_has 'shared preflight defines missing local target checkout degradation' 'destino sem checkout local' "$(cat "$PREFLIGHT")"
expect_has 'shared preflight distinguishes missing gh executable' 'gh ausente' "$(cat "$PREFLIGHT")"
expect_has 'shared preflight distinguishes GitHub authentication failure' 'gh nao autenticado' "$(cat "$PREFLIGHT")"
expect_has 'shared preflight distinguishes inaccessible GitHub destination' 'destino GitHub inacessivel' "$(cat "$PREFLIGHT")"
expect_has 'shared preflight distinguishes missing GitHub write permission' 'sem permissao de escrita GitHub' "$(cat "$PREFLIGHT")"
expect_has 'equip reemits banner after target checkout failure' 'reemitir o banner completo com' "$(cat "$SKILL")"
expect_has 'equip marks missing target checkout as unresolved' 'destino: nao resolvido' "$(cat "$SKILL")"
expect_has 'equip reemits banner after GitHub preflight failure' 'reemitir o banner completo preservando os campos resolvidos' "$STEP4E"

SOURCE="$TMP/source"
TARGET="$TMP/target"
init_repo "$SOURCE"
init_repo "$TARGET"
write_agent "$SOURCE" '.claude/agents/review/architecture.md' 'architecture-review' 'Read, Grep' 'Read-only code review.' 'Architecture finding.'
write_agent "$SOURCE" '.claude/agents/repo-owner.md' 'repo-owner' 'Read, Grep' 'Read-only review orchestrator that dispatches review agents.' 'Owner body.'
write_agent "$SOURCE" '.claude/agents/analysis.md' 'code-inspector' none 'Read-only analysis of code changes.' 'Analysis body.'
write_agent "$SOURCE" '.claude/agents/review/unknown-tools.md' 'unknown-tool-reviewer' 'Read, Grep, mcp__docs__search' 'Read-only code review.' 'Unknown tool body.'
write_agent "$SOURCE" '.claude/agents/review/review-implementer.md' 'review-implementer' 'Read, Grep' 'Reviews code and implements requested fixes.' 'Mixed-intent body.'
write_agent "$SOURCE" '.claude/agents/implementation.md' 'implementation' 'Read, Write' 'Implement code changes.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/test-runner.md' 'test-runner' 'Read, Write' 'Run tests and edit fixtures.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/review/unsafe.md' 'unsafe-reviewer' 'Read, Edit' 'Review code and modify files.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/README.md' '' none 'not an agent' 'Suite index.'
write_agent "$SOURCE" '.claude/agents/untracked-reviewer.md' 'untracked-reviewer' 'Read, Grep' 'Read-only code review.' 'Untracked body.'
git -C "$SOURCE" add .claude/agents/review .claude/agents/repo-owner.md .claude/agents/analysis.md .claude/agents/implementation.md .claude/agents/test-runner.md .claude/agents/README.md
git -C "$SOURCE" commit -q -m 'source fixture'
git -C "$TARGET" commit --allow-empty -q -m 'target fixture'
SELECTED_SOURCE="$TMP/source-selected.z"
write_agent_list "$SELECTED_SOURCE" '.claude/agents/review/architecture.md' '.claude/agents/repo-owner.md'

DISCOVERY="$(bash "$L3_PR" discover --source-repo "$SOURCE" --source-slug origin --agent-list "$SELECTED_SOURCE")"
expect_has 'discovery only transforms the approved review agent paths' '.claude/agents/review/architecture.md -> .claude/agents/origin-l3/review/architecture.md' "$DISCOVERY"
expect_not_has 'mixed review and implementation intent is not approved' 'review-implementer.md' "$DISCOVERY"
expect_not_has 'discovery does not inspect a target' 'Target:' "$DISCOVERY"
expect_not_has 'discovery does not inspect a base' 'Base:' "$DISCOVERY"
expect_not_has 'discovery does not compare conflicts' 'Conflicts:' "$DISCOVERY"
expect_not_has 'discovery does not print a diff or plan hash' 'Full diff:' "$DISCOVERY"
expect_not_has 'discovery does not create a plan hash' 'Plan hash:' "$DISCOVERY"

SELECT_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE" --source-slug origin --agent-list "$SELECTED_SOURCE" --target-checkout "$TARGET" --target-repo example/target --base main --branch feat/l3-agents-origin)"
expect_has 'review path selected' '.claude/agents/review/architecture.md -> .claude/agents/origin-l3/review/architecture.md' "$SELECT_PREVIEW"
expect_has 'repo-owner review agent selected' '.claude/agents/repo-owner.md -> .claude/agents/origin-l3/repo-owner.md' "$SELECT_PREVIEW"
expect_not_has 'analysis agent without a tools allowlist is not approved' '.claude/agents/analysis.md ->' "$SELECT_PREVIEW"
expect_not_has 'agent with an unknown MCP tool is not approved' 'unknown-tools.md ->' "$SELECT_PREVIEW"
expect_not_has 'execution agent is absent from approved transformation paths' 'implementation.md ->' "$SELECT_PREVIEW"
expect_not_has 'test runner is absent from approved transformation paths' 'test-runner.md ->' "$SELECT_PREVIEW"
expect_not_has 'write-capable reviewer is absent from approved transformation paths' 'review/unsafe.md ->' "$SELECT_PREVIEW"
expect_not_has 'untracked candidate is absent from approved transformation paths' 'untracked-reviewer.md ->' "$SELECT_PREVIEW"
expect_not_has 'README never becomes an approved agent path' 'README.md ->' "$SELECT_PREVIEW"

SOURCE2="$TMP/source2"
TARGET2="$TMP/target2"
init_repo "$SOURCE2"
init_repo "$TARGET2"
write_agent "$SOURCE2" '.claude/agents/review/existing.md' 'existing-reviewer' 'Read, Grep' 'Read-only code review.' 'Conflicting path content.'
write_agent "$SOURCE2" '.claude/agents/review/new.md' 'new-reviewer' 'Read, Grep' 'Read-only code review.' 'Conflicting name content.'
write_agent "$SOURCE2" '.claude/agents/review/valid.md' 'valid-reviewer' 'Read, Grep' 'Read-only code review.' 'Complete first body line.
Complete second body line.'
write_agent "$SOURCE2" '.claude/agents/repo-owner.md' 'dumps-repo-owner' 'Read, Grep' 'Read-only code review.' 'Slug prefix regression body.'
mkdir -p "$SOURCE2/.claude/agents/review"
cat > "$SOURCE2/.claude/agents/review/single-quoted.md" <<'EOF'
---
name: 'architecture-review'
description: "Single quoted name fixture."
tools: Read, Grep
---
Single quoted scalar body.
EOF
cat > "$SOURCE2/.claude/agents/review/double-quoted.md" <<'EOF'
---
name: "double-architecture-review"
description: "Double quoted name fixture."
tools: Read, Grep
---
Double quoted scalar body.
EOF
cat > "$SOURCE2/.claude/agents/review/commented-name.md" <<'EOF'
---
name: reviewer # comentário que deve permanecer
description: "Inline comment preservation fixture."
tools: Read, Grep
---
Plain scalar with an inline YAML comment.
EOF
cat > "$SOURCE2/.claude/agents/review/unsupported-escape.md" <<'EOF'
---
name: "\u0061rchitecture-review"
description: "Unsupported YAML escape fixture."
tools: Read, Grep
---
The valid YAML escape is intentionally outside the helper's supported name scalar subset.
EOF
cat > "$SOURCE2/.claude/agents/review/duplicate-name.md" <<'EOF'
---
name: first-reviewer
'name': 'second-reviewer'
"name": "third-reviewer"
description: "Duplicate key fixture."
tools: Read, Grep
---
Duplicate name keys must never produce a preview.
EOF
cat > "$SOURCE2/.claude/agents/review/flow-sequence-name.md" <<'EOF'
---
name: [reviewer]
description: "Flow sequence name fixture."
tools: Read, Grep
---
Flow collections are unsupported as agent identities.
EOF
cat > "$SOURCE2/.claude/agents/review/flow-mapping-name.md" <<'EOF'
---
name: {id: reviewer}
description: "Flow mapping name fixture."
tools: Read, Grep
---
Flow collections are unsupported as agent identities.
EOF
commit_repo "$SOURCE2" 'source fixture'
SELECTED_SOURCE2="$TMP/source2-selected.z"
write_agent_list "$SELECTED_SOURCE2" '.claude/agents/review/existing.md' '.claude/agents/review/new.md' '.claude/agents/review/valid.md' '.claude/agents/repo-owner.md' '.claude/agents/review/single-quoted.md' '.claude/agents/review/double-quoted.md' '.claude/agents/review/commented-name.md'

SOURCE_SYMLINK="$TMP/source-symlink"
init_repo "$SOURCE_SYMLINK"
write_agent "$SOURCE_SYMLINK" '.claude/agents/review/real.md' 'real-reviewer' 'Read, Grep' 'Read-only code review.' 'Regular source target.'
ln -s real.md "$SOURCE_SYMLINK/.claude/agents/review/approved-link.md"
commit_repo "$SOURCE_SYMLINK" 'source symlink fixture'
SOURCE_SYMLINK_LIST="$TMP/source-symlink-list.z"
write_agent_list "$SOURCE_SYMLINK_LIST" '.claude/agents/review/approved-link.md'
expect_failure 'approved source agent symlink is rejected before discovery output' bash "$L3_PR" discover --source-repo "$SOURCE_SYMLINK" --source-slug origin --agent-list "$SOURCE_SYMLINK_LIST"
expect_has 'approved source symlink path is reported' 'agent aprovado usa symlink, não suportado para esta proposta: .claude/agents/review/approved-link.md' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'approved source symlink emits no paths' 'Paths:' "$(cat "$TMP/expected-failure.out")"

write_agent "$TARGET2" '.claude/agents/origin-l3/review/existing.md' 'other-agent' 'Read, Grep' 'Read-only code review.' 'Existing path must remain unchanged.'
write_agent "$TARGET2" '.claude/agents/elsewhere.md' 'origin-new-reviewer' 'Read, Grep' 'Read-only code review.' 'Existing name must remain unchanged.'
commit_repo "$TARGET2" 'target fixture'
BARE_TARGET="$TMP/target-remote.git"
git init --bare -q "$BARE_TARGET"
git --git-dir="$BARE_TARGET" symbolic-ref HEAD refs/heads/main
SSH_WRAPPER="$TMP/test-ssh"
EVENTS="$TMP/publish-events"
cat > "$SSH_WRAPPER" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    *git-upload-pack*) exec git-upload-pack "$L3_BARE_TARGET" ;;
    *git-receive-pack*)
        printf 'push\n' >> "$L3_EVENTS"
        if [ -n "${L3_SEED_BRANCH:-}" ]; then
            git --git-dir="$L3_BARE_TARGET" update-ref "refs/heads/$L3_SEED_BRANCH" "$L3_SEED_COMMIT"
        fi
        exec git-receive-pack "$L3_BARE_TARGET"
        ;;
esac
exit 1
EOF
chmod +x "$SSH_WRAPPER"
git -C "$TARGET2" remote add origin git@github.com:example/target.git
L3_BARE_TARGET="$BARE_TARGET" L3_EVENTS="$EVENTS" GIT_SSH_COMMAND="$SSH_WRAPPER" git -C "$TARGET2" push -q -u origin main

PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-origin)"
expect_has 'preview names the explicit target' 'Target: example/target' "$PREVIEW"
expect_has 'preview names the selected base' 'Base: main (' "$PREVIEW"
expect_has 'preview names the proposed branch' 'Branch: feat/l3-agents-origin' "$PREVIEW"
expect_has 'path conflict is shown before writing' 'path já existe na base' "$PREVIEW"
expect_has 'name conflict is shown before writing' 'name: já existe na base' "$PREVIEW"
expect_has 'full diff includes first body line' '+Complete first body line.' "$PREVIEW"
expect_has 'full diff includes second body line' '+Complete second body line.' "$PREVIEW"
expect_has 'valid path is proposed' '.claude/agents/review/valid.md -> .claude/agents/origin-l3/review/valid.md' "$PREVIEW"
expect_has 'single quoted name keeps its YAML semantic value in the preview diff' '+name: origin-architecture-review' "$PREVIEW"
expect_has 'single quoted name path is proposed' '.claude/agents/review/single-quoted.md -> .claude/agents/origin-l3/review/single-quoted.md' "$PREVIEW"
expect_has 'double quoted name keeps its YAML semantic value in the preview diff' '+name: origin-double-architecture-review' "$PREVIEW"
expect_has 'plain scalar inline comment is preserved in the preview diff' '+name: origin-reviewer # comentário que deve permanecer' "$PREVIEW"
expect_has 'plain scalar names remain supported in the preview diff' '+name: origin-valid-reviewer' "$PREVIEW"
expect_not_has 'conflicting file is absent from proposed diff' '+Conflicting path content.' "$PREVIEW"
PLAN_HASH="$(printf '%s\n' "$PREVIEW" | sed -n 's/^Plan hash: //p')"
expect_true 'preview emits a plan hash' test -n "$PLAN_HASH"

UNSUPPORTED_LIST="$TMP/unsupported-name.z"
write_agent_list "$UNSUPPORTED_LIST" '.claude/agents/review/unsupported-escape.md'
expect_failure 'unsupported but valid YAML name escape is rejected before preview' bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$UNSUPPORTED_LIST" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-unsupported
expect_has 'unsupported name error explains the rejected scalar' 'scalar YAML de name inválido ou não suportado' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'unsupported name rejection prints no target preview' 'Target:' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'unsupported name rejection prints no diff' 'Full diff:' "$(cat "$TMP/expected-failure.out")"

DUPLICATE_LIST="$TMP/duplicate-name.z"
write_agent_list "$DUPLICATE_LIST" '.claude/agents/review/duplicate-name.md'
expect_failure 'plain and quoted duplicate name keys are rejected before preview' bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$DUPLICATE_LIST" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-duplicate-name
expect_has 'duplicate name error is explicit' 'frontmatter contém múltiplas chaves name' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'duplicate name rejection prints no target preview' 'Target:' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'duplicate name rejection prints no diff' 'Full diff:' "$(cat "$TMP/expected-failure.out")"

FLOW_SEQUENCE_LIST="$TMP/flow-sequence-name.z"
write_agent_list "$FLOW_SEQUENCE_LIST" '.claude/agents/review/flow-sequence-name.md'
expect_failure 'flow sequence name is rejected before preview' bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$FLOW_SEQUENCE_LIST" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-flow-sequence
expect_has 'flow sequence rejection explains unsupported YAML name' 'scalar YAML de name inválido ou não suportado' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'flow sequence rejection prints no target' 'Target:' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'flow sequence rejection prints no diff' 'Full diff:' "$(cat "$TMP/expected-failure.out")"

FLOW_MAPPING_LIST="$TMP/flow-mapping-name.z"
write_agent_list "$FLOW_MAPPING_LIST" '.claude/agents/review/flow-mapping-name.md'
expect_failure 'flow mapping name is rejected before preview' bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$FLOW_MAPPING_LIST" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-flow-mapping
expect_has 'flow mapping rejection explains unsupported YAML name' 'scalar YAML de name inválido ou não suportado' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'flow mapping rejection prints no target' 'Target:' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'flow mapping rejection prints no diff' 'Full diff:' "$(cat "$TMP/expected-failure.out")"

DUMP_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug dumps --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-dumps)"
expect_has 'existing slug prefix is not duplicated' 'name: dumps-repo-owner' "$DUMP_PREVIEW"
expect_has 'slug-prefixed path is stable' '.claude/agents/dumps-l3/repo-owner.md' "$DUMP_PREVIEW"
expect_not_has 'double slug is not generated' 'name: dumps-dumps-repo-owner' "$DUMP_PREVIEW"

ESCAPE_BRANCH='feat/l3-agents-escape-test'
ESCAPE_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$ESCAPE_BRANCH")"
ESCAPE_PLAN_HASH="$(printf '%s\n' "$ESCAPE_PREVIEW" | sed -n 's/^Plan hash: //p')"
ESCAPE_WORKTREE="$TARGET2/.worktrees/$ESCAPE_BRANCH"
ESCAPE_OUTSIDE="$TMP/outside-worktree"
ESCAPE_GIT_BIN="$TMP/escape-bin"
mkdir -p "$ESCAPE_OUTSIDE" "$ESCAPE_GIT_BIN"
REAL_GIT="$(command -v git)"
cat > "$ESCAPE_GIT_BIN/git" <<'EOF'
#!/usr/bin/env bash
"$L3_REAL_GIT" "$@"
status=$?
if [ "$status" -eq 0 ] && [ "${1:-}" = -C ] && [ "${3:-}" = worktree ] && [ "${4:-}" = add ] && [ "${6:-}" = "$L3_ESCAPE_BRANCH" ]; then
    worktree="${7:-}"
    rm -rf "$worktree/.claude/agents/origin-l3/review"
    mkdir -p "$worktree/.claude/agents/origin-l3"
    ln -s "$L3_ESCAPE_ROOT" "$worktree/.claude/agents/origin-l3/review"
fi
exit "$status"
EOF
chmod +x "$ESCAPE_GIT_BIN/git"
expect_failure 'apply rejects a symlink injected into the worktree before writing' env L3_REAL_GIT="$REAL_GIT" L3_ESCAPE_BRANCH="$ESCAPE_BRANCH" L3_ESCAPE_ROOT="$ESCAPE_OUTSIDE" PATH="$ESCAPE_GIT_BIN:$PATH" bash "$L3_PR" apply --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$ESCAPE_BRANCH" --plan-hash "$ESCAPE_PLAN_HASH" --authorized yes
expect_has 'worktree escape is reported as unsafe' 'destino inseguro após criar a worktree' "$(cat "$TMP/expected-failure.out")"
expect_true 'worktree escape leaves no generated file outside the target' test -z "$(find "$ESCAPE_OUTSIDE" -type f -print -quit)"
expect_true 'worktree escape cleanup removes the temporary worktree' test ! -e "$ESCAPE_WORKTREE"
expect_true 'worktree escape cleanup removes the temporary branch' test -z "$(git -C "$TARGET2" branch --list "$ESCAPE_BRANCH")"

BRANCH='feat/l3-agents-origin'
WORKTREE="$(git -C "$TARGET2" rev-parse --show-toplevel)/.worktrees/$BRANCH"
TARGET_HEAD="$(git -C "$TARGET2" rev-parse HEAD)"
CANCEL="$(bash "$L3_PR" apply --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$BRANCH" --plan-hash "$PLAN_HASH" --authorized no)"
expect_has 'cancel is explicit' 'cancelled; no branch, worktree, file or remote action created' "$CANCEL"
expect_true 'cancel creates no worktree' test ! -e "$WORKTREE"
expect_true 'cancel creates no local branch' test -z "$(git -C "$TARGET2" branch --list "$BRANCH")"
expect_true 'cancel leaves target HEAD unchanged' test "$TARGET_HEAD" = "$(git -C "$TARGET2" rev-parse HEAD)"
expect_true 'cancel leaves no generated target path' test ! -e "$TARGET2/.claude/agents/origin-l3/review/valid.md"

APPLY="$(bash "$L3_PR" apply --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$BRANCH" --plan-hash "$PLAN_HASH" --authorized yes)"
GENERATED="$WORKTREE/.claude/agents/origin-l3/review/valid.md"
SINGLE_GENERATED="$WORKTREE/.claude/agents/origin-l3/review/single-quoted.md"
DOUBLE_GENERATED="$WORKTREE/.claude/agents/origin-l3/review/double-quoted.md"
COMMENTED_GENERATED="$WORKTREE/.claude/agents/origin-l3/review/commented-name.md"
expect_has 'approved apply creates the isolated worktree' "worktree: $WORKTREE" "$APPLY"
expect_true 'new branch starts at the confirmed base' test "$(git -C "$WORKTREE" rev-parse HEAD)" = "$TARGET_HEAD"
expect_true 'generated body is complete in the worktree' grep -qF 'Complete second body line.' "$GENERATED"
expect_true 'single quoted name is serialized with the correct semantic value' grep -Fxq 'name: origin-architecture-review' "$SINGLE_GENERATED"
expect_true 'double quoted name is serialized with the correct semantic value' grep -Fxq 'name: origin-double-architecture-review' "$DOUBLE_GENERATED"
expect_true 'plain scalar comment suffix is preserved in generated output' grep -Fxq 'name: origin-reviewer # comentário que deve permanecer' "$COMMENTED_GENERATED"
expect_true 'conflicting target file is preserved' grep -qF 'Existing path must remain unchanged.' "$WORKTREE/.claude/agents/origin-l3/review/existing.md"
expect_true 'generated files do not enter the target checkout' test ! -e "$TARGET2/.claude/agents/origin-l3/review/valid.md"
git -C "$WORKTREE" add -- .claude/agents/origin-l3/review/valid.md .claude/agents/origin-l3/review/single-quoted.md .claude/agents/origin-l3/review/double-quoted.md .claude/agents/origin-l3/review/commented-name.md .claude/agents/origin-l3/repo-owner.md
git -C "$WORKTREE" commit -q -m 'Add generated L3 review agent'
PROPOSED_COMMIT="$(git -C "$WORKTREE" rev-parse HEAD)"
expect_true 'generated commit is based directly on the selected base' test "$(git -C "$WORKTREE" rev-parse HEAD^)" = "$TARGET_HEAD"

MOCK_BIN="$TMP/mock-bin"
CALLS="$TMP/remote-calls"
mkdir -p "$MOCK_BIN"
cat > "$MOCK_BIN/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
    'auth status')
        printf 'auth\n' >> "$L3_EVENTS"
        [ "${L3_GH_FAIL:-}" != auth ]
        ;;
    'repo view')
        printf 'repo\n' >> "$L3_EVENTS"
        [ "${L3_GH_FAIL:-}" != repo ] || exit 1
        if [ "${L3_GH_FAIL:-}" = permission ]; then
            printf 'example/target\tREAD\n'
        else
            printf 'example/target\tWRITE\n'
        fi
        ;;
    'pr create')
        printf 'pr\n' >> "$L3_EVENTS"
        printf 'gh' >> "$L3_CALLS"
        printf ' <%s>' "$@" >> "$L3_CALLS"
        printf '\n' >> "$L3_CALLS"
        ;;
    *) exit 2 ;;
esac
EOF
chmod +x "$MOCK_BIN/gh"
: > "$CALLS"
: > "$EVENTS"
printf '%s\n' 'Proposed PR body.' > "$TMP/body.md"
L3_CALLS="$CALLS" L3_EVENTS="$EVENTS" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$WORKTREE" --target-repo example/target --base main --branch "$BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized no --execute > "$TMP/cancel-publish.txt"
expect_true 'publication cancel triggers no remote commands' test ! -s "$CALLS"
if ! L3_CALLS="$CALLS" L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$WORKTREE" --target-repo example/target --base main --branch "$BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute > "$TMP/publish.txt" 2>&1; then
    cat "$TMP/publish.txt" >&2
    exit 1
fi
expect_true 'publication pushes the proposed branch to the isolated target remote' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$BRANCH")" = "$PROPOSED_COMMIT"
expect_true 'pushed commit retains the selected base as its parent' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$BRANCH^")" = "$TARGET_HEAD"
REMOTE_CONTENT="$(git --git-dir="$BARE_TARGET" show "refs/heads/$BRANCH:.claude/agents/origin-l3/review/valid.md")"
expect_has 'pushed destination contains the complete generated content' 'Complete second body line.' "$REMOTE_CONTENT"
REMOTE_SINGLE_CONTENT="$(git --git-dir="$BARE_TARGET" show "refs/heads/$BRANCH:.claude/agents/origin-l3/review/single-quoted.md")"
expect_has 'published single quoted name retains the correct final name' 'name: origin-architecture-review' "$REMOTE_SINGLE_CONTENT"
REMOTE_DOUBLE_CONTENT="$(git --git-dir="$BARE_TARGET" show "refs/heads/$BRANCH:.claude/agents/origin-l3/review/double-quoted.md")"
expect_has 'published double quoted name retains the correct final name' 'name: origin-double-architecture-review' "$REMOTE_DOUBLE_CONTENT"
REMOTE_COMMENTED_CONTENT="$(git --git-dir="$BARE_TARGET" show "refs/heads/$BRANCH:.claude/agents/origin-l3/review/commented-name.md")"
expect_has 'published plain scalar comment suffix remains intact' 'name: origin-reviewer # comentário que deve permanecer' "$REMOTE_COMMENTED_CONTENT"
expect_true 'GitHub auth and target access are checked before push and draft creation' test "$(tr '\n' ' ' < "$EVENTS")" = 'auth repo push pr '
expect_has 'mock PR uses draft mode' 'gh <pr> <create> <--draft>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit repo' '<--repo> <example/target>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit base' '<--base> <main>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit head' '<--head> <feat/l3-agents-origin>' "$(cat "$CALLS")"
expect_has 'mock PR uses the proposed title' '<--title> <Review agents from origin>' "$(cat "$CALLS")"
expect_has 'mock PR uses the reviewed body file' "<--body-file> <$TMP/body.md>" "$(cat "$CALLS")"

RACE_BRANCH='feat/l3-agents-existing'
RACE_WORKTREE="$TMP/race-worktree"
git --git-dir="$BARE_TARGET" update-ref "refs/heads/$RACE_BRANCH" "$TARGET_HEAD"
git -C "$TARGET2" worktree add --detach -q "$RACE_WORKTREE" "$PROPOSED_COMMIT"
git -C "$RACE_WORKTREE" checkout -qb "$RACE_BRANCH"
: > "$EVENTS"
: > "$CALLS"
expect_failure 'unfetched preexisting remote branch blocks publish' env L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$RACE_WORKTREE" --target-repo example/target --base main --branch "$RACE_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'preexisting ref is reported' 'branch remota já existe' "$(cat "$TMP/expected-failure.out")"
expect_true 'preexisting remote ref is preserved' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$RACE_BRANCH")" = "$TARGET_HEAD"
expect_true 'preexisting ref stops before auth, push and PR' test ! -s "$EVENTS"
expect_true 'preexisting remote ref remains unfetched locally' test -z "$(git -C "$TARGET2" show-ref --hash --verify "refs/remotes/origin/$RACE_BRANCH" 2>/dev/null || true)"

MISMATCH_BRANCH='feat/l3-agents-mismatch'
: > "$EVENTS"
expect_failure 'origin destination mismatch blocks publish' env L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$WORKTREE" --target-repo other/target --base main --branch "$BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'origin mismatch is explicit' 'destino aprovado é other/target' "$(cat "$TMP/expected-failure.out")"
expect_true 'mismatched origin never pushes or queries GitHub' test ! -s "$EVENTS"
expect_true 'mismatched destination has no remote branch' test -z "$(git --git-dir="$BARE_TARGET" show-ref --hash --verify "refs/heads/$MISMATCH_BRANCH" 2>/dev/null || true)"

PUSH_MISMATCH_BRANCH='feat/l3-agents-push-mismatch'
PUSH_MISMATCH_WORKTREE="$TMP/push-mismatch-worktree"
git -C "$TARGET2" config extensions.worktreeConfig true
git -C "$TARGET2" worktree add --detach -q "$PUSH_MISMATCH_WORKTREE" "$PROPOSED_COMMIT"
git -C "$PUSH_MISMATCH_WORKTREE" checkout -qb "$PUSH_MISMATCH_BRANCH"
git -C "$PUSH_MISMATCH_WORKTREE" config --worktree remote.origin.pushurl git@github.com:attacker/wrong.git
: > "$EVENTS"
expect_failure 'mismatched origin push URL blocks publish' env L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$PUSH_MISMATCH_WORKTREE" --target-repo example/target --base main --branch "$PUSH_MISMATCH_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'push URL mismatch is explicit' 'push do origin aponta para attacker/wrong' "$(cat "$TMP/expected-failure.out")"
expect_true 'mismatched push URL never reaches GitHub or push' test ! -s "$EVENTS"

: > "$EVENTS"
NO_GH_BRANCH='feat/l3-agents-no-gh'
NO_GH_WORKTREE="$TMP/no-gh-worktree"
git -C "$TARGET2" worktree add --detach -q "$NO_GH_WORKTREE" "$PROPOSED_COMMIT"
git -C "$NO_GH_WORKTREE" checkout -qb "$NO_GH_BRANCH"
expect_failure 'missing gh blocks publish before push' env L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="/usr/bin:/bin" /bin/bash "$L3_PR" publish --worktree "$NO_GH_WORKTREE" --target-repo example/target --base main --branch "$NO_GH_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'missing gh states that no push was made' 'gh CLI não está instalado; nenhum push foi feito' "$(cat "$TMP/expected-failure.out")"
expect_true 'missing gh leaves the destination unchanged' test "$(tr '\n' ' ' < "$EVENTS")" = ''

NO_AUTH_BRANCH='feat/l3-agents-no-auth'
NO_AUTH_WORKTREE="$TMP/no-auth-worktree"
git -C "$TARGET2" worktree add --detach -q "$NO_AUTH_WORKTREE" "$PROPOSED_COMMIT"
git -C "$NO_AUTH_WORKTREE" checkout -qb "$NO_AUTH_BRANCH"
: > "$EVENTS"
expect_failure 'missing GitHub auth blocks publish before push' env L3_GH_FAIL=auth L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$NO_AUTH_WORKTREE" --target-repo example/target --base main --branch "$NO_AUTH_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'auth failure states that no push was made' 'gh não está autenticado em github.com; nenhum push foi feito' "$(cat "$TMP/expected-failure.out")"
expect_true 'auth failure stops before repo access and push' test "$(tr '\n' ' ' < "$EVENTS")" = 'auth '

: > "$EVENTS"
NO_ACCESS_BRANCH='feat/l3-agents-no-access'
NO_ACCESS_WORKTREE="$TMP/no-access-worktree"
git -C "$TARGET2" worktree add --detach -q "$NO_ACCESS_WORKTREE" "$PROPOSED_COMMIT"
git -C "$NO_ACCESS_WORKTREE" checkout -qb "$NO_ACCESS_BRANCH"
expect_failure 'GitHub destination access failure blocks publish before push' env L3_GH_FAIL=repo L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$NO_ACCESS_WORKTREE" --target-repo example/target --base main --branch "$NO_ACCESS_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'access failure states that no push was made' 'sem acesso ao destino example/target via gh; nenhum push foi feito' "$(cat "$TMP/expected-failure.out")"
expect_true 'destination access failure leaves the remote unchanged' test "$(tr '\n' ' ' < "$EVENTS")" = 'auth repo '

NO_WRITE_BRANCH='feat/l3-agents-no-write'
NO_WRITE_WORKTREE="$TMP/no-write-worktree"
git -C "$TARGET2" worktree add --detach -q "$NO_WRITE_WORKTREE" "$PROPOSED_COMMIT"
git -C "$NO_WRITE_WORKTREE" checkout -qb "$NO_WRITE_BRANCH"
: > "$EVENTS"
expect_failure 'GitHub read-only permission blocks publish before push' env L3_GH_FAIL=permission L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$NO_WRITE_WORKTREE" --target-repo example/target --base main --branch "$NO_WRITE_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'read-only permission is reported' 'viewerPermission=READ' "$(cat "$TMP/expected-failure.out")"
expect_true 'read-only permission stops before push' test "$(tr '\n' ' ' < "$EVENTS")" = 'auth repo '

ATOMIC_BRANCH='feat/l3-agents-raced'
ATOMIC_WORKTREE="$TMP/atomic-worktree"
git -C "$TARGET2" worktree add --detach -q "$ATOMIC_WORKTREE" "$PROPOSED_COMMIT"
git -C "$ATOMIC_WORKTREE" checkout -qb "$ATOMIC_BRANCH"
: > "$EVENTS"
expect_failure 'atomic create rejects a branch appearing after preflight' env L3_SEED_BRANCH="$ATOMIC_BRANCH" L3_SEED_COMMIT="$TARGET_HEAD" L3_EVENTS="$EVENTS" L3_BARE_TARGET="$BARE_TARGET" GIT_SSH_COMMAND="$SSH_WRAPPER" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$ATOMIC_WORKTREE" --target-repo example/target --base main --branch "$ATOMIC_BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute
expect_has 'atomic push race is reported' 'push atômico recusado' "$(cat "$TMP/expected-failure.out")"
expect_true 'branch created in race is preserved' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$ATOMIC_BRANCH")" = "$TARGET_HEAD"
expect_true 'PR is not attempted after atomic push rejection' test "$(tr '\n' ' ' < "$EVENTS")" = 'auth repo push '

TARGET3="$TMP/target3"
init_repo "$TARGET3"
git -C "$TARGET3" commit --allow-empty -q -m 'target fixture'
write_agent "$TARGET3" '.claude/agents/local-only.md' 'origin-valid-reviewer' 'Read, Grep' 'Read-only code review.' 'Untracked target agent.'
UNTRACKED_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET3" --target-repo example/target --base main --branch feat/l3-agents-untracked)"
expect_has 'preview treats untracked target names as conflicts' 'name: já existe na árvore local do destino' "$UNTRACKED_PREVIEW"
expect_not_has 'untracked target conflict is absent from diff' '+Untracked target agent.' "$UNTRACKED_PREVIEW"
CHECKOUT_SYMLINK_OUTSIDE="$TMP/checkout-symlink-outside"
mkdir -p "$CHECKOUT_SYMLINK_OUTSIDE"
printf '%s\n' 'outside checkout sentinel' > "$CHECKOUT_SYMLINK_OUTSIDE/outside.md"
ln -s "$CHECKOUT_SYMLINK_OUTSIDE/outside.md" "$TARGET3/.claude/agents/unsafe-checkout-link.md"
expect_failure 'preview fails closed on checkout symlink escaping the repo' bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$TARGET3" --target-repo example/target --base main --branch feat/l3-agents-checkout-escape
expect_has 'checkout symlink escape is explicit' 'checkout contém symlink não suportado em .claude/agents: .claude/agents/unsafe-checkout-link.md' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'checkout symlink escape emits no target preview' 'Target:' "$(cat "$TMP/expected-failure.out")"
expect_not_has 'checkout symlink escape emits no diff' 'Full diff:' "$(cat "$TMP/expected-failure.out")"
rm "$TARGET3/.claude/agents/unsafe-checkout-link.md"

assert_symlink_preview_rejected() {
    local label="$1" target="$2" branch="$3" expected="$4"
    expect_failure "$label" bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --agent-list "$SELECTED_SOURCE2" --target-checkout "$target" --target-repo example/target --base main --branch "$branch"
    expect_has "$label identifies the symlink path" "$expected" "$(cat "$TMP/expected-failure.out")"
    expect_not_has "$label emits no target preview" 'Target:' "$(cat "$TMP/expected-failure.out")"
    expect_not_has "$label emits no diff" 'Full diff:' "$(cat "$TMP/expected-failure.out")"
}

TARGET_BASE_FILE_SYMLINK="$TMP/target-base-file-symlink"
init_repo "$TARGET_BASE_FILE_SYMLINK"
mkdir -p "$TARGET_BASE_FILE_SYMLINK/.claude/agents"
printf '%s\n' 'regular base file' > "$TARGET_BASE_FILE_SYMLINK/.claude/agents/real.md"
ln -s real.md "$TARGET_BASE_FILE_SYMLINK/.claude/agents/linked.md"
commit_repo "$TARGET_BASE_FILE_SYMLINK" 'target base file symlink fixture'
assert_symlink_preview_rejected 'base symlinked file blocks preview' "$TARGET_BASE_FILE_SYMLINK" feat/base-file-symlink 'base contém symlink não suportado em .claude/agents: .claude/agents/linked.md'

TARGET_BASE_DIR_SYMLINK="$TMP/target-base-dir-symlink"
init_repo "$TARGET_BASE_DIR_SYMLINK"
mkdir -p "$TARGET_BASE_DIR_SYMLINK/.claude/agents/real-dir"
printf '%s\n' 'regular nested base file' > "$TARGET_BASE_DIR_SYMLINK/.claude/agents/real-dir/agent.md"
ln -s real-dir "$TARGET_BASE_DIR_SYMLINK/.claude/agents/linked-dir"
commit_repo "$TARGET_BASE_DIR_SYMLINK" 'target base directory symlink fixture'
assert_symlink_preview_rejected 'base symlinked directory blocks preview' "$TARGET_BASE_DIR_SYMLINK" feat/base-dir-symlink 'base contém symlink não suportado em .claude/agents: .claude/agents/linked-dir'

TARGET_BASE_ROOT_SYMLINK="$TMP/target-base-root-symlink"
init_repo "$TARGET_BASE_ROOT_SYMLINK"
mkdir -p "$TARGET_BASE_ROOT_SYMLINK/.claude" "$TARGET_BASE_ROOT_SYMLINK/agent-store"
printf '%s\n' 'root link target' > "$TARGET_BASE_ROOT_SYMLINK/agent-store/agent.md"
ln -s ../agent-store "$TARGET_BASE_ROOT_SYMLINK/.claude/agents"
commit_repo "$TARGET_BASE_ROOT_SYMLINK" 'target base root symlink fixture'
assert_symlink_preview_rejected 'base agents root symlink blocks preview' "$TARGET_BASE_ROOT_SYMLINK" feat/base-root-symlink 'base contém symlink não suportado em .claude/agents: .claude/agents'

TARGET_BASE_CLAUDE_SYMLINK="$TMP/target-base-claude-symlink"
init_repo "$TARGET_BASE_CLAUDE_SYMLINK"
mkdir -p "$TARGET_BASE_CLAUDE_SYMLINK/claude-store/agents"
printf '%s\n' 'ancestor symlink target' > "$TARGET_BASE_CLAUDE_SYMLINK/claude-store/agents/agent.md"
ln -s claude-store "$TARGET_BASE_CLAUDE_SYMLINK/.claude"
commit_repo "$TARGET_BASE_CLAUDE_SYMLINK" 'target base .claude ancestor symlink fixture'
assert_symlink_preview_rejected 'base .claude ancestor symlink blocks preview' "$TARGET_BASE_CLAUDE_SYMLINK" feat/base-claude-symlink 'base contém symlink não suportado no ancestral de agents: .claude'

TARGET_CHECKOUT_FILE_SYMLINK="$TMP/target-checkout-file-symlink"
init_repo "$TARGET_CHECKOUT_FILE_SYMLINK"
write_agent "$TARGET_CHECKOUT_FILE_SYMLINK" '.claude/agents/real.md' 'real-reviewer' 'Read, Grep' 'Read-only code review.' 'Regular checkout target.'
commit_repo "$TARGET_CHECKOUT_FILE_SYMLINK" 'target checkout file symlink base'
ln -s real.md "$TARGET_CHECKOUT_FILE_SYMLINK/.claude/agents/linked.md"
assert_symlink_preview_rejected 'checkout symlinked file blocks preview' "$TARGET_CHECKOUT_FILE_SYMLINK" feat/checkout-file-symlink 'checkout contém symlink não suportado em .claude/agents: .claude/agents/linked.md'

TARGET_CHECKOUT_DIR_SYMLINK="$TMP/target-checkout-dir-symlink"
init_repo "$TARGET_CHECKOUT_DIR_SYMLINK"
write_agent "$TARGET_CHECKOUT_DIR_SYMLINK" '.claude/agents/real-dir/agent.md' 'real-reviewer' 'Read, Grep' 'Read-only code review.' 'Regular checkout directory target.'
commit_repo "$TARGET_CHECKOUT_DIR_SYMLINK" 'target checkout directory symlink base'
ln -s real-dir "$TARGET_CHECKOUT_DIR_SYMLINK/.claude/agents/linked-dir"
assert_symlink_preview_rejected 'checkout symlinked directory blocks preview' "$TARGET_CHECKOUT_DIR_SYMLINK" feat/checkout-dir-symlink 'checkout contém symlink não suportado em .claude/agents: .claude/agents/linked-dir'

if [ "$PASS" -ne "$TOTAL" ]; then
    echo "test-l3-pr: $PASS/$TOTAL" >&2
    exit 1
fi
echo "test-l3-pr: $PASS/$TOTAL"
