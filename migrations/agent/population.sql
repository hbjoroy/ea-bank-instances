INSERT INTO core.agent_population(bank,instance,opening_minor,entity_type,display_name) VALUES
('MINO','e10459d8-679b-4958-abf5-0add8a30b3f8',1200000,'company','Sim Minoa Husleige AS'),
('MINO','62ff6cff-f6ba-4365-97b3-a335209c86d4',860000,'company','Sim Minoa Nærbutikk AS'),
('MINO','d0b73e7d-5e7d-4e94-9069-439f748b4329',1500000,'company','Sim Minoa Bybuss AS'),
('MINO','9b12786b-adc6-46ca-94c5-d5b555a2b481',670000,'company','Sim Minoa Bilverkstad AS'),
('MINO','c7c9eca2-1206-4f15-90b6-90b73b0bcdc0',183350,'person','Ida Testminoa'),
('MINO','789d4ed4-320e-435e-b9c6-0a69b06d7be2',4800000,'company','Sim Minoa Drift AS'),
('MINO','8ef4e3c8-437a-4568-86e6-7847aaa3bb22',185280,'person','Ola Testminoa'),
('MINO','277e0c44-369d-4332-a081-c91287f59548',4800000,'company','Sim Minoa Bygg AS'),
('MINO','9ddc7c41-a863-432b-a7f5-a18d9d9c982e',271600,'person','Ane Testminoa'),
('MINO','a451ec55-afbb-40e3-945e-c49006fe0001',6000000,'company','Sim Minoa Design AS'),
('MINO','19ea20da-f30f-4be1-b176-8c9f91fc00ed',41160,'person','Kim Testminoa'),
('MINO','a778bdf5-aff8-4022-9c53-92375cbca06e',3200000,'company','Sim Minoa Kafé AS'),
('MINO','3b8dd60f-ac8a-49e2-b995-03ffe963a9e0',156420,'person','Siv Testminoa'),
('MINO','3876e604-c5b7-469c-b61d-3d402385b0ad',4100000,'company','Sim Minoa Reise AS')
ON CONFLICT (bank,instance) DO NOTHING;
INSERT INTO core.agent_partners(bank,instance,purpose,remote_bank,remote_instance,iban,payee) VALUES
('MINO','62ff6cff-f6ba-4365-97b3-a335209c86d4','food','ISDA','d1e62030-7132-45f5-9042-afb380cd16ce','NO0932881100133','Sim Isdalen Nærbutikk AS'),
('MINO','d0b73e7d-5e7d-4e94-9069-439f748b4329','transport','ISDA','a14a8da1-5d37-4f41-a9a9-a2a2214de7b7','NO3432881100168','Sim Isdalen Bybuss AS'),
('MINO','9b12786b-adc6-46ca-94c5-d5b555a2b481','workshop','ISDA','dbc23da6-9a12-4a74-a721-698389c80f56','NO8732881100184','Sim Isdalen Bilverkstad AS')
ON CONFLICT(bank,instance) DO NOTHING;
