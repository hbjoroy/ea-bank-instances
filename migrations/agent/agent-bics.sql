-- BRG pilot from bank-core b31806f. Additive migration for the agent banks.
ALTER TABLE payments.payment_orders ADD COLUMN IF NOT EXISTS payment_product TEXT;
-- BICS synthetic BRG pilot. Standing orders remain on the legacy product.
ALTER TABLE payments.payment_orders DROP CONSTRAINT IF EXISTS payment_orders_payment_product_check;
ALTER TABLE payments.payment_orders ADD CONSTRAINT payment_orders_payment_product_check
    CHECK (payment_product IN ('SCT', 'norwegian-domestic-credit-transfers'));
CREATE TABLE IF NOT EXISTS payments.bics_requests (
    payment_id UUID PRIMARY KEY REFERENCES payments.payment_orders(id),
    customer_id UUID NOT NULL,
    request_key TEXT,
    original_request JSONB NOT NULL,
    decision TEXT CHECK (decision IN ('confirmed','declined')),
    UNIQUE(customer_id, request_key)
);
CREATE TABLE IF NOT EXISTS payments.bics_outbox (
    payment_id UUID PRIMARY KEY REFERENCES payments.payment_orders(id),
    reservation_id UUID UNIQUE NOT NULL REFERENCES core.reservations(id),
    debtor_bban TEXT NOT NULL CHECK (debtor_bban ~ '^[0-9]{11}$'),
    creditor_bban TEXT NOT NULL CHECK (creditor_bban ~ '^[0-9]{11}$'),
    amount_minor BIGINT NOT NULL CHECK (amount_minor > 0),
    end_to_end_id TEXT NOT NULL CHECK (end_to_end_id ~ '^[A-Za-z0-9-]{1,35}$'),
    requested_date DATE NOT NULL,
    execution_date DATE NOT NULL,
    state TEXT NOT NULL DEFAULT 'ready' CHECK (state IN ('ready','claimed','cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Serialize competing debits and holds on the master account, including existing
-- writers. Only BICS funds receive the additional protection below.
CREATE OR REPLACE FUNCTION core.guard_bics_funds() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    master UUID;
    booked NUMERIC;
    held NUMERIC;
    protected NUMERIC;
    incoming_hold BOOLEAN := TG_TABLE_NAME='reservations';
    bics_hold BOOLEAN;
BEGIN
    IF incoming_hold THEN
        IF NEW.status <> 'active' OR NEW.amount <= 0 THEN RETURN NEW; END IF;
        SELECT COALESCE(parent_account_id,id) INTO master FROM core.ledger_accounts WHERE id=NEW.sub_account_id;
    ELSE
        IF NEW.amount >= 0 THEN RETURN NEW; END IF;
        SELECT id INTO master FROM core.ledger_accounts WHERE id=NEW.account_id AND account_type='customer' AND parent_account_id IS NULL;
    END IF;
    IF master IS NULL THEN RETURN NEW; END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(master::text,69));
    SELECT COALESCE(sum(r.amount),0),
           COALESCE(sum(r.amount) FILTER (WHERE p.payment_product='norwegian-domestic-credit-transfers'),0)
        INTO held,protected
        FROM core.reservations r JOIN core.ledger_accounts l ON l.id=r.sub_account_id
        LEFT JOIN payments.payment_orders p ON p.id=r.payment_order_id
        WHERE COALESCE(l.parent_account_id,l.id)=master AND r.status='active' AND r.amount>0;
    IF incoming_hold THEN
        SELECT payment_product='norwegian-domestic-credit-transfers' INTO bics_hold
          FROM payments.payment_orders WHERE id=NEW.payment_order_id;
        IF protected=0 AND bics_hold IS NOT TRUE THEN RETURN NEW; END IF;
    ELSIF protected=0 THEN RETURN NEW;
    END IF;
    SELECT COALESCE(sum(amount),0) INTO booked FROM core.postings WHERE account_id=master;
    IF incoming_hold THEN
        IF TG_OP='UPDATE' AND OLD.status='active' THEN held := held - OLD.amount; END IF;
        IF booked-held < NEW.amount THEN RAISE EXCEPTION 'Insufficient available funds for reservation'; END IF;
    ELSIF booked+NEW.amount < protected THEN
        RAISE EXCEPTION 'Debit would spend funds reserved for BICS';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS guard_bics_funds ON core.postings;
CREATE TRIGGER guard_bics_funds BEFORE INSERT ON core.postings FOR EACH ROW EXECUTE FUNCTION core.guard_bics_funds();
DROP TRIGGER IF EXISTS guard_bics_funds ON core.reservations;
CREATE TRIGGER guard_bics_funds BEFORE INSERT OR UPDATE ON core.reservations FOR EACH ROW EXECUTE FUNCTION core.guard_bics_funds();

-- A bank acknowledges an authenticated BICS decision only after its journal
-- and every affected order have committed. Retain the bytes for reconciliation.
CREATE TABLE IF NOT EXISTS payments.bics_result_receipts (
    result_id TEXT PRIMARY KEY,
    participant TEXT NOT NULL,
    round_id TEXT NOT NULL,
    settlement_day DATE NOT NULL,
    outcome TEXT NOT NULL CHECK (outcome IN ('settled','rejected')),
    instruction_digest TEXT NOT NULL CHECK (instruction_digest ~ '^[0-9a-f]{64}$'),
    body_sha256 TEXT NOT NULL CHECK (body_sha256 ~ '^[0-9a-f]{64}$'),
    body BYTEA NOT NULL CHECK (encode(sha256(body),'hex')=body_sha256),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(participant,round_id)
);
CREATE TABLE IF NOT EXISTS payments.bics_result_lines (
    result_id TEXT NOT NULL REFERENCES payments.bics_result_receipts(result_id),
    participant TEXT NOT NULL,
    sender_partner TEXT NOT NULL,
    business_reference TEXT NOT NULL,
    interchange TEXT NOT NULL,
    message TEXT NOT NULL,
    lin TEXT NOT NULL,
    seq TEXT NOT NULL,
    receipt_id BIGINT NOT NULL,
    account TEXT NOT NULL,
    counter_account TEXT NOT NULL,
    order_reference TEXT NOT NULL,
    minor BIGINT NOT NULL CHECK (minor <> 0),
    payment_order_id UUID UNIQUE REFERENCES payments.payment_orders(id),
    transaction_id UUID UNIQUE REFERENCES core.transactions(id),
    PRIMARY KEY(participant,sender_partner,business_reference),
    UNIQUE(participant,sender_partner,interchange,message,lin,seq)
);

-- FINPAY publication from the same bank database.
CREATE SEQUENCE IF NOT EXISTS payments.bics_file_number MAXVALUE 499999999 NO CYCLE;
CREATE TABLE IF NOT EXISTS payments.bics_file (
    payment_id uuid PRIMARY KEY REFERENCES payments.bics_outbox(payment_id),
    file_id text UNIQUE NOT NULL,
    filename text GENERATED ALWAYS AS (file_id || '.bin') STORED,
    sender text NOT NULL,
    receiver text NOT NULL,
    agreement text NOT NULL,
    interchange text NOT NULL,
    debit_ack text NOT NULL,
    credit_ack text NOT NULL,
    digest char(64) NOT NULL,
    body bytea NOT NULL CHECK (octet_length(body) BETWEEN 1 AND 4194304),
    length integer GENERATED ALWAYS AS (octet_length(body)) STORED,
    state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','enqueued','delivered','conflict')),
    tries bigint NOT NULL DEFAULT 0,
    next_attempt_at timestamptz NOT NULL DEFAULT now(),
    talk_attempts bigint NOT NULL DEFAULT 0,
    UNIQUE(sender, interchange),
    UNIQUE(sender, debit_ack),
    UNIQUE(sender, credit_ack)
);
CREATE INDEX IF NOT EXISTS bics_file_due ON payments.bics_file(sender, receiver, agreement, next_attempt_at)
    WHERE state IN ('pending','enqueued');
-- A bad order remains cancellable and visible for reconciliation.
CREATE TABLE IF NOT EXISTS payments.bics_encoding_failure (
    payment_id uuid PRIMARY KEY REFERENCES payments.bics_outbox(payment_id),
    reason text NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT now()
);
-- Transport node names and clearing participant IDs are independent. Files
-- frozen by older adapters retain their original transport identity fallback.
ALTER TABLE payments.bics_file ADD COLUMN IF NOT EXISTS sender_participant TEXT;

-- The alias is the beneficiary enrolled for this mandate. Only the bank
-- provisions its remote destination. A different principal cannot reuse it.
CREATE TABLE IF NOT EXISTS core.agent_bics_routes (
    bank text NOT NULL CHECK(core.is_agent_test_bank(bank)),
    principal uuid NOT NULL REFERENCES core.sim_customers(id),
    beneficiary uuid NOT NULL REFERENCES core.sim_customers(id),
    purpose text NOT NULL CHECK (purpose IN ('salary','rent')),
    remote_instance uuid NOT NULL,
    iban text NOT NULL,
    payee text NOT NULL,
    active boolean NOT NULL DEFAULT true,
    PRIMARY KEY(bank,principal,beneficiary,purpose),
    CHECK ((bank='MINO' AND iban ~ '^NO[0-9]{2}3288[0-9]{7}$')
        OR (bank='ISDA' AND iban ~ '^NO[0-9]{2}3609[0-9]{7}$'))
);
CREATE TABLE IF NOT EXISTS core.agent_bics_senders (
    bank text NOT NULL CHECK(core.is_agent_test_bank(bank)),
    sender_bban text NOT NULL,
    recipient uuid NOT NULL REFERENCES core.sim_customers(id),
    purpose text NOT NULL CHECK(purpose IN ('rent','salary')),
    PRIMARY KEY(bank,sender_bban,recipient),
    CHECK ((bank='MINO' AND sender_bban ~ '^3288[0-9]{7}$')
        OR (bank='ISDA' AND sender_bban ~ '^3609[0-9]{7}$'))
);
ALTER TABLE core.transactions ADD COLUMN IF NOT EXISTS agent_bics_purpose text
    CHECK(agent_bics_purpose IN ('salary','rent'));

-- Only exact cross-bank instructions reviewed by both participants.
-- Keep digests after settlement for replay. No access to the simulation queue
-- or to unrelated customer records is needed by the file receiver.
CREATE TABLE IF NOT EXISTS payments.simulation_batch_plan (
    fingerprint bytea PRIMARY KEY CHECK (octet_length(fingerprint)=32),
    purpose text NOT NULL
);
ALTER TABLE payments.simulation_batch_plan DROP CONSTRAINT IF EXISTS simulation_batch_plan_purpose_check;
ALTER TABLE payments.simulation_batch_plan ADD CONSTRAINT simulation_batch_plan_purpose_check
    CHECK (purpose IN ('salary','rent',
        'bill:Straum og nettleige',
        'bill:Mobil',
        'bill:Forsikring',
        'bill:Årspremie reise',
        'bill:Barnehage',
        'bill:SFO',
        'bill:Felleskostnader',
        'bill:Vedlikehald bustad',
        'bill:Kommunale avgifter',
        'bill:Kortoppgjer'));
CREATE OR REPLACE FUNCTION payments.simulation_batch(src text, dst text, minor bigint, ref text)
RETURNS text LANGUAGE sql STABLE STRICT AS $$
    SELECT purpose FROM payments.simulation_batch_plan
    WHERE fingerprint=sha256(convert_to(src||':'||dst||':'||minor::text||':'||ref,'UTF8'))
$$;

-- Check the approved simulator plan separately from agent mandates.
-- The BICS consumer commits the result line and the journal in one transaction.
CREATE OR REPLACE FUNCTION payments.bind_agent_bics_result() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    usage_code text;
BEGIN
    IF NEW.order_reference ~ '^SIM-[0-9a-f]{26}$' THEN
        usage_code := payments.simulation_batch(
            CASE WHEN NEW.minor<0 THEN NEW.account ELSE NEW.counter_account END,
            CASE WHEN NEW.minor<0 THEN NEW.counter_account ELSE NEW.account END,
            abs(NEW.minor), NEW.order_reference);
        IF usage_code IS NULL OR NEW.sender_partner <> (CASE WHEN usage_code='salary' THEN 'ISDA' ELSE 'MINO' END)
            OR NEW.participant <> (CASE WHEN (usage_code='salary')=(NEW.minor<0) THEN 'ISDA' ELSE 'MINO' END)
        THEN RAISE EXCEPTION 'Unapproved simulation settlement'; END IF;
        IF NEW.payment_order_id IS NOT NULL THEN
            PERFORM 1 FROM payments.payment_orders o
            WHERE o.id=NEW.payment_order_id AND o.currency='BRG'
              AND o.payment_product='norwegian-domestic-credit-transfers'
              AND o.amount=abs(NEW.minor)/100.0 AND o.end_to_end_id=NEW.order_reference
              AND ((NEW.minor<0 AND o.payment_type='bics'
                    AND o.initiator_subject='urn:rocket:bank-simulator:v1'
                    AND o.initiator_customer_id='042eb769-37f9-46fb-b4f2-cc17ea5351ca'
                    AND right(o.debtor_identifier,11)=NEW.account
                    AND right(o.creditor_identifier,11)=NEW.counter_account)
                OR (NEW.minor>0 AND o.payment_type='bics-incoming'
                    AND o.debtor_identifier=NEW.counter_account AND o.creditor_identifier=NEW.account));
            IF NOT FOUND THEN RAISE EXCEPTION 'Simulation order mismatch'; END IF;
        ELSIF NEW.minor<0 OR NEW.transaction_id IS NOT NULL THEN
            RAISE EXCEPTION 'Missing simulation payment';
        END IF;
        IF NEW.transaction_id IS NOT NULL THEN
            UPDATE core.transactions SET description=
                CASE usage_code WHEN 'salary' THEN 'Løn' WHEN 'rent' THEN 'Husleige'
                    ELSE split_part(usage_code,':',2) END || ' · ' || description
            WHERE id=NEW.transaction_id AND end_to_end_id=NEW.order_reference
                AND agent_payment_id IS NULL AND agent_bics_purpose IS NULL;
            IF NOT FOUND THEN RAISE EXCEPTION 'Missing simulation booking'; END IF;
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.minor < 0 THEN
        SELECT m.purpose INTO STRICT usage_code FROM payments.agent_orders x
        JOIN payments.agent_mandates m ON m.id=x.mandate
        JOIN core.sim_customers s ON s.id=m.principal AND s.bank=NEW.participant
        JOIN payments.payment_orders o ON o.id=x.payment AND o.debtor_account_id=s.account_id
        WHERE x.payment=NEW.payment_order_id AND x.minor=-NEW.minor AND x.batch_id IS NOT NULL
          AND o.currency='BRG' AND o.payment_type='bics' AND o.initiator_subject='agent:'||s.agent
          AND m.purpose IN ('salary','rent') AND o.description=m.purpose
          AND right(o.debtor_identifier,11)=NEW.account AND right(o.creditor_identifier,11)=NEW.counter_account
          AND o.end_to_end_id=replace(x.instruction::text,'-','');
    ELSIF NEW.transaction_id IS NOT NULL THEN
        SELECT r.purpose INTO STRICT usage_code FROM core.agent_bics_senders r
        JOIN core.sim_customers s ON s.id=r.recipient AND s.bank=r.bank AND s.phase='ready'
        JOIN payments.payment_orders o ON o.creditor_account_id=s.account_id AND o.id=NEW.payment_order_id
        WHERE r.bank=NEW.participant AND r.sender_bban=NEW.counter_account AND o.currency='BRG'
          AND NEW.sender_partner=CASE r.bank WHEN 'MINO' THEN 'ISDA' ELSE 'MINO' END
          AND o.amount=NEW.minor/100.0 AND o.payment_type='bics-incoming';
    END IF;
    IF NEW.transaction_id IS NOT NULL THEN
        UPDATE core.transactions SET agent_bics_purpose=usage_code,
            agent_payment_id=CASE WHEN NEW.minor<0 THEN NEW.payment_order_id END,
            description='BICS agent '||usage_code||' '||description
        WHERE id=NEW.transaction_id AND agent_payment_id IS NULL AND agent_bics_purpose IS NULL;
        IF NOT FOUND THEN RAISE EXCEPTION 'Missing BICS journal entry'; END IF;
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS bind_agent_bics ON payments.bics_result_lines;
CREATE TRIGGER bind_agent_bics BEFORE INSERT ON payments.bics_result_lines FOR EACH ROW EXECUTE FUNCTION payments.bind_agent_bics_result();
