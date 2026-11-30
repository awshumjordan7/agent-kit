# Lens: content clarity

Ask, for every visible string the change adds or alters
- Does the label say what the thing **is** or **does**, in the words the product's own users use? ("Cancel subscription", not "Process termination")
- Do buttons say what happens ("Save changes"), and confirm with the same word ("Saved")?
- Do empty states say what would appear here and how to get it?
- Do errors say what went wrong **and** how to fix it — no apologies, no codes without meaning?
- Is the same concept called one thing everywhere on the screen and across the app?
- Is anything written for the system instead of the person (IDs, enum names, internal states leaking through)?
- Numbers, dates, money: formatted the way the rest of the app does it? Are long codes the user must read, copy or compare (keys, reference numbers) shown in short groups rather than one long run?

Severity: HIGH for an error the user can't act on; MEDIUM for a misleading label or leaked internal name; LOW for tone.
