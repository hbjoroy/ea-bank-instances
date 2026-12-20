INSERT INTO core.agent_population(bank,instance,opening_minor,entity_type,display_name) VALUES
('ISDA','9085a870-867d-4542-9644-d2296c37709b',1200000,'company','Sim Isdalen Husleige AS'),
('ISDA','d1e62030-7132-45f5-9042-afb380cd16ce',860000,'company','Sim Isdalen Nærbutikk AS'),
('ISDA','a14a8da1-5d37-4f41-a9a9-a2a2214de7b7',1500000,'company','Sim Isdalen Bybuss AS'),
('ISDA','dbc23da6-9a12-4a74-a721-698389c80f56',670000,'company','Sim Isdalen Bilverkstad AS'),
('ISDA','5f41f0e1-e531-4da6-8b6d-f49dc9947019',193000,'person','Lea Testisdalen'),
('ISDA','1706ff8a-6496-453c-8542-f6fae6e58b26',4800000,'company','Sim Isdalen Drift AS'),
('ISDA','0671c789-9fe2-4be3-aa28-3b2e1b548e8a',194930,'person','Ask Testisdalen'),
('ISDA','de98ad70-86d2-4ef5-a2d0-1fc464e804cb',4800000,'company','Sim Isdalen Bygg AS'),
('ISDA','291d30da-9c87-40fd-9ad2-1924ef74a76b',285600,'person','Liv Testisdalen'),
('ISDA','37edc699-97a0-4ed5-bc60-f4d77d02f5d6',6000000,'company','Sim Isdalen Design AS'),
('ISDA','d13b88a8-7afa-4581-b194-c4216cd884b1',43260,'person','Pål Testisdalen'),
('ISDA','a2822556-2e84-434f-befe-eff09431541e',3200000,'company','Sim Isdalen Kafé AS'),
('ISDA','820b0b80-f6cf-4ea0-856b-0ed93aaa7fa2',164320,'person','Ina Testisdalen'),
('ISDA','968e0517-68ef-4cd7-b56c-a2e1230780eb',4100000,'company','Sim Isdalen Reise AS')
ON CONFLICT (bank,instance) DO NOTHING;
INSERT INTO core.agent_partners(bank,instance,purpose,remote_bank,remote_instance,iban,payee) VALUES
('ISDA','d1e62030-7132-45f5-9042-afb380cd16ce','food','MINO','62ff6cff-f6ba-4365-97b3-a335209c86d4','NO6936091000258','Sim Minoa Nærbutikk AS'),
('ISDA','a14a8da1-5d37-4f41-a9a9-a2a2214de7b7','transport','MINO','d0b73e7d-5e7d-4e94-9069-439f748b4329','NO2536091000274','Sim Minoa Bybuss AS'),
('ISDA','dbc23da6-9a12-4a74-a721-698389c80f56','workshop','MINO','9b12786b-adc6-46ca-94c5-d5b555a2b481','NO7836091000290','Sim Minoa Bilverkstad AS')
ON CONFLICT(bank,instance) DO NOTHING;
