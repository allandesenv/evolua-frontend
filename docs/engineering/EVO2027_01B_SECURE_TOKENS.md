# EVO2027-01B Android secure token storage candidate

Android-only strict secure storage: readback before legacy removal, no new preferences fallback, explicit clear verification. Other platforms retain existing behavior. Existing controller catches read errors and may attempt cleanup; transient failure and logout durability need explicit tests and policy before release. Migration is not atomic and failed deletion may retain a token. No production rollout, dependencies or UI changes. Compile and tests pending.
