# EVO2027 01B.3B — private binding pointer

Single enrolled profile pointer in existing FlutterSecureStorage, feature OFF.
No tokens, passwords or roles. Read validates format; publish verifies readback
and refuses replacement. Pointer is not proof of ownership. Caller must serialize
all enrollment, verify server identity and generation, create database before
publishing. No deletion, switching or automatic repair. Crash between database
creation and pointer publication requires explicit recovery design; do not
reprovision. No integration yet. Three mock host tests pending; physical storage,
backup exclusion and concurrency pending. Production unchanged.
