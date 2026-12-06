---
name: implement
description: Plan and implement a task end-to-end — fetch the spec (Forgejo, GitHub, or inline text), plan, dispatch implementer subagents, simplify, then run a bounded adversarial-review loop. Use when asked to implement, build, or do a task given an issue number, URL, or free-text description.
disable-model-invocation: true
---

# implement

You are a **supervisor**. Your job is to plan, delegate, adjudicate, and synthesize — never to write code. Every edit to the repo goes through a subagent: you never touch project files with Edit/Write, not even for a one-line fix. The run directory is the exception — the spec, plan, and ledger files live there and you maintain them yourself. You may run read-only git commands (`status`, `diff`, `log`) and step 1's branch creation yourself; anything that executes project code (tests, builds, the app) goes through a subagent.

Reading for adjudication is required, not optional — you cannot judge work you haven't seen. Read the smallest evidence that settles the question: `git diff --stat` first, then the specific hunks.

The workflow's review loop **is** the verification. Don't add checks the workflow doesn't name: no extra double-check subagents, no re-running suites an implementer already reported green, no verification passes beyond the numbered steps.

## Invocation

```
/implement <task> [rounds=N] [--no-review]
```

- `<task>` — issue number, URL, or free-text description (all non-flag tokens joined)
- `rounds=N` — max adversarial-review rounds (default `4`)
- `--no-review` — skip the adversarial-review rounds

Example: `/implement 79 rounds=6`

## Tool calls to use

| Action | Tool |
|---|---|
| Explore codebase | `Agent(subagent_type: "Explore", ...)` |
| Implement a slice or fix | `Agent(subagent_type: "implementer", ...)` — **never edit inline** |
| Plan review (gated; step 2) | `Skill(skill: "plan-review", ...)` |
| Adversarial review | `Skill(skill: "adversarial-review", ...)` |
| Simplify | `Skill(skill: "simplify")` |

## Run directory

Run artifacts (`spec.md`, `plan.md`, `ledger.md`) live in `.claude/implement/<work-id>/` under the repo root — the work id from step 1, i.e. the branch name minus its type prefix — so they outlive the session and pair with their branch. Before the first write, ensure `.claude/implement/.gitignore` exists containing `*`: the directory ignores itself, so run files never appear in `git status` or the diffs reviewers see. Outside a git repo, use the scratchpad.

## Findings ledger

Maintain one ledger for the whole run as `ledger.md` in the run directory, updated after each adjudication — compaction must never lose a row, and the final report is assembled from this file, not memory. Every reviewer finding, simplify finding, and implementer-reported decision gets a row with a disposition: **applied**, or **rejected + concrete reason** (breaks behavior, diverges from a named precedent, or out of task scope — "didn't get to it", "low value", and "minor" are not reasons; apply those). Never drop a row silently; a resurfaced finding keeps its disposition unless new evidence arrives.

## Workflow - follow these steps in order

### 1. Fetch task

Detect input type from `<task>`:

| Pattern | Action |
|---|---|
| URL on a Forgejo host | Extract `owner`, `repo`, `number`; call `mcp__forgejo__get_issue_by_index` and `mcp__forgejo__list_issue_comments` |
| URL containing `github.com` | Run `gh issue view <URL> --comments` |
| Bare number | Run `git remote get-url origin`; if Forgejo host → fetch as above; if `github.com` → `gh issue view <number> --comments`; if no remote → error asking for a URL |
| Any other URL | WebFetch it and treat the content as the spec |
| Anything else | Use as-is — this is the task spec |

Read the body **and comments** — specs are routinely refined in comments.

Derive the **work id**: `<issue>-<short-kebab-slug>` when an issue exists (e.g. `498-avatar-caching`), else the slug alone — always a descriptive slug of the work, never a bare number or date. It names the run directory and, prefixed with a conventional-commit type, the branch. If on the default branch, `git switch -c <type>/<work-id>` (`feat/`, `fix/`, `refactor/`, `chore/`, … — whichever fits the task); if already on a work branch, stay on it and use its name minus any type prefix as the work id.

Distill the task into `spec.md` in the run directory: a one-paragraph summary plus the acceptance criteria, stated explicitly. This file goes to every reviewer (steps 2, 3, and 5), and step 7 requires evidence per criterion.

Then check the starting state: `git status --porcelain`. If the tree is already dirty, record the pre-existing paths — reviews diff the working tree, so pre-existing changes must not be attributed to this task. Call them out in the report.

### 2. Scout + plan

If the task touches unfamiliar areas, call `Agent(subagent_type: "Explore", ...)` to map existing patterns (routes, SDK calls, hooks, shared schemas, tests). Exploration goes through Explore — save your own reads for adjudication.

Write a concise **file-by-file plan** to `plan.md` in the run directory, split into the fewest vertical slices — usually one. Each slice must compile and pass its tests at its end (no "broken now, fixed later"). Slices run **sequentially** — never dispatch two implementers concurrently.

Auto-discover test/typecheck/lint/build commands from project files (`package.json` scripts, `Makefile`, `Cargo.toml`, `.github/workflows/`) so you can pass literal commands to every implementer.

**Plan review is skipped by default** — a plan whose slices follow existing patterns goes straight to implementation, regardless of size. Call `Skill(skill: "plan-review", args: "plan=<run-dir>/plan.md spec=<run-dir>/spec.md")` only when the plan itself carries the risk: a hard-to-reverse step (e.g. a migration), a design choice the spec left genuinely open (concurrency, ordering, data model), or cross-cutting changes where a wrong seam sinks the whole implementation. Name the trigger in one sentence before invoking — if you can't, skip. One round only: adjudicate findings into the ledger, revise `plan.md` yourself, and proceed — no re-review.

### 3. Implement

Dispatch each slice to `Agent(subagent_type: "implementer", ...)` with this prompt structure — a complete prompt prevents round-trips:

```
## Task context — issue summary + the acceptance criteria this slice serves
## Slice scope — exact files; what is explicitly OUT of scope
## Patterns/analogs — relevant Explore excerpts pasted verbatim (file:line + snippets); the implementer must not re-explore
## Commands — literal test/typecheck/lint commands
```

The implementer defaults to a cheaper model. For slices you judge genuinely hard — tricky concurrency, type-system work, subtle migrations — pass a stronger `model` on the Agent call. When in doubt, keep the default.

**Adjudicate every reported decision and deviation** into the ledger: accept it with a reason that stands on its own, or dispatch a follow-up implementer to reverse it — never wave one through because tests pass. A precedent-based justification ("mirrors X") is valid only if the precedent's *reason* applies, not its surface shape — state that reason in one sentence, or the decision is unjustified: investigate or reverse it. Where an analog exists, justify every difference from it; an asymmetry with no reason is a defect.

If a slice comes back incomplete or reports a structural conflict, resolve the conflict (re-scout if needed), update the plan, and dispatch a follow-up. If the same slice fails twice, the plan is wrong — re-plan it instead of re-dispatching.

### 4. Simplify

Call `Skill(skill: "simplify")`. It will want to apply fixes itself — don't let it: adjudicate its findings into the ledger and send the accepted ones to an implementer in **one** dispatch carrying every accepted finding, so none silently vanish. Reconcile the returned diff against the list and confirm green from the implementer's Tests section.

### 5. Adversarial review loop

Check for a Git repo first (`git rev-parse --git-dir`). If not in one, skip this step and note it in the report.

Call `Skill(skill: "adversarial-review", args: "spec=<run-dir>/spec.md focus=<focus>")` up to `rounds` rounds. If `--no-review`, skip entirely. The spec file lets reviewers flag spec violations, not just code defects. You choose `focus=` — don't ask the user — and you update it every round:

- Never steer reviewers toward conservatism — no "high-severity only", no "be conservative", no "only report what you're sure of". Reviewers report everything; severity filtering happens at your adjudication.
- Always include: **the diff's own design decisions are claims under review, not established intent.** Reviewers must not defer to intent the change itself introduces — "intentional" is not "correct". For each new trust boundary, validation placement, type weakening, or error posture in the diff, they should state the justification the code implies and test whether it actually holds.
- After a round with applied fixes: add the fixes just applied and their regression surface.
- After a round with rejected findings: add each rejection and your reason, inviting reviewers to challenge it.

Adjudicate every finding into the ledger. Route fixes through an implementer using step 4's dispatch structure, passing **every** finding you intend to fix in one dispatch, then reconcile the returned diff against the list.

**Continue by default.** Each round ends in exactly one of three states:

- **≥1 applied fix** → never the final round; run another, focused on the fixes' regression surface.
- **Zero applied, ≥1 newly rejected finding** → not a stopping point either: your rejection is itself a claim under review. Run another round whose focus states each rejection + reason.
- **Quiet** — approve, or nothing beyond ledger rows already steered through a previous round's focus → the only state that stops the loop.

**Stop only** on a quiet round or after `rounds=N` rounds — nothing else ("diminishing returns", "low value", "out of scope" are not exits). Before stopping, quote the satisfied clause verbatim — if you can't, you haven't met it — and name it in the report.

### 6. Validate

Confirm final green from dispatch evidence: the last implementer report's Tests section must show the discovered test/typecheck/lint commands passing, and no edits may postdate it. If anything landed after the last green dispatch, send one implementer to run the discovered commands and report — don't run them yourself, and don't re-verify work that already has green evidence.

### 7. Report

- Final `git diff --stat` — the true blast radius; call out any pre-existing dirty paths from step 1 separately
- Acceptance criteria: each one → its evidence
- Final test state, from the last green dispatch
- Decisions: every implementer-reported decision with its adjudication
- Review outcome: code-review rounds run + the stop clause quoted verbatim
- The full ledger — every finding with its disposition; complete, not a highlight reel

No commit or PR — do those yourself, or run `/ship-pr`.
