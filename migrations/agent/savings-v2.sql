-- Isdalen only. Source hbjoroy/bank-core 453adc3. Apply after the bundled bank migration.

CREATE OR REPLACE FUNCTION core.finish_savings_interest(day_row core.savings_interest_days)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    request core.savings_interest_closures;
    enrolled core.savings_interest_enrolments;
    transfer UUID;
BEGIN
    SELECT * INTO request FROM core.savings_interest_closures
      WHERE arrangement_id=day_row.arrangement_id AND bank_date=day_row.bank_date FOR UPDATE;
    IF NOT FOUND OR request.settled_at IS NOT NULL THEN RETURN; END IF;
    SELECT * INTO STRICT enrolled FROM core.savings_interest_enrolments WHERE arrangement_id=request.arrangement_id;
    IF (SELECT COALESCE(sum(amount),0) FROM core.postings WHERE account_id=enrolled.accrued_account_id)
       <> day_row.booked_accrual THEN RAISE EXCEPTION 'Final interest payable fails reconciliation' USING ERRCODE='P0492'; END IF;
    transfer := day_row.capitalisation_transaction_id;
    IF day_row.booked_accrual<>0 THEN
        transfer := core.savings_interest_transfer(request.arrangement_id,request.bank_date,enrolled.currency,
            day_row.booked_accrual,enrolled.accrued_account_id,'savings_interest_payable',
            enrolled.ledger_account_id,'savings_interest_capital','final savings interest capitalisation');
    END IF;
    UPDATE core.savings_interest_closures SET settled_at=transaction_timestamp(),
        capitalised_amount=day_row.capitalised_amount+day_row.booked_accrual,
        capitalisation_transaction_id=transfer, cleared_carry_units=day_row.carry_units
        WHERE arrangement_id=request.arrangement_id;
END;
$$;

CREATE OR REPLACE FUNCTION core.settle_savings_interest_day(arrangement UUID, day DATE)
RETURNS core.savings_interest_days LANGUAGE plpgsql AS $$
DECLARE
    enrolled core.savings_interest_enrolments;
    previous core.savings_interest_days;
    settled core.savings_interest_days;
    frozen RECORD;
    settings JSONB;
    exact_units NUMERIC;
    scaled_units NUMERIC;
    integral NUMERIC;
    fraction NUMERIC;
    scale_factor NUMERIC;
    rounded_total NUMERIC;
    expense_id UUID;
    period_end BOOLEAN;
    current_daily BOOLEAN;
BEGIN
    SELECT * INTO STRICT enrolled FROM core.savings_interest_enrolments WHERE arrangement_id=arrangement FOR UPDATE;
    SELECT * INTO settled FROM core.savings_interest_days WHERE arrangement_id=arrangement AND bank_date=day;
    IF FOUND THEN PERFORM core.finish_savings_interest(settled); RETURN settled; END IF;
    IF EXISTS (SELECT 1 FROM core.savings_interest_closures WHERE arrangement_id=arrangement AND bank_date<day) THEN
        RAISE EXCEPTION 'After final savings earning day' USING ERRCODE='P0492';
    END IF;
    SELECT * INTO previous FROM core.savings_interest_days WHERE arrangement_id=arrangement ORDER BY bank_date DESC LIMIT 1;
    IF day <> COALESCE(previous.bank_date+1,enrolled.start_date) THEN
        RAISE EXCEPTION 'Previous enrolled savings day must be settled before %', day USING ERRCODE='P0492';
    END IF;
    -- The receipt and actual sub-ledger must agree before any customer transfer.
    IF (SELECT COALESCE(sum(amount),0) FROM core.postings WHERE account_id=enrolled.accrued_account_id)
       <> COALESCE(previous.booked_accrual,0) THEN
        RAISE EXCEPTION 'Accrued interest sub-account differs from its settled balance' USING ERRCODE='P0492';
    END IF;
    SELECT * INTO STRICT frozen FROM core.daily_interest_basis WHERE arrangement_id=arrangement AND bank_date=day;
    IF frozen.currency <> enrolled.currency OR frozen.ledger_account_id <> enrolled.ledger_account_id THEN
        RAISE EXCEPTION 'Frozen account or currency differs from savings enrolment' USING ERRCODE='P0492';
    END IF;
    IF frozen.result NOT IN ('calculated','zero','no_interest') OR frozen.numerator < 0
       OR (frozen.result='no_interest' AND frozen.numerator<>0)
       OR (frozen.denominator NOT IN (360,365) AND NOT (frozen.result='no_interest' AND frozen.denominator=1)) THEN
        RAISE EXCEPTION 'Unsupported frozen interest basis' USING ERRCODE='P0492';
    END IF;
    settings := NULLIF(frozen.basis #> '{daily_calculation,terms}', 'null'::jsonb);
    IF settings IS NULL AND frozen.result <> 'no_interest' THEN
        RAISE EXCEPTION 'Missing frozen interest conventions' USING ERRCODE='P0492';
    END IF;
    -- A disabled rate contributes zero, but previously earned interest remains owed.
    settings := COALESCE(settings,previous.terms);
    current_daily := coalesce(frozen.basis #>> '{daily_calculation,settlement_contract}'='current_daily_v1',false);
    IF current_daily AND NOT (settings @> '{"capitalisation_frequency":"daily","rounding_basis":"daily","rounding":"half_even","posting_scale":2,"remainder":"discard_after_daily_credit","day_count":"actual_365_fixed"}'::jsonb AND frozen.denominator=365) THEN
        RAISE EXCEPTION 'Unsupported demand deposit settlement terms' USING ERRCODE='P0492';
    END IF;
    IF NOT current_daily AND settings IS NOT NULL AND (
        COALESCE(settings->>'capitalisation_frequency','') NOT IN ('monthly','quarterly')
        OR COALESCE(settings->>'rounding','') NOT IN ('half_even','half_up')
        OR COALESCE(settings->>'posting_scale','') NOT IN ('0','1','2','3','4')
        OR COALESCE(settings->>'remainder','') <> 'carry_signed'
        OR COALESCE(settings->>'rounding_basis','') <> 'period_to_date') THEN
        RAISE EXCEPTION 'Unsupported settlement conventions: %',settings USING ERRCODE='P0492';
    END IF;
    exact_units := (COALESCE(previous.booked_accrual,0)*26280) + COALESCE(previous.carry_units,0)
                   + frozen.numerator*(26280/frozen.denominator);
    scale_factor := power(10::numeric, COALESCE((settings->>'posting_scale')::int,2));
    scaled_units := abs(exact_units)*scale_factor;
    integral := div(scaled_units,26280);
    fraction := mod(scaled_units,26280);
    IF fraction*2 > 26280 OR (fraction*2=26280 AND (settings->>'rounding'='half_up' OR mod(integral,2)=1)) THEN
        integral := integral+1;
    END IF;
    rounded_total := sign(exact_units)*integral/scale_factor;
    IF rounded_total < 0 THEN RAISE EXCEPTION 'Settlement policy change requires review of signed remainder' USING ERRCODE='P0492'; END IF;
    settled.arrangement_id := arrangement;
    settled.bank_date := day;
    settled.currency := enrolled.currency;
    settled.terms := settings;
    settled.accrued_amount := rounded_total - COALESCE(previous.booked_accrual,0);
    settled.carry_units := CASE WHEN current_daily THEN 0 ELSE exact_units - rounded_total*26280 END;
    period_end := extract(day FROM day+1)=1 AND
        (settings->>'capitalisation_frequency'='monthly' OR
         (settings->>'capitalisation_frequency'='quarterly' AND extract(month FROM day)::int % 3=0));
    period_end := current_daily OR COALESCE(period_end,false) OR EXISTS (
        SELECT 1 FROM core.savings_interest_closures WHERE arrangement_id=arrangement AND bank_date=day);
    settled.capitalised_amount := CASE WHEN period_end THEN rounded_total ELSE 0 END;
    settled.booked_accrual := rounded_total-settled.capitalised_amount;
    IF settled.accrued_amount<>0 THEN
        INSERT INTO core.ledger_accounts(id,account_type,account_subtype,currency)
        VALUES(gen_random_uuid(),'general_ledger','interest_expense',enrolled.currency)
        ON CONFLICT (currency) WHERE account_type='general_ledger' AND account_subtype='interest_expense' DO NOTHING;
        SELECT id INTO STRICT expense_id FROM core.ledger_accounts WHERE account_type='general_ledger'
            AND account_subtype='interest_expense' AND currency=enrolled.currency;
        settled.accrual_transaction_id := core.savings_interest_transfer(arrangement,day,enrolled.currency,
            settled.accrued_amount,expense_id,'savings_interest_expense',enrolled.accrued_account_id,
            'savings_interest_payable','daily savings interest');
    END IF;
    settled.capitalisation_transaction_id := core.savings_interest_transfer(arrangement,day,enrolled.currency,
        settled.capitalised_amount,enrolled.accrued_account_id,'savings_interest_payable',enrolled.ledger_account_id,
        CASE WHEN current_daily THEN 'current_interest_capital' ELSE 'savings_interest_capital' END,'savings interest capitalisation');
    INSERT INTO core.savings_interest_days SELECT settled.*;
    PERFORM core.finish_savings_interest(settled);
    RETURN settled;
END;
$$;

-- Upgrades retain the child-based contract of every existing date. The new
-- counters and currency totals are maintained only by the page worker.
ALTER TABLE core.savings_interest_batches
    ADD COLUMN IF NOT EXISTS process_version TEXT NOT NULL DEFAULT '1.0.0'
        CHECK (process_version IN ('1.0.0','2.0.0')),
    ADD COLUMN IF NOT EXISTS posted BIGINT NOT NULL DEFAULT 0 CHECK (posted>=0),
    ADD COLUMN IF NOT EXISTS skipped BIGINT NOT NULL DEFAULT 0 CHECK (skipped>=0),
    ADD COLUMN IF NOT EXISTS failed BIGINT NOT NULL DEFAULT 0 CHECK (failed>=0),
    ADD COLUMN IF NOT EXISTS reconciled_at TIMESTAMPTZ;
ALTER TABLE core.savings_interest_batch_members
    ADD COLUMN IF NOT EXISTS currency VARCHAR(3),
    ADD COLUMN IF NOT EXISTS exemption_reason TEXT;
CREATE INDEX IF NOT EXISTS savings_interest_batch_pending ON core.savings_interest_batch_members
    (batch_id,arrangement_id) WHERE state='pending';
CREATE TABLE IF NOT EXISTS core.savings_interest_batch_totals (
    batch_id UUID NOT NULL REFERENCES core.savings_interest_batches(id),
    currency VARCHAR(3) NOT NULL,
    posted BIGINT NOT NULL CHECK (posted>=0),
    skipped BIGINT NOT NULL CHECK (skipped>=0),
    accrued NUMERIC NOT NULL,
    capitalised NUMERIC NOT NULL,
    PRIMARY KEY (batch_id,currency)
);

CREATE INDEX IF NOT EXISTS savings_interest_transactions_by_day
    ON core.transactions(interest_bank_date,id) WHERE interest_bank_date IS NOT NULL;

-- An older v1 binary on a rolling deploy may not know the new header pin.
-- Even that worker cannot reserve a child slot in a page-based batch.
CREATE OR REPLACE FUNCTION core.guard_savings_batch_child() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM core.savings_interest_batches WHERE id=NEW.batch_id AND process_version<>'1.0.0') THEN
        RAISE EXCEPTION 'Cannot start child for a page-based savings batch';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS guard_savings_batch_child ON core.savings_interest_batch_members;
CREATE TRIGGER guard_savings_batch_child BEFORE INSERT OR UPDATE OF state,child_instance_id
    ON core.savings_interest_batch_members FOR EACH ROW
    WHEN (NEW.state='started' OR NEW.child_instance_id IS NOT NULL)
    EXECUTE FUNCTION core.guard_savings_batch_child();
