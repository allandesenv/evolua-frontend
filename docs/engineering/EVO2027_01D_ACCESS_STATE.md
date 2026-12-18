# 01D.2 explicit private access state

Expose read-only authorized indicator from offline coordinator, distinct from native session indicator. False before enrollment/unlock and immediately on lock; true only after successful current-generation unlock. UI must require both authorized and native unlocked, and clear cached data on either false. No UI or local-only routing yet. Feature OFF, tests not run.
