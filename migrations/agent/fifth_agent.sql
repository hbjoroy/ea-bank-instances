-- The connector owns the wire UETR. Never invent one in Core. Retain the
-- payment UUID (the authenticated connector's stable reference) instead.
ALTER TABLE payments.agent_inst ADD COLUMN IF NOT EXISTS fifth_payment_id uuid;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='payments.agent_inst'::regclass
                 AND conname='agent_inst_one_transport') THEN
    ALTER TABLE payments.agent_inst ADD CONSTRAINT agent_inst_one_transport CHECK (
      (fifth_payment_id IS NULL AND uetr IS NOT NULL) OR
      (fifth_payment_id IS NOT NULL AND fifth_payment_id=payment AND uetr IS NULL
       AND message_id=replace(payment::text,'-','')));
  END IF;
END $$;
ALTER TABLE payments.agent_inst ALTER COLUMN uetr DROP NOT NULL;
