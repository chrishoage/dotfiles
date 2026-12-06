---
name: adversarial-review
description: Run an adversarial code review against the working diff — uncommitted changes by default, or changes since a ref with --base. Challenges the implementation to find real failure paths, missing guards, and design risks — not style issues. Use when asked for adversarial review, to challenge a change, or as a review step within implement workflows. Accepts focus= to steer toward specific risk areas, and spec= to review against acceptance criteria.
---

# adversarial-review

Runs a Claude subagent as an adversarial reviewer that returns structured JSON using [findings-schema.json](findings-schema.json). Dispatch mechanics and prompt structure are mirrored in [plan-review](../plan-review/SKILL.md) — when editing them here, apply the same edit there.

## Invocation

```
/adversarial-review [focus=TEXT] [--base <ref>] [spec=SOURCE]
```

- `focus=TEXT` — steers the reviewer (e.g. `focus=idempotency`)
- `spec=SOURCE` — the task spec / acceptance criteria: a file path, a Forgejo issue (URL, or bare number with a Forgejo remote — fetch body + comments via `mcp__forgejo__get_issue_by_index` / `mcp__forgejo__list_issue_comments`), or a GitHub issue (`gh issue view <ref> --comments`). The resolved text goes into the reviewer's prompt so it can flag spec violations, not just code defects
- `--base <ref>` — review changes since `<ref>`; defaults to uncommitted changes

## Workflow

### 1. Prepare

Read [prompt.md](prompt.md) and fill template vars:
- `{{USER_FOCUS}}` → `focus=` arg value, or `none specified`
- `{{TARGET_LABEL}}` → `uncommitted working-tree changes` (or `changes since <ref>`)
- `{{TASK_SPEC}}` → the resolved `spec=` text (it's small — load it), or `none provided`
- `{{DIFF_COMMAND}}` → `git diff HEAD -- <file>` (or `git diff <ref>...HEAD -- <file>` for `--base`)

Note the absolute path to this skill's directory (you read SKILL.md from it). All sibling files are referenced by that path.

Create a unique temp directory and resolve its absolute path:
```bash
AR_DIR=$(mktemp -d)
```

Write the filled prompt followed by the changed-file list to `$AR_DIR/prompt.txt` — no diff is assembled; the reviewer derives change content itself from the repository.

For uncommitted changes (the porcelain list covers untracked/added files too):
```bash
git status --porcelain >> $AR_DIR/prompt.txt
```

For `--base <ref>`:
```bash
git diff --name-status <ref>...HEAD >> $AR_DIR/prompt.txt
```

### 2. Dispatch the reviewer

Substitute literal resolved paths everywhere — the reviewer doesn't inherit shell variables.

Dispatch `Agent(subagent_type: "opus-adversarial-reviewer", ...)`:
> Review file: `<AR_DIR>/prompt.txt`
> Schema: `(paste contents of <SKILL_DIR>/findings-schema.json here)`

Use its output directly from context.

### 3. Present

The output is JSON matching [findings-schema.json](findings-schema.json). Present the findings sorted by confidence descending, and state the overall verdict (`approve` / `needs-attention`).

### 4. Fix (if needs-attention)

Never implement fixes in this context — every fix goes through the `implementer` agent.

- **Invoked from `/implement` (or another supervising skill):** stop after presenting the findings. The caller adjudicates and routes fixes — do not dispatch implementers from here.
- **Standalone:** present the findings and wait for the user to choose which to apply. Then dispatch one `Agent(subagent_type: "implementer", ...)` call carrying **every** accepted finding (finding + exact files to touch + fix description), and reconcile the returned diff against that list — a finding left out of the dispatch is a fix that silently vanishes.
