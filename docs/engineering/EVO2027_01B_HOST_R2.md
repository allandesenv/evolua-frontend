# Host gate R2

R1 NO_GO at analyzer: depend_on_referenced_packages for crypto. Tests not run. Replace transitive crypto import with existing cryptography Sha256 async API, preserve canonical input and lowercase hex output; adapt tests. No pubspec changes. R2 pending.
