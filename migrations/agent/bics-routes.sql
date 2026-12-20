-- Newly enrolled synthetic BRG population only. No user-selected recipients.
INSERT INTO core.agent_bics_routes(bank,principal,beneficiary,purpose,remote_instance,iban,payee) VALUES
    ('ISDA','68077f5f-6d29-4cf1-a03c-d49531e7be41','c58e8eed-dc22-41c1-bb46-38ada57a48e4','salary','c7c9eca2-1206-4f15-90b6-90b73b0bcdc0','NO1636091000339','Ida Testminoa'),
    ('ISDA','c58e8eed-dc22-41c1-bb46-38ada57a48e4','1a9e63b0-9958-4488-9216-b51397512b09','rent','e10459d8-679b-4958-abf5-0add8a30b3f8','NO4436091000223','Sim Minoa Husleige AS'),
    ('ISDA','225ad307-2587-4e4f-ba7b-6e9a0209c041','8b05ce63-26c5-4f85-a5d6-b3af6b3ed5ef','salary','8ef4e3c8-437a-4568-86e6-7847aaa3bb22','NO2536091000371','Ola Testminoa'),
    ('ISDA','8b05ce63-26c5-4f85-a5d6-b3af6b3ed5ef','1a9e63b0-9958-4488-9216-b51397512b09','rent','e10459d8-679b-4958-abf5-0add8a30b3f8','NO4436091000223','Sim Minoa Husleige AS'),
    ('ISDA','5794d853-e6cc-4aaa-a982-0ee62624a588','f1dbca62-3e3f-4446-a412-6097bb579b83','salary','9ddc7c41-a863-432b-a7f5-a18d9d9c982e','NO1636091000436','Ane Testminoa'),
    ('ISDA','f1dbca62-3e3f-4446-a412-6097bb579b83','1a9e63b0-9958-4488-9216-b51397512b09','rent','e10459d8-679b-4958-abf5-0add8a30b3f8','NO4436091000223','Sim Minoa Husleige AS'),
    ('ISDA','42738bd2-0676-4a69-a683-e0a1580b9d39','ca1f15ca-dcc8-4201-834c-34e91d340842','salary','19ea20da-f30f-4be1-b176-8c9f91fc00ed','NO1936091000479','Kim Testminoa'),
    ('ISDA','ca1f15ca-dcc8-4201-834c-34e91d340842','1a9e63b0-9958-4488-9216-b51397512b09','rent','e10459d8-679b-4958-abf5-0add8a30b3f8','NO4436091000223','Sim Minoa Husleige AS'),
    ('ISDA','71348015-34c7-40ac-bd03-df3e90334e2c','06fd6f0c-d25e-463c-8d3b-abac410978d9','salary','3b8dd60f-ac8a-49e2-b995-03ffe963a9e0','NO6036091000517','Siv Testminoa'),
    ('ISDA','06fd6f0c-d25e-463c-8d3b-abac410978d9','1a9e63b0-9958-4488-9216-b51397512b09','rent','e10459d8-679b-4958-abf5-0add8a30b3f8','NO4436091000223','Sim Minoa Husleige AS')
ON CONFLICT DO NOTHING;
INSERT INTO core.agent_bics_senders(bank,sender_bban,recipient,purpose) VALUES
    ('ISDA','36091000312','c58e8eed-dc22-41c1-bb46-38ada57a48e4','salary'),
    ('ISDA','36091000339','1a9e63b0-9958-4488-9216-b51397512b09','rent'),
    ('ISDA','36091000355','8b05ce63-26c5-4f85-a5d6-b3af6b3ed5ef','salary'),
    ('ISDA','36091000371','1a9e63b0-9958-4488-9216-b51397512b09','rent'),
    ('ISDA','36091000401','f1dbca62-3e3f-4446-a412-6097bb579b83','salary'),
    ('ISDA','36091000436','1a9e63b0-9958-4488-9216-b51397512b09','rent'),
    ('ISDA','36091000452','ca1f15ca-dcc8-4201-834c-34e91d340842','salary'),
    ('ISDA','36091000479','1a9e63b0-9958-4488-9216-b51397512b09','rent'),
    ('ISDA','36091000495','06fd6f0c-d25e-463c-8d3b-abac410978d9','salary'),
    ('ISDA','36091000517','1a9e63b0-9958-4488-9216-b51397512b09','rent')
ON CONFLICT DO NOTHING;
