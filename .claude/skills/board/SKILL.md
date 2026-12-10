---
name: board
description: Show the OptiBook task board, with every task's status, owner, priority and branch, plus active worktrees. Use when the user types /board or asks what's in progress.
---

# /board

1. Read the frontmatter of every `T-*.md` file in `D:/Projects/OptiBook/docs/tasks/` (skip `_TEMPLATE.md`).
2. Run `git worktree list` from `D:/Projects/OptiBook`.
3. Show one table grouped by column, in this order: **Needs you** (`blocked`, plus `approved` waiting to merge), **In progress** (`building`, `testing`, `reviewing`, `changes-needed`), **Ready to build** (`planned`), **Backlog** (`idea`, `specced`), sorted by priority. Columns: ID, title, priority, status, owner, branch.
4. Below the table, list worktrees whose task is `done` (they can be removed), and tasks marked in progress that have no worktree (possibly abandoned).
5. Leave out `done` tasks unless the user asks for them.

Read only; change nothing.
