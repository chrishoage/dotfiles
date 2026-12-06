---
name: skill-lint
description: Semantic audit of the skills and subagents under modules/agents/ in the dotfiles repo — find dangling references, caller/callee contract mismatches, internal contradictions, and undocumented flags across SKILL.md and agent files. Use when asked to lint, audit, or check skills for drift, or after renaming, deleting, or reworking a skill or agent.
---

# skill-lint

Skills are prompts with no tests; their failure mode is drift — a contract stated in one file and forgotten in its counterpart, a reference to a skill that was deleted last week. This skill sweeps `modules/agents/` in the dotfiles repo (run from its checkout) for the drift classes that actually happen. Report-only: present findings; fix only on request.

## Invocation

```
/skill-lint [target]
```

- `target` — a skill/agent name or path to audit; omit to sweep all of `modules/agents/skills/` and `modules/agents/subagents/`

## Method

Build the inventory first: every `modules/agents/skills/*/SKILL.md` and `modules/agents/subagents/*.md`; each file's frontmatter; every cross-reference — `Skill(skill: "…")`, `Agent(subagent_type: "…")`, markdown links, sibling files (`prompt.md`, `*-schema.json`), and `{{TEMPLATE_VARS}}`.

For a tree of this size, do the checks inline with targeted reads. If it grows past ~20 files, fan out one reader agent per skill to extract its inventory, then run the contract checks centrally — contract checks need both sides of a reference in one context.

## Checks

1. **Dangling references** — every referenced skill, agent, sibling file, and linked path exists under `modules/agents/`. References to host built-ins (`simplify`, `verify`, `Explore`, `general-purpose`, …) can't be verified from `modules/agents/` — list them separately as external dependencies rather than failures.
2. **Caller/callee contract mismatches** — for each place skill A invokes skill B or agent C: every flag A passes appears in B's documented invocation; report sections or output formats A relies on match what B/C actually defines; fix-routing instructions in A and B don't contradict; every template var A is told to fill exists in B's template, and B's template has no var A never fills.
3. **Internal contradictions** — rules within one file that conflict ("never X" alongside "do X when …"); step-number references that no longer match after renumbering; the same default stated in two places with different values.
4. **Frontmatter sanity** — `name` matches the directory or filename; description says what it does *and* when to trigger; agents declare tools/model/effort, and the declared tools cover what the body instructs (a body that says "grep for call sites" needs Grep in tools).
5. **Dead weight** — the same rule restated in multiple places in one file (edits will hit one copy and drift), and sections describing behavior that no longer exists.

## Report

Findings grouped by severity: broken reference → contract mismatch → contradiction → hygiene. Each with `file:line`, what's wrong, and a one-line fix. End with the external-dependency list (built-ins referenced but unverifiable from `modules/agents/`). If there are zero findings, say so and list what was checked.
