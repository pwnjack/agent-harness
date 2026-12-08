---
name: grill
description: Challenge the user on a design, plan or decision with hard questions until nothing open would change it. Use for "grill me", "challenge this", "poke holes", "what am I missing", /grill, and as the second step of the design skill.
---

# Grill

Question a design until every decision in it is made on purpose. The subject
is whatever the user names: an idea, a spec, a plan, a diff, a habit.

- **Look before asking.** What the code, docs or memory answer, you report.
- **One question at a time**, the one whose answer changes the most first,
  with the answer you would give and what it costs.
- **Follow the answer**: settle the decisions it opens before another branch.
- **Push back** on a weak answer: say why and ask again. "Later",
  "flexible" and "just in case" are not answers: it is in, or named as
  skipped.
- **Disagree out loud** once, with the evidence, then go with the user's
  call and record it.

Cover, most consequential first:

1. Does it need to exist? What happens if nothing is built?
2. What already does this, here or in the platform?
3. The smallest version that does the core job, and what everyone assumes
   it must also do.
4. Who loses data, access or a working feature if it goes wrong?
5. The edges: empty, first use, the thousandth item, two people at once, a
   failure half way, no network, the wrong role, a saved copy (every input
   it is keyed by, everything its reader needs).
6. How will anyone know it works, and know when it stops working?

Stop when no open question would change the design. End with:

```
Decided:  <decision> (instead of <alternative>, because <reason>)
Skipped:  <what was left out, by name>
Open:     <what only the user can still settle>, or none
```

Inside the `design` skill this list goes into the spec; on its own, it is
the answer.
