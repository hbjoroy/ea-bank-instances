# Isdalen 2026-12-21 one-day pilot

The operator runs this Job once in namespace isdalen, outside recurring Helm syncs. The Job uses the existing database credential via a Secret reference. No financial data is copied. Run files must use LF line endings.

The Job sleeps without a database session until 12:12 UTC on 22 December. The scheduler retains its ordinary 12:15 UTC occurrence. The prior EOD and this day's GL import must already be confirmed. The pilot selects v2 only on the existing schedule. A narrowly scoped after-insert trigger restores v1 in the transaction that reserves the pilot. Heart always starts from the immutable journal request. At 12:20 UTC the Job disarms even if no reservation appeared. It removes the temporary trigger and function as soon as the reservation is visible.

Only the matching reconciled v2 batch, the dated GL, Treasury and EOD receipts, customer payment activity, certified reports, clean Accounting reconciliation and corresponding interest journals permit selection of v2 for following dates. The Job checks until 13:10 UTC. Any unresolved discrepancy leaves v1 as default. Never restart a reserved date under another version.

Inspect with kubectl -n isdalen logs job/isdalen-savings-pilot-20261221. If interrupted during the reservation window, inspect the stored request and run disarm.sql against isdalen_bank as the bank role. It leaves journal rows and ledger postings intact. For a later rollback select v1 on the existing schedule for the next unreserved date. Keep the v2 definition and worker for any open day.

The one-off ConfigMap is created from arm.sql, disarm.sql, verify.sql and run.sh. The Job has a three-day TTL. The ConfigMap should be collected with the Job.
