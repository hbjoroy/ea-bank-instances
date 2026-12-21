-- Require one complete chain and its independently stored receipts. Each
-- query feeding gset must return exactly one row. Stop before UPDATE on error.
\set ON_ERROR_STOP on
\set day '2026-12-21'
\set bank '92bd614e-c1f9-4f2f-993b-4c0e833cb61b'
SELECT e.id AS eod, r.id AS batch,
       e.terminal_evidence->>'reconciliation_run_id' AS recon,
       e.terminal_evidence->'flash_ids' AS flashes,
       e.terminal_evidence->'liquidity_snapshots' AS snapshots,
       (SELECT coalesce(jsonb_agg(id ORDER BY id),'[]') FROM core.transactions WHERE interest_bank_date=:'day') AS interest_ids,
       b.expected,b.posted,b.skipped
FROM admin.schedule_runs r
JOIN core.savings_interest_batches b ON b.id=r.id AND b.bank_date=r.bank_date AND b.bank_instance_id=r.bank_instance_id
JOIN admin.schedule_runs t ON t.bank_date=r.bank_date AND t.bank_instance_id=r.bank_instance_id
JOIN admin.schedule_runs e ON e.bank_date=r.bank_date AND e.bank_instance_id=r.bank_instance_id
WHERE r.schedule_id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3' AND r.bank_date=:'day' AND r.bank_instance_id=:'bank'
 AND r.slot IS NOT NULL AND t.slot IS NOT NULL AND e.slot IS NOT NULL
 AND r.status='completed' AND t.status='completed' AND e.status='completed'
 AND r.completed_at<=t.started_at AND t.completed_at<=e.started_at
 AND r.start_request->>'version'='2.0.0' AND b.process_version='2.0.0'
 AND b.reconciled_at IS NOT NULL AND b.failed=0 AND b.expected=b.posted+b.skipped AND b.expected>0
 AND r.terminal_evidence @> jsonb_build_object('batch_id',b.id,'reconciled',true,'version','2.0.0',
     'posted',b.posted,'skipped',b.skipped,'expected',b.expected,'failed',0,'unfinished',0,'node','end-completed')
 AND t.terminal_evidence @> '{"definition":"daily-position","node":"end-ok"}'
 AND e.terminal_evidence @> '{"definition":"eod-batch","node":"end-completed"}'
 AND EXISTS (SELECT FROM admin.schedule_runs g WHERE g.bank_date=r.bank_date AND g.bank_instance_id=r.bank_instance_id
      AND g.slot IS NOT NULL AND g.status='completed' AND g.terminal_evidence @> '{"definition":"gl-sync","node":"end-completed"}')
 AND b.expected=(SELECT count(*) FROM core.savings_interest_batch_members WHERE batch_id=b.id)
 AND b.posted=(SELECT count(*) FROM core.savings_interest_batch_members WHERE batch_id=b.id AND state='posted')
 AND b.skipped=(SELECT count(*) FROM core.savings_interest_batch_members WHERE batch_id=b.id AND state='skipped' AND reason IS NOT NULL)
 AND NOT EXISTS (SELECT FROM core.savings_interest_batch_members WHERE batch_id=b.id AND child_instance_id IS NOT NULL)
 AND EXISTS (SELECT FROM payments.payment_orders WHERE created_at >= (:'day'::date::timestamp AT TIME ZONE 'Europe/Oslo')
     AND created_at < ((:'day'::date+1)::timestamp AT TIME ZONE 'Europe/Oslo') AND status='ACSC')
\gset
\connect isdalen_treasury
SELECT 1 AS treasury_ok WHERE jsonb_array_length(:'snapshots'::jsonb)>=2 AND NOT EXISTS (
 SELECT FROM jsonb_to_recordset(:'snapshots'::jsonb) x(id uuid,currency text)
 LEFT JOIN treasury.liquidity_snapshots s ON s.id=x.id AND s.currency=x.currency AND s.snapshot_date=:'day'
   AND s.details->>'bank_instance_id'=:'bank' AND s.details->>'source'='core_closed_day_roles_v1'
 WHERE s.id IS NULL OR EXISTS (SELECT FROM treasury.limit_alerts WHERE snapshot_id=s.id))
\gset
\connect isdalen_accounting
SELECT 1 AS accounting_ok FROM accounting.reconciliation_runs a
WHERE a.id=:'recon' AND a.run_date=:'day' AND a.status='clean' AND a.breaks=0
 AND a.total_accounts>0 AND a.matched=a.total_accounts AND a.failure_reason IS NULL
 AND NOT EXISTS (SELECT FROM accounting.reconciliation_exceptions WHERE run_id=a.id)
 AND jsonb_array_length(:'flashes'::jsonb)>=2
 AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(:'flashes'::jsonb) f(id)
   WHERE NOT EXISTS (SELECT FROM accounting.daily_flash WHERE id=f.id::uuid AND run_date=:'day' AND certified))
 AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(:'interest_ids'::jsonb) i(id)
   WHERE (SELECT count(*) FROM accounting.journal_entries j WHERE j.core_transaction_id=i.id::uuid AND j.interest_bank_date=:'day')<>1)
\gset
\connect isdalen_bank
\echo Verified :batch :expected members :posted posted :skipped skipped. EOD :eod reconciliation :recon
\if :promote
BEGIN;
SET LOCAL lock_timeout='2s';
UPDATE admin.schedules SET definition_version='2.0.0',updated_at=now()
WHERE id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3' AND definition_name='daily-savings-batch'
 AND definition_namespace='default' AND enabled AND definition_version='1.0.0'
 AND last_run_at='2026-12-22 12:15:00+00' AND now()<'2026-12-22 13:15:00+00'
 AND :treasury_ok=1 AND :accounting_ok=1
 AND NOT EXISTS (SELECT FROM admin.schedule_runs r WHERE r.schedule_id=admin.schedules.id AND r.slot IS NOT NULL AND r.status<>'completed')
 AND EXISTS (SELECT FROM admin.schedule_runs WHERE id=:'eod' AND status='completed' AND slot IS NOT NULL)
 AND NOT EXISTS (SELECT FROM pg_trigger WHERE tgname='isdalen_pilot_return_v1')
RETURNING definition_version AS active_version
\gset
COMMIT;
\echo Selected :active_version for subsequent Isdalen dates
\endif
