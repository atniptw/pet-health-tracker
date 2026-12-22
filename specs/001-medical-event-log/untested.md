# Untested

The spec ids, or the parts of them, no test can check, each with its reason (`scripts/spec-coverage.sh`).

- 001-FR-013: the app holds no feed, social features or diary entries, which a test can't prove absent.
- 001-SC-002: whether a first-time user logs without help needs a person to try it; `expectAccessible` on every screen covers what a test can check.
