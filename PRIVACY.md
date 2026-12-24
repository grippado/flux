# Privacy

Flux is a set of command definitions written in Markdown. It has no server, no
account and no build step. Everything it does happens on your machine, inside the
harness you already run it in.

## What Flux collects

Nothing.

There is no telemetry, no analytics, no crash reporting and no usage tracking, in
the plugin or on the website. No data is sent to the author of this project, and
there is no endpoint that could receive it.

The files Flux keeps on your machine (see "What Flux writes" and "Local evidence")
are your own records. They are not collected, uploaded or synced by Flux, and
nothing reads them except you and the commands you run.

## What Flux reads

Only what the command you invoked needs, on the machine it runs on:

- files in the repository you point it at, and its Git history
- the repository's own instructions (`AGENTS.md`, `CLAUDE.md`, `.claude/`)
- a context manifest (`flux-context.json`), if you created one
- notes in your own vault, when a command persists to one
- agent and plug-in directories under your home directory, when `map`, `equip` or a
  review looks for the agents and context installed on your machine
- paths of your harness session transcripts (`~/.claude/projects/`), recorded in the
  `provenance` block described below when a vault context is configured
- an API token, when a command needs one for a tracker, quality gate or telemetry
  service you configured: from the environment variable named in your manifest, or
  from the secrets file it points to (default `~/.secrets`)

## What leaves your machine, and when

Flux delegates to tools you have already installed and authenticated. When it does,
it uses your credentials and speaks to the services you already use:

| tool | what it reaches |
|------|-----------------|
| `git`, `gh` | your Git remote, typically GitHub |
| `curl`, the `sentry` CLI | only when a command needs them and you have configured the service: the Linear API, a SonarCloud or SonarQube quality gate, Sentry and Datadog (`probe`) |
| review comments posted to GitHub | the comment text may embed badge images from `img.shields.io` and links to `pullpo.io`, which readers of the comment reach through GitHub |
| MCP servers you configured | only the services you connected, such as an issue tracker or a chat workspace |
| the web reading tool of your harness | only the web URLs you include when you run `prospect`, opened as you sent them, including redirects issued by that server (which may lead to another host); it does not search the web or follow links found in pages |
| the model provider of your harness | the conversation itself, under that provider's own terms |

Flux adds nothing to those requests and routes nothing through any service of its
own.

**Who decides what is written elsewhere.** It depends on the command. No command
merges a pull request.

These ask before they write: `review` before posting, approving or committing fixes
to your own pull request; `issue` before creating issues; `equip` before writing
agent files or opening its pull request; `land` before posting a review request to
a Slack channel you pick. That `land` step is the one place where a chat message is
sent; `reply` only saves drafts.

These write once you invoke them, without asking before each write:

- `build` produces code, commits, pushes a branch and opens a draft pull request,
  usually through your repository's own workflow command, which may do more
- `iterate` applies fixes, replies to and resolves review threads, commits and
  pushes to the pull request's branch. Its first pass shows the plan and asks; with
  `--auto` and in the follow-up rounds of its watch it does not ask again. It may
  push a mechanical conflict resolution with `--force-with-lease`. `--dry` is
  read-only and `--once` turns the watch off
- `land` runs `iterate` on each pull request of a delivery and, unless you pass
  `--no-restack`, rewrites stacked branches with `--force-with-lease`

## What Flux writes

- a dedicated Git worktree, when a command produces code
- files in your notes vault, when your manifest declares one
- files where you confirm, when a command scaffolds agents or configuration
  (by default `~/.claude/flux-specialists/<repo>/`, after you confirm the destination)
- `flux-agents.json`, an index of the agents installed on your machine, in each agents
  directory your harness scans, when you run `map`
- `~/.flux/sessions/<id>.json`, written by the `flux` command line: one small file
  per run of `flux <verb>`, with the verb, the process id, the terminal application
  and start and end times. It holds no arguments, output or content
- `~/.flux/runs/<run_id>/`, only when you ask for it with `--record`: see "Local evidence"

It does not write inside a repository you are only reviewing.

Board and review artifacts written to your vault carry a small `provenance` block: the machine's
short hostname (`hostname -s`), the literal command you invoked, a local timestamp, and, when a
vault context is configured, the paths of the session transcript files (`.jsonl` under
`~/.claude/projects/`) that produced the note. The block also includes the name of the harness
that ran the command, the plug-in version, the model and effort when the harness reports them, the
name of the command that generated the note, and a compact stamp (`harness | flux:verb@version`).
This never leaves your machine on its own, the same as everything else on this page, but a
hostname or a transcript path can be identifying (a person's name, an asset tag, a local username
in the path), and vaults are sometimes synced or shared beyond the machine that wrote them. If
that matters to you, treat it like any other content of your vault: edit or strip it before
sharing.

## Local evidence

`flux review <PR> --record` writes a local record of that execution, a "run", under
`~/.flux/runs/<run_id>/` (or under `FLUX_RUNS_ROOT`, if you set it). It is opt-in:
without `--record` nothing is written there. The run is outside any repository, its
directories are readable only by you (`0700`) and its files too (`0600`).

A run contains: a run id and timestamps; the verb, its exit code and status; the
session id; which harness was launched; the model and effort when the harness reports
them, otherwise `unknown`; the capability level and which required tools or files were
missing (names only, never paths); the human approvals you gave and the option you chose;
references to the artifacts the command produced; and a short summary written by the
model. The target is recorded as `github:pr/<number>`.

A run does **not** contain: environment variables, tokens, SSH targets, raw command
output, the conversation transcript, your hostname, the literal command line, or the
content of the review. The review itself stays where it already was, in your vault, and
the run only points to it. The writer refuses absolute paths in the fields that could
hold one.

Runs are never uploaded, synced or sent anywhere by Flux. To delete them, remove the
directory: `rm -rf ~/.flux/runs`.

**Publishing is a separate, explicit step, and it does not exist yet.** A run is a
private record, and it can still be identifying (a session id, a PR number, the
summary text), so it is not meant to be shared as it is. When a way to publish a run
is added, it will produce a sanitized copy from a fixed list of allowed fields, you
will review it, and nothing will be published until you say so.

## The website

The page at `grippado.github.io/flux` is static and served by GitHub Pages. It
loads one script, from the same origin, and no third-party resource of any kind.

It sets no cookies. It uses `localStorage` for exactly two keys, both of them your
own display preferences:

- `flux-lang`, the language you picked
- `flux-theme`, light or dark

Both stay in your browser. Clearing site data removes them.

GitHub Pages is operated by GitHub and, like any web host, records requests. That
logging is GitHub's, described in the
[GitHub Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-privacy-statement).

## Children

Flux is a developer tool and is not directed at children.

## Changes

This document is versioned with the project. Its history is the changelog: see the
file's commits in the repository.

## Contact

Open an issue at [github.com/grippado/flux/issues](https://github.com/grippado/flux/issues).
See also [SUPPORT.md](SUPPORT.md) and [TERMS.md](TERMS.md).
