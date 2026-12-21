-- Run with psql -XAt -v ON_ERROR_STOP=1 to produce SCHEDULES.json for check-heart-release.
SELECT coalesce(json_agg(row_to_json(export) ORDER BY export.name), '[]'::json)
FROM (
    SELECT s.name, s.definition_namespace, s.definition_name, s.definition_version,
           s.enabled, s.schedule_type,
           ARRAY(SELECT p.name FROM admin.schedule_dependencies d
                 JOIN admin.schedules p ON p.id=d.depends_on
                 WHERE d.schedule_id=s.id ORDER BY p.name) AS dependencies,
           ARRAY(SELECT DISTINCT r.start_request->>'version' FROM admin.schedule_runs r
                 WHERE r.schedule_id=s.id AND r.slot IS NOT NULL AND r.status<>'completed'
                   AND r.start_request IS NOT NULL ORDER BY 1) AS open_definition_versions
    FROM admin.schedules s
) export;
