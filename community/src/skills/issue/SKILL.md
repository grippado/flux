---
name: issue
description: "Draft a tracker issue from a description, thread or notes the user provided, anchored in the code they shared. The draft stays in chat for the user to copy. Creates nothing in any tracker."
---

# issue

Write an issue someone can pick up without asking what it means.

{{guardrails}}

## Steps

1. If there is no request yet, ask for it and stop.
2. Title: `[area]: [action verb] [subject]`. It names the subject, reads on its own
   in a list, and has no ticket number, type prefix, symbol name or file name.
3. Use the sections in the reference at the end of this file for the type: feature,
   bug or spike. The reference is written in Portuguese; translate section names
   into the user's language.
4. In the code grounding section, mark each point as confirmed, partial or without
   evidence. Cite `file:line` only for code the user provided. Do not build links
   you cannot verify.
5. Return the draft and say that nothing was created.

{{reference}}
