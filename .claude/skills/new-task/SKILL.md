---
name: new-task
description: Turn a feature idea or bug report into a specced and planned OptiBook task on the board, using the product-owner then the architect agent. Use when the user types /new-task or asks to add something to the backlog.
---

# /new-task <idea>

The argument is the user's idea or bug report, in their words.

1. Use the Agent tool with `subagent_type: product-owner`. Give it the user's words unchanged and ask it to create the task file on the board at `D:/Projects/OptiBook/docs/tasks/` from `_TEMPLATE.md`, following its instructions.
2. Read the task file it created. If it is `status: blocked`, show the user the open questions and stop. Once the user answers, write the answers into the task file and continue.
3. Use the Agent tool with `subagent_type: architect`, giving it the task file path. Ask it to write the technical plan.
4. Read the task file again. If it is blocked, show the questions and stop.
5. Run the `feature-keeper` agent ("sync") so the new task shows in `docs/FEATURES.md`.
6. Reply to the user in at most eight lines: the task ID and title, priority, the acceptance criteria in one line each, the approach in one line, any rules or schema change, and the next step:
   `claude -w T-NNN`, then `/deliver T-NNN` in that session.

Don't build anything in this command.
