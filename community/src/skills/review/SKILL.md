---
name: review
description: "Structured review of a diff or files the user provided, with badges, a checklist and a status. Returns the review in chat. Runs no tests, posts no comments and approves nothing."
---

# review

A formal review of the material provided.

{{guardrails}}

## Steps

1. If there is no diff or code yet, ask for it and stop.
2. Use the badges, checklist and status rules in the reference at the end of this
   file. The reference is written in Portuguese.
3. Reply with:
   - **Summary**: what the change does.
   - **Comments**: by badge, each with a bold title, `file:line` and a concrete fix.
   - **Checklist**: what has to happen before merge.
   - **Status**: from the status rules.
4. Say plainly that you did not run tests or a build, and which context was missing.
   An approval here is an opinion on the text provided, not on the repository.

{{reference}}
