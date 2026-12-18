# 01C.10 explicit enrollment and unlock actions

Feature-gated application actions use current nonexpired online session, dedicated non-instrumented Dio verifier with same authority as account observer, sanitized Dio errors and existing enrollment coordinator. No credentials retained in provider state. Unlock delegates to existing local credential boundary. No UI, local-only context selection, recovery or production activation. Observer readiness and lifecycle race tests pending; no tests run. No new dependencies.
