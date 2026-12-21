-- Synthetic opening balances use the bank's existing simulated settlement GL
-- (1940). Prove the original two postings against the simulator's durable
-- enrollment receipt before designating their offset. Never create or amend a
-- transaction here, and never infer a central-bank or correspondent balance.
CREATE OR REPLACE FUNCTION core.register_simulation_opening_funding(sim_id uuid)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    funding_account uuid;
    funding_currency varchar(3);
BEGIN
    SELECT gl.id, gl.currency INTO STRICT funding_account, funding_currency
    FROM core.sim_customers s
    JOIN core.arrangements a ON a.id=s.account_id AND a.customer_id=s.customer_id
        AND a.currency=s.currency
    JOIN core.arrangements b ON b.id=s.buffer_id AND b.customer_id=s.customer_id
        AND b.currency=s.currency AND b.id<>a.id
    JOIN core.transactions t ON t.reference='sim-open:'||s.id::text
        AND t.description='Syntetisk opningssaldo'
        AND t.timestamp>=s.created_at AND t.interest_bank_date IS NULL
        AND t.agent_payment_id IS NULL AND t.end_to_end_id IS NULL
    JOIN core.postings credit ON credit.transaction_id=t.id
        AND credit.account_id=a.ledger_account_id AND credit.currency=s.currency
        AND credit.amount=s.opening_minor::numeric/100 AND credit.interest_role IS NULL
    JOIN core.ledger_accounts depositor ON depositor.id=credit.account_id
        AND depositor.account_type='customer' AND depositor.currency=credit.currency
        AND depositor.parent_account_id IS NULL
    JOIN core.postings debit ON debit.transaction_id=t.id AND debit.id<>credit.id
        AND debit.amount=-credit.amount AND debit.currency=credit.currency
        AND debit.interest_role IS NULL
    JOIN core.ledger_accounts gl ON gl.id=debit.account_id AND gl.currency=s.currency
        AND gl.account_type='general_ledger' AND gl.account_subtype IS NULL
        AND gl.parent_account_id IS NULL
    WHERE s.id=sim_id AND s.phase='ready' AND s.opening_minor>0
        AND core.is_agent_test_bank(s.bank)
        AND (current_database()=lower(s.bank)||'_sim' OR EXISTS (
            SELECT 1 FROM core.agent_population p WHERE (p.bank,p.instance,p.opening_minor)
                =(s.bank,s.instance,s.opening_minor)))
        AND (SELECT count(*) FROM core.transactions x WHERE x.reference=t.reference)=1
        AND (SELECT count(*) FROM core.postings x WHERE x.transaction_id=t.id)=2;

    INSERT INTO core.savings_settlement_counterparties(account_id,currency)
    VALUES(funding_account,funding_currency) ON CONFLICT(account_id) DO NOTHING;
    IF NOT EXISTS (SELECT 1 FROM core.savings_settlement_counterparties c
        WHERE c.account_id=funding_account AND c.currency=funding_currency) THEN
        RAISE EXCEPTION 'Simulation settlement currency conflicts with the recorded designation';
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND OR TOO_MANY_ROWS THEN
        RAISE EXCEPTION 'Simulation opening funding requires a unique, verified two-leg receipt';
END $$;

CREATE OR REPLACE FUNCTION core.register_simulation_opening_funding_on_ready()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM core.register_simulation_opening_funding(NEW.id);
    RETURN NEW;
END $$;

-- The existing enrollment transaction books the opening before setting ready.
-- The designation and the opening therefore commit or roll back together.
DROP TRIGGER IF EXISTS simulation_opening_funding_on_ready ON core.sim_customers;
CREATE TRIGGER simulation_opening_funding_on_ready
AFTER INSERT OR UPDATE OF phase, account_id, buffer_id, opening_minor, currency
ON core.sim_customers FOR EACH ROW
WHEN (NEW.phase='ready' AND NEW.opening_minor>0)
EXECUTE FUNCTION core.register_simulation_opening_funding_on_ready();

-- Upgrade existing ready fixtures in the same transaction. The original source
-- IDs and amounts stay intact; the ordinary Core role extract will now resolve
-- the explicitly proven settlement counterparty for Accounting and Treasury.
DO $$
DECLARE
    sim record;
BEGIN
    FOR sim IN SELECT id FROM core.sim_customers WHERE phase='ready' AND opening_minor>0 LOOP
        PERFORM core.register_simulation_opening_funding(sim.id);
    END LOOP;
END $$;
