-- Provision the bank-specific recovery identity, leaving existing accounts untouched.
\getenv recovery_password_hash RECOVERY_PASSWORD_HASH
CREATE TEMP TABLE recovery_identity (id uuid, password_hash text);
INSERT INTO recovery_identity VALUES ('102f296e-b283-4a9f-8f86-fec0d9c9839f', :'recovery_password_hash');

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM admin.batch_bank
        WHERE id='92bd614e-c1f9-4f2f-993b-4c0e833cb61b' AND bank_timezone='Europe/Oslo') THEN
        RAISE EXCEPTION 'Recovery identity is for Isdalen only';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM recovery_identity WHERE password_hash ~ '^\$2a\$12\$[./A-Za-z0-9]{53}$') THEN
        RAISE EXCEPTION 'Missing valid recovery credential hash';
    END IF;
END $$;

INSERT INTO admin.users (id, username, password_hash, display_name, status)
SELECT id, 'isdalen-bank-day-recovery', password_hash, 'Isdalen bank-day recovery agent', 'active'
FROM recovery_identity ON CONFLICT (id) DO NOTHING;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM admin.users u JOIN recovery_identity r ON u.id=r.id
        WHERE u.username='isdalen-bank-day-recovery' AND u.password_hash=r.password_hash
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
