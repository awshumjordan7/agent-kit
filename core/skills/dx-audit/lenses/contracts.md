# Lens: contracts and versioning

Question: will an existing caller break, and would they find out before production?

Look for
- Removed or renamed response fields, changed types, changed nullability — check every caller the dependents step found (frontends or downstream services).
- New required request fields on an existing endpoint.
- Changed status codes for existing outcomes.
- Enum values added without the client tolerating unknowns.
- Behavior changes under the same route and version with no flag or version bump.
- Deprecation: a breaking change or a planned removal of a field or endpoint is announced first with a `Deprecation` header (RFC 9745). It also gives a `Sunset` date (RFC 8594) when a removal date exists, and a link to the replacement when a replacement exists. Compatible changes need none of this.

The docs lens covers an OpenAPI schema that is out of date with the change.

Severity: CRITICAL for a breaking change with external callers, or on a hot route when an extend step supplied traffic; HIGH for any other breaking change; MEDIUM for a missing deprecation signal on a breaking change or planned removal, reported as its own finding in addition to the break itself.
