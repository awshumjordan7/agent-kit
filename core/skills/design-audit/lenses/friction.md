# Lens: behavioral friction

Use the browser capture record — what you actually had to do to reach each state
(`screen, route, reached_by, steps, states, waits, dead_ends, surprises`).

Ask
- **Steps to value** — how many clicks/fields from landing on the screen to completing each acceptance criterion? (needs browser evidence)
- **Hardest step and final screen** — people judge a flow mostly by its hardest moment and by how it ends (Peak-End rule, lawsofux.com). Does every state inside the flow offer an obvious next action, with no dead end? Does the final screen say plainly whether the task succeeded and what to do next? (needs browser evidence)
- **Surprise** — did anything happen the user didn't ask for (navigation, data change, modal)? (needs browser evidence)
- **Waiting without feedback** — any action over ~1 s with no indicator? Does the hardest or longest step show progress? (needs browser evidence)
- **Re-entry or recall** — people hold only a few items in working memory (Miller's Law, lawsofux.com). Does the user have to retype, re-select or remember something from an earlier step that the app already knows? Are options shown rather than remembered? Does a confirmation restate what was selected?
- **Mobile/narrow** — if the app is used narrow, does the flow survive it? (only if the repo supports it; needs browser evidence)

Severity: HIGH for dead ends inside a criterion's flow or a final screen that hides whether the task succeeded; MEDIUM for surprise navigation, missing feedback, or recall the app could have avoided; LOW for extra clicks.
