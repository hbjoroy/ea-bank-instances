-- Shared dated extract v1. One bank per database. Store each transaction once.
CREATE TABLE IF NOT EXISTS core.day_extracts (
    bank_date date PRIMARY KEY, id uuid UNIQUE NOT NULL DEFAULT gen_random_uuid(),
    batch_id uuid NOT NULL, transaction_count bigint NOT NULL, payload jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS core.day_extract_transactions (
    id uuid PRIMARY KEY, economic_day date NOT NULL, payload jsonb NOT NULL
);
CREATE INDEX IF NOT EXISTS extract_economic_day ON core.day_extract_transactions(economic_day);
CREATE INDEX IF NOT EXISTS extract_ordinary_time ON core.transactions(timestamp) WHERE interest_bank_date IS NULL;
-- Keep page metadata small. Reading a transaction page must not detoast the balances.
ALTER TABLE core.day_extracts ADD COLUMN IF NOT EXISTS counts jsonb
    GENERATED ALWAYS AS (payload-'balances') STORED;
-- One marker per writing transaction and affected date. Drain only visible markers,
-- never a sequence watermark (a lower XID can commit after the builder).
CREATE TABLE IF NOT EXISTS core.day_extract_changes (
    affects_from date NOT NULL, writer xid8 NOT NULL DEFAULT pg_current_xact_id(),
    PRIMARY KEY(affects_from,writer)
);
CREATE TABLE IF NOT EXISTS core.day_extract_builder (singleton boolean PRIMARY KEY CHECK(singleton));
INSERT INTO core.day_extract_builder VALUES(true) ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION core.mark_extract_change() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    affected date := '-infinity';
    zone text;
    tx uuid;
BEGIN
    IF TG_LEVEL = 'ROW' THEN
        SELECT bank_timezone INTO zone FROM admin.batch_bank;
        IF TG_TABLE_NAME='postings' THEN
            IF TG_OP='UPDATE' AND OLD.transaction_id<>NEW.transaction_id THEN
                affected := '-infinity';
            ELSE
                tx := CASE WHEN TG_OP='DELETE' THEN OLD.transaction_id ELSE NEW.transaction_id END;
                SELECT coalesce(c.effective_bank_date,t.interest_bank_date,(t.timestamp AT TIME ZONE zone)::date)
                INTO affected FROM core.transactions t LEFT JOIN core.opening_capital_receipts c
                    ON c.transaction_id=t.id WHERE t.id=tx;
            END IF;
        ELSIF TG_TABLE_NAME='transactions' THEN
            affected := least(coalesce(OLD.interest_bank_date,(OLD.timestamp AT TIME ZONE zone)::date),
                              coalesce(NEW.interest_bank_date,(NEW.timestamp AT TIME ZONE zone)::date));
        ELSIF TG_TABLE_NAME='ledger_accounts' AND TG_OP='INSERT' THEN
            affected := (NEW.created_at AT TIME ZONE zone)::date;
        ELSIF TG_TABLE_NAME='savings_interest_enrolments' THEN
            affected := least(OLD.start_date,NEW.start_date);
        ELSIF TG_TABLE_NAME IN ('arrangements','product_definitions') AND TG_OP='INSERT' THEN
            affected := (NEW.interest_inputs_since AT TIME ZONE zone)::date;
        ELSIF TG_TABLE_NAME='reservations' THEN
            SELECT min(coalesce(t.interest_bank_date,(t.timestamp AT TIME ZONE zone)::date))
            INTO affected FROM core.postings p JOIN core.transactions t ON t.id=p.transaction_id
            WHERE p.id IN (OLD.posting_id,OLD.release_posting_id,NEW.posting_id,NEW.release_posting_id)
            AND (TG_OP<>'UPDATE' OR OLD.posting_id IS DISTINCT FROM NEW.posting_id
                OR (OLD.amount,OLD.currency,OLD.sub_account_id) IS DISTINCT FROM (NEW.amount,NEW.currency,NEW.sub_account_id)
                OR p.id IN (OLD.release_posting_id,NEW.release_posting_id));
            IF affected IS NULL THEN RETURN NULL; END IF;
        END IF;
    END IF;
    INSERT INTO core.day_extract_changes(affects_from) VALUES(coalesce(affected,'-infinity')) ON CONFLICT DO NOTHING;
    RETURN NULL;
END;
$$;
-- A transaction with no legs is not part of the ledger. Its first posting marks it.
-- Changes to role provenance with no safe date force a fresh baseline.
DO $$
DECLARE rel text; events text;
BEGIN
    FOREACH rel IN ARRAY ARRAY['transactions','postings','ledger_accounts','arrangements',
        'interest_arrangement_history','product_definitions','interest_definition_history',
        'products','savings_interest_enrolments','savings_settlement_counterparties',
        'reservations','deposit_openings','deposit_opening_legs','opening_capital_receipts']
    LOOP
        events := CASE rel WHEN 'transactions' THEN 'UPDATE OR DELETE'
            WHEN 'reservations' THEN 'INSERT OR DELETE OR UPDATE OF posting_id,release_posting_id,amount,currency,sub_account_id'
            WHEN 'arrangements' THEN 'INSERT OR DELETE OR UPDATE OF ledger_account_id,product_id,currency,definition_name,definition_version,interest_inputs_since'
            ELSE 'INSERT OR UPDATE OR DELETE' END;
        EXECUTE format('CREATE OR REPLACE TRIGGER mark_extract AFTER %s ON core.%I FOR EACH ROW EXECUTE FUNCTION core.mark_extract_change()',events,rel);
        EXECUTE format('CREATE OR REPLACE TRIGGER reset_extract AFTER TRUNCATE ON core.%I FOR EACH STATEMENT EXECUTE FUNCTION core.mark_extract_change()',rel);
    END LOOP;
END $$;
CREATE OR REPLACE TRIGGER mark_extract AFTER UPDATE OR DELETE ON admin.batch_bank
    FOR EACH ROW EXECUTE FUNCTION core.mark_extract_change();
CREATE OR REPLACE TRIGGER reset_extract AFTER TRUNCATE ON admin.batch_bank
    FOR EACH STATEMENT EXECUTE FUNCTION core.mark_extract_change();

-- Resolve counterparties once per set. Retain all eligibility tests for each pair.
CREATE OR REPLACE FUNCTION core.posting_roles_for(txs uuid[])
RETURNS TABLE(id uuid, role text) LANGUAGE sql STABLE AS $roles$
WITH proven AS MATERIALIZED (
    SELECT pr.id,pr.role FROM core.proved_deposit_principals pr
    JOIN core.postings src ON src.id=pr.id WHERE src.transaction_id=ANY(txs)
), paired AS MATERIALIZED (
    SELECT p.id,p.account_id,p.currency,p.amount,q.id AS opposite,q.account_id AS opposite_account
    FROM core.postings p JOIN core.postings q ON q.transaction_id=p.transaction_id AND p.id<>q.id
        AND p.currency=q.currency AND p.amount=-q.amount AND q.interest_role IS NULL
    JOIN core.transactions t ON t.id=p.transaction_id AND t.interest_bank_date IS NULL
    WHERE p.transaction_id=ANY(txs) AND p.interest_role IS NULL AND p.amount<>0 AND NOT EXISTS(
        SELECT 1 FROM core.postings third WHERE third.transaction_id=p.transaction_id AND third.id NOT IN(p.id,q.id))
), funding AS MATERIALIZED (
    SELECT p.id,p.opposite,deposit.role,CASE WHEN peer.id IS NOT NULL THEN peer.role
              WHEN gl.account_type='nostro' AND gl.account_subtype='nostro_bragd' AND gl.parent_account_id IS NULL THEN 'deposit_nostro_bragd'
              WHEN gl.account_type='general_ledger' AND gl.account_subtype IS NULL AND gl.parent_account_id IS NULL
                AND EXISTS(SELECT 1 FROM core.savings_settlement_counterparties c WHERE c.account_id=gl.id AND c.currency=p.currency)
              THEN 'savings_settlement' END AS peer_role
    FROM paired p JOIN proven deposit ON deposit.id=p.id
    LEFT JOIN proven peer ON peer.id=p.opposite
    JOIN core.ledger_accounts gl ON gl.id=p.opposite_account AND gl.currency=p.currency
), holds AS MATERIALIZED (
    SELECT p.id,p.opposite FROM paired p JOIN core.reservations r ON r.sub_account_id=p.account_id AND r.currency=p.currency
        AND ((r.posting_id=p.id AND r.amount=p.amount) OR (r.release_posting_id=p.id AND r.amount=-p.amount))
    JOIN core.ledger_accounts sub ON sub.id=p.account_id AND sub.account_type='sub_account'
        AND sub.account_subtype='payment-reservation' AND sub.currency=p.currency
    JOIN core.ledger_accounts parent ON parent.id=sub.parent_account_id AND parent.account_type='customer' AND parent.currency=p.currency
    JOIN core.ledger_accounts gl ON gl.id=p.opposite_account AND gl.account_type='general_ledger'
        AND gl.account_subtype IS NULL AND gl.parent_account_id IS NULL AND gl.currency=p.currency
)
SELECT id,role FROM funding WHERE peer_role IS NOT NULL
UNION SELECT opposite,peer_role FROM funding WHERE peer_role IS NOT NULL
UNION SELECT id,'reservation_hold' FROM holds
UNION SELECT opposite,'reservation_control' FROM holds;
$roles$;
