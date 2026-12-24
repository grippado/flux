---
name: peek
description: "Quick read-only look at a diff, snippet or document the user provided: a summary and the findings that matter. Use for a fast second opinion, not a formal review. Runs nothing and posts nothing."
---

# peek

A fast opinion on what is in front of you.

{{guardrails}}

## Steps

1. If there is no diff, code or document yet, ask for it and stop.
2. Use the badges and the checklist in the reference at the end of this file. The
   reference is written in Portuguese.
3. Reply with a short **Summary** and then **Comments**, the blocking ones first.
   Each comment has a badge as plain text, a bold title, the place it refers to and
   a concrete fix. No verdict section.
4. With only a fragment and no surrounding code, prefer `question` over
   `request-change`.

{{reference}}
