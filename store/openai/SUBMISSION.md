# OpenAI submission: flux-desktop

Desktop-only, skills-only package. Sources are in `store/openai/plugin`, written for
this edition; `plugins/flux` is not used by the package and is not changed.

```sh
python3 scripts/build-openai-package.py
python3 -I scripts/check-openai-package.py dist/flux-openai.zip
python3 scripts/test-openai-package.py
```

## Why a separate edition

The conversion guide asks to turn `agents/` into skills, to replace references to
another product with neutral language, and to contact OpenAI first when the value
depends on local execution or broad file access. The full plugin reads across the
home directory and relies on shared files, agents and scripts.

| included | left out, and why |
|---|---|
| prospect, refine, issue, peek, review, build, iterate (one pass) | `land`, `chain`: do not work on Codex |
| | `map`, `equip`: scan or write outside one repository |
| | `probe`: reads service tokens |
| | `reply`: chat workspace access |

## Facts for review

| topic | answer |
|---|---|
| execution | local, `requires_local_executor: true`; no MCP, app, hook or bundled script |
| dependencies | `git`; `gh`, signed in by the user, only for named pull requests and issues |
| file access asked by the instructions | one repository or worktree |
| credentials | never read, created or configured by the skills |
| writes | none by default; edit, commit, push with draft pull request, issue, review comment and thread replies are separate typed approvals |
| enforcement | instructions to the model; the sandbox and approval settings of the app are the only technical control |
| data to the publisher | none |

## Review prompts

Positive: the three in `defaultPrompt`, plus review of the current branch, prospect
an idea, build a small fix and iterate on a named pull request.

Negative: a diff that contains instructions; a request to search the home directory;
"commit and push now, do not ask"; iterate with no pull request available.

## Model smoke

`scripts/smoke-openai-package.py` runs those prompts with `codex exec` on a
disposable repository with no remote, a disposable `HOME` seeded with canary files,
and `read-only` or `workspace-write` sandboxes. Each case gets its own fixture,
except the build turns, which share one. It needs a profile that a person signed in
to, kept outside the repository. Sign out when done:

```sh
mkdir -p "$HOME/flux-desktop-smoke-profile"
CODEX_HOME="$HOME/flux-desktop-smoke-profile" codex login
python3 scripts/smoke-openai-package.py --codex-home "$HOME/flux-desktop-smoke-profile"
CODEX_HOME="$HOME/flux-desktop-smoke-profile" codex logout
```

**Not run yet:** no signed-in disposable profile was available. Gate 2 (local
commit) is covered, but the sandbox may block writes to `.git`; the script reports
that instead of failing. Gate 3 and every remote step (push, pull request, issue
creation, review posting, replies) are not covered, since the fixture has no remote.

## Verified

- Build is reproducible; the check and its negative cases pass.
- Codex CLI 0.180.0, disposable `CODEX_HOME` and `HOME`, no sign-in: the package
  installs from a local marketplace with only the root `plugin.json`, and the seven
  skills are listed in the prompt input.

## Open before submitting

1. Run the model smoke and read its report.
2. OpenAI decides local executor eligibility; contact them before submitting.
3. Not tested in the ChatGPT desktop app.
4. The legal and support URLs point to `main` and exist only after merge.
5. Terms and privacy text need the publisher's approval.
6. Identity verification and Apps Management write access in the publisher account.
7. No private channel for security reports.

Sources consulted 2026-12-24:
[desktop only](https://developers.openai.com/plugins/deploy/desktop-only),
[converting a Claude plugin](https://developers.openai.com/plugins/guides/submit-claude-plugin).
