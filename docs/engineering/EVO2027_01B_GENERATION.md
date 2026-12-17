 # EVO2027-01B online operation generation

Candidate guards for stale login/Google/register/refresh results and serialized session writes/clears within one controller instance. Refresh cannot use stored fallback when state is absent; rejects changed user ID. Logout invalidates state immediately. Not a complete concurrency proof: boot read/migration, profile side effects, provider recreation, Dio retry and storage errors require separate gates. Existing UI and private feature OFF. No compilation/tests executed. Do not release.
