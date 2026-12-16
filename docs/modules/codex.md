# Codex

Disabled by default. Installs the Codex collaboration contract and configuration under `~/.codex`. Forge review and
plan review run through Codex when their role's provider is `codex`; implementation always uses the `implementer` agent.
Enabling the module sets the `roles.plan-review` provider to `codex`, which runs on `gpt-6.3-astra` at xhigh effort from
`codex.roles.plan-review`. Without it plan review uses provider `claude` and runs as the `plan-reviewer` agent, on Fable at xhigh. With it, the
builder adds that agent on round 1 and when Codex is out. Plan review runs at most 2 rounds by default
(`thresholds.planReviewRounds`): round 1 at xhigh, later rounds at high, for both Codex and the `plan-reviewer` agent.
The after-fix verify reviewer runs at medium effort. A Codex plan review or code review that hits its tool budget gets
one finish turn with no tool calls to give its answer (`finalizeOnCap`, on by default for both roles).

Codex reads its global `AGENTS.md` only from `$CODEX_HOME` (default `~/.codex`). Install, update, and doctor's
`codex-agents-sync` check always use `~/.codex/AGENTS.md`. The old `doctor.codex.agents_md` profile setting still
validates but is ignored.

## config.toml updates

Install and update merge `~/.codex/config.toml` key by key, the same way as `settings.json`. The kit data from
the previous install is kept in `~/.ai-setup/codex-config.base.json` (mode 0600). A key the kit changed gets the
new kit value. A key you or Codex changed or added, such as `projects.<path>.trust_level` or `tui.*`, keeps its
local value. When both changed the same key, the local value stays and the key path is reported as a conflict.
Arrays merge as whole values, except arrays at `permissions.allow`, `permissions.deny`, `permissions.ask`, and
`hooks.<name>`, which merge element by element as in `settings.json`. Output lists key paths only, never values.

When the merge changes nothing, the file is not touched. Otherwise the old file is copied to
`~/.ai-setup/backups/<timestamp>/home/.codex/config.toml` and the merged data is written. Backup folders older than
30 days are deleted after a successful install, except the newest 10.
The rewrite does not keep blank lines or custom formatting.

The merge is skipped, and the whole-file rule applies instead, in two cases:

- The live file contains `#` anywhere, because a rewrite would drop comments.
- The live file holds a value the writer cannot write (a date or time, or an array of tables).

Then the live file is kept, the kit version goes to `config.toml.kit-new`, and the reason is printed. The base file
is left as it was, so the kit change is applied on a later install once the cause is removed. A live file that is
not valid TOML is backed up and replaced by the kit version.

Keep the kit file `modules/codex/codex/config.toml` free of comments. A fresh or replaced live file is a copy of
it, and a `#` in the live file turns off the key merge on every later install.

`update --check` lists config.toml key changes prefixed with `.codex/config.toml`. A pending kit change counts as
drift; a kept local value does not.
