# EVO2027 01B.2 — Account namespace primitive

R3 host authority remains ae8a8e5fbda3a759981c1a94bb68b61c41b1a446.
Introduce versioned SHA-256 of canonical JSON tuple (domain, authority, subject).
Existing crypto dependency; no tokens, email or password. This is a namespace,
not authentication, anonymization or key derivation. Authority must be a stable
explicit deployment identifier, not an arbitrary user URL. Subject must come
from a successful authenticated server response with explicit account ID, not
decoded unverified JWT claims or cached session alone. No caller wired yet.
Offline enrollment, authenticated binding persistence, lifecycle races, recovery
and authority migration remain pending. Three host tests added, not executed.
Feature OFF; no UI, backend or production changes.
