---
name: design-audit
description: >-
  Audits a UI screen or flow through four fixed lenses — usability heuristics (Nielsen), visual grouping (Gestalt), content clarity, and behavioral friction — by driving the real page in a browser on a preview and returning structured, file-anchored findings with screenshots. Use when the user says "design audit", "audit this page/screen/flow", "UX review", "does this screen make sense", or when forge's review panel fires the design-audit lens on frontend changes. Do NOT use for API changes (dx-audit) or for pixel-level brand/style-guide enforcement.
---

# design-audit

Structured UI review instead of "looks fine". Four lenses, each with a fixed question set,
applied to the screens a change actually touches, on a running preview.

## Inputs
- The diff (or changed files) in the frontend, and the acceptance criteria.
- A running preview: the caller passes `previewUrl` + `loginUrl`. Without one, skip step 3, audit from the diff and the code, and say no screens were driven. Standalone runs can use a local dev server or an existing preview.

## Evidence modes
Some lens bullets end with "(needs browser evidence)". They can only be judged from the browser
capture record, the screenshots, or rendered sizes from step 3. When the audit has only the diff
(for example forge's review panel, which skips browser steps), skip those bullets. Every finding
states its basis inside its `claim` text: `evidence: code` or `evidence: browser`.

## Steps

### 1 · Extend steps
If `references/extend-*.md` files exist in this skill folder, read them in name order and follow
them; each names the step it extends. Each extend file starts with these lines, then its steps:
- `Extends step: <step name in this file>`
- `Inputs: <what it needs, for example a preview URL or a sandbox id>`
- `Skips when: <inputs missing>`
- `Adds to standalone output: <field names, or none>`

Run each at the step it names, and skip it when its inputs are missing. With no extend files,
say "no extend steps ran". Fields an extend file adds appear only in standalone output; the
forge output shape below never changes.

### 2 · Map changed files to screens
From the diff: components → routes/pages that render them (grep the router, imports).
Output: `screen · route · changed components · acceptance criteria that touch it`.

### 3 · Drive the screens
When the caller passed a `loginUrl`, save it to `<runDir>/design-audit/login-url.txt`; otherwise skip the save. `<runDir>` is the caller's run folder; a standalone run uses `<repo>/.workflow/<YYYY-MM-DD>-design-audit/`. Brief the `browser` agent with that path (if saved), each screen and each criterion's flow. Use a 1440x900 viewport. Delete `login-url.txt` when the audit ends; it can hold a sign-in token.
- States: at most three per screen. Capture the screen at rest first, then whichever of these the
  diff touches: the main decision point, the final screen of the flow, an error state, empty,
  loading, success.
- Sizes: for the main action and any destructive action on a screen, ask the browser to record
  the rendered width and height in CSS pixels.
- Record: per screen, the browser saves screenshots to `<runDir>/design-audit/` and returns a
  capture record with `screen, route, reached_by, steps, states, waits, dead_ends, surprises`
  (what it actually had to do to reach each state).

### 4 · Lenses
Read and apply every `lenses/*.md`. The four core lenses are always present: `lenses/heuristics.md`,
`lenses/gestalt.md`, `lenses/content.md`, `lenses/friction.md`. Keep only findings with a screenshot
and, where possible, a component `file:line`. When step 3 was skipped, keep findings with a component
`file:line` instead, and skip the bullets that need browser evidence.

## Output
Under forge, return exactly forge's reviewer shape `{verdict, score, findings:[{file, line, severity, claim, fix_hint}]}` and put the screenshot path, lens name and `evidence: code|browser` inside `claim`. Standalone, add `screenshot`, `lens` and `screens` as below, plus any fields an extend file adds.
```json
{ "verdict": "approve|request_changes", "score": 1-5,
  "findings": [ { "file": "src/…tsx", "line": 0, "severity": "LOW|MEDIUM|HIGH|CRITICAL",
                  "claim": "what a user would experience, one sentence; evidence: code|browser", "fix_hint": "",
                  "screenshot": "design-audit/…png", "lens": "heuristics|gestalt|content|friction" } ],
  "screens": [ { "screen": "", "route": "", "criteria_checked": 0, "criteria_passed": 0 } ] }
```
Severity guide: a criterion that can't be completed or a destructive action without confirmation → CRITICAL; an error with no recovery → HIGH; unclear labels/grouping → MEDIUM; polish → LOW.
Standalone: publish a short Artifact with the screenshots inline (data URIs) and the findings.

## Don't
- Don't audit screens the change didn't touch (note them as out of scope).
- Don't report taste as findings — every claim names the user consequence.
- Don't restyle; recommend, in `fix_hint`, and leave the change to the implementer.
