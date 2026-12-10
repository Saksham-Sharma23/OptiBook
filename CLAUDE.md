# OptiBook: brief for every Claude session and agent

OptiBook is a Flutter app (Android first) that replaces an optical shop's paper notebook: customers, eye prescriptions (Rx), orders and bills, prescription photos. It uses Firebase Auth and Firestore on the free Spark plan, and photos go to the shop owner's own Google Drive. It works offline. One app serves many shops, and each shop sees only its own data.

## Where things are

| Path | What |
|---|---|
| `app/lib/core/` | Clarity design system (`clarity.dart`), theme, motion, router, formatting, optics maths, flavor/config |
| `app/lib/data/models/` | Plain Dart models with `toMap`/`fromMap`; tolerant parsing in `parse.dart` |
| `app/lib/data/repositories/` | Interfaces plus memory (demo) and Firestore implementations; `kSchemaVersion` lives in `firestore_repositories.dart` |
| `app/lib/data/providers.dart` | The one place that chooses demo data or Firestore |
| `app/lib/features/<area>/` | Screens by area: dashboard, customers, orders, prescriptions, billing, calculator, settings, auth, lock, birthdays, pricelist, account |
| `app/firebase/` | `firestore.rules`, `firestore.indexes.json`, `rules-test/` (emulator tests) |
| `app/test/` | Unit, widget, repository and auth tests; `support/test_app.dart` is the test harness |
| `D:/Projects/OptiBook/docs/` | FDD (requirements `FR-*`, business rules `BR-*`), TDD (architecture, data model), plans. **Git-ignored, so it exists only in the main checkout.** Always use this absolute path, even from a worktree. |
| `D:/Projects/OptiBook/docs/tasks/` | The task board (see "Team workflow" below) |
| `D:/Projects/OptiBook/docs/FEATURES.md` | The feature list: every feature (live, waiting on a branch, being built, planned, idea) and every known bug, traced to FR/BR IDs, TDD sections, tasks and tests. Owned by the `feature-keeper` agent (`/features`) |
| `D:/Projects/OptiBook/docs/research/` | Distilled research (e.g. the VO wholesaler project in `RnD/`, which is git-ignored) |

## Commands (run from `app/`)

```bash
flutter pub get                     # first thing in a fresh worktree
flutter analyze                     # must be clean (no new warnings)
flutter test test/*.dart            # the real suite; do NOT run test/screenshots (their images predate the redesign and fail by design)
flutter test test/<file>_test.dart  # one file

# Security rules on the Firestore emulator (needs Java 17+; run `npm --prefix firebase/rules-test ci` once in a fresh worktree)
firebase emulators:exec --only firestore --project demo-optibook "npm --prefix firebase/rules-test test"
```

On Windows the Bash tool is Git Bash. `flutter` and `firebase` are on PATH.

## Hard rules

1. **Spark plan only.** No Cloud Functions, Blaze, budget alerts, managed exports or anything that needs billing. Solve on the client or in security rules. If something truly needs Blaze, say so and offer a Spark alternative.
2. **APK distribution, no Play Store.** Nothing that depends on Play Console (Play App Signing, Play Billing, in-app updates). Never regenerate or move the upload signing key in `C:\Users\saksh\.optibook-keys\`.
3. **Never touch prod without the user's go-ahead**: `firebase deploy ... --project optibook-prod`, pushing tags, pushing to `origin`.
4. **If `app/firebase/firestore.rules` or new fields change**, the task must say so: prod refuses the new fields until the rules are deployed ("the cloud refused it"). Rules ship before the APK that needs them.
5. **Schema changes** bump `kSchemaVersion`, add an upgrade step in `upgradeOldRecords()`, keep reading tolerant (old and newer records), and update TDD section 6.8.
6. **Read budget.** Screens use targeted, limited queries. Never add a query that downloads a whole collection.
7. **No visual self-checks.** Don't render screenshots or golden images, or visually test UI, unless the user asks. The user checks on the phone. `flutter analyze` and tests are fine.
8. **Don't commit, merge or push unless your role or the user says to.** Never include unrelated working-tree changes in a commit.
   New features are built and committed on their task branch and **stay there until the user decides they're worth merging** (they show as "Waiting for you" in `docs/FEATURES.md`).
9. **Report honestly.** Paste the failing output. Never say "tests pass" without having run them in this session.

## Conventions

- UI uses Clarity components and tokens from `lib/core/clarity.dart`, never raw colours or ad-hoc spacing. Copy is plain English, ₹ for money, and customers are addressed by first name.
- State is Riverpod; navigation is go_router (`lib/core/router.dart`).
- Writes are fire-and-forget and tracked (TDD 8.1); bill and Rx numbering is gap-free and offline-safe (TDD 8.2). Don't bypass these.
- Every behaviour change comes with tests in `app/test/`. Name new test files after the feature.
- When a feature changes what the app does, update the FR/BR entries in the FDD, and the TDD where the architecture or data changes.

## Team workflow

The work is split across role agents (`.claude/agents/`). Each task is one markdown file on the board, and that file is how one session hands work to the next.

| Role (agent) | Does | Writes to the task file |
|---|---|---|
| `product-owner` | Turns an idea into a spec with acceptance criteria and FR/BR IDs; keeps the backlog ordered | Sections 1–2 |
| `architect` | Technical plan: files, data and rules changes, migration, risks, test plan | Section 3 |
| `flutter-dev` | Builds UI, state and models to the plan, with tests | Section 4 |
| `backend-engineer` | Firestore rules, indexes, repositories, schema upgrades, Drive, sync, with emulator tests | Section 4 |
| `qa-engineer` | Tests against the acceptance criteria and runs the full suite; reports bugs and doesn't fix app code | Section 5 |
| `code-reviewer` | Reviews the branch diff against the plan and these rules; approves or requests changes | Section 6 |
| `release-manager` | Merges approved work, updates docs, prepares the version tag and rules deploy (asks first) | Section 7 |
| `feature-keeper` | Keeps `docs/FEATURES.md` in step with the FDD, TDD, board and git; records ideas (yours and Claude's) and bugs | `feature:` field only |

**Task lifecycle** (the `status:` field in the task file):
`idea → specced → planned → building → testing → reviewing → approved → done`, with `changes-needed` (back to the developer) and `blocked` (needs the user) at any point.

**Rules for every role**
- Read the task file first. Work only on your own section, then set `status:` and `owner:` for the next role and add a line to the Log at the bottom (`- YYYY-MM-DD role: what happened`).
- One task = one branch = one git worktree (`claude -w T-NNN`). Never build a task on `main`.
- If something in the spec or plan is wrong or missing, don't guess: write the question under "Open questions", set `status: blocked`, and stop.
- Keep to the task's scope. Note other problems you find under "Found along the way" instead of fixing them.
- Only the `feature-keeper` edits `docs/FEATURES.md`. Bugs go in the QA report or "Found along the way"; ideas go to `/features idea: …`. The keeper picks them up.

**Commands**: `/new-task <idea>` creates and plans a task; `/deliver T-NNN` runs build → test → review in one session; `/board` shows the board; `/features [idea: … | bug: … | question]` syncs or queries the feature list.
