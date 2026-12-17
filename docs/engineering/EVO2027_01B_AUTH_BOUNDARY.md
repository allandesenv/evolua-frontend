# EVO2027-01B first auth boundary

Default OFF, no UI or router changes. Explicit login/register/Google exchange and session clearing request private lock before proceeding when enabled. No password or token passed to private identity. This is a preliminary integration seam, not an enabled offline login. Existing online refresh races, lifecycle, close failures, enrollment and account binding remain gates. Do not enable the constant before these are resolved. No dependencies. Tests and compilation pending.
