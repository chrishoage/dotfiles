---
name: plan-review
description: Adversarially review an implementation plan against its spec before any code is written — a Claude subagent returns structured findings on missing spec coverage, wrong seams, and simpler alternatives. Use before dispatching implementation, or when asked to review, challenge, or poke holes in a plan.
---

# plan-review

Runs a Claude subagent as an adversarial reviewer over a plan. Same mechanics as [adversarial-review](../adversarial-review/SKILL.md), but the material is a plan + spec instead of a diff — a wrong approach caught here costs one review pass; caught after implementation it costs the implementation. Dispatch mechanics and prompt structure are mirrored between the two skills — when editing them here, apply the same edit there.

## Invocation

```
/plan-review [plan=SOURCE] [spec=SOURCE] [focus=TEXT]
```

- `plan=SOURCE` — the plan to review. If omitted, use the plan under discussion in the conversation.
- `spec=SOURCE` — the spec / acceptance criteria the plan serves. Strongly recommended: without it the reviewer can only judge coherence, not coverage. If one issue holds both the requirements and the plan, passing it as `plan=` alone is fine — the reviewer sees the whole text.
- `focus=TEXT` — steers the reviewer (e.g. `focus=migration ordering`)

A `SOURCE` is any of:

| Value | Resolution |
|---|---|
| Path to an existing file | Read it |
| Forgejo issue URL, or bare number with a Forgejo remote | Fetch body + comments (`mcp__forgejo__get_issue_by_index`, `mcp__forgejo__list_issue_comments`) |
| `github.com` URL, or bare number with a GitHub remote | `gh issue view <ref> --comments` |

## Workflow

### 1. Prepare

Resolve `plan=` and `spec=` to text per the SOURCE table. Read [prompt.md](prompt.md) and fill template vars:
- `{{USER_FOCUS}}` → `focus=` arg value, or `none specified`
- `{{TASK_SPEC}}` → the resolved `spec=` text, or `none provided`

Note the absolute path to this skill's directory (you read SKILL.md from it). Create a unique temp directory:

```bash
AR_DIR=$(mktemp -d)
```

Write the filled prompt followed by the resolved plan text to `$AR_DIR/prompt.txt` — plans are small; unlike a diff, there's no need to keep the material out of context.

### 2. Dispatch the reviewer

Substitute literal resolved paths everywhere — the reviewer doesn't inherit shell variables.

Dispatch `Agent(subagent_type: "opus-adversarial-reviewer", ...)`:
> Review file: `<AR_DIR>/prompt.txt`
> Schema: `(paste contents of <SKILL_DIR>/findings-schema.json here)`

### 3. Present

The output is JSON matching [findings-schema.json](findings-schema.json). Present the findings sorted by confidence descending, and state the overall verdict (`approve` / `needs-revision`).

### 4. Revise

- **Invoked from `/implement` (or another supervising skill):** stop after presenting the findings. The caller adjudicates into its ledger and revises the plan itself.
- **Standalone:** present the findings and let the user decide which to fold in, then apply them — a plan is a document, not code; editing it directly is fine. If the plan came from a file, update the file; if it came from an issue, offer to post the revised plan back as an issue comment.
