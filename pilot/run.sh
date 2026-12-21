#!/bin/sh
# UTC dates. This one-shot job never triggers a financial run itself.
set -eu
db() { psql -X -v ON_ERROR_STOP=1 -qAt -d isdalen_bank "$@"; }
now() { date -u +%s; }
target=$(date -u -d '2026-12-22 12:12:00 UTC' +%s)
reserve_end=$(date -u -d '2026-12-22 12:20:00 UTC' +%s)
verify_end=$(date -u -d '2026-12-22 13:10:00 UTC' +%s)
delay=$((target - $(now)))
if [ "$delay" -gt 0 ]; then
    echo "Waiting without a database session until 2026-12-22 12:12 UTC for the Isdalen 2026-12-21 pilot"
    sleep "$delay"
fi
[ "$(now)" -lt "$verify_end" ] || exit 1
state() {
    db -c "SELECT CASE WHEN EXISTS (SELECT FROM admin.schedule_runs
          WHERE schedule_id='0410006d-6b38-4d7c-85ef-b0c906e8d3b3' AND bank_date='2026-12-21'
            AND start_request->>'version'='2.0.0' AND slot IS NOT NULL)
          THEN 'reserved' WHEN EXISTS (SELECT FROM pg_trigger WHERE tgname='isdalen_pilot_return_v1')
          THEN 'armed' ELSE 'unarmed' END"
}
current=$(state)
if [ "$current" = unarmed ]; then
    db -f /pilot/arm.sql
    echo "Pilot armed for one savings reservation"
fi
while [ "$(now)" -lt "$reserve_end" ]; do
    current=$(state)
    [ "$current" != reserved ] || break
    sleep 15
done
db -f /pilot/disarm.sql
[ "$(state)" = reserved ] || { echo "No v2 reservation, pilot cancelled"; exit 1; }
echo "Reservation stored, v1 default restored pending verification"
while [ "$(now)" -lt "$verify_end" ]; do
    close=$(db -c "SELECT count(*) FROM admin.schedule_runs r JOIN admin.schedules s ON r.schedule_id=s.id
      WHERE s.name='eod-batch' AND r.bank_date='2026-12-21' AND r.status='completed' AND r.slot IS NOT NULL")
    if [ "$close" = 1 ]; then
        db -v promote=on -f /pilot/verify.sql
        exit 0
    fi
    sleep 45
done
echo "Close not confirmed in the pilot window, leaving the schedule on v1"
exit 1
