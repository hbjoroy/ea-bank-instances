# Bankbruk i Minoa og Isdalen

Denne malen samlar dei felles filene frå [Minoa](https://github.com/hbjoroy/ea-bank-instances/tree/8708a65) og [Isdalen](https://github.com/hbjoroy/ea-bank-instances/tree/9b438d7). Han er av som standard. Argo CD les framleis bankgreinene. Ei endring på master startar ingen jobbar.

## Klargjering

Køyr frå rota av dette repoet med Python 3.9 eller nyare. Vel ei ny mappe utanfor arbeidskopien for kvar bank.

```powershell
python scripts/stage-bank-bruk.py minoa-bank ../review-minoa
python scripts/stage-bank-bruk.py isdalen ../review-isdalen
```

Samanlikn dei fem filene med rett bankgrein før utrulling. Skriptet skriv ut tre migreringar og to Helm-malar. Det vel mottakarrolle frå banknamnet. Migreringane kjem frå [bank-core](https://github.com/hbjoroy/bank-core/tree/3e5897a4cc/migrations) med kontroll av signerte opplysningar ved forfall. Tilgangane for oppgjersarbeidaren krev PostgreSQL 17 eller nyare.

| Bankgrein | Bank-ID | BICS-rolle | Køyretid i Oslo |
| --- | --- | --- | --- |
| `minoa-bank` | MINO | `bics_mino` | Minutt 17 og 47 |
| `isdalen` | ISDA | `bics_isda` | Minutt 22 og 52 |

## Det som høyrer til den enkelte banken

* Behald `migrations/agent/population.sql` og `bics-routes.sql` i den aktuelle bankgreina. Dei bind kundar, startbeløp og godkjende mottakarar til banken. Migreringsjobben køyrer dei i same transaksjon som skjema og tilgangar.
* Bruk ein versjon av `bjoroy-bank` med `agentSimulation`, som `0.13.9-sim.1` i testbankane. Set `enabled`, URL til kunderegisteret og produkt-ID i `bjoroy-bank.agentSimulation`. Kontroller `paymentEngine.bankId` mot tabellen og bruk banken sine eigne databaseinnstillingar og løyndomar.
* Behald `bankBruk.imageTag` med verifisert digest og `bankBruk.schedule` i kvar bankgrein. Ved nytt oppsett står `bankBruk.suspend` på `true` til fullmakter, oppgjersruter og den separate minnedisken er kontrollerte. Ikkje kopier `population.state` mellom bankane.
* Agenten sender gjennom channel-gateway. Rekningar og løn mellom bankane går via BICS i BRG. Direktekjøp mellom bankane går via INST. Mottak og oppgjer krev [FITS](https://github.com/hbjoroy/fits/tree/main/services/nics-netto/deploy/brg) og Bragd. Sjå [driftsrettleiinga](https://github.com/hbjoroy/bank-bruk-simulator/blob/master/deploy/DRIFT.md) for rolleskilje, oppfølging av opne ordrar og fornying av fullmakter.
