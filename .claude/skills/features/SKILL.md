---
name: features
description: Sync or query the OptiBook feature list (docs/FEATURES.md) through the feature-keeper agent - statuses from the board and git, new ideas, bugs traced to FDD/TDD. Use when the user types /features, gives an idea to record, reports a bug to track, or asks what's built, being built or waiting for them.
---

# /features [request]

The argument is optional: an idea ("idea: …"), a bug ("bug: …"), a question, or nothing (a full sync).

1. Use the Agent tool with `subagent_type: feature-keeper`. Pass the user's words unchanged, or "sync" when there are none, and the current branch and worktree path.
2. Reply with the agent's summary, at most twelve lines. Put anything waiting for the user's decision first.

Don't edit `docs/FEATURES.md` yourself: the feature-keeper owns it.
