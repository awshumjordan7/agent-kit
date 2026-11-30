---
name: dx-audit
description: >-
  Audits an API change through six developer-experience lenses — naming, errors, pagination/filtering, contracts/versioning, docs, consistency — after mapping the touched endpoints and their internal dependents (CGC when indexed, grep otherwise). Layers can add measurement steps (traffic baseline, query counts, timing) through extend files. Use when the user says "dx audit", "audit this endpoint/API", "review the API surface", or when forge's review panel fires the dx-audit lens on views/serializers/urls/clients. Do NOT use for UI screens (design-audit) or for general code review with no API surface change.
---

# dx-audit

An API change is only as safe as your knowledge of who calls it. This skill maps who calls
the changed endpoints and checks the change against six fixed lenses before anyone judges it.

## Inputs
- The diff (or a list of changed files) and the acceptance criteria, if any.
- Whatever inputs an extend file names (for example a preview URL or a sandbox id). Without them, that extend file is skipped.

## Steps

### 1 · Extend steps
If `references/extend-*.md` files exist in this skill folder, read them in name order and run
their steps (for example a traffic baseline, query counts or timing). Each extend file starts
with these lines, then its steps:
- `Extends step: <step name in this file>`
- `Inputs: <what it needs, for example a preview URL or a sandbox id>`
- `Skips when: <inputs missing>`
- `Adds to standalone output: <field names, or none>`

Run each at the step it names, and skip it when its inputs are missing; say what was skipped.
With no extend files, say "no measurements ran". Fields an extend file adds appear only in
standalone output; the forge output shape below never changes.

### 2 · Map the touched endpoints
From the diff: changed views or handlers, serializers or schemas, URL patterns or routers, API
clients. For each, resolve the route(s) it serves (grep the URL config or router; a generated
OpenAPI schema, for example from `drf-spectacular`, if present).
Output a table: `route · method · view · serializer · changed how`.

### 3 · Internal dependents (CGC when indexed)
Follow `~/.claude/skills/forge/references/cgc.md` to find the callers of each changed view,
serializer or service function. When CGC is not installed or the repository is not indexed,
grep for the names instead. List dependents with `file:line`; flag anything outside the
changed app.

### 4 · Lenses
Read and apply every `lenses/*.md` to the changed surface; keep only findings you can point to
with `file:line`. The six core lenses are `lenses/naming.md`, `lenses/errors.md`,
`lenses/pagination.md`, `lenses/contracts.md`, `lenses/docs.md`, `lenses/consistency.md`.

## Output
Under forge, return exactly `{verdict, score, findings}`, with the backing evidence inside each `claim`. Standalone, add any fields an extend file adds.
```json
{ "verdict": "approve|request_changes", "score": 1-5,
  "findings": [ { "file": "", "line": 0, "severity": "LOW|MEDIUM|HIGH|CRITICAL",
                  "claim": "one sentence, with the evidence that backs it", "fix_hint": "" } ] }
```
Severity guide: contract break with external callers → CRITICAL; error-handling gap → HIGH;
naming/docs/consistency → LOW–MEDIUM. Wording that depends on traffic ("hot route": more than
1000 calls/day) applies only when an extend step supplied traffic numbers; without them, judge
by callers found in step 3.
Standalone: also publish a short Artifact (endpoint table, dependents, findings) instead of a
terminal dump.

## Don't
- Don't invent traffic, query-count or timing numbers; report only what an extend step measured.
