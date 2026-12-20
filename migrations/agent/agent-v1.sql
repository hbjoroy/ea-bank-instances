-- No wildcard: the bank and its database must match. The two existing test
-- banks additionally require an exact, operator-approved population and credit.
CREATE OR REPLACE FUNCTION core.is_agent_test_bank(bank_id text) RETURNS boolean
LANGUAGE sql STABLE AS $$
 SELECT current_database()=lower(bank_id)||'_sim'
    OR (bank_id='MINO' AND current_database()='minoa_bank')
    OR (bank_id='ISDA' AND current_database()='isdalen_bank')
$$;
CREATE TABLE IF NOT EXISTS core.agent_population (
    bank text NOT NULL CHECK(core.is_agent_test_bank(bank)),
    instance uuid NOT NULL,
    opening_minor bigint NOT NULL CHECK (opening_minor BETWEEN 0 AND 16000000),
    PRIMARY KEY (bank,instance)
);
ALTER TABLE core.agent_population ADD COLUMN IF NOT EXISTS entity_type text NOT NULL DEFAULT 'person'
    CHECK(entity_type IN ('person','company'));
ALTER TABLE core.agent_population ADD COLUMN IF NOT EXISTS display_name text
    CHECK(length(display_name) BETWEEN 3 AND 65 AND display_name LIKE '% %');
-- Delegated orders in isolated simulation banks. The operator never supplies a
-- customer, account number or arbitrary beneficiary. Only newly opened accounts
-- registered here can participate. No cascade from an expired grant to history.
CREATE TABLE IF NOT EXISTS core.sim_customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    bank text NOT NULL CHECK (bank ~ '^[A-Z0-9]{2,12}$' AND core.is_agent_test_bank(bank)),
    agent text NOT NULL,
    operator_subject text NOT NULL CHECK (operator_subject <> agent),
    instance uuid NOT NULL,
    currency varchar(3) NOT NULL DEFAULT 'BRG' CHECK(currency IN ('BRG','NOK')),
    person_id uuid UNIQUE,
    customer_id uuid UNIQUE,
    account_id uuid UNIQUE REFERENCES core.arrangements(id),
    buffer_id uuid UNIQUE REFERENCES core.arrangements(id),
    opening_minor bigint NOT NULL CHECK (opening_minor BETWEEN 0 AND 100000000),
    phase text NOT NULL CHECK (phase IN ('person_sent','person','customer_sent','customer','ready')),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (bank, instance),
    CHECK (phase <> 'ready' OR (customer_id IS NOT NULL AND account_id IS NOT NULL
        AND buffer_id IS NOT NULL AND account_id <> buffer_id))
);
-- A stop can precede a delayed or unacknowledged grant. A tombstone prevents
-- creating the same grant later, including after a setup process restart.
CREATE TABLE IF NOT EXISTS payments.agent_stops (
    mandate uuid NOT NULL,
    bank text NOT NULL,
    agent text NOT NULL,
    stopped_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (mandate, bank, agent)
);
CREATE TABLE IF NOT EXISTS payments.agent_mandates (
    id uuid PRIMARY KEY,
    principal uuid NOT NULL REFERENCES core.sim_customers(id),
    beneficiary uuid NOT NULL REFERENCES core.sim_customers(id),
    purpose text NOT NULL CHECK (purpose IN ('salary','rent','food','transport','saving','workshop')),
    max_minor bigint NOT NULL CHECK (max_minor BETWEEN 1 AND 10000000),
    total_minor bigint NOT NULL CHECK (total_minor BETWEEN max_minor AND 1000000000),
    valid_until timestamptz NOT NULL,
    revoked_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((principal=beneficiary) = (purpose='saving'))
);
CREATE INDEX IF NOT EXISTS agent_mandates_principal ON payments.agent_mandates(principal);
CREATE TABLE IF NOT EXISTS payments.agent_orders (
    payment uuid PRIMARY KEY REFERENCES payments.payment_orders(id),
    mandate uuid NOT NULL REFERENCES payments.agent_mandates(id),
    instruction uuid NOT NULL UNIQUE,
    minor bigint NOT NULL CHECK(minor>0),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS agent_orders_mandate ON payments.agent_orders(mandate);
ALTER TABLE core.transactions ADD COLUMN IF NOT EXISTS agent_payment_id uuid REFERENCES payments.agent_orders(payment);
CREATE UNIQUE INDEX IF NOT EXISTS agent_payment_once ON core.transactions(agent_payment_id) WHERE agent_payment_id IS NOT NULL;

-- These synthetic recipients are approved by the bank, never supplied by a caller.
CREATE TABLE IF NOT EXISTS core.agent_partners (
    bank text NOT NULL,
    instance uuid NOT NULL,
    purpose text NOT NULL CHECK (purpose IN ('food','transport','workshop')),
    remote_bank text NOT NULL,
    remote_instance uuid NOT NULL,
    iban text UNIQUE NOT NULL,
    payee text NOT NULL,
    PRIMARY KEY(bank,instance),
    FOREIGN KEY(bank,instance) REFERENCES core.agent_population(bank,instance),
    CHECK ((bank='MINO' AND remote_bank='ISDA' AND iban ~ '^NO[0-9]{2}3288[0-9]{7}$')
        OR (bank='ISDA' AND remote_bank='MINO' AND iban ~ '^NO[0-9]{2}3609[0-9]{7}$'))
);
CREATE TABLE IF NOT EXISTS payments.agent_batches (
    id uuid PRIMARY KEY,
    bank text NOT NULL,
    instructions jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE payments.agent_orders ADD COLUMN IF NOT EXISTS batch_id uuid REFERENCES payments.agent_batches(id);
CREATE TABLE IF NOT EXISTS payments.agent_inst (
    payment uuid PRIMARY KEY REFERENCES payments.agent_orders(payment),
    message_id text UNIQUE NOT NULL,
    end_to_end_id text UNIQUE NOT NULL,
    uetr uuid UNIQUE NOT NULL,
    state text NOT NULL DEFAULT 'submitted' CHECK(state IN ('submitted','ACSC','RJCT')),
    submitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    decision_at timestamptz,
    response jsonb
);
DROP VIEW IF EXISTS payments.valid_agent_orders;

-- Authoritative account pair, amount limits and actor. Resolved again at
-- validation, at execution and in the same database transaction as booking.
CREATE OR REPLACE VIEW payments.agent_pairs AS
SELECT m.*, p.bank,p.agent,p.customer_id,d.id AS debtor,CASE WHEN r.iban IS NULL THEN c.id END AS creditor,
       d.ledger_account_id AS debit_ledger,CASE WHEN r.iban IS NULL THEN c.ledger_account_id ELSE n.id END AS credit_ledger,
       d.currency,di.identifier_value AS from_iban,COALESCE(r.iban,ci.identifier_value)::varchar(255) AS to_iban,
       COALESCE(r.payee,pop.display_name,'Sim '||left(b.instance::text,8)) AS payee,
       CASE WHEN r.iban IS NOT NULL THEN 'INST'
            WHEN m.purpose IN ('rent','salary') THEN 'BRG_BATCH' ELSE 'INTERNAL' END AS product,
       r.remote_bank, r.remote_instance
FROM payments.agent_mandates m
JOIN core.sim_customers p ON p.id=m.principal AND p.phase='ready'
JOIN core.sim_customers b ON b.id=m.beneficiary AND b.phase='ready' AND p.bank=b.bank AND p.agent=b.agent
LEFT JOIN core.agent_population pop ON pop.bank=b.bank AND pop.instance=b.instance
LEFT JOIN core.agent_partners r ON r.bank=b.bank AND r.instance=b.instance AND r.purpose=m.purpose
LEFT JOIN core.ledger_accounts n ON r.iban IS NOT NULL AND n.account_type='nostro'
    AND n.account_subtype='nostro_bragd' AND n.currency='BRG'
JOIN core.arrangements d ON d.id=p.account_id AND d.customer_id=p.customer_id AND d.status='active'
JOIN core.arrangements c ON c.id=CASE WHEN m.purpose='saving' THEN b.buffer_id ELSE b.account_id END
    AND c.customer_id=b.customer_id AND c.currency=d.currency AND d.currency=p.currency AND c.currency=b.currency AND c.status='active'
JOIN core.account_identifiers di ON di.arrangement_id=d.id AND di.identifier_type='IBAN' AND di.is_primary
JOIN core.account_identifiers ci ON ci.arrangement_id=c.id AND ci.identifier_type='IBAN' AND ci.is_primary
WHERE core.is_agent_test_bank(p.bank) AND d.id<>c.id AND d.currency IN ('BRG','NOK')
  AND (p.bank NOT IN ('MINO','ISDA') OR current_database()=lower(p.bank)||'_sim'
       OR (d.currency='BRG' AND ((m.purpose IN ('food','transport','workshop') AND r.iban IS NOT NULL AND n.id IS NOT NULL)
          OR m.purpose IN ('salary','rent','saving'))));

CREATE OR REPLACE VIEW payments.valid_agent_orders AS
SELECT a.*,x.payment,x.minor,o.status,o.description,o.end_to_end_id
FROM payments.agent_pairs a
JOIN payments.agent_orders x ON x.mandate=a.id
JOIN payments.payment_orders o ON o.id=x.payment
LEFT JOIN payments.agent_inst i ON i.payment=x.payment
WHERE ((a.revoked_at IS NULL AND a.valid_until>clock_timestamp()) OR (a.product='INST' AND i.state IN ('submitted','ACSC')))
  AND ((a.product='BRG_BATCH')=(x.batch_id IS NOT NULL))
  AND o.initiator_customer_id=a.customer_id AND o.initiator_subject='agent:'||a.agent
  AND o.initiation_key='sct:'||x.instruction::text
  AND o.debtor_account_id=a.debtor AND o.creditor_account_id IS NOT DISTINCT FROM a.creditor
  AND o.debtor_identifier=a.from_iban AND o.creditor_identifier=a.to_iban
  AND o.creditor_name=a.payee AND o.amount=x.minor/100.0 AND o.currency=a.currency
  AND x.minor<=a.max_minor AND o.payment_type='immediate' AND o.requested_execution_date IS NULL
  AND o.reference=a.purpose AND o.description=a.purpose AND o.end_to_end_id=replace(x.instruction::text,'-','')
  AND o.standing_order_id IS NULL AND o.sca_proof_id IS NULL
  AND (SELECT sum(t.minor) FROM payments.agent_orders t WHERE t.mandate=a.id)<=a.total_minor;
