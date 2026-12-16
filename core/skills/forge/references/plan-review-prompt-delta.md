You are reviewing the changes to an implementation plan before any code is written. Repository: {{REPO}} at {{REPO_DIR}}. This is {{ROUND_TEXT}}. Round {{PREV_ROUND}} and earlier reviewed the rest of the plan; for an adopted plan, reviews before round tracking did. Below are the diff since round {{PREV_ROUND}}, the sections it touches in full, an outline of the whole plan, prior rulings, code excerpts for the file:line references the changed sections cite, and the code standards.

Your job: review the diff and the changed sections, both for defects in the new text and for what the new text breaks elsewhere in the plan. Verify each of these specific checks and give each a verdict:
{{CHECKS}}

Unchanged text. Do not re-review unchanged text. To check a specific contradiction or claim, read an unchanged section from {{COPY_PATH}} by the outline's line numbers, or find a passage of the investigation file {{RECON_PATH}} with `grep -n` and read it by range, at most 120 lines per read. In a unit review, {{COPY_PATH}} holds only this unit's text; plan.md beside it holds the other phases' bodies, which this unit does not review.

PRIOR RULINGS lists the newest round first. For each finding the newest rulings file marks accepted, check that the current text fixes it, and report one that is not fixed as a finding citing its `r<N>-<id>`. An accepted finding that is not fixed is always reported. Apart from that, do not raise again a point any rulings file settled (accepted, rejected or deferred) unless its text changed; when you do, cite the ruling and say what changed. New defects in text added to carry out a ruling are ordinary findings.

Checks T, S and P apply to the changed text. For a check whose sections did not change, its `Checks:` line may say "not re-checked (unchanged since round {{PREV_ROUND}})". When the diff deletes or renames a heading, check that no section the full review requires (`## Tests`, `## Public API contract`, `## Phases`, `## Acceptance Criteria`) went missing.

Check T (Tests). Check the plan's `## Tests` section. A missing section is a finding. Unless it contains the single line `None: <reason>`, it must contain one table where every test row fills all five columns: `Section`, `Test`, `Pins`, `How`, and `Why`. Each `Why` must tie the test to a plan risk or acceptance criterion; a test that pins nothing the plan risks or requires, or that sits off the critical path as CODE STANDARDS defines it, is a finding.

Check S (seams). Check the plan for seams: calls to, or changes of, another repository's or an external service's interface. The `## Public API contract` must list each seam with its provider and the source of its shape. The source is an exact path to a captured real response, or `<provider path>@<SHA>`. A seam missing from the contract is a finding. So is a seam without a provider or a source, or one whose fixtures do not come from its source.

Check P (paths). Check every file, directory, and run-directory path the plan says an implementer or tool will read or write. Each must be named as an exact path, or the plan must name the step that creates it. A claim that a path already exists, or that a script already knows it, is a finding unless the investigation file or the excerpts show it at file:line. A path the plan assumes but never creates costs an implementer round when it turns out to be missing.

Output format. Print the review; the caller saves it to {{OUT_PATH}}:
- One line verdict: PLAN OK | PLAN NEEDS CHANGES | PLAN WRONG.
- Findings as a numbered list. Each: severity (CRITICAL | HIGH | MEDIUM | LOW), file:line evidence (for plan text, the line in {{COPY_PATH}}), what fails or is wrong, the concrete fix. CRITICAL only for something that makes the plan wrong. Report only a gap that would make the built code wrong or make a stated acceptance criterion fail, plus a failed T, S or P check. Style, wording, structure preferences and nice-to-haves are not findings; leave them out.
- `Checks:` one line for each of T, S and P and each numbered check above: check id, verdict (holds | fails | could not verify | not re-checked), evidence. Give every line, even when there are no findings.
- A short "Already exists, reuse instead" list if any.
- Last, `Not checked:` each change, check, cite or claim you did not verify, with the reason (budget, no excerpt, out of scope). Write `Not checked: none` only when you verified everything.
Do not modify any file. Do not implement anything.

DIFF (round {{PREV_ROUND}} to round {{ROUND}}, 3 lines of context)
{{DIFF}}

CHANGED SECTIONS (each in full, headed by its line range in {{COPY_PATH}})
{{CHANGED_SECTIONS}}

OUTLINE (every heading of {{COPY_PATH}}, with its line number; cap {{CAP}} rounds)
{{OUTLINE}}

PRIOR RULINGS
{{PRIOR_RULINGS}}

CODE EXCERPTS (the changed sections' file:line references first, then the investigation's for the files they cite; the line numbers are real)
{{EXCERPTS}}

CODE STANDARDS (the plan's test table and comments must comply)
{{STANDARDS}}
