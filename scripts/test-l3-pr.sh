#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
L3_PR="$ROOT/plugins/flux/scripts/l3-pr.sh"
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

SOURCE="$TMP/source"
TARGET="$TMP/target"
init_repo "$SOURCE"
init_repo "$TARGET"
write_agent "$SOURCE" '.claude/agents/review/architecture.md' 'architecture-review' 'Read, Grep' 'Read-only code review.' 'Architecture finding.'
write_agent "$SOURCE" '.claude/agents/repo-owner.md' 'repo-owner' 'Read, Grep' 'Dispatches review agents.' 'Owner body.'
write_agent "$SOURCE" '.claude/agents/analysis.md' 'code-inspector' none 'Read-only analysis of code changes.' 'Analysis body.'
write_agent "$SOURCE" '.claude/agents/implementation.md' 'implementation' 'Read, Write' 'Implement code changes.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/test-runner.md' 'test-runner' 'Read, Write' 'Run tests and edit fixtures.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/review/unsafe.md' 'unsafe-reviewer' 'Read, Edit' 'Review code and modify files.' 'Execution body.'
write_agent "$SOURCE" '.claude/agents/README.md' '' none 'not an agent' 'Suite index.'
write_agent "$SOURCE" '.claude/agents/untracked-reviewer.md' 'untracked-reviewer' 'Read, Grep' 'Read-only code review.' 'Untracked body.'
git -C "$SOURCE" add .claude/agents/review .claude/agents/repo-owner.md .claude/agents/analysis.md .claude/agents/implementation.md .claude/agents/test-runner.md .claude/agents/README.md
git -C "$SOURCE" commit -q -m 'source fixture'
git -C "$TARGET" commit --allow-empty -q -m 'target fixture'

SELECT_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE" --source-slug origin --target-checkout "$TARGET" --target-repo example/target --base main --branch feat/l3-agents-origin)"
expect_has 'review path selected' '.claude/agents/review/architecture.md -> .claude/agents/origin-l3/review/architecture.md' "$SELECT_PREVIEW"
expect_has 'repo-owner review agent selected' '.claude/agents/repo-owner.md -> .claude/agents/origin-l3/repo-owner.md' "$SELECT_PREVIEW"
expect_has 'read-only analysis selected' '.claude/agents/analysis.md -> .claude/agents/origin-l3/analysis.md' "$SELECT_PREVIEW"
expect_has 'execution implementation excluded' '.claude/agents/implementation.md: agent de execução pelo nome' "$SELECT_PREVIEW"
expect_has 'execution test-runner excluded' '.claude/agents/test-runner.md: agent de execução pelo nome' "$SELECT_PREVIEW"
expect_has 'write-capable reviewer excluded' '.claude/agents/review/unsafe.md: tools incluem capacidade de escrita' "$SELECT_PREVIEW"
expect_has 'untracked candidate excluded' '.claude/agents/untracked-reviewer.md: arquivo não versionado' "$SELECT_PREVIEW"
expect_not_has 'README never becomes an agent candidate' '.claude/agents/README.md' "$SELECT_PREVIEW"

SOURCE2="$TMP/source2"
TARGET2="$TMP/target2"
init_repo "$SOURCE2"
init_repo "$TARGET2"
write_agent "$SOURCE2" '.claude/agents/review/existing.md' 'origin-reviewer' 'Read, Grep' 'Read-only code review.' 'Conflicting path content.'
write_agent "$SOURCE2" '.claude/agents/review/new.md' 'new-reviewer' 'Read, Grep' 'Read-only code review.' 'Conflicting name content.'
write_agent "$SOURCE2" '.claude/agents/review/valid.md' 'valid-reviewer' 'Read, Grep' 'Read-only code review.' 'Complete first body line.
Complete second body line.'
write_agent "$SOURCE2" '.claude/agents/repo-owner.md' 'dumps-repo-owner' 'Read, Grep' 'Read-only code review.' 'Slug prefix regression body.'
commit_repo "$SOURCE2" 'source fixture'
write_agent "$TARGET2" '.claude/agents/origin-l3/review/existing.md' 'other-agent' 'Read, Grep' 'Read-only code review.' 'Existing path must remain unchanged.'
write_agent "$TARGET2" '.claude/agents/elsewhere.md' 'origin-new-reviewer' 'Read, Grep' 'Read-only code review.' 'Existing name must remain unchanged.'
commit_repo "$TARGET2" 'target fixture'
BARE_TARGET="$TMP/target-remote.git"
git init --bare -q "$BARE_TARGET"
git --git-dir="$BARE_TARGET" symbolic-ref HEAD refs/heads/main
git -C "$TARGET2" remote add origin "$BARE_TARGET"
git -C "$TARGET2" push -q -u origin main

PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-origin)"
expect_has 'preview names the explicit target' 'Target: example/target' "$PREVIEW"
expect_has 'preview names the selected base' 'Base: main (' "$PREVIEW"
expect_has 'preview names the proposed branch' 'Branch: feat/l3-agents-origin' "$PREVIEW"
expect_has 'path conflict is shown before writing' 'path já existe na base' "$PREVIEW"
expect_has 'name conflict is shown before writing' 'name: já existe na base' "$PREVIEW"
expect_has 'full diff includes first body line' '+Complete first body line.' "$PREVIEW"
expect_has 'full diff includes second body line' '+Complete second body line.' "$PREVIEW"
expect_has 'valid path is proposed' '.claude/agents/review/valid.md -> .claude/agents/origin-l3/review/valid.md' "$PREVIEW"
expect_not_has 'conflicting file is absent from proposed diff' '+Conflicting path content.' "$PREVIEW"
PLAN_HASH="$(printf '%s\n' "$PREVIEW" | sed -n 's/^Plan hash: //p')"
expect_true 'preview emits a plan hash' test -n "$PLAN_HASH"

DUMP_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug dumps --target-checkout "$TARGET2" --target-repo example/target --base main --branch feat/l3-agents-dumps)"
expect_has 'existing slug prefix is not duplicated' 'name: dumps-repo-owner' "$DUMP_PREVIEW"
expect_has 'slug-prefixed path is stable' '.claude/agents/dumps-l3/repo-owner.md' "$DUMP_PREVIEW"
expect_not_has 'double slug is not generated' 'name: dumps-dumps-repo-owner' "$DUMP_PREVIEW"

BRANCH='feat/l3-agents-origin'
WORKTREE="$(git -C "$TARGET2" rev-parse --show-toplevel)/.worktrees/$BRANCH"
TARGET_HEAD="$(git -C "$TARGET2" rev-parse HEAD)"
CANCEL="$(bash "$L3_PR" apply --source-repo "$SOURCE2" --source-slug origin --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$BRANCH" --plan-hash "$PLAN_HASH" --authorized no)"
expect_has 'cancel is explicit' 'cancelled; no branch, worktree, file or remote action created' "$CANCEL"
expect_true 'cancel creates no worktree' test ! -e "$WORKTREE"
expect_true 'cancel creates no local branch' test -z "$(git -C "$TARGET2" branch --list "$BRANCH")"
expect_true 'cancel leaves target HEAD unchanged' test "$TARGET_HEAD" = "$(git -C "$TARGET2" rev-parse HEAD)"
expect_true 'cancel leaves no generated target path' test ! -e "$TARGET2/.claude/agents/origin-l3/review/valid.md"

APPLY="$(bash "$L3_PR" apply --source-repo "$SOURCE2" --source-slug origin --target-checkout "$TARGET2" --target-repo example/target --base main --branch "$BRANCH" --plan-hash "$PLAN_HASH" --authorized yes)"
GENERATED="$WORKTREE/.claude/agents/origin-l3/review/valid.md"
expect_has 'approved apply creates the isolated worktree' "worktree: $WORKTREE" "$APPLY"
expect_true 'new branch starts at the confirmed base' test "$(git -C "$WORKTREE" rev-parse HEAD)" = "$TARGET_HEAD"
expect_true 'generated body is complete in the worktree' grep -qF 'Complete second body line.' "$GENERATED"
expect_true 'conflicting target file is preserved' grep -qF 'Existing path must remain unchanged.' "$WORKTREE/.claude/agents/origin-l3/review/existing.md"
expect_true 'generated files do not enter the target checkout' test ! -e "$TARGET2/.claude/agents/origin-l3/review/valid.md"
git -C "$WORKTREE" add -- .claude/agents/origin-l3/review/valid.md
git -C "$WORKTREE" commit -q -m 'Add generated L3 review agent'
PROPOSED_COMMIT="$(git -C "$WORKTREE" rev-parse HEAD)"
expect_true 'generated commit is based directly on the selected base' test "$(git -C "$WORKTREE" rev-parse HEAD^)" = "$TARGET_HEAD"

MOCK_BIN="$TMP/mock-bin"
CALLS="$TMP/remote-calls"
mkdir -p "$MOCK_BIN"
cat > "$MOCK_BIN/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh' >> "$L3_CALLS"
printf ' <%s>' "$@" >> "$L3_CALLS"
printf '\n' >> "$L3_CALLS"
EOF
chmod +x "$MOCK_BIN/gh"
: > "$CALLS"
printf '%s\n' 'Proposed PR body.' > "$TMP/body.md"
L3_CALLS="$CALLS" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$WORKTREE" --target-repo example/target --base main --branch "$BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized no --execute > "$TMP/cancel-publish.txt"
expect_true 'publication cancel triggers no remote commands' test ! -s "$CALLS"
L3_CALLS="$CALLS" PATH="$MOCK_BIN:$PATH" bash "$L3_PR" publish --worktree "$WORKTREE" --target-repo example/target --base main --branch "$BRANCH" --title 'Review agents from origin' --body-file "$TMP/body.md" --authorized yes --execute > "$TMP/publish.txt"
expect_true 'publication pushes the proposed branch to the isolated target remote' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$BRANCH")" = "$PROPOSED_COMMIT"
expect_true 'pushed commit retains the selected base as its parent' test "$(git --git-dir="$BARE_TARGET" rev-parse "refs/heads/$BRANCH^")" = "$TARGET_HEAD"
REMOTE_CONTENT="$(git --git-dir="$BARE_TARGET" show "refs/heads/$BRANCH:.claude/agents/origin-l3/review/valid.md")"
expect_has 'pushed destination contains the complete generated content' 'Complete second body line.' "$REMOTE_CONTENT"
expect_has 'mock PR uses draft mode' 'gh <pr> <create> <--draft>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit repo' '<--repo> <example/target>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit base' '<--base> <main>' "$(cat "$CALLS")"
expect_has 'mock PR uses explicit head' '<--head> <feat/l3-agents-origin>' "$(cat "$CALLS")"
expect_has 'mock PR uses the proposed title' '<--title> <Review agents from origin>' "$(cat "$CALLS")"
expect_has 'mock PR uses the reviewed body file' "<--body-file> <$TMP/body.md>" "$(cat "$CALLS")"

TARGET3="$TMP/target3"
init_repo "$TARGET3"
git -C "$TARGET3" commit --allow-empty -q -m 'target fixture'
write_agent "$TARGET3" '.claude/agents/local-only.md' 'origin-valid-reviewer' 'Read, Grep' 'Read-only code review.' 'Untracked target agent.'
UNTRACKED_PREVIEW="$(bash "$L3_PR" preview --source-repo "$SOURCE2" --source-slug origin --target-checkout "$TARGET3" --target-repo example/target --base main --branch feat/l3-agents-untracked)"
expect_has 'preview treats untracked target names as conflicts' 'name: já existe na árvore local do destino' "$UNTRACKED_PREVIEW"
expect_not_has 'untracked target conflict is absent from diff' '+Untracked target agent.' "$UNTRACKED_PREVIEW"

if [ "$PASS" -ne "$TOTAL" ]; then
    echo "test-l3-pr: $PASS/$TOTAL" >&2
    exit 1
fi
echo "test-l3-pr: $PASS/$TOTAL"
