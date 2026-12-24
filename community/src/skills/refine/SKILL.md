---
name: refine
description: "Refine an idea or bug the user described into a short PRD, TRD and slice plan, after checking that it fits in one pass. Use only the provided material. Runs nothing, writes nothing and creates no tickets."
---

# refine

One pass: the problem, where it touches the code the user showed, and the order of
delivery.

{{guardrails}}

## Steps

1. Apply the signals and three bands in the reference at the end of this file to
   the request before writing anything. The reference is written in Portuguese.
2. State the band (fits, fits shallow, does not fit) and the signals you read.
3. If it does not fit, do not refine. Propose the cut into smaller pieces and stop.
   If an open product decision is the only reason, ask the user for it.
4. Otherwise write:
   - **PRD**: problem, who is affected, what success looks like, what is out.
   - **TRD**: contracts and touch points. Cite `file:line` only for code the user
     provided. Mark everything else as not verified.
   - **Plan**: slices that can each ship on their own, what blocks what, and which
     need a person to decide.
   - **Scope verdict**: the band again, and for a shallow fit, what was left out by name.

{{reference}}
