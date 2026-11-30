# Lens: pagination and filtering

Question: does this endpoint stay fast and predictable as the data grows?

Look for
- List endpoints without pagination, or with a page size the client can set unbounded.
- Filters implemented in Python after fetching everything (`.all()` then a comprehension).
- Ordering that isn't deterministic (no tiebreaker) — pages will repeat or skip rows.
- When an extend step supplied query counts: any list route whose count scales with result size is an N+1. Without counts, flag a per-row query only when the code shows it (a related lookup inside a loop with no prefetch or join).
- Filter parameters that aren't validated (the errors lens covers the status code a bad value returns).

Severity: HIGH for unpaginated lists, or an N+1 on a hot route when an extend step supplied traffic; MEDIUM elsewhere; LOW for missing tiebreaker on a small table.
