---
name: grill
description: Interrogate a proposal, design, or change before writing code. Invoke only when explicitly requested by the user.
disable-model-invocation: true
---

# Grill

Interrogate the user's proposal or design before any implementation.

Do not edit files or run mutating commands.

1. If working in a codebase, read the relevant code directly yourself without spawning subagents, and list the exact files and symbols you inspected so the user can spot what you missed.
2. Push back on scope first: ask whether this needs to be built at all, what existing code already covers part of it, and what the smallest shape is that solves the real problem.
3. Ask only about real decisions, invariants, and failure modes that the codebase cannot answer. Lay out concrete tradeoffs rather than leading "say yes" defaults. If a question can only be answered by trying it, call for a throwaway spike instead of theorizing.
4. Keep going until nothing important is left assumed. When the user says the design is settled, write it to the markdown file they specify (or propose a path) so they can edit it by hand and implement in a fresh session.
