# Lens: errors

Question: when this fails, does the caller learn what happened and what to do?

Look for
- Bare 500s where a 4xx with a body was available (validation, not-found, permission, a bad filter or query parameter value).
- Error bodies that don't follow the repo's existing error shape (find it in a neighboring view).
- Swallowed exceptions (`except Exception`, `except: pass`) that turn failures into silent empties.
- When an extend step supplied an error rate above zero: what are those errors, and does the change address or worsen them?
- Retries: a create or update that a caller may retry is repeat-safe — it is naturally idempotent, or a retry with the same idempotency key returns the first result instead of acting twice (IETF HTTPAPI draft "The Idempotency-Key HTTP Header Field"). Retries and timeouts on outbound calls to third-party APIs are bounded.
- Rate limits: a rate-limited endpoint answers 429 Too Many Requests (RFC 6585 section 4), not a 500 or a silent drop. Sending `Retry-After` (RFC 9110 section 10.2.3) tells the caller when to try again; its absence is LOW.

Severity: HIGH for silent failure or a swallowed exception on a write path, or a retried write that acts twice; MEDIUM for shape inconsistency or a missing 429; LOW for message wording or a missing `Retry-After`.
