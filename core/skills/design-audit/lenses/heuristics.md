# Lens: usability heuristics (Nielsen)

Wording checks live in `content.md`; waiting feedback, dead ends, re-entry and the final screen of a flow live in `friction.md`.

Ask, per screen and state
- **Visibility of status** — after an action inside a flow, does the user know its outcome (saved, failed, sent)?
- **User control** — can they cancel, undo, or go back without losing work?
- **Consistency and conventions** — does the same action sit in the same place and behave the same way as in the rest of the app? Does the screen follow common web conventions and the patterns of the tools the product's users already use, so they can rely on what they know (Jakob's Law, lawsofux.com)?
- **Error prevention** — are destructive or permanent actions confirmed, so nothing permanent happens on a single click? Are invalid inputs prevented rather than rejected later?
- **Error recovery** — after an error, can the user fix it and carry on without starting over (input kept, retry offered)?
- **Help where needed** — is a first-time user stuck anywhere? (needs browser evidence)

Severity: CRITICAL if a flow can't complete or a destructive action has no confirmation; HIGH for unrecoverable errors or hidden status; MEDIUM for inconsistency or a broken common convention; LOW for minor convention drift.
