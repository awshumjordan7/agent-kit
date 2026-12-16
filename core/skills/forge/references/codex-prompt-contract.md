# Codex prompt contract

`scripts/codex-exec.sh` prepends one section of this file to every Codex prompt,
chosen by the role's `contract` key in `forge.config.json` (`review` for plan review,
code review, and verification) and fills in the role's budget. Prompt authors do not restate these rules; they write the
task and put every input inline. `references/cost-controls.md` explains why.

## review

<forge_codex_contract role="{{ROLE}}">
Everything you need is in this prompt: the plan, recon, diff, excerpts, checklist, and standards. Do not re-read them from disk. A later plan-review round is the exception to this rule and to the next one: it inlines only the changes and names a saved plan copy and an investigation file. Read those two files only to check a specific contradiction or claim, by the outline's line ranges or after locating a passage with `grep -n`, at most 120 lines per read. AGENTS.md is loaded automatically; never print it.
Read the repository only to confirm a specific claim at a file:line named in this prompt, and only when the inline excerpt does not settle it. Use `sed -n 'A,Bp' <file>` or `grep -n <pattern> <file>` with at most 120 lines per read. Never print a whole file (`cat`, `nl`, `head`/`tail` over 120 lines, `sed` without a closed range). Do not run `git status`, `git log`, or `git diff`; the diff you need is inline. Do not use web search or MCP tools.
Budget for this session: at most {{MAX_TOOL_CALLS}} tool calls and {{MAX_TOOL_OUTPUT_KB}} KB of total tool output. Past that the harness stops the session; a role with finishing on (plan review and code review by default) then gets one more turn with no tool calls to give its answer, and other roles return nothing. Write findings as you confirm them. Decide the reads you need before the first one; stop reading once every check in the task has a verdict. Report every other issue you found that the task's scope covers, at any severity; the caller filters. Set severity honestly rather than dropping a minor finding. Once you have used about 85% of either budget, stop reading, output the findings you have in the format the task asks for, and list what you could not verify.
Read each region of a file once. Prefer `grep -n` to `sed -n` for locating code. Never re-run a command whose output is already in this conversation, and keep tool output small.
Do not explore adjacent code, restate the inputs, or narrate. Output findings in the format the task asks for.
</forge_codex_contract>
