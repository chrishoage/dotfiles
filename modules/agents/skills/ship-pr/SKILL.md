---
name: ship-pr
description: Turn a verified working tree into commits and a PR — group changes into logical commits, draft messages in the repo's style and a PR body from the implement report when available, then confirm with the user before committing or pushing anything. Use when asked to ship, commit, or open a PR for completed work.
disable-model-invocation: true
---

# ship-pr

The bookend to `/implement`, which deliberately stops at a verified working tree. This skill takes it the rest of the way: branch, commits, PR.

## Invocation

```
/ship-pr [issue=N] [no-pr]
```

- `issue=N` — issue to close (`Closes #N` in the PR body); infer it when the shipped work came from an issue in this session
- `no-pr` — commits only, skip the PR

## Workflow

### 1. Survey

- `git status --porcelain` and `git diff --stat HEAD`. Clean tree → nothing to ship; stop.
- Exclude any paths an earlier implement run flagged as pre-existing dirt (in context, or recorded in the latest `.claude/implement/<run>/` directory).
- If on the default branch, plan a new branch named for the task — never commit to the default branch directly.
- Detect the forge from `git remote get-url origin`: Forgejo host → `mcp__forgejo__create_pull_request`; `github.com` → `gh pr create`; no remote → commits only.

### 2. Draft

- Read `git log --oneline -15` and match the repo's commit-message conventions.
- Group the changes into the fewest logical commits where each message explains one coherent change — a single commit is usually right.
- Draft the PR title and body. If an implement run directory exists (`.claude/implement/<current branch minus its type prefix>/`, else latest, or the report is already in context), build the body from its `spec.md` and `ledger.md`: task summary, acceptance criteria → evidence, final test state, notable adjudicated decisions. Otherwise derive it from the diff. Include the issue link.

### 3. Execute

Create the branch if planned. For each commit group: `git add <exact paths>`, then commit — never `git add -A`. Push, open the PR, and report the branch, commit SHAs, and PR URL.
