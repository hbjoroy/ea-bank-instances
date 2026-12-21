-- One existing schedule, one eligible reservation. Never edit the journal.
BEGIN;
SET LOCAL lock_timeout='2s';
DO $$
BEGIN
    IF current_database()<>'isdalen_bank' OR NOT EXISTS (
        SELECT FROM admin.batch_bank WHERE id='92bd614e-c1f9-4f2f-993b-4c0e833cb61b' AND bank_timezone='Europe/Oslo'
    ) THEN RAISE EXCEPTION 'Wrong pilot bank'; END IF;
    PERFORM 1 FROM admin.schedules WHERE id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3'
        AND name='daily-savings-batch' AND definition_namespace='default'
        AND definition_name=name AND definition_version='1.0.0' AND enabled
        AND last_run_at='2026-12-21 12:15:00+00' AND bank_date_offset=-1
        AND cron_expression='15 12 * * *' FOR UPDATE;
    IF NOT FOUND OR now() NOT BETWEEN '2026-12-22 12:10:00+00' AND '2026-12-22 12:14:59+00'
       OR EXISTS (SELECT FROM admin.schedule_runs WHERE schedule_id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3'
          AND slot IS NOT NULL AND (status<>'completed' OR bank_date>='2026-12-21'))
       OR EXISTS (SELECT FROM core.savings_interest_batches WHERE bank_date>='2026-12-21')
       OR NOT EXISTS (SELECT FROM admin.schedule_runs r JOIN admin.schedules s ON s.id=r.schedule_id
          WHERE s.name='gl-sync' AND r.bank_date='2026-12-21' AND r.slot IS NOT NULL AND r.status='completed'
            AND r.terminal_evidence->>'node'='end-completed')
       OR NOT EXISTS (SELECT FROM admin.schedule_runs r JOIN admin.schedules s ON s.id=r.schedule_id
          WHERE s.name='eod-batch' AND r.bank_date='2026-12-20' AND r.slot IS NOT NULL AND r.status='completed'
            AND r.terminal_evidence->>'node'='end-completed')
       THEN RAISE EXCEPTION 'Calendar, import or prior close unsuitable for pilot'; END IF;
END $$;
CREATE FUNCTION admin.isdalen_pilot_return_v1() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE admin.schedules SET definition_version='1.0.0',updated_at=clock_timestamp()
    WHERE id=NEW.schedule_id AND definition_version='2.0.0';
    RETURN NEW;
END $$;
CREATE TRIGGER isdalen_pilot_return_v1 AFTER INSERT ON admin.schedule_runs FOR EACH ROW
    WHEN (NEW.schedule_id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3' AND NEW.bank_date='2026-12-21'
          AND NEW.start_request->>'version'='2.0.0')
    EXECUTE FUNCTION admin.isdalen_pilot_return_v1();
UPDATE admin.schedules SET definition_version='2.0.0',updated_at=clock_timestamp()
 WHERE id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3';
COMMIT;
