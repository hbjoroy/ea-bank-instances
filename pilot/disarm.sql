BEGIN;
SET LOCAL lock_timeout='2s';
-- If no reservation arrived in the pilot window, also restore the default.
UPDATE admin.schedules SET definition_version='1.0.0',updated_at=now()
WHERE id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3' AND definition_version='2.0.0'
  AND EXISTS (SELECT FROM pg_trigger WHERE tgname='isdalen_pilot_return_v1'
              AND tgrelid='admin.schedule_runs'::regclass);
DROP TRIGGER IF EXISTS isdalen_pilot_return_v1 ON admin.schedule_runs;
DROP FUNCTION IF EXISTS admin.isdalen_pilot_return_v1();
COMMIT;
