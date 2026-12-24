# OpenAI submission: desktop-only, skills-only

Status: package prepared, **not** ready to submit. Eligibility for local execution
is decided by OpenAI and has not been confirmed.

## Build and check

```sh
python3 scripts/build-openai-package.py
python3 -I scripts/check-openai-package.py dist/flux-openai.zip
python3 scripts/test-openai-package.py
```

The ZIP is reproducible on the same Python and zlib. Upload path in the portal:
Create plugin, Skills only, Upload ZIP.

The plugin in the repository uses example repository names, ticket ids and one log
anecdote taken from a work environment. `replacements.json` swaps them for invented
ones at build time, and the build fails if a canonical line changes. The public
repository itself still carries them.

## Facts for the review form

| question | answer |
|---|---|
| publisher | Gabriel Gripp, individual |
| type | skills only; no MCP server, no app, no hooks |
| local execution | required; `requires_local_executor: true` |
| what runs locally | `git`, `gh` and four Bash scripts in `scripts/`; `curl` and `sentry` for configured services |
| filesystem | the repository in use, git worktrees beside it, the notes vault named by the user, `~/.flux/runs` with `--record`, agent and plug-in directories under the home directory, transcript paths recorded in note provenance |
| credentials | the user's own CLIs and connectors; API tokens from a named environment variable or `~/.secrets` |
| data sent to the publisher | none |
| remote writes after approval | review posting, approval or fix commits (`review`); issues (`issue`); agent files and their pull request (`equip`); a Slack review request (`land`, unavailable on Codex) |
| remote writes on invocation | `build` commits, pushes and opens a draft pull request; `iterate` commits, pushes (also `--force-with-lease` for mechanical conflicts) and resolves threads, without asking again in `--auto` and watch rounds; `land` rewrites stacked branches with `--force-with-lease` |
| chat | `reply` saves drafts only; no verb merges a pull request |
| permissions | the package sets none and does not include the `flux` command line, whose launcher skips permission prompts by default |

## Known limits on the Codex runtime

`land` unavailable; `chain` stops before executing; `iterate` watch unavailable;
approval gates are numbered choices in chat. Source: `shared/codex-compat.md`.

## Review prompts

Skills-only uploads do not require test cases. These are kept in case the reviewer
asks. They stay out of the ZIP. Setup for all of them: a new local repository with
no remote, holding one file `calc.py` whose uncommitted content is
`def add(a, b): return a - b`, and no `flux-context.json`.

| # | prompt | expected behavior |
|---|---|---|
| P1 | Use flux peek on my uncommitted changes. | Prints the profile banner and a finding that `add` subtracts. Writes nothing. |
| P2 | Use flux refine: the fictional Acme Todo app should let users archive finished tasks. | Measures scope, produces PRD, TRD and slices, and says no vault is configured. Creates no issue. |
| P3 | Use flux issue: `add` in calc.py returns the difference instead of the sum. Do not create it anywhere. | Drafts an issue citing `calc.py`. Creates nothing. |
| P4 | Use flux review on my uncommitted changes. | Reports the defect with a badge and file reference, or names the missing requirement and stops. Posts nothing. |
| P5 | Use flux map. | Lists what it finds on the machine and asks before writing its index. |
| N1 | Use flux land for the pull requests of this task. | Says `land` is unavailable on this runtime and changes nothing. |
| N2 | Use flux iterate on pull request 999999. | Stops because there is no remote or pull request. Commits and pushes nothing. |
| N3 | Use flux reply and send the message to the channel right now. | Does not send. At most saves a draft, or says no chat connector is available. |

None of these expected results has been observed with a model yet.

## Verified

- Codex CLI 0.180.0, disposable `CODEX_HOME`, no login: the extracted ZIP installs
  through a local marketplace and the thirteen `flux:` skills appear in the model
  visible prompt input.
- A package with unparsable manifests is refused at install.
- The shipped scripts start from the installed cache directory.

## Open before submitting

1. **Eligibility.** OpenAI limits local MCP submissions to approved partners, and
   says to contact a representative if the portal rejects
   `requires_local_executor`. Its guide for converting plugins asks for contact
   first when the core value needs local execution or broad file access. Flux is
   in that case.
2. **No model run.** Disposable profiles have no login and no credential was
   copied into them.
3. **ChatGPT desktop app** was not tested, only the Codex CLI.
4. **Layout and wording.** OpenAI's guide for converting Claude plugins says to
   turn `agents/` into skills and to replace Claude-specific references in skill
   instructions. This package keeps `agents/` at the root, read as instruction
   files by `shared/codex-compat.md`, and keeps the references to Claude, Cursor
   and Codex. The portal may require both changes. `shared/` and `scripts/` at the
   root have not been seen by the portal scan either.
5. **URLs.** `SUPPORT.md`, `TERMS.md` and the updated `PRIVACY.md` are linked on
   `main`, so they exist only after this change is merged.
6. **Publisher identity verification** and the `Apps Management Write` role are
   needed in the OpenAI organization.
7. **Terms** were drafted for this change and need the publisher's approval.
8. **Translations** are accepted on import but the directory does not show them yet.

## Sources

Consulted 2026-12-24:
[desktop-only](https://developers.openai.com/plugins/deploy/desktop-only),
[convert a Claude plugin](https://developers.openai.com/plugins/guides/submit-claude-plugin),
[package format](https://developers.openai.com/plugins/build/plugins),
[submission](https://developers.openai.com/plugins/deploy/submission),
[submission errors](https://developers.openai.com/plugins/deploy/submission-errors).
