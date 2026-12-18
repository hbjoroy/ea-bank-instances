# Bragd 0.6.0 onboarding and bank cutover

[Business process and task guide](https://github.com/hbjoroy/ea-bragd-rtgs/blob/master/docs/onboarding/README.md) · [Independent bank connector](https://github.com/hbjoroy/fifth-network/blob/feat/fifth-v1/relay/docs/activation.md)

## Deployment order

1. Run a full Argo CD **Sync** of **fifth-network** at `bcad1aa` or its successor. Wait for Healthy including the internal gateway certificate. This preserves the public tunnel on port 8080 and adds private WSS on 8443. A membership refresh warning can occur before Bragd is updated.
2. Run a full **Sync** of **bragd-rtgs** on the `bragd-rtgs` branch with chart 0.6.0. Include hooks. Wait for Healthy and Succeeded including the `bragd-onboarding-definition` PostSync job. Successful hooks disappear. Existing Authentik settings and credentials stay in place. Bragd applies its migrations and the bridge reuses the existing settlement signer and database credentials.
3. Check that [the membership directory](https://bragd-rtgs.bjoroy.me/api/v1/fifth/directory) returns a JSON list (initially it can be empty) and [the scheme roots](https://bragd-rtgs.bjoroy.me/api/v1/fifth/roots.pem) return PEM. Check the bridge separately. In the `fifth-bragd` container of the Bragd API pod run `python -c 'from urllib.request import urlopen; print(urlopen("http://127.0.0.1:18191/ready",timeout=3).status)'`. Expect 200 for a signed session. The normal API readiness check only verifies database availability.
4. Pause new interbank transfers and reconcile any in flight. Merge [Minoa #66](https://github.com/hbjoroy/ea-bank-instances/pull/66) and [Isdalen #67](https://github.com/hbjoroy/ea-bank-instances/pull/67) during the same cutover. Both bank apps auto-sync. Check both payment-engine deployments including their connectors. Test a small BRG transfer in each direction and reconcile the customer postings and Bragd settlement before resuming traffic.
5. For a new external bank, check the public WebSocket upgrade and signed challenge on `wss://fifth.bjoroy.me/v1/connect`. The internal cutover does not test the Cloudflare route.

## Onboard a new bank

Open the [portal](https://bragd-rtgs.bjoroy.me/onboarding/) and choose **Onboard a bank**. With the demo setting `managerOnboarding` enabled, both portal users and managers can start directly. Managers who start their own application can perform both roles. An invitation is optional. A separate claimant needs identity confirmation.

Follow the task guide through approval, key registration, account provisioning and manager activation. The one-time credit is limited to 0–10,000 demo BRG. Request both directions for a two-way bank. The case stays open until each required direction has settled and the bank representative confirms the local ledger. Existing Minoa and Isdalen identities do not need new applications.

## What Sync creates

- The `bragd-heart-init` job generates the PostgreSQL passwords and a token scoped to the `bragd-onboarding` Heart namespace. Its service account can only get and patch `bragd-onboarding-heart-db` and `bragd-onboarding-heart-adapter`. It validates and reuses existing credentials. Secret values stay inside Kubernetes.
- PostgreSQL 17 runs privately on the 2 GiB Longhorn claim `bragd-heart-data`. Heart 0.4.5 (chart 0.8.5) migrates its own database as the non-superuser owner. The existing Bragd database configuration stays in place. This demo uses a single database instance with no separate backup job.
- The existing `bragd-rtgs-participant-ca` Issuer signs the internal Heart HTTPS certificate. Network policies limit Heart ingress to Bragd and the definition job, and database ingress to Heart. Enforcement depends on the cluster network plugin.
- PostSync installs [profile review](files/bragd-onboarding.yaml), [activation](files/bragd-activation.yaml) and [payment verification](files/bragd-verification.yaml). Repeating Sync reuses each unchanged definition.

## Recovery

For a stalled Sync, inspect the first failing resource in Argo CD. Check the initializer job, Longhorn claim binding, PostgreSQL readiness, certificate status and the definition job in that order. Correct the failed dependency and repeat a full Sync. Keep both Secrets and the data claim together. Regenerating passwords on an existing volume breaks database access.

If the new payment path fails, pause transfers. Record the original IDs and reconcile unsettled work before reverting both bank branches together. Keep Bragd and FIFTH available for recovery. Preserve the database, signing material, membership records and pending Heart tasks. Avoid downgrading the Bragd API against a migrated database without checking migration compatibility.
