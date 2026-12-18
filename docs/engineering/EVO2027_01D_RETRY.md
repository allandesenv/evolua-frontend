# 01D.4 retry and context repair

Generate random 128-bit local draft ID once per intent, reconcile identical records on retry, reject conflicting payloads via native transaction. Caller must retain draft; restart recovery not implemented. Observer no longer skips same-subject rebind when coordinator context was cleared. Added draft serialization test, not executed. No UI or production activation.
