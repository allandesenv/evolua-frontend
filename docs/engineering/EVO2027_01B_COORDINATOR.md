# 01B.4A — shared lock boundary

Lifecycle and existing auth lock helper now use the same offline coordinator. Foreground defaults false; only resumed permits unlock. Disposal invalidates pending operations. Feature OFF. Direct identity calls must not bypass coordinator in future UI. Enrollment, account-switch authorization, storage races, close failure and tests remain pending. No production changes or new dependencies. Not executed.
