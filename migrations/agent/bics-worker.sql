-- A dedicated receiver uses only the bank file, booking and acknowledgement APIs.
-- No rights on customer identities, mandates, grants, or the counterparty bank.
GRANT USAGE ON SCHEMA core,payments TO bics_isda;
GRANT SELECT ON core.account_identifiers,core.arrangements,core.ledger_accounts,
  core.transactions,core.postings,core.reservations,core.agent_bics_senders,
  core.sim_customers,payments.agent_mandates,payments.agent_orders,
  payments.payment_orders,payments.bics_outbox,payments.bics_encoding_failure,
  payments.bics_file,payments.bics_result_lines,payments.bics_result_receipts TO bics_isda;
GRANT USAGE ON SEQUENCE payments.bics_file_number TO bics_isda;
GRANT INSERT ON core.transactions,core.postings,core.ledger_accounts,payments.payment_orders,
  payments.bics_file,payments.bics_encoding_failure,payments.bics_result_lines,
  payments.bics_result_receipts TO bics_isda;
GRANT UPDATE (state) ON payments.bics_outbox TO bics_isda;
GRANT UPDATE (state,tries,next_attempt_at,talk_attempts) ON payments.bics_file TO bics_isda;
GRANT UPDATE (status,rejection_reason,updated_at) ON payments.payment_orders TO bics_isda;
GRANT UPDATE (status,settled_at,release_posting_id) ON core.reservations TO bics_isda;
GRANT UPDATE (agent_payment_id,agent_bics_purpose,description) ON core.transactions TO bics_isda;
-- PostgreSQL requires lock permissions for the receiver's identity resolution.
GRANT UPDATE (id) ON core.arrangements,core.ledger_accounts TO bics_isda;
GRANT MAINTAIN ON core.account_identifiers TO bics_isda;
-- Read-only access for the certified deposit opening guard on journal inserts.
GRANT SELECT ON core.deposit_openings TO bics_isda;
GRANT SELECT (transaction_id) ON core.deposit_opening_transactions TO bics_isda;
-- The bank's existing interest and account-closing guards run with the caller's rights.
GRANT SELECT ON core.savings_interest_closures,core.savings_interest_enrolments,
    core.interest_arrangement_versions,core.interest_definition_versions,
    core.savings_interest_days,core.savings_settlement_counterparties TO bics_isda;
-- The bank's current/savings classifier annotates its new legs.
GRANT UPDATE (savings_movement_role) ON core.postings TO bics_isda;
DO $$
BEGIN
    IF to_regclass('core.opening_capital_receipts') IS NOT NULL THEN
        GRANT SELECT (transaction_id) ON core.opening_capital_receipts TO bics_isda;
    END IF;
END;
$$;
GRANT SELECT ON core.proved_deposit_principals TO bics_isda;
GRANT SELECT ON payments.simulation_batch_plan TO bics_isda;
