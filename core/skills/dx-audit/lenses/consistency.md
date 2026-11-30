# Lens: consistency

Question: does this look like the rest of the API, or like a new author arrived?

Look for
- Auth/permission handling done differently from neighboring endpoints (a custom check where the repo uses a shared permission class).
- Serializer patterns that diverge from the app's convention (nested vs flat, `source=` usage, read-only handling).
- A new helper that duplicates one found in recon or the dependents step.
- Success response envelopes that differ from the rest of the app (the errors lens covers error bodies; the naming lens covers names).
- Deviations from the repository's own documented conventions (AGENTS.md, CLAUDE.md, docs).

Severity: MEDIUM when the inconsistency is in auth; LOW otherwise. Always cite the neighboring endpoint you compared against.
