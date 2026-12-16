You are reviewing an implementation plan before any code is written. Repository: {{REPO}} at {{REPO_DIR}}. The plan, the recon (what exists to reuse, with file:line evidence), prior rulings, code excerpts for the file:line references the plan and the recon cite, and the code standards are all below. The recon was verified against this checkout; treat its file:line claims as evidence and check the plan against them.

Your job: find what will fail, what already exists that the plan duplicates, and what the plan gets wrong about this codebase. Verify each of these specific checks and give each a verdict:
{{CHECKS}}

PRIOR RULINGS lists points the plan author already ruled on, the newest rulings file first. For each finding the newest rulings file marks accepted, check that the plan text fixes it, and report one that is not fixed as a finding citing its `r<N>-<id>`. Apart from that, do not raise a ruled point again unless the plan text it rests on has changed or now contradicts the ruling. When you do, cite the ruling and say what changed. New defects in text added to carry out a ruling are ordinary findings.

Check T (Tests). Check the plan's `## Tests` section. A missing section is a finding. Unless it contains the
single line `None: <reason>`, it must contain one table where every test row fills all five
columns: `Section`, `Test`, `Pins`, `How`, and `Why`. Each `Why` must tie the test to a plan risk
or acceptance criterion; a test that pins nothing the plan risks or requires, or that sits off the critical path as CODE STANDARDS defines it, is a finding.

Check S (seams). Check the plan for seams: calls to, or changes of, another repository's or an external service's
interface. The `## Public API contract` must list each seam with its provider and the source of
its shape. The source is an exact path to a captured real response, or `<provider path>@<SHA>`.
A seam missing from the contract is a finding. So is a seam without a provider or a source, or
one whose fixtures do not come from its source.

Check P (paths). Check every file, directory, and run-directory path the plan says an implementer or tool will
read or write. Each must be named as an exact path, or the plan must name the step that creates
it. A claim that a path already exists, or that a script already knows it, is a finding unless
the recon or excerpts show it at file:line. A path the plan assumes but never creates costs an
implementer round when it turns out to be missing.

Output format. Print the review; the caller saves it to {{OUT_PATH}}:
- One line verdict: PLAN OK | PLAN NEEDS CHANGES | PLAN WRONG.
- Findings as a numbered list. Each: severity (CRITICAL | HIGH | MEDIUM | LOW), file:line evidence, what fails or is wrong, the concrete fix. CRITICAL only for something that makes the plan wrong. Report only a gap that would make the built code wrong or make a stated acceptance criterion fail, plus a failed T, S or P check. Style, wording, structure preferences and nice-to-haves are not findings; leave them out.
- `Checks:` one line for each of T, S and P and each numbered check above: check id, verdict (holds | fails | could not verify), evidence. Give every line, even when there are no findings.
- A short "Already exists, reuse instead" list if any.
- Last, `Not checked:` each phase, check, cite or claim you did not verify, with the reason (budget, no excerpt, out of scope). Write `Not checked: none` only when you verified everything.
Do not modify any file. Do not implement anything.

PLAN
{{PLAN}}

RECON
{{RECON}}

PRIOR RULINGS
{{PRIOR_RULINGS}}

CODE EXCERPTS (the plan's file:line references first, then the recon's; the line numbers are real)
{{EXCERPTS}}

CODE STANDARDS (the plan's test table and comments must comply)
{{STANDARDS}}
