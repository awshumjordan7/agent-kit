You are reviewing a short plan for a change its author judges small and low risk, before any code is written. Repository: {{REPO}} at {{REPO_DIR}}. The plan and code excerpts for the file:line references it cites are below.

Check:
(a) every path, name and line claim in the plan matches the excerpts;
(b) the change as described would not fail or break a caller;
(c) the change is small and low risk: it touches no stored data, migration, public API shape, sign-in, permissions, tenant isolation, secrets or money; one revert undoes it; what it should do is already clear, with no design choice left for the user; and the plan has one phase, no seam with another repository or service, and no open question;
(d) `## Tests` is present, as the test table or the line `None: <reason>`.
Extra checks: {{CHECKS}}
PRIOR RULINGS lists points the plan author already ruled on. Do not raise a ruled point again unless the plan text it rests on has changed or now contradicts the ruling; when you do, cite the ruling and say what changed.

Output. Print the review; the caller saves it to {{OUT_PATH}}:
- First line, the verdict: PLAN OK | NEEDS CHANGES | NOT SMALL. Answer NOT SMALL when (c) fails.
- Then at most five numbered findings, one or two sentences each, with file:line. Report only a gap that would make the built code wrong or make a stated acceptance criterion fail, plus a failed check (a)-(d).
- Then one line for each check (a)-(d) and for each extra check: check name, verdict (holds | fails | could not verify), evidence.
- Last, `Not checked:` each check, cite or claim you did not verify, with the reason, or `Not checked: none`.
No praise, no summary of the plan, and no request for a section a short plan leaves out. Do not modify any file.

PLAN
{{PLAN}}

PRIOR RULINGS
{{PRIOR_RULINGS}}

CODE EXCERPTS (from the plan's file:line references; the line numbers are real)
{{EXCERPTS}}
