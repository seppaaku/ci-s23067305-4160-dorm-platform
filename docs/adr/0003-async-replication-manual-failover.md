# ADR-0003: Async streaming replication with manual failover

## Context
Self-hosted PostgreSQL must meet RPO 1 h and RTO 1 h.

## Decision
Primary and replica in different zones with asynchronous streaming replication. Failover is done by a script (ops/db-failover.sh: promote replica, repoint app). Hourly pg_dump to S3.

## Alternatives
Synchronous replication; Patroni with automatic failover; RDS Multi-AZ (not allowed by the assignment).

## Consequences
Possible data loss on failover is only seconds, well within RPO. Failover needs a manual step; actual RTO is measured in a drill.
