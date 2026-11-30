# Lens: docs

Question: is what this endpoint does written down where its callers will look?

Look for
- New or changed endpoints missing from, or out of date in, the schema or docstring that generates the API docs (for example an OpenAPI schema from `drf-spectacular`).
- Docstrings or `AGENTS.md`/architecture docs entries that now describe the old behavior.
- Parameters without descriptions or example values in the schema.
- A behavior change with no note for frontend or downstream teams in the PR body (the handoff should carry it).

Severity: LOW; MEDIUM if the architecture docs or public schema are now wrong.
