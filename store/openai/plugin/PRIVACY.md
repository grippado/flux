# Flux Desktop privacy

Effective 2026-12-24.

Flux Desktop is a set of instructions. Its author runs no service, receives no data
and collects no telemetry.

**Read.** Files and Git history of the one repository you work in, and the text of
pull requests or issues you name. The instructions tell the model not to read your
home directory, other repositories, session logs, environment variables or secret
files.

**Sent.** What the model reads is processed by the provider of the app you run it
in, under that provider's terms. Requests to GitHub go through the `gh` CLI with your
account, for what you named.

**Written.** Only what you approve: files in the repository, commits, a pushed
branch, a draft pull request, an issue, a review comment or thread replies. GitHub
content follows GitHub's retention.

**Limits.** These are instructions to a model, not a technical control. Your sandbox
and approval settings are what enforce access.

Questions: see [support](SUPPORT.md).
