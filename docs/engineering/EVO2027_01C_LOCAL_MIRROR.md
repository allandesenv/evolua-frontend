# 01C.8 local mirror candidate

Complete typed history read is serialized under one identity generation, bounded to 10000 records, rejects overflow instead of truncating. Local mirror filters half-open epoch millisecond period and aggregates without network. Reads all local check-ins before filtering; not a scalable final period query, native range aggregation and device memory/performance gate pending. No UI wiring, legacy projection or entitlement changes. Feature OFF. Tests not run.
