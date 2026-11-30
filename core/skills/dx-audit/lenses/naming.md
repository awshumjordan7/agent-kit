# Lens: naming

Question: could a developer guess this endpoint, field, or parameter without reading the code?

Look for
- Route nouns that don't match the model or resource they return; verbs in REST paths.
- Field names that differ from the model field they serialize without reason.
- The same concept under two names across endpoints (`customer_id` vs `customerId` vs `cust`).
- Boolean fields phrased as negatives (`disabled`, `not_active`).
- Query parameters that don't follow the repo's existing convention (check two neighboring endpoints).

Naming checks live here; the consistency lens does not repeat them.

Severity: LOW unless the name is actively misleading (says one thing, returns another) → MEDIUM.
