# A code change outside forge

These steps apply to a main-session edit, a `worker` change, or an `implementer` spawn. Forge runs skip them.

1. **Run dir.** The change gets its own run dir: `<workflow dir>/<YYYY-MM-DD>-<slug>/`. `<workflow dir>` is the
   `.workflow/` folder that holds the session's own run dir, or `<repo>/.workflow/` when the session has none.
   Create it with an empty `decisions.md` before any worker starts, and name it in every brief for the change.
2. **Label.** Pick a label once per change (default `change`). A follow-up in the same run dir takes a new label.
   The review command, every ship_record call and the shipper brief name that label.
3. **With a plan.** Write `<run dir>/plan.md`. Run
   `~/.claude/skills/forge/scripts/build-plan-review-prompt.sh --run-dir <run dir> --repo-dir <repo>` and the
   `plan-review` role. For a small, low-risk change, the plan has the short shape (forge SKILL.md step 2) and
   the script runs with `--short`; when the reviewer answers `NOT SMALL`, write the full plan and review that.
   Launch the reviewers the builder's `PLAN_REVIEWERS` line names (the builder only prints them), write the round's
   rulings file at the printed `rulings_out` path after each fold of a tracked round (`--short` prints none), and stop at the round cap, as forge SKILL.md step 3 says; a plan too big for one review
   is split into separate plans, or reviewed once per phase with `--unit <phase id>` only after the user's OK
   (`--big-plan-ok "<the user's words>"`). On exit 68 (`PLAN_TOO_LARGE`, `UNIT_NEEDS_OK` or `PLAN_GREW`), follow
   forge SKILL.md step 3, and pass the `PLAN_REVIEWERS` line's `claude_effort` as described there. When the script prints `CODEX_LIMIT_ACTIVE` or Codex exits 80,
   do not start Codex before the until= time.
   Then wait for the user's go. When the plan has a `## Changelog` section, write
   `<run dir>/user-ok.md` with the user's approval quoted word for word and the date, as forge does (forge SKILL.md step 4).
4. **Code review, with or without a plan.** After the change, run
   `~/.claude/skills/forge/scripts/build-code-review-prompt.sh --run-dir <run dir> --repo-dir <repo> --label <label>`
   and the `review` role. Record the verdict with `ship_record.py verdict --repo <repo> --run-dir <run dir>
   --stage review --label <label> --provider <p> --model <m> --verdict <v>`.
5. **Who reviews.** The role's provider decides: `codex` runs `codex-exec.sh`, and `claude` runs the `reviewer`
   agent with the printed paths.
6. **Ship confirm.** When the shipper returns `NEEDS_SHIP_CONFIRM`, ask "Ship without <what is missing>?". Only on
   yes, relaunch it with a new brief file that holds a `SHIP ANYWAY: "<the user's words>"` line. Briefs are not
   edited after a spawn, and ship-pr reads that line only from the brief.
