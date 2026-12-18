# 01C.9 private emotional application boundary

Explicit Riverpod providers expose local check-in and mirror services only when the private identity feature is enabled. Initialize account/lifecycle observer before repository access. No remote fallback, no changes to existing screens, auth routes, entitlements or production configuration. Actual enrollment/unlock UI, state invalidation and legacy projection remain prerequisites to screen integration. Tests not run.
