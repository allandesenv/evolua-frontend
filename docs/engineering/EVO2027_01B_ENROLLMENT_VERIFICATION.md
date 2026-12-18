# EVO2027 01B.3A — online enrollment verification prerequisite

The existing backend contract GET /v1/auth/me returns data.userId. Require
explicit matching subject in a successful authenticated response; reject
redirects and non-200 responses. Do not use decoded JWT claims as proof.
This component is not wired into auth or UI. The injected Dio must be a
dedicated trusted auth client, with a pinned deployment namespace and no
automatic cross-account token substitution. Caller must guard generation
before and after verification and enrollment. No token is persisted here.
Persistent binding and offline unlock are not implemented by this commit.
No dependency or production changes; host/native validation pending.
