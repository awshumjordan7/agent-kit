# Forge build lane

Use the default build lane for confirmed bugs, features, contract changes, and multi-phase work. The investigation is `recon.md`, short for a narrow ask and broader when reuse and caller mapping matter, and every build receives one plan review. A small, low-risk change needs no `recon.md` and gets the short plan and the short review brief (`SKILL.md` steps 1 to 3).

## What runs

| Step | Owner | Notes |
|---|---|---|
| Investigate | main session and scoped scouts | Diagnose before fixing: read the code path and capture live evidence before naming a cause. Map reusable patterns and affected callers. |
| Plan | main session | These sections apply to a full plan; a small, low-risk change uses the short shape in `SKILL.md` step 2. Open with a summary, then `## Why`, `## How it works` (`**Data:**`, `**Endpoints:**`, `**Screens:**`) and `## What the user sees`, in plain English for the user. State the public contract, files, acceptance criteria, access rules, risks, run settings, and one `## Tests` table with `Section`, `Test`, `Pins`, `How`, and `Why` columns; use `None: <reason>` when there are no tests. A plan that changes instruction files carries `## Changelog`, and its last phase writes those lines to CHANGELOG.md. |
| Plan review | configured reviewer | Build one prompt with the plan, investigation, excerpt pack, standards, and `plan-review-checks.md`; run the reviewers the builder's `PLAN_REVIEWERS` line names and fold in only findings that change the code or would make an acceptance criterion fail, plus every failed T, S or P check (other accepted findings are recorded as `deferred`); after each fold of a tracked round (not `--short`) the caller writes that round's rulings file at the printed `rulings_out` path; later rounds usually review only the changes and carry every earlier rulings file; the builder caps the rounds (`thresholds.planReviewRounds`, default 2) and refuses a plan over 80 KB or one that grew more than 25% (exit 68); and a big plan can be reviewed one phase at a time with `--unit` only after the user's OK (`--big-plan-ok`). A short plan gets the short review brief (`--short`): the plan and its excerpts only. |
| Confirm | user | The user confirms the plan, test table included, before the run starts, in chat or with an `approve-plan` control record (SKILL.md `## Control records`). On approval of a plan with `## Changelog`, the main session writes `<runDir>/user-ok.md` with the quoted approval and date, or the record line; ship-pr's changelog check needs it. |
| Workflow | `forge-core.js`, `args.lane='build'` | Implement (the implementer runs the repository's gate command as its last step and fixes its own failures), gate check (the same command, reused when the tree has not changed), general review (Codex, or Claude when Codex is skipped or does not return; Claude with provider `claude`) plus lenses on the local diff, triage, the capped fix loop (at most `MAX_FIX_ROUNDS` (2) rounds; each round that applies a fix runs the full gate once when a gate is configured and, when review items changed, is re-checked by a scoped Claude verifier), ship (one push and the PR), handoff. |

The `implementer` agent writes the code at its file's model and effort, whether or not `fullySpecified` is true.

## Phase loop

A plan with two or more `### Phase <id>: <title>` headings under `## Phases` runs one phase at a time:

1. Before the first phase, Forge switches to a new branch when the checkout is on the base branch or detached, as ship-pr does. A launch with `continueBranch` stays on that branch. Forge records the run in `<runDir>/phases.json`, which `run_context.py phases-save` writes with titles taken from the plan file. A failed write stops the run BLOCKED.
2. Each phase gets its own implementer turn (`implement-phase-<id>`) with the full plan as context and the instruction to implement only that phase.
3. The phase's files are committed as `Phase <id>: <title>` through `gate.sh --no-stages --commit`, and the SHA is recorded in `<runDir>/phases.json`.
4. The phase's implementer runs only the gate's lint stage on its changed files (gate mode `full` with a lint command). A format check goes last in a lint chain, so a formatting-only failure is the last thing left. The phase gate is the full check of that phase. In gate mode `full`, the phase gate (`gate-phase-<id>`) runs on that SHA with `gate.sh --sha` in `<runDir>/gate-checkout` while the next phase is implemented. Gates run one at a time. The last phase gets no gate of its own: after every earlier gate and its fix commits have settled, the final gate runs on HEAD over every run file.
5. A failed gate is collected at the next phase boundary, never while an implementer is editing. The phase commit and each fix-round commit run the repository's `format` command on the committed files first, when the gate entry sets one. The fix loop runs in the primary worktree, each applied round is committed as `Fix Phase <id> gate`, and that SHA is re-gated. The final gate, and any fix it needs, finishes before review.

Gate mode `none` keeps the phase commits, which still go through `gate.sh --no-stages`, and runs no gates. After the final phase, the review panel sees the whole branch diff once, the fix loop runs, and then the shipper pushes the recorded branch and opens one PR. Every diff starts at the merge-base with the base branch. A resumed run re-gates the pending and failed gates saved in `phases.json`, starts at the first uncommitted phase, and runs the final gate. The handoff removes the gate checkout; a run that stops for a judge or throws removes it directly.

A new session passes `resumeFromRunId` only after carrying the journal over with `workflow_carry.py` (see `SKILL.md` step 6).

## Evidence rules

- Put a `## Public API contract` in a full plan for any client, CLI, library, data shape, or externally visible behavior. Implementation and verification must preserve it. A short plan has no such section (`SKILL.md` step 2); a change that needs one is not small.
- When live behavior matters, build or keep a runnable evidence harness before feature work. Emit per-capability evidence with pass, fail, or blocked status.
- Harness and QA setup must be idempotent: use get_or_create/update_or_create, or clean up the rows it owns first, so the setup is safe to run twice against the same database.
- The post-fix verifier receives only the original post-triage findings, the implementer's per-finding explanations, and the fix diff. It marks each of those findings `RESOLVED` or `UNRESOLVED` and cannot add findings; unresolved items stay open for the next round or the BLOCKED handoff. Codex reports inaccessible live targets as implemented-unverified.
- When a deliverable mirrors a reference implementation, run both against the same target and compare observable results.
- Capture external contracts before confirmation. Build fixtures from captures, not guessed response shapes.

## Review panel

With review provider `codex`, Codex is the general reviewer and the Claude reviewer runs only when the Codex review does not return; with provider `claude`, the Claude reviewer is the general reviewer. Matching lenses run in parallel with the general reviewer. The Codex reviewer receives the validated diff file through `codex-exec.sh --inline-diff`. The Claude reviewer and path-selected lenses read that same file with the Read tool in ranges of at most 2,000 lines. Reviewers work independently and return file-and-line findings in the shared schema. When every changed file is docs, instruction text or config and none is an instruction file, the Codex reviewer is skipped, decisions.md records the skip, and the Claude reviewer runs instead. When the Codex review does not return, decisions.md records that the review ran on Claude alone and the run continues; when the Claude fallback also fails, the run is BLOCKED. Triage always runs.

The triage agent confirms each finding against current code. A confirmed LOW finding from a non-security reviewer, with no ruling and not in `fixedIds`, skips the fix loop and becomes a follow-up (decisions.md, PR Notes, handoff.md, `followups.md` and the return's `followups`), unless triage raises it to MEDIUM with `promote`; a LOW finding triage cannot decide also becomes a follow-up, not a ruling. Other confirmed findings, and gate failures, go through the capped fix loop: at most `MAX_FIX_ROUNDS` (2) rounds of decide, apply, then check. The `judge` agent decides the fix spec and applies a small fix set itself; otherwise the `implementer` agent applies only that spec. In gate mode `full`, every round that applies a fix runs the full gate once, with the same command the applier ran as its last step (`gate-fix-<round>` for review-fix rounds), so a passing applier result is reused; a round the judge applied runs the gate fresh. A gate that fails after a review-fix round becomes a gate item for the next round. A fresh Claude reviewer re-checks only the review items fixed that round. The loop returns BLOCKED `fix-cap` at the cap and BLOCKED `no-progress` when a round shrinks neither the open review set nor the failing gate count. Rejected, deferred, and cannot-decide review items stop the run for a human ruling. Before that stop, forge runs Ship (commit, push and the PR) when nothing is pushed yet, the loop is not blocked and the gate passes, so the work is on GitHub while the user decides. A resume after a ruling passes the stop's `fixedIds`, so findings fixed and verified before the stop stay closed, and every later round that applies a fix rechecks them.

## Repository gate modes

`gate.mode` is resolved per repository and defaults to `full`. Full mode retains the configured gate. Personal repositories use `none`: they have no tests, spawn no gate agent, and run no test, lint, typecheck, migration, or Semgrep command; Forge still creates the review diff with plain `git diff`.

Every build goes from the gate check to review, fixes and ship, with no pause; nothing is pushed before review. After the one push, the wait for GitHub's checks and the bot review (when `stages.ff_review` is on) start together, and each stops after 10 minutes at the latest. A failed check ends the run BLOCKED with the check named. Bot findings triaged real and worth fixing get one fix pass, one more push and one more checks wait. QA runs only by hand, on demand, with the overlay stage docs. Mode `none` skips the gate check and goes straight to review.

## Multi-repository work

Use a separate run directory and repository-specific `planPath` for each repository. Start the dependent repository's run as soon as the upstream phase commit and its captures exist, not when the upstream run ends. Each repository has its own gate mode and ship decision; never make one repository's shipper poll another run's artifact.

## What the user receives

The handoff includes the implementation summary, gate result, review disposition, the result of GitHub's checks, what the review bot found and which findings were fixed (or that it did not answer within 10 minutes), live-evidence status, manual QA checklist, decision log, a Follow-ups section listing the LOW findings not fixed in this run (with a pointer to `followups.md` when there are any), and branch and pull-request link. For `mode: none`, it states `gates: none (personal repo)`.
