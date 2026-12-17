# Private envelope persistence

Exclusive creation in noBackupFilesDir; validates device authentication tag before writing; bounded reads, no overwrite, no delete, no fallback. Incomplete provisioning or write remains fail closed; no recovery or atomic crash guarantee yet. Existing key may remain orphaned after failure. Native malformed argument decoding moved inside worker exception boundary. Feature remains OFF. No auth or UI wiring. Physical tests and compilation pending. Backup/restore and explicit recovery policy required before release.
