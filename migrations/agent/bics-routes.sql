-- Newly enrolled synthetic BRG population only. No user-selected recipients.
INSERT INTO core.agent_bics_routes(bank,principal,beneficiary,purpose,remote_instance,iban,payee) VALUES
    ('MINO','8c74e6c8-5f98-4474-a643-2cfe0bce3239','ae49ad56-0865-4653-8ac9-5679f87943db','salary','5f41f0e1-e531-4da6-8b6d-f49dc9947019','NO3132881100222','Lea Testisdalen'),
    ('MINO','ae49ad56-0865-4653-8ac9-5679f87943db','4c08331d-497a-44f3-8953-b50516f19305','rent','9085a870-867d-4542-9644-d2296c37709b','NO5332881100117','Sim Isdalen Husleige AS'),
    ('MINO','04cf1616-e941-4cbd-9042-4c67ca4ac44d','a398e967-a19e-445f-bc81-35df92aa6a1b','salary','0671c789-9fe2-4be3-aa28-3b2e1b548e8a','NO3432881100265','Ask Testisdalen'),
    ('MINO','a398e967-a19e-445f-bc81-35df92aa6a1b','4c08331d-497a-44f3-8953-b50516f19305','rent','9085a870-867d-4542-9644-d2296c37709b','NO5332881100117','Sim Isdalen Husleige AS'),
    ('MINO','852a1213-5ee2-46f7-88e4-7aaf73058b51','83dde82b-05d6-4bb4-81d5-bfd3a5c50d6c','salary','291d30da-9c87-40fd-9ad2-1924ef74a76b','NO5332881100311','Liv Testisdalen'),
    ('MINO','83dde82b-05d6-4bb4-81d5-bfd3a5c50d6c','4c08331d-497a-44f3-8953-b50516f19305','rent','9085a870-867d-4542-9644-d2296c37709b','NO5332881100117','Sim Isdalen Husleige AS'),
    ('MINO','82652abb-5dd9-4c3d-beb1-b079ca78cfd1','d3062b4f-c44d-4853-b8f7-a23f6cabe161','salary','d13b88a8-7afa-4581-b194-c4216cd884b1','NO3432881100362','Pål Testisdalen'),
    ('MINO','d3062b4f-c44d-4853-b8f7-a23f6cabe161','4c08331d-497a-44f3-8953-b50516f19305','rent','9085a870-867d-4542-9644-d2296c37709b','NO5332881100117','Sim Isdalen Husleige AS'),
    ('MINO','57423394-aef6-496a-8a98-06a9d613a421','bf717473-c6dc-4650-a329-c4651a981c83','salary','820b0b80-f6cf-4ea0-856b-0ed93aaa7fa2','NO7532881100400','Ina Testisdalen'),
    ('MINO','bf717473-c6dc-4650-a329-c4651a981c83','4c08331d-497a-44f3-8953-b50516f19305','rent','9085a870-867d-4542-9644-d2296c37709b','NO5332881100117','Sim Isdalen Husleige AS')
ON CONFLICT DO NOTHING;
INSERT INTO core.agent_bics_senders(bank,sender_bban,recipient,purpose) VALUES
    ('MINO','32881100206','ae49ad56-0865-4653-8ac9-5679f87943db','salary'),
    ('MINO','32881100222','4c08331d-497a-44f3-8953-b50516f19305','rent'),
    ('MINO','32881100249','a398e967-a19e-445f-bc81-35df92aa6a1b','salary'),
    ('MINO','32881100265','4c08331d-497a-44f3-8953-b50516f19305','rent'),
    ('MINO','32881100281','83dde82b-05d6-4bb4-81d5-bfd3a5c50d6c','salary'),
    ('MINO','32881100311','4c08331d-497a-44f3-8953-b50516f19305','rent'),
    ('MINO','32881100346','d3062b4f-c44d-4853-b8f7-a23f6cabe161','salary'),
    ('MINO','32881100362','4c08331d-497a-44f3-8953-b50516f19305','rent'),
    ('MINO','32881100389','bf717473-c6dc-4650-a329-c4651a981c83','salary'),
    ('MINO','32881100400','4c08331d-497a-44f3-8953-b50516f19305','rent')
ON CONFLICT DO NOTHING;
