# Intentional changes from the private setup

| Source | Public change |
|---|---|
| `.claude/settings.json:51,72,84,96,127,177,189,230` | Machine-local webhook hooks move to the local layer. |
| `.claude/settings.json:62,117` | The macOS sound command moves to the local layer. |
| `.claude/CLAUDE.md` Code Philosophy and MCP Usage sections | Internal library and MCP guidance is omitted. |
| `.claude/CLAUDE.md` Model Routing section | Private ticket, sandbox, and review agents are omitted; the routing table is replaced by a pointer to agent frontmatter. |
| `.claude/agents/scout.md:9-11,33-34` | Company repositories and services are replaced with generic workspace guidance. |
| `.claude/agents/reviewer.md:9` | Company-specific workspace wording is removed. |
| `.claude/agents/spot-reviewer.md:9` | Company-specific workspace wording is removed. |
| `.claude/references/env-recipe.md:3-8,14,25` | Private paths and service assumptions are replaced with project guidance. Agents never source env files inline: they use the fixed runner script or `gate.sh`. |
| `.claude/references/brief-template.md:17` | The private sandbox agent name is replaced with the core `browser` agent. |
| `skills/design-audit/SKILL.md` | Product-specific wording, login helper, layout reason and stage pointer are removed; an extend-file step, evidence modes and a capture-state limit are added. |
| `skills/design-audit/lenses/heuristics.md` | Product user vocabulary is replaced with generic wording; duplicate checks move to the other lenses; the consistency check covers common web conventions. |
| `skills/design-audit/lenses/gestalt.md` | Choice-count and target-size checks are added and duplicate grouping checks are merged. |
| `skills/design-audit/lenses/content.md` | Duplicate checks are merged and long-code chunking is added. |
| `skills/design-audit/lenses/friction.md` | The record reference names the browser capture record; memory-load and final-screen checks are merged in. |
| `skills/dx-audit/SKILL.md` | Private measurement steps, agent and script references and the stage pointer are removed; an extend-file step is added. |
| `skills/dx-audit/lenses/consistency.md` | Private convention sources are replaced with the repository's own documented conventions; duplicate checks are merged. |
| `skills/dx-audit/lenses/contracts.md` | Named consumers are replaced with dependents found by the dependents step; a deprecation check is added. |
| `skills/dx-audit/lenses/docs.md` | Private doc names and team names are replaced with generic wording; duplicate checks are merged. |
| `skills/dx-audit/lenses/errors.md` | Vendor names are replaced with third-party APIs; error-rate wording depends on an extend step; repeat-safe request and rate-limit checks are added. |
| `skills/dx-audit/lenses/pagination.md` | Query-count wording depends on an extend step; duplicate checks are merged. |
| `skills/dx-audit/lenses/naming.md` | Checks duplicated in the consistency lens are merged. |
