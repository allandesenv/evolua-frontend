# EVO2027-01A P1 — device wrapping primitive

Owner approved Android private identity and subsequent authentication integration, preserving existing UI and validation. P4B local lifecycle GREEN; services stopped, volume preserved.

This increment extracts a bounded native AES-GCM primitive from the previously validated key probe. Explicit provision refuses an existing alias; seal/open never provision. Profile-specific alias and AAD; version byte, 12-byte IV, ciphertext/tag. Input is the credential-encrypted envelope, not the raw password. No channel, caller, storage, UI, network or auth changes yet. Existing feature flag remains OFF. OS authentication is not required by this primitive; no biometric claim. Process-local serialization is not a multi-process guarantee. Provisioning and persisted envelope consistency require a later coordinator; never call provision as recovery.

Validation pending: compile actual source, physical Android synthetic roundtrip, duplicate provision, wrong profile, tamper, missing key, restart and non-exportability. No new dependencies. Rollback: revert this isolated commit before integration. No production release authorized.

Auth audit: existing secure-storage fallback to preferences, refresh/logout race risk, router relies on online session, Dio captures fallback session. These require scoped tests and separate integration; never treat 401/403 as private unlock. Preserve Google, form validators, reset password, online entitlements. No offline route to existing online Home until private data sources are isolated.
