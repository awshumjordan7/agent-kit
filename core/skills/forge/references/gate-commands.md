# Gate commands

Forge reads commands from the repository entry in `forge.config.json`. Use only the configured lint, typecheck, migration, test, and Semgrep commands. Do not infer service setup or broaden test scope.

When a command needs credentials or local services, run it through the repository's documented environment wrapper. Never print environment variables. Treat unavailable services as an environmental failure and report the command and concise error.

Repository entries may define `env` for variables exported to every command and `setup` for shell preparation run
before each command. A `testPathRules` entry can override the default test command with `command`; targets from
rules sharing that command are grouped. Test commands may include `<create-db>`, which expands to ` --create-db`
only when the changed files include a Python migration. Every command sees `FORGE_GATE_RUN_ID`, a run-scoped id
of at most 40 characters (the run dir's basename plus a short hash of its path), for naming per-run resources such
as a test database.

Repository entries may define `envFiles`, a list of repository-relative untracked files (for example `.env.local`)
that are copied from the primary worktree into the gate checkout before `setup`. An absent key means none. An entry
that is tracked in the repository or present in the gated commit stops the gate with exit 2.

Repository entries may define `localOnly`, a list of repository-relative fnmatch patterns (`*` also matches `/`)
for tracked or untracked files that are never run files. A repository that tracks session files uses
`"localOnly": ["session/*"]`. Matching paths, and the run dir when it sits inside the repository, are left out of
every diff, of the launch check and the post-ship check, and of `--commit` staging; excluded `--files` entries are
listed in the result's `excludedFiles`. An absent key means none. Unlike `diffExclude`, whose files are still
committed, `localOnly` files are never committed by forge.

Repository entries may define `testFileInfixes`, the text between a file's name and its extension that marks a
test file, for example `[".spec", ".test"]`. When set, a changed test file runs itself, and a changed source file
runs every same-name test file next to it (`x.ts` runs `x.spec.ts`, `x.spec.tsx` or `x.test.ts`). For that file, a
found test file takes precedence over `testPathRules`. A file without one falls back to `testPathRules`. An absent
key means off. When another changed file selects a folder through a rule, and that folder contains the selected test
files, the whole folder runs, because a folder target covers the files inside it.

Repository entries may define `format`, a formatter command that must contain `<paths>`, together with
`formatExtensions`, a non-empty list of extensions such as `[".py"]`; one without the other, or `format` without
`<paths>`, stops the gate with a config error. Only `--no-stages --commit` runs use them: before staging, the
command runs on the `--files` entries that passed the commit safety filters and are regular files inside the
repository with a listed extension (no symlinks, no folders). A failure or timeout (`timeoutSeconds.format`, default
300) adds a `format` item to `warnings` naming `<runDir>/gate-<label>-format.log`, and the commit still proceeds. An
absent key means no formatting. Example: `"format": "uv run ruff format <paths>", "formatExtensions": [".py"]`.

`gate.sh --sha <sha> --files <paths>` gates a committed SHA in the run's detached checkout `<runDir>/gate-checkout`
instead of `--repo` in place. The checkout is created once per run and moved between SHAs so installed dependencies
persist; the repository's `worktree` overrides apply there, Semgrep compares against the merge-base of the base
ref and the SHA (`<sha>^` without `--base`), and failure paths are reported relative to the repository.
`gate.sh --base <branch>` starts `gate-<label>.diff` at the merge-base of `origin/<branch>` (or `<branch>` as written
when it is `HEAD` or no `origin/<branch>` branch exists) and HEAD; without it the diff starts at HEAD. Forge's gate and phase-commit calls pass `--base` from the launch's required `base`; gate.sh never resolves or guesses a base itself. Without `--sha`, the gate runs in place. `--no-stages` runs
no stage and is used with `--commit` for phase commits; `--commit` restages and retries once when a pre-commit hook
rewrites files. `--commit` first runs the entry's `format` command on eligible files, when set; the
result's `diffPath` and `diffBytes` describe the tree before formatting. A run without `--sha` or `--no-stages` runs no stage when a `gate-*.json` in the same run dir passed
with the same `head`, `baseSha` (the merge-base sha), `diffSha256`, `configSha256`, `filesSha256` and
`stageSelection`; its JSON names that result's label in `reusedFrom`. A run without `--base` or any unequal value
runs the stages. A `--only lint` run without `--sha` or `--commit` writes an empty diff (`diffBytes` 0) and is never reused. Without `--files`, the gate gates the working-tree changes; when there are none after the run-dir and
`localOnly` filters and `--base` is given, it gates `git diff --name-only <merge-base> HEAD`, and Semgrep then
compares against the merge-base instead of HEAD. When that is also empty it returns `passed:false` with `no files
selected: no changed file is left to gate after the run-dir and localOnly filters (working tree, and the base diff
when --base is given)`. Pass `--allow-empty` by hand only when an empty change is expected to pass; forge agents never
pass it. Gate mode `none`, `--no-stages` and `--print-mode` are not checked.

Use `gate.sh --only lint,typecheck,migrations,tests,semgrep` to run selected stages. The JSON result lists
unselected stages in `skipped`. New Semgrep ERROR findings block only for security rules outside test paths; other
new findings are returned in `warnings`. In `full` mode, a repository with Semgrep enabled fails the gate when the
Semgrep binary is not installed; install it or set `"semgrep": false` in that repository's entry.
