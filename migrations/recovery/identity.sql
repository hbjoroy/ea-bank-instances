-- Provision the bank-specific recovery identity, leaving existing accounts untouched.
\getenv recovery_password_hash RECOVERY_PASSWORD_HASH
CREATE TEMP TABLE recovery_identity (id uuid, password_hash text);
INSERT INTO recovery_identity VALUES ('8715ffe4-0a83-48ad-9361-c681a83ca867', :'recovery_password_hash');

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM admin.batch_bank
        WHERE id='8ad66301-2528-4aff-a878-f5814957abfb' AND bank_timezone='Europe/Oslo') THEN
        RAISE EXCEPTION 'Recovery identity is for Minoa only';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM recovery_identity WHERE password_hash ~ '^\$2a\$12\$[./A-Za-z0-9]{53}$') THEN
        RAISE EXCEPTION 'Missing valid recovery credential hash';
    END IF;
END $$;

INSERT INTO admin.users (id, username, password_hash, display_name, status)
SELECT id, 'minoa-bank-day-recovery', password_hash, 'Minoa bank-day recovery agent', 'active'
FROM recovery_identity ON CONFLICT (id) DO NOTHING;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM admin.users u JOIN recovery_identity r ON u.id=r.id
        WHERE u.username='minoa-bank-day-recovery' AND u.password_hash=r.password_hash
          AND u.status='active' AND u.oidc_sub IS NULL) THEN
        RAISE EXCEPTION 'Recovery identity differs from its GitOps configuration';
    END IF;
END $$;

INSERT INTO admin.user_permissions (user_id, module, role)
SELECT id, 'bank-day-recovery', 'operator' FROM recovery_identity
ON CONFLICT (user_id,module) DO NOTHING;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM admin.user_permissions p JOIN recovery_identity r ON p.user_id=r.id
        WHERE p.module='bank-day-recovery' AND p.role='operator')
       OR EXISTS (SELECT 1 FROM admin.user_permissions p JOIN recovery_identity r ON p.user_id=r.id
        WHERE (p.module,p.role) <> ('bank-day-recovery','operator')) THEN
        RAISE EXCEPTION 'Recovery agent permission is not exclusively bank-day-recovery/operator';
    END IF;
END $$;
