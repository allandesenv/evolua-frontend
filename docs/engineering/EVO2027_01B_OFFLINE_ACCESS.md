# EVO2027 01B.3C — offline access candidate

Connect persisted profile pointer to existing private identity unlock.
No online session, token, entitlement, automatic provision or fallback.
Generation invalidates pending pointer reads when lock is called.
All lifecycle and auth boundary calls must use the same access coordinator
once integrated; direct identity locks alone cannot cancel pending pointer
reads. No provider/UI wiring yet. Enrollment orchestration, background
state gating, concurrency tests and native validation remain pending.
Feature OFF. No dependencies or production changes. Not tested.
