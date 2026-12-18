# 01D.1 observable private session

Expose read-only ValueListenable<bool> from identity; invalidate synchronously on provision/unlock/lock and publish true only after accepting a current native session. This is a session indicator, not an online authorization or enrollment-completion indicator. UI must additionally require completed enrollment and account context; provisioning temporarily opens a session. No UI wired, feature OFF. Tests and lifecycle disposal review pending.
