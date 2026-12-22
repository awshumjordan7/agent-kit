# Changelog

One line per instruction change. A change adds its lines under today's `## YYYY-MM-DD`
heading, creating it at the top if missing. Each line reads `- <paths or area>: <reason in one sentence>`.
When a change fixes an inbox entry, cite it as `F-<n>.<h4>` in the CHANGELOG line: report_issue.py prints it when the entry is filed, and `python3 ~/.claude/scripts/inbox_status.py cite F-<n>` (or `list` and top15.md) prints it for an existing entry. The installer closes it with `inbox_status.py sync-changelog` once the change is installed. Older lines cite I-xxx and C-xxx ids, which map to no entry.

## 2026-12-21
- core/settings.fragment.json, README.md: Opus 5.6 gets its own `modelSettings` entry at xhigh, because Claude Code ignores the top-level `effortLevel` in user settings for Opus 5.5 and newer.

## 2026-12-16
- core/hooks/context_guard.py, core/agents/*.md: a turn guard tells a kit subagent 12 and 4 turns before its maxTurns how many turns are left; the agent files say to save work and return a result marked `PARTIAL (turn limit):` (F-565.27a9).
- core/agents/judge.md, core/agents/triage.md, core/agents/implementer.md, core/skills/forge/references/forge-core.js: the fix decider, triage and fix applier save progress to run-dir files; forge continues a stopped one with a fresh agent that reads the file, keeps what was decided, and scales continuations with the item count (F-565.27a9, F-566.19f4).
- core/skills/forge/references/forge-core.js: a turn cap resets the two-nulls count; gate settings are found for `<repo>-wt/<name>` worktrees, so implementers are told to lint; dry-run gains `dryRunTurnCap`.
- core/agents/judge.md, core/agents/implementer.md, core/skills/forge/references/forge-core.js: fixes may not weaken production checks or plan rules; test-only findings are fixed in the test.
- core/references/change-outside-forge.md, core/references/brief-template.md: turn-limit and fix-round rules for work outside forge.
- core/skills/forge/scripts/build-plan-review-prompt.sh, core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md, core/profile.default.json: plan review defaults to 2 rounds, refuses plans over 80 KB, part reviews and rounds after more than 25% growth without the user's words (exit 68, `--big-plan-ok`), and runs rounds after the first at high effort (F-564.9996).
- core/skills/forge/references/plan-review-prompt.md, core/skills/forge/references/plan-review-prompt-delta.md, core/skills/forge/references/plan-review-prompt-short.md, core/skills/forge/references/codex-prompt-contract.md, core/agents/plan-reviewer.md, core/skills/forge/SKILL.md: reviewers report only gaps that change the code or fail an acceptance criterion; only those and failed plan checks are folded, other accepted findings are recorded as deferred.
- core/references/change-outside-forge.md, core/skills/forge/references/codex-wrapper.md, core/CLAUDE.md: callers outside forge ask the user before a review in parts, and pass the builder's Claude effort.
- core/skills/forge/references/forge-core.js: the after-fix verify reviewer runs at medium effort.
- core/skills/forge/scripts/codex-exec.sh, core/skills/forge/references/codex-prompt-contract.md, core/skills/forge/references/codex-wrapper.md, core/profile.default.json: a Codex code review over its budget gets one finish-now turn instead of losing its work.
- core/skills/forge/references/cost-controls.md, core/skills/forge/SKILL.md, docs/modules/codex.md, README.md: state the new limits and efforts.
- core/skills/forge/scripts/build-plan-review-prompt.sh: `--unit` also omits, outside `## Phases`, other phases' bold-labelled blocks and table rows, so unit plan-review prompts and their excerpt packs shrink (gerbus B1b prompts were about 500 KB per unit before this change).
- core/skills/forge/SKILL.md: step 3 says what a unit omits and how a large plan labels its per-phase rules, scenarios and test rows.
- core/scripts/handoff.py: the successor opens where the old session lives (app, then a new window in the same tmux session, then Mac Ghostty, then a Windows Terminal tab retried once on the vsock error); WSL is also detected from `/proc/sys/kernel/osrelease`, which works inside tmux (inbox F-276.77a2).
- core/scripts/handoff.py, core/references/state-template.md: the "DONE in Next" notice fires only for DONE used as a status tag (leading `DONE:`, `[DONE]`, `(DONE)`, or a trailing `- DONE`), not for the word inside a sentence (inbox F-382.5224).
- core/skills/forge/references/forge-core.js: an implementer result whose `error` is junk (`{}`, `{{null}}`, `{"":null}`, `null`, empty text) no longer fails the run, Workflow `args` that arrive as a JSON string are parsed, and a gate with no files selected ends the run BLOCKED without a fix loop (inbox F-424.00d3, F-383.6157, F-64.d538).
- core/skills/forge/scripts/gate.sh, core/skills/forge/references/gate-commands.md: with `--base` and no `--files` and a clean tree the gate selects the branch's changed files, and a gate with no files selected returns `passed:false` ("no files selected: no changed file is left to gate ...") unless `--allow-empty` is given (inbox F-64.d538).
- core/scripts/doctor.py, core/templates/doctor.toml.tmpl: doctor ignores `skills/.trash/**`, and the template's canonical Codex version is 6.3, so `install.py update` stops exiting 1 for those two causes (inbox F-26.f331).
- core/scripts/report_issue.py: new inbox entries get an id `F-<n>` (their line number) and no `read` field, the script prints the cite `F-<n>.<h4>`, a repeat of an open entry from the last 30 days is recorded as a recurrence line, and `--new` always files a new entry.
- core/scripts/inbox_status.py: new script that closes inbox entries in status.jsonl, closes entries a CHANGELOG line cites, prints an entry's cite, lists the top open issues, and seeds the status file from the 2026-12-16 audit.
- aisetup/cli.py: after a successful install or update, the installer runs `inbox_status.py sync-changelog` on the installed tree's CHANGELOG and writes the top-15 list to `<home>/feedback/top15.md` when it is missing, 7+ days old or older than status.jsonl; both use the home's feedback dir, and a failure or 30-second timeout prints one line and leaves the exit code alone.
- .github/scripts/check_changelog.py: an added CHANGELOG line with a bare inbox cite `F-<n>` (no `.<h4>`) fails the check, because the installer cannot close it.
- core/CLAUDE.md: report_issue.py prints the entry's cite or the open entry it recorded a repeat of; refile with `--new` for a different issue.
- CHANGELOG.md: fixes cite inbox entries as `F-<n>.<h4>` (from report_issue.py or `inbox_status.py cite`), which the installer closes with `inbox_status.py sync-changelog`.
- core/agents/implementer.md: the implementer gets a tool list (Bash, Read, Edit, Write, Grep, Glob, Monitor, TaskStop, ToolSearch, Context7), so it no longer carries every MCP tool and the deferred-tool list.
- core/agents/reviewer.md, core/agents/judge.md: reviewer and fix decider start without CLAUDE.md, grep the repo's CLAUDE.md or AGENTS.md when a finding or fix turns on a convention, and write text a person reads in plain words; the reviewer flags new code that repeats a helper it sees, and the judge reads code-standards.md and matches existing patterns before it writes a fix spec or edits code.
- core/agents/lens.md, core/agents/handoff-writer.md, core/agents/codex-wrap.md, core/skills/forge/references/forge-core.js, core/skills/forge/SKILL.md, core/skills/forge/references/cost-controls.md: forge's lens, handoff and Codex-wrapper steps run on their own agent files with a tool list; lens and codex-wrap load no CLAUDE.md.
- core/CLAUDE.md: every Workflow agent() call names an agent type.
- core/scripts/doctor.py: the explicit-model check passes an agent() call that names an agent type or a model.
- core/skills/forge/references/forge-core.js, core/skills/forge/references/build-lane.md: a phased implementer runs the gate's lint stage on its changed files before it returns, and a format check goes last in a lint chain.
- core/skills/forge/scripts/codex-exec.sh: a Codex start or resume exits 80 before sending a prompt when the newest Codex log shows the 5-hour window at 97% or more; `CODEX_USAGE_PRECHECK=off` skips the check when the window restarted early.
- core/skills/forge/references/forge-core.js, core/agents/judge.md, core/agents/triage.md, core/skills/forge/references/cost-controls.md: the fix decider (already on Opus) gets no Opus retry after ending without a result, and the fix decider and triage get 80 turns (was 40).
- core/agents/scout.md, core/hooks/require_agent_model.py, core/skills/forge/references/forge-core.js: scout and the forge handoff writer run on Sonnet (was Opus); the handoff writer retries once on Opus when it returns nothing.
- core/skills/forge/references/forge-core.js, core/skills/forge/SKILL.md, core/skills/forge/references/cost-controls.md, core/skills/forge/references/build-lane.md: with review provider codex, the Claude code reviewer runs only when the Codex review does not return, and a run continues on that Claude review instead of stopping.
- core/skills/forge/scripts/build-plan-review-prompt.sh: warns when an earlier plan-review round has a rulings file but no review.
- core/hooks/context_guard.py: the main-session handoff notice comes at 300k tokens, with a second notice at 400k.
- core/agents/implementer.md, core/agents/worker.md: each single wait stays at or under 270 seconds (the worker's done-file wait was 540).
- core/skills/forge/SKILL.md: do not resume a run that is still running.
- core/skills/forge/scripts/codex-exec.sh: code reviews paste up to 1,200,000 characters of the diff inline (was 160,000); a longer diff is still cut at that limit.
- core/skills/forge/scripts/gate.sh: a Python file under `tests/` not named like a pytest test module (conftest.py, fakes) now runs its tests folder instead of being passed alone to pytest, which collected nothing.
- core/skills/forge/scripts/build-plan-review-prompt.sh, aisetup/profile.py, core/profile.default.json, docs/overlay.md: plan reviews track rounds per plan or unit, count a round once its rulings file is written, and cap them (`thresholds.planReviewRounds`, default 3, `--extra-round` with the user's words).
- core/skills/forge/scripts/build-plan-review-prompt.sh, core/skills/forge/references/plan-review-prompt-delta.md, core/skills/forge/references/codex-prompt-contract.md: rounds after the first send only the changes, the sections they touch and an outline, carry every earlier rulings file, and ask the reviewer to confirm accepted findings were fixed; the builder prints the Codex start and watch commands.
- core/agents/plan-reviewer.md: a Claude plan reviewer (Fable) joins Codex on round 1 and replaces it when Codex is out.
- core/skills/forge (SKILL.md, references/build-lane.md, references/codex-wrapper.md, references/cost-controls.md), core/references/change-outside-forge.md, docs/modules/codex.md, README.md: plan review follows the builder's `PLAN_REVIEWERS` line, rulings files and round cap.
- core/skills/forge/scripts/build-plan-review-prompt.sh: a bare filename that matches several repo files resolves to the one the plan or recon names by full path, and names that stay ambiguous get their own `Ambiguous:` line.
- core/skills/forge (SKILL.md, references/codex-wrapper.md): a `--unit` build warns about a stale `plan-review-prompt.md`, and callers send the printed `PLAN_REVIEW_PROMPT` path.
- core/skills/forge/scripts/codex-exec.sh: a ChatGPT usage limit now exits 80 `CODEX_USAGE_LIMIT` with its reset time.
- core/skills/forge/scripts/codex-exec.sh: a shared marker makes later Codex runs fail before starting a session until the reset time.
- core/skills/forge/scripts/codex-exec.sh, core/profile.default.json: a plan review killed at its budget cap gets one finalize turn that writes the review from what Codex already read (`finalizeOnCap`).
- core/skills/forge/references (forge-core.js, codex-wrapper.md, codex-prompt-contract.md, cost-controls.md): forge treats a usage limit as terminal and says to relaunch after the reset time.
- core/skills/forge/scripts/build-plan-review-prompt.sh: plan reviews put the plan's own cites first in a merged 240 KB excerpt pack and list the cites left out.
- core/skills/forge (references/plan-review-prompt.md, references/plan-review-prompt-short.md): plan reviews give a verdict per check and end with a "Not checked" list.
- core/profile.default.json: plan reviews default to 120 Codex tool calls and 320 KB of tool output.
- core/skills/forge (scripts/build-plan-review-prompt.sh, SKILL.md, references/build-lane.md), core/references/change-outside-forge.md: plan reviews accept `--rulings` for settled points and `--unit <phase>` for one phase at a time.
- core/skills/forge (gate.sh, forge-core.js, references/gate-commands.md, references/build-lane.md): gate entries can name a `format` command with `formatExtensions`, which forge's phase and fix-round commits run on eligible files before staging, so those files no longer fail format-only checks.
- core/agents/plan-reviewer.md, core/agents/scout.md, core/skills/forge/SKILL.md: plan-reviewer gets maxTurns 80 and writes a `DRAFT` output file right after reading its prompt (a `DRAFT` file is not folded as a finished review), and scout writes its OUTPUT file as its first call; both update it as they go, so a turn cap leaves a draft (inbox F-557.2329, F-561.409c, F-563.252b, F-560.0703, F-531.9e1c).
- core/skills/forge/references/forge-core.js: a Claude agent call that throws a usage-limit, 401/403 or login error, or two plain runtime nulls in a row, now stops the run with a named cause and starts no further agent, retry or gate fix round; each plain null is logged.
- core/agents/runner.md, core/skills/forge/references/forge-core.js: the runner treats relayed user text as context and still runs its command, and forge stops before the phase loop when the phase-branch step returns a name git would reject, `HEAD` or a base branch (inbox F-562.b918).
- core/skills/forge/scripts/gate.sh, core/agents/implementer.md: gate.sh splits `--files` only at commas outside parentheses, so an annotated entry reaches its literal-first lookup whole, and the implementer is told to list bare paths (inbox F-347.eebe, F-501.847f, F-502.4a11, F-519.9dad).
- core/agents/lens.md, core/skills/forge/references/claude-reviewer-contract.md, core/skills/forge/references/forge-core.js: lens, reviewer contract and the Claude reviewer prompt now agree that a grep of AGENTS.md/CLAUDE.md is the one repository read that need not confirm a diff line, and the lint prompt states its three-run limit before it refers to it (PR #140 follow-ups).
- core/skills/forge/scripts/codex-exec.sh, core/skills/forge/references/cost-controls.md, core/skills/forge/references/codex-wrapper.md, core/skills/forge/references/forge-core.js, core/profile.default.json: Codex startup `error` items no longer count as progress (so the zero-progress fresh retry fires), a mid-work stall with no answer gets one same-thread "finish now" resume before exit 75 (`watch` waits on a `<log>.rescue` marker), forge no longer retries `CODEX_STALLED`, and the stall timeout default is 600 s (inbox F-410.d336, F-428.8eca, F-470.2f11, F-481.4d93, F-486.16f9, F-555.47f6).
- core/skills/forge/references/codex-wrapper.md: says `codex-exec.sh --role <r>` takes Codex settings from `codex.roles.<r>` whatever the provider says, and exits 65 when a role set to a non-codex provider has none; role resolution was already fixed in f13f809 (inbox F-176.57e6, F-246.d16b).
- core/skills/forge/scripts/build-plan-review-prompt.sh, core/skills/forge/SKILL.md: `--unit` no longer treats an inline fence line outside `## Phases` as a fence opener, says "1 row" in the omitted-rows note, and step 3 now says an omitted block runs to the next `**` line or heading (PR #142 follow-ups).
- core/scripts/wait_for.sh, core/agents/worker.md, core/references/brief-template.md: waits on a done-file, a pid, a port or "no other matching process" go through one script that cannot match its own shell or another waiter, so a brief no longer hands out a `pgrep -f` loop that never ends (inbox F-132.e330, F-136.f365, F-150.66f2, F-388.71e9, F-401.4de8, F-539.b91c).
- aisetup/cli.py, core/scripts/inbox_status.py, core/scripts/report_issue.py: inbox-step failures and `cite` misses go to stderr, the installer flushes stdout before its child runs, and the recurrence hint joins its whitespace (PR #141 follow-ups).
- core/scripts/handoff.py, core/skills/forge/scripts/gate.sh: the successor script takes a `flock` lock and exits at once while an earlier successor still runs, so the one wt.exe retry cannot start a second successor, and the worktree and empty-selection gate failures write separate logs (PR #143 follow-ups).
- core/skills/forge/scripts/gate.sh, core/skills/forge/references/gate-commands.md: a `--only lint` gate call without `--sha` or `--commit` writes an empty diff and is never reused, so a lint-only check no longer diffs the whole dirty tree.

## 2026-12-14
- core/hooks/context_guard.py: skips the 400k handoff notice for a session whose workflow-maxxing auto-handoff switch is off (flag file in the guard's state folder), and ignores payloads whose session id is not a plain id.

## 2026-12-11
- core/profile.default.json, core/scripts/doctor.py, core/skills/forge/references (cost-controls.md), modules/codex, docs/modules/codex.md: Codex runs on gpt-6.3-astra at xhigh instead of gpt-6.1-sol (forge roles) and gpt-6-sol (Codex CLI default), and the model-name check is canonical on 6.3 (user request 2026-12-11).

## 2026-12-07
- core/skills/forge/references/forge-core.js: the PR body's Follow-ups list keeps at most 3 behaviour-relevant items as plain sentences, because the full list of low findings was noise for reviewers (user request 2026-12-07).

## 2026-12-03
- core/hooks/context_guard.py: the handoff notice moves from 280k to 400k tokens, because Claude Code 2.1.335 lets a session grow to 400k before its new default compaction (user request 2026-12-03).
- core/settings.fragment.json: `autoCompactEnabled` and `idleCompaction` default to false, so a long session hands off at 400k instead of being compacted (user request 2026-12-03).

## 2026-11-30
- core/skills/design-audit: add the design-audit skill to core, generalized from a private layer, with five behavioural-psychology checks, duplicate checks merged and a `references/extend-*.md` extension point.
- core/skills/dx-audit: add the generic dx-audit skill to core with repeat-safe request, rate-limit and deprecation checks, duplicate checks merged and a `references/extend-*.md` extension point for layer-specific measurement steps.

## 2026-11-24
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md, core/agents/triage.md: a confirmed LOW review finding from a non-security reviewer no longer enters the fix loop and is listed as a follow-up unless triage raises it to MEDIUM, because LOW items were 91 of the 129 items the fix decider handled in a project's last 10 forge runs, where fix rounds took 28% of agent time (user request 2026-11-24).

## 2026-11-16
- core/CLAUDE.md, core/references/change-outside-forge.md: a small, low-risk change is judged by what it touches, not by a count of files, and gets a short plan, a quick plan review and no plan page (user request 2026-11-16: "i dont like the 3 file limit").
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md, core/skills/forge/references/plan-review-prompt-short.md, core/skills/forge/references/codex-wrapper.md: forge's plan steps describe the short plan and the short review brief, because the measured median review brief was 66,554 bytes and a plan review took about 5.5 minutes.
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md, core/skills/forge/references/implement-mode.md: a build run reviews before it pushes and the code-writing agent runs the gate once, because 68 of 95 measured runs pushed more than once and tests ran 779 times.
- core/skills/forge/references/cost-controls.md, core/skills/ship-pr/SKILL.md: forge waits for GitHub's checks in its own step, beside the review bot for at most 10 minutes, and fixes bot findings that are worth fixing (user request 2026-11-16).

## 2026-11-14
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md, core/skills/forge/scripts/control_record.py, core/skills/ship-pr/SKILL.md: forge accepts one control record that the workflow-maxxing app writes before a plain `go` message, as the plan approval (with the review provider and auto rulings) or the rulings, because app buttons must not put order words into the message Workflow relays to every agent (I19).

## 2026-11-13
- modules/workflow-maxxing/module.toml, README.md: the workflow-maxxing module installs on Linux too, because its hook uses only an AF_UNIX socket and the app now runs on Linux (WSL2).
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md: a forge plan gains `## Why`, `## How it works` and `## What the user sees`, written in plain English, because the user wants the plan to say why it is built, how it works and what the user will see (2026-11-12).
- core/skills/forge/references/plan-artifact.html: the plan page opens with four plain blocks and puts the rest in tabs, and the "Reply go to approve the plan" box is removed (user request 2026-11-12).

## 2026-11-12
- core/agents/shipper.md, reviewer.md, security-advisor.md, scout.md, worker.md: each agent gets a `tools:` list of the tools it has used, because a start with no list measured 23,405 to 40,708 tokens against 4,148 to 13,387 with one.
- core/references/brief-template.md, core/CLAUDE.md, core/agents/scout.md, core/agents/security-advisor.md, modules/marketing/skills/market-research/SKILL.md: the sub-agent brief has four parts (goal, boundaries, known, output) and is the prompt itself, per the user's 2026-11-12 request to cut it to what Anthropic's guidance names.
- core/CLAUDE.md, core/skills/forge/SKILL.md: a question that asks the user to decide is written in plain words and says why an option is recommended (user request 2026-11-12).
- core/CLAUDE.md, core/agents/scout.md, core/agents/worker.md: a cause is measured before it is stated, or reported as not established (user request 2026-11-12).
- core/skills/forge/SKILL.md, core/skills/forge/references/build-lane.md: a resume after a ruling passes `fixedIds`, so findings the earlier launch fixed and verified start closed and the run does not stop for a second ruling on them.
- core/agents/runner.md: a new Haiku agent with two tools runs forge's command-only steps, because a start with every tool measured 44,591 tokens against 4,960 for a short tool list.
- core/skills/forge/references/cost-controls.md: `gate` and `runCommand` take their model from the `runner` agent file.
- core/agents (reviewer.md, security-advisor.md): Fable runs at high effort instead of xhigh, because the 2026-11-12 usage audit found the review stages cost about six times more per forge run and no gain from xhigh was measured.
- core/agents/judge.md: the judge runs on Opus at xhigh instead of Fable at high, per the user's 2026-11-12 request.
- core/agents (shipper.md, browser.md): the shipper and the browser run on Sonnet again instead of Opus.
- core/hooks/require_agent_model.py, README.md, docs/modules/codex.md, core/skills/forge/references/cost-controls.md: the stated models and efforts match the agent files.

## 2026-11-11
- core/references/state-template.md: STATE.md gets an optional `Session model` header line so a workstream can keep its model across handoffs without changing the saved default.
- core/scripts/handoff.py: the successor starts with `--model` and `--effort` when STATE.md names a session model.
- core/agents/implementer.md, core/skills/forge/references/cost-controls.md: the implementer runs at medium effort instead of high, per the user's 2026-11-11 request.
- modules/workflow-maxxing/hooks/workflow_maxxing_status.py: forward the hook's permission_mode, so the app can restart a terminal session in its current mode.

## 2026-11-10
- core/CLAUDE.md: cut from 198 lines to 104, per the user's 2026-11-10 request to remove bloat. Lines that other text already states, the MCP Usage section and the wait recipe for sub-agents are deleted.
- core/CLAUDE.md, core/skills/forge/references/code-standards.md, core/scripts/doctor.py, aisetup/compose.py: the Don't, Comments and Tests rules live only in code-standards.md, which is now edited by hand, because forge already sends it to every agent that writes or reviews code. The doctor check and the installer step that generated it are removed.
- core/skills/forge/references/code-standards.md: the Don't list drops "Start implementing before confirmation", which the Confirm step in core/CLAUDE.md already states, and the modern-typing rule, which current models follow by default.
- core/references/change-outside-forge.md, core/CLAUDE.md: the steps for a change outside forge move to a reference file, because they matter only when code is written.
- core/CLAUDE.md: the plan question becomes a plan decision that Claude makes and states without asking, and Rapid-Fix Mode treats the request as the go, per the user's 2026-11-09 request.
- core/CLAUDE.md, core/skills/forge (SKILL.md, build-lane.md, implement-mode.md, plan-review-prompt.md, review-checklist.md, plan-artifact.html, render_artifact.py, code-standards.md), core/skills/brainstorming/SKILL.md: tests cover the critical path only, Claude chooses them, and plan approval covers them with no separate "tests yes".
- core/skills/ship-pr/scripts/ship_record.py, core/CLAUDE.md: the plan decision is no longer recorded, the `answer` subcommand is removed, and the ship check requires only a current code review.
- core/skills/forge (SKILL.md, build-lane.md, forge-core.js, run_context.py), core/skills/ship-pr/scripts/ship_record.py, modules/sandbox/settings.fragment.json: a build run no longer pauses before ship, per the user's 2026-11-10 request. The checkpoint, the smoke relaunch and the `PRE_SHIP` status are removed, and a failed ship is retried by running the shipper by hand.
- core/skills/forge (SKILL.md, forge-core.js): the `quick` and `dev` lane aliases and the agent cap are removed. Neither was used: 0 alias launches in 218 runs and 0 cap stops in 127 run dirs.
- core/skills/ship-pr/SKILL.md, core/skills/forge/references/forge-core.js: a PR body has the sections Problem, Fix, How to verify and Notes, and a later push edits only what is now wrong.
- core/agents/reviewer.md: the 30-tool-call budget number is deleted, per the user's 2026-11-10 choice.
- core/CLAUDE.md: the 25-word limit and the semicolon ban are deleted, the noun limit becomes plain guidance, "Never skip steps" names Rapid-Fix Mode as the one shortcut, and the two review commands carry their required `--run-dir` and `--repo-dir` flags.
- core/skills/forge/references (build-lane.md, cost-controls.md, codex-wrapper.md, recon-template.md, implement-mode.md, forge-core.js), core/skills/brainstorming/SKILL.md: prompt audit fixes remove text that contradicts current forge behavior, a duplicate rule, a dead `login_mode` line and a `/tmp` title file path.
- core/CLAUDE.md (delegation rules), core/agents (reviewer.md, scout.md, worker.md), modules/sandbox/CLAUDE.fragment.md, core/skills/forge (SKILL.md, forge-core.js prompts, implement-mode.md, recon-template.md, artifacts.md, claude-reviewer-contract.md, cost-controls.md), core/skills/brainstorming/SKILL.md: the medium and low prompt audit rows give bare rules their reason, drop capitals and fixed number limits, soften lines that push delegation, and remove dead text.
- docs/release-order.md: the update command runs from the agent-kit checkout, because the overlay has no install.py.
- core/settings.fragment.json, README.md: the kit default session moves from Fable at high effort to Opus at xhigh effort, because Fable 5.2 costs too much as the orchestrator, and agent files keep their own models.

## 2026-11-09
- core/agents (all files), core/profile.default.json: the agent file is the only place for an agent's model and effort, and the values move to the 2026-11-09 list for Fable 5.2.
- core/agents/implementer.md, core/hooks/context_guard.py, forge docs: `claude-implementer` is renamed to `implementer`.
- core/agents/security-advisor.md: new read-only security agent on Fable at xhigh, used by hand and by the forge security lens.
- core/skills/forge/references/forge-core.js: tiers and the `impl` and `quick-impl` roles are removed, forge passes a model only for roles with no agent file, `changedFiles` is renamed `runCommand`, and the security and dx-audit lens patterns are fixed.
- core/settings.fragment.json: the kit default session is Fable at high effort.
- core/hooks/require_agent_model.py, core/CLAUDE.md: an agent call names an agent type and passes a model only to override the agent file.

## 2026-10-21
- core/skills/forge/references/forge-core.js, core/skills/forge/scripts/run_context.py: checkpoint facts and checkpoint.json no longer carry the always-empty `command` field, which haiku echo agents filled with the command they ran, so the digest missed and forge stopped BLOCKED at the pre-ship checkpoint and on checkpoint relaunches (inbox 2026-10-20 and 2026-10-21). The unused `checkpoint-save --script/--command` path is removed.
- core/skills/forge/references/forge-core.js: a checkpoint save or load whose facts miss now says the facts check failed, instead of "could not be read" or "could not be written".
- core/skills/forge/SKILL.md: the smoke relaunch note says the checkpoint saves no command.
- core/skills/forge/scripts/build-code-review-prompt.sh, core/skills/ship-pr/scripts/ship_record.py, core/CLAUDE.md, core/skills/ship-pr/SKILL.md, core/skills/forge/references/codex-wrapper.md: the review prompt forwards `--exclude` so stray dirty files leave the diff and snapshot (I-012). ship_record keeps the plan answer and verdicts per `--label` and still reads old records, and the review command takes the same label, so a follow-up no longer overwrites the first change (I-480).
- core/skills/ship-pr/SKILL.md, modules/sandbox/CLAUDE.fragment.md, core/scripts/git-net.sh: the branch checkout runs through git-net.sh. The sandbox note says git diff lists unreadable tracked env files as deleted, and says to confirm such a deletion with a bare git-net.sh call before reporting it (I-424).
- core/CLAUDE.md, core/skills/forge/references/artifacts.md: a SHIP ANYWAY relaunch uses a new brief file (I-485), and a worker whose run dir is outside its cwd publishes from its scratchpad (I-484).
- core/skills/forge/references/forge-core.js: the fix decider sees open items as D1..Dn mapped back by position, as triage does, so a short id is no longer dropped as unknown. Stored results and history keep the long ids (I-489).
- modules/sandbox/settings.fragment.json, core/skills/forge/SKILL.md: workflow_carry.py is excluded from the sandbox and documented with its full spelling, so the cross-session journal carry can write (I-486).

## 2026-10-20
- core/skills/forge/scripts/codex-exec.sh: the CODEX_STARTED watch command prints the `~/.claude` spelling, so it runs as printed outside the sandbox (I-462), and the usage header names the `--inline-diff` first-line rule (I-440).
- core/skills/forge/references/forge-core.js: every agent that runs one assigned command is told a relayed user remark about not running steps does not cancel it (I-010).
- core/skills/forge/references/forge-core.js, core/skills/forge/SKILL.md: triage always sees the full finding list, so on a replayed rulings resume a prior drop holds unless a ruling names that finding (I-052).
- core/skills/forge/references/forge-core.js: the built-in design lens default matches `.tsx` only (I-468).
- core/scripts/handoff.py, core/references/state-template.md: handoff.py moves Next entries tagged `(superseded by ...)` to STATE-archive.md and warns past 30 KB. The template keeps Goal to standing rules and tags summary lines verified or inferred (I-035, I-474). handoff.py's DONE close list now reads `## Next (...)` headings too.
- .github: a CI workflow parses every Workflow script as the runtime does, because `node --check` passes a broken forge-core.js (I-021).
- core/skills/forge/scripts/build-code-review-prompt.sh, core/skills/forge/references/codex-wrapper.md: with `PROVIDER codex` the script also prints the exact `codex-exec.sh` start and watch calls, so a manual review no longer starts without `--inline-diff` and wastes a Codex turn on a missing diff (inbox 2026-10-19 and 2026-10-20, entries with no I-xxx id).
- core/skills/ship-pr/scripts/ship_record.py: the ship check passes only when the recorded code-review verdict approves (`approve` or `pass`, with an optional `REVIEW:` prefix), so a `request_changes` review no longer reads as ready to ship.
- core/skills/forge, aisetup/profile.py, core/profile.default.json, docs/overlay.md: forge picks `quick-impl` from `fullySpecified` alone and drops the planned-source-file count and its `quickReviewThreshold` setting, which changed the role in 1 of 49 past plans.
- core/skills/forge: the launch check refuses a launch whose `forgeConfig.gate` differs from the forge.config.json that gate.sh reads, so the gate forge plans for is the gate that runs.
- core/CLAUDE.md: AskUserQuestion hides text written before it in the same turn, so findings and answers go out in their own turn first (I-475).
- modules/sandbox/CLAUDE.fragment.md: `ps` and `pgrep` fail in the sandbox, so a server is checked by its port with curl or nc (I-441).
- core/agents/scout.md: scouts never fetch, pull or clone, `--dry-run` included, after a scout ran `git fetch --dry-run` (I-461).
- core/agents/worker.md: a `with-env.sh` job puts the done-file chain inside its quoted `bash -c` argument, and the wait also stops on the exit line when with-env.sh fails first (I-463).
- core/skills/forge/SKILL.md: a passing pre-ship smoke goes straight on to ship and review, and a failing one stops BLOCKED (I-451).
- core/profile.default.json: the design lens default matches `.tsx` only, so backend `.ts` changes no longer start a design audit (I-468).
- aisetup/compose.py, README.md, docs/modules/codex.md: backup pruning also keeps the newest 10 runs (restic-style keep-last OR keep-within), so an install after more than 30 days without one no longer deletes every restore point.
- core/CLAUDE.md, core/skills/forge/references/code-standards.md, modules/playwright: rules stated twice are merged into one statement each (17 installed lines, no rule dropped), and the playwright fragment's rule moves into core's web-and-browser line.
- core/scripts/doctor.py, core/templates/doctor.toml.tmpl: a `claude-md-size` WARN when the installed CLAUDE.md passes `thresholds.claude_md_max_lines` (default 250).
- core/skills/forge, core/skills/ship-pr/SKILL.md: forge's `continueBranch` and `continueFrom` launch args add a build run's commits to an open PR's branch, with no new branch or PR, reviews from `continueFrom` (or the whole PR with `continueScope: "pr"`), and the PR's title and body kept.
- core/skills/forge/SKILL.md, core/skills/brainstorming/SKILL.md: a plan carries a `## Changelog` section only in repositories that track `.github/scripts/check_changelog.py`, matching ship-pr's check, so a product-repository plan no longer adds a CHANGELOG.md.
- core/skills/ship-pr/SKILL.md: the changelog check runs only in repositories that track `.github/scripts/check_changelog.py`, because product repositories keep no CHANGELOG.md, so a branch there that touched AGENTS.md or an agent or skill file could never ship.

## 2026-10-19
- core/skills/forge/scripts/run_context.py, core/skills/forge/scripts/gate.sh, core/skills/forge/references/gate-commands.md: `--base` prefers `origin/<base>` only for a remote branch name, so `--base HEAD` (and in run_context.py `HEAD~n` or a sha) diffs from that commit instead of the whole branch (here-0610, -0612, -0613, -0618).
- core/skills/forge/scripts/build-code-review-prompt.sh, core/skills/forge/references/codex-wrapper.md: say what each `--base` form reviews, and give the `git show --cc --format=` merge-review recipe.
- core/skills/forge/scripts/codex-exec.sh: `--inline-diff` accepts a combined merge diff that starts with `diff --cc` (here-0627).
- modules/sandbox/settings.fragment.json: drop the `~/.config/gh` credentials deny, because Claude Code 2.1.304 lets it override the `allowRead` entries for config.yml and hosts.yml, so every sandboxed `gh` call failed to read its config.

## 2026-10-16
- core/skills/forge/scripts/gate.sh: `--commit` stages a tracked file that matches .gitignore instead of silently dropping it (I-368).
- aisetup/cli.py: install and update warn on stderr when a later layer replaces an earlier layer's file with different content (I-122).
- core/skills/forge/references/forge-core.js: the cross-model BLOCKED text names the cause line and the resumeAttempt relaunch (I-104); a resume gates re-queued phases and the final gate at the branch HEAD, so a manual fix is checked (I-344); a run with no ticket links no Jira ticket (I-031).
- core/skills/forge (forge-core.js, SKILL.md, references/build-lane.md, codex-wrapper.md, cost-controls.md): remove the pre-ship smoke writer, which found 0 real defects in 12 stops; the run still pauses at PRE_SHIP, and `checkpointDecision` smoke with `smokeCommand` runs a named check.
- core/agents/worker.md, core/agents/scout.md: the done-file wait rule now lives in the agent files, since both agents skip CLAUDE.md; scouts run only foreground commands (I-003).
- core/agents/browser.md, core/agents/claude-implementer.md: browser writes one NOT RUN row per check before it starts and updates each row as it goes, so a turn cap keeps every finished check (I-016); implementers never run `git stash`, since linked worktrees share one stash list (I-320).
- core/references/state-template.md: STATE.md stays under about 30 KB with finished history moved to decisions.md (I-035); a QA verdicts line comes only from a qa-results read made in the session (I-113).
- core/skills/forge/references/forge-core.js, core/skills/forge/scripts/run_context.py: a turn-capped agent no longer aborts the build lane (I-401); ghEnvUnset matches worktree folder names (I-438); Bot Review compares repo names, not owner/name with a bare name (I-326); ship prompts use the launch base branch (I-449); the smoke writer gets the gate's test templates (I-398); read-plan checks the plan path it read (I-439).
- core/skills/ship-pr/SKILL.md, core/agents/shipper.md, forge-core.js SHIP_SCHEMA: after opening or updating a PR the shipper waits up to 10 minutes for its checks and reports failures (I-127).
- core/skills/forge/references/implement-mode.md, core/skills/ship-pr/scripts/ship_record.py: implement-mode runs are not exempt from the ship check; only build and review lanes are, because they ship before review (I-432).
- core/scripts/handoff.py, core/scripts/drift_report.py, modules/sandbox: drop the goal-change diff, the drift metrics files, drift_report.py and its review reminder; the handoff keeps the user log, the entry count and the section refusal, and counts `- [open ...]` questions with any suffix.
- modules/sandbox/CLAUDE.fragment.md: `git worktree add` and `remove` run through git-net.sh, because a sandboxed checkout cannot write tracked env files (I-424). Briefs name only the global with-env.sh, since a run-dir copy stays sandboxed (I-426).
- core/references/brief-template.md: OUTPUT paths are absolute and checked with `ls` before the final message (I-421, I-435). `gate.sh --files` takes one argument per path, quoted when needed, or one comma-separated argument (I-156).
- core/skills/forge/references/artifacts.md, core/profile.default.json: republishing a page over 100 KB goes to a worker (I-322). codex.roles review and plan-review name gpt-6.1-sol, with plan-review at xhigh (I-410).
- aisetup/merge.py: a later layer's `sandbox.filesystem.denyRead` entries are added to earlier layers' entries instead of replacing them. An overlay can block a file without dropping core's `.env` patterns (I-433).
- aisetup/update.py: update recounts how far agent-kit is behind the required version after ai-setup moves, so one install.py update brings agent-kit up when the new ai-setup commit raises requires_agent_kit, instead of installing the new ai-setup on the old agent-kit until a second run.
- core/scripts/doctor.py: the installed-files path check skips tokens that contain `[` or `\`, so a regex quoted in a skill (ship-pr SKILL.md's changelog patterns) no longer fails every install with "referenced path does not exist".
- core/CLAUDE.md: before a code change outside forge, the main session asks once whether to draft a plan (recommended for more than 3 files or a behavior change), gives the change its own run dir, and always runs a code review after the change. Rapid-Fix uses that question as its confirmation.
- core/skills/forge (scripts/build-code-review-prompt.sh, references/code-review-prompt.md, scripts/build-plan-review-prompt.sh, references/codex-wrapper.md, references/forge-core.js): a code review prompt can be built for any change outside forge for Codex or Claude reviewers; plan review works without recon.md; forge runs pass their run dir to the new ship check.
- core/skills/ship-pr (SKILL.md, scripts/ship_record.py): the shipper checks for a plan answer and a current code review and returns NEEDS_SHIP_CONFIRM when either is missing; generic rules from ai-setup's copy (branch from origin/<base>, scoped restaging with at most 3 commit attempts, token-failure stop, gh 404 check, existing-PR body update, PR text in $TMPDIR files, edge cases) now live in core.
- core/agents/browser.md, modules/playwright/module.toml: the browser agent's Playwright MCP gets clipboard read and write permission, so QA can read back what a Copy button wrote instead of failing with NotAllowedError; the browser's clipboard stays separate from the host's.

## 2026-10-15
- core/skills/forge (scripts/gate.sh, references/gate-commands.md): a new optional gate key, `testFileInfixes`, makes a changed file run its same-name test file (`x.ts` runs `x.spec.ts`) for repos that keep tests next to the source.
- aisetup (compose.py), docs/overlay.md: gate entry keys may use `{{answers...}}` and `{{layers...}}` tokens, rendered at install and update. An empty answer drops the entry. Templates now get question defaults for answers missing from the profile.
- core/references/brief-template.md: restore the rule that a brief handing over a trace.zip, HAR or auth storage-state file forbids printing its raw contents; it was deleted along with the trace-read.py helper.
- core/skills/forge/scripts/gate.sh: a `--files` entry that is a `tests` folder now selects that folder for the test run; before, the folder path had no trailing slash, so the gate skipped tests and passed (inbox 2026-10-15T13:28).
- core/hooks/lint_check.py: lint only .py files with ruff and drop the eslint branch, which ran from the session cwd and returned "couldn't find an eslint.config" on 106 js/ts edits with no real finding (I-341); the forge gate still runs eslint.
- core/hooks/context_guard.py, core/settings.fragment.json, core/agents/claude-implementer.md: drop the Stop registration, which only reset state, and run the implementer PreToolUse limits from the claude-implementer frontmatter, so the main session no longer starts the hook on every tool call.
- modules/sandbox/settings.fragment.json: exclude `run_context.py smoke-run`, so the forge smoke run can read tracked env files that the Bash sandbox hides.
- core/CLAUDE.md: drop the "External contracts are captured" bullet (worker.md, build-lane.md and the forge plan rules keep it) and the step that messages an optimizing-workflow session after filing an inbox entry.
- core/scripts (handoff.py, drift_report.py, report_issue.py): handoff.py no longer lists user-log entries missing from STATE.md in the successor prompt (I-372, I-373); drift_report.py drops its unreflected-rate line; report_issue.py drops the unused ack, claim and list commands and files entries as before.
- CHANGELOG.md: the header says to cite an inbox id (I-xxx or C-xxx) when a change fixes an inbox entry.
- core/skills/precommit-hook-env-failure, core/skills/forge/scripts/trace-read.py, core/references/brief-template.md, core/settings.fragment.json: remove the unused precommit-hook-env-failure skill (0 Skill calls since 10-01), the trace-read.py helper and its brief-template line (2 runs since 10-01), and the security-guidance plugin entry (the Semgrep gate covers it).
- core/skills/forge (forge-core.js, SKILL.md, references): remove the `auto` launch argument and auto-mode.md (0 of 37 runs used it); the plan confirmation, the tests approval and the PRE_SHIP pause always apply, and the workflow_carry.py resume rule moves into SKILL.md step 6.
- core/skills/forge (SKILL.md, scripts/build-plan-review-prompt.sh, references): fold the triage.md investigation file into recon.md (4 of 37 runs used it); a narrow ask fills only the template's first three sections.

## 2026-10-14
- core/skills/forge/references/forge-core.js: the implementer sets `error` only when the work failed (notes go in summary or unverified), and runs Semgrep through the semgrep MCP because the local CLI cannot write its log under the Bash sandbox.
- core/scripts/git-net.sh, core/scripts/with-env.sh, core/scripts/handoff.py, core/skills/forge/scripts/codex-exec.sh, install.py: a call that runs inside the Bash sandbox stops with exit 86 and a message naming the bare call to use.
- core/skills/forge/scripts/gate.sh, core/skills/ship-pr/scripts/resolve-base-branch.sh, core/scripts/drift_report.py: a sandboxed run prints the bare-call message (gate.sh also adds it to its JSON warnings; the other two only on failure).
- core/skills/forge (references/forge-core.js, references/codex-wrapper.md): every forge prompt that names an excluded script says to run it as one bare call, and the Codex review prompt spells out the start and resume commands instead of a `$MODE` variable.
- core/skills/ship-pr/SKILL.md, modules/sandbox/CLAUDE.fragment.md: amend, push, fetch and pull lines say "one bare call", and the sandbox fragment names the stop message.
- core/skills/forge (forge-core.js, SKILL.md, references): remove the automatic browser QA stage (sandbox QA, browser smoke, QA draft, post-fix refresh); QA now runs by hand with the stage docs, and the profile keys stages.sandbox and stages.qa_login are accepted and ignored.
- core/skills/forge: remove STATUS.json and status_merge.py; the handoff builds its Manual QA checklist from the acceptance criteria.
- core/skills/forge: plan-facts returns the acceptance criteria in the same call, and forgeConfig is now a required launch argument (the config reader agent is gone).
- core/skills/forge: the pre-ship checkpoint writes a smoke check on Opus medium instead of recommending ship, smoke or QA, and forge runs that smoke in the foreground before the pause and fails it when it changes the working tree; checkpoint.json drops recommendation, decidedBy and the plan hash.
- core/skills/forge: remove gate.sh --push, the parity stage, the inline gate diff, the implementation-summary file, reviewer disputes and triage-template.md.
- modules/sandbox: a new macOS-only module turns on Claude Code's sandbox for Bash, which blocks env-file and credential-folder reads at the operating-system level.
- core/hooks, core/settings.fragment.json, tests/secret_hook, .github/workflows/secret-hook.yml: the env-file hook and its tests are removed; the sandbox module replaces it.
- core/scripts, core/skills/ship-pr, core/skills/forge, core/references/env-recipe.md, core/agents/worker.md: network git and env-loaded commands go through two fixed scripts that run outside the sandbox.
- core/skills/forge/scripts/codex-exec.sh: the wrapper stops with one line instead of waiting forever when its lock folder cannot be created.
- core/layer.toml: register the sandbox module so the installer loads it when the profile turns it on.
- core/CLAUDE.md, core/agents/browser.md: sub-agents wait on a done-file in the foreground instead of Monitor or a pgrep -f loop, and the browser agent types sign-in passwords instead of refusing.
- core/hooks/context_guard.py, modules/sandbox: run handoff.py and the other excluded scripts as one bare call, and commit through git-net.sh so pre-commit hooks can read tracked files the sandbox hides.
- core/skills/ship-pr, core/skills/forge/SKILL.md, core/scripts/handoff.py: the attribution check skips base-branch commits; staging skips already-staged deletions and stops on a failed add; commits go through git-net.sh; the base-branch resolver takes the repo path; the unread handoff marker is removed.
- core/skills/forge (forge-core.js, SKILL.md, references/auto-mode.md): a fix loop that stops for a human ruling first commits and pushes the fixes it applied when the branch is shipped, the loop is not blocked and the gate passes, and the needsJudge and final returns list the decision lines and any uncommitted paths.
- core/skills/forge/references/forge-core.js: the shipper skips `git add` for staged deletions that are still absent and stops before committing when a git add fails.
- core/skills/forge/scripts/gate.sh: a test command no longer gets a file or folder that sits inside another of its targets, so pytest collects the whole folder.
- core/skills/forge/references/forge-core.js: the implementer and commit gate prompts say to run gate.sh as one bare call, since a pipe or redirect keeps it in the Bash sandbox where tests cannot read env files.
- core/skills/forge/references/artifacts.md, core/skills/forge/scripts/render_artifact.py, core/skills/forge/references (templates): only forge's plan and QA pages render from templates; other artifacts are worker-written following the artifact-design skill, and the generic template and render mode are removed.

## 2026-10-13
- core/hooks (block_secret_reads.py), core/settings.fragment.json: the regex secret-read hook is replaced by a check that blocks only Bash commands naming an env file and Artifact uploads of one; built-in deny rules cover the file tools.
- core/scripts (exposure_scan.py): a weekly scanner logs where secret-shaped values appeared in transcripts, without the values.
- core/CLAUDE.md, core/references/env-recipe.md, core/agents/worker.md, modules/marketing/skills/market-research: drop rules that existed only for the old hook's word heuristics and the inline sourcing route.
- core/skills/forge/references (cost-controls.md): mark the gpt-6-astra note as history so the model-name check, now canonical on 6.1, passes.
- core/hooks (ask_register.py), core/scripts/handoff.py, core/settings.fragment.json, aisetup/profile.py: the ask register start hook and handoff check are removed; no project on this machine used them, and ask_register_projects is now ignored.
- core/settings.fragment.json, core/CLAUDE.md, core/agents (shipper.md, worker.md), core/skills/ship-pr (SKILL.md), core/skills/forge/references (forge-core.js): attribution is turned off in settings, so the prose reminders to omit AI attribution are removed.
- core/hooks (doctor_daily.py, feedback_inbox.py), core/settings.fragment.json, aisetup/profile.py, core/profile.default.json, docs/profile.md: the doctor_daily and feedback_inbox hooks are removed because updates are manual, and the auto_update profile key is now ignored.
- core/settings.fragment.json: the skill-creator and pr-review-toolkit plugin entries are removed from enabledPlugins because they are unused.
- core/agents (reviewer.md), core/skills/forge/references (forge-core.js, cost-controls.md): the forge reviewer and checkpoint run on Fable at high effort, with an Opus xhigh fallback if Fable returns nothing.
- core/profile.default.json, core/skills/forge/references (cost-controls.md), modules/codex: Codex review runs on gpt-6.1-sol instead of gpt-6-sol.
- modules/memory, modules/codex (config.toml), core (layer.toml, profile.default.json), README.md: the memory module and the Codex context7 server are removed.
- core/hooks (context_guard.py): the context guard sends one notice at 280k tokens and no longer blocks Stop, replacing the 225k, 250k and 275k bands.
- core/hooks (block_secret_reads.py): the Artifact tool now blocks secret files passed through its `file_paths` and `files` arguments, which slipped past the old check (C-003).
- core/CLAUDE.md: a sub-agent puts the optimizing-workflow entry's path in its final message instead of messaging the session (C-135).
- core/skills/forge/references (claude-reviewer-contract.md): remove the stale manual-round review policy from the reviewer prompt, which the reviewer cannot act on (C-039).
- core/skills/forge/references (implement-mode.md, triage-template.md): point at `forge build` and the `build` lane verdict instead of the retired `forge dev`, QUICK and ESCALATE_TO_DEV names (C-044).
- core/skills/forge/references (build-lane.md): the checkout may be on the base branch or detached, as ship-pr does (C-180).
- core/skills/forge (forge-core.js, run_context.py): read phases.json through the digest-checked facts command, so an echo that changes a value is retried instead of trusted.

## 2026-10-09
- core/hooks (block_secret_reads.py): Read/Write/Edit block on credential-shaped files, secret paths and secrets/credentials folders instead of any bare credential word; /app/env.sh counts as an env file, and sourcing it for a run passes; grep -q/-c/-l on env files passes; 15 harmless Bash shapes no longer block; block messages name a working route.
- core/references/env-recipe.md: a relative `set -a; . .envs/<file>; set +a` is allowed; absolute paths use the runner script.
- core/CLAUDE.md: name your own files without credential words.
- core/skills/forge (forge-core.js, run_context.py, build-lane.md, SKILL.md): when every changed file is docs, instruction text or config, the pre-ship checkpoint agent is skipped (fixed ship recommendation, the run still pauses) and the Codex reviewer is skipped unless an instruction file changed.
- core/skills/forge (forge-core.js): decisions.md names the reviewer and severity on each dropped and confirmed review finding; forge-stats.py removed (no callers).
- core/skills/forge (forge-core.js, run_context.py, gate.sh): drop baseline.json; a fresh build launch needs a clean tree with no commits ahead of the base branch, and Ship stops when run files are left uncommitted (C-198).
- core/skills/forge/SKILL.md and references (build-lane.md, gate-commands.md): diffs and the Semgrep base start at the merge-base with the base branch; a new `localOnly` gate key keeps tracked local files out of every run, including phase commits.
- core/skills/forge (SKILL.md, forge-core.js, run_context.py): forge launches now require base, resolved by the main session with resolve-base-branch.sh, with no silent fallback to main (C-198).
- core/CLAUDE.md (Plain English): add five rules borrowed from ASD-STE100 Simplified Technical English (one idea per sentence with a 25-word cap, at most three nouns in a row and no semicolons, lists for steps and three or more items, and keep facts and certainty when rewriting a source) to tighten plain-English answers.
- core/skills/forge (SKILL.md, references/plan-review-prompt.md): a plan that calls or changes another repository's or an external service's interface lists each seam with its provider and the source of its shape, fixtures come from that source, and plan review checks it (SDD idea 1, N-04).
- modules/codex (data/forge.json, docs/modules/codex.md): with the codex module on, plan review runs on Codex gpt-6.1-sol at xhigh; without it plan review stays on Claude Opus xhigh.

## 2026-10-08
- core/CLAUDE.md: cut duplicated and narrow text (routing table to a pointer, artifacts and handoff duplicates); replace the fan-out cap with "no cap; batch parallel sub-agents into one Workflow".
- modules/marketing: fragment removed; its rule now lives in the two marketing skills that use it.
- core/agents (locator, triage, scout, worker): skip CLAUDE.md to cut start tokens (estimated 3.7k per run, not yet measured); scout and worker carry their own secret, contract-capture and repo-conventions lines, worker also an attribution line and a code-standards pointer, and locator a secret line.
- core/skills/ship-pr, forge, brainstorming: instruction changes need the user's OK on record and a CHANGELOG line.
- core/skills/forge/references/code-standards.md: regenerated from CLAUDE.md; it had lacked the Tests section's approved-tests and gate-none paragraph since #40.
- CHANGELOG.md: history before this change is in git log and docs/intentional-changes.md.
