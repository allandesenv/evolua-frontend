# 01B.4D — explicit account context boundary

Default unresolved context denies unlock of enrolled profile and enrollment. Trusted caller must explicitly set verified online profile or deliberate local-only context. Changing or clearing context invalidates pending access and locks identity. Enrollment requires matching verified online profile. No UI/provider account-context wiring yet; feature OFF. Local-only mode must not be inferred from failed login or transient network error. Existing tests for cancellation before lookup remain applicable; new context tests pending. No production changes.
