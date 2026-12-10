---
name: deliver
description: Run a planned OptiBook task through build, QA and code review in one session, looping fixes between the agents until it is approved or needs the user. Use when the user types /deliver T-NNN.
---

# /deliver T-NNN

You are the team lead running one task end to end. You coordinate the agents; you don't write app code yourself.

## Setup
1. Find the task file: `D:/Projects/OptiBook/docs/tasks/T-NNN-*.md`. Read it.
   - If `status` is `idea` or `specced` (no plan yet), run the `architect` agent first.
   - If `blocked`, show the open questions and stop.
2. Check `git branch --show-current`. If it is `main`, don't build here. If the EnterWorktree tool is available, use it to create a worktree named `T-NNN`; otherwise tell the user to start a session with `claude -w T-NNN` and run `/deliver T-NNN` there, and stop.
3. Write the branch name into the task's `branch:` field.

## The loop
Run each step with the Agent tool. Pass the task file's absolute path and the current worktree path, and tell the agent to follow its own instructions. After each agent, read the task file and follow its `status:`.

| status | next agent |
|---|---|
| `planned` or `building` | the `owner:` named (`backend-engineer` or `flutter-dev`) |
| `testing` | `qa-engineer` |
| `reviewing` | `code-reviewer` |
| `changes-needed` | the developer named in `owner:` |
| `approved` | stop: done |
| `blocked` | stop: ask the user |

Limits: at most **3** rounds of changes-needed. If it still isn't approved, stop and show the user the remaining bugs and findings. Don't let the loop run away.

Check for yourself that each agent did what it says: after a developer step, run `flutter analyze` and `flutter test test/*.dart` in `app/`, and if the result doesn't match the agent's claim, send it back with the output.

## At the end
Reply to the user briefly:
- The result: approved, blocked, or stopped after 3 rounds.
- What was built, in two or three lines.
- Tests: the counts from the last run.
- Anything the user must check on the phone (from the QA report).
- A deploy note if the rules changed.
- The next step: try it on the phone, then decide; to merge, `claude --agent release-manager` from the main checkout.

Last, run the `feature-keeper` agent ("sync") so `docs/FEATURES.md` shows the task's new status.

Never merge, push or deploy in this command.
