# Bragd 0.8.2 onboarding and bank cutover

[Business process and task guide](https://github.com/hbjoroy/ea-bragd-rtgs/blob/master/docs/onboarding/README.md) · [Independent bank connector](https://github.com/hbjoroy/fifth-network/blob/feat/fifth-v1/relay/docs/activation.md)

## Sync Bragd and check signing key registration

For an existing 0.8.0 or 0.8.1 installation, run a full **Sync** of **bragd-rtgs**, including hooks. Wait for **Healthy** and **Succeeded**. The upgrade keeps the same database schema, Heart definitions, Authentik settings and FIFTH configuration.

As the representative, open an approved application awaiting **Register the bank’s signing key**. Check that the form offers a setup file, operator handoff and instructions for existing tools. You can check the form without creating a new key or submitting anything. Existing banks keep their keys. See the [registration guide](https://github.com/hbjoroy/ea-bragd-rtgs/blob/7e11cadae1a618c72d3b7947c5e2fdd2dfc17009/docs/onboarding/README.md#register-the-banks-signing-key).

## Try the process viewer

Reload the [onboarding portal](https://bragd-rtgs.bjoroy.me/onboarding/), open a submitted application and choose **View process**. Open **Case data** on an earlier visit and choose **Result** or **Changes**. Viewer 0.3.1 includes automated results here. Use **Go to latest** to return to the latest step. **Open task** should take the authorized user to the form without claiming the task. Closing the viewer should stop polling. For a completed bank, use the selector to inspect individual payment attempts. Older applications show their original profile review.

[Viewer screenshots and evaluation](https://github.com/hbjoroy/ea-bragd-rtgs/blob/3548809b25739da2266047d05ec1eb9de488c50f/docs/onboarding/README.md) · [Library feedback](https://github.com/hbjoroy/heart-felt/issues/1)

## Deploy Heart-orchestrated onboarding

If the earlier FIFTH cutover is still pending, sync **fifth-network** first and wait for the internal gateway certificate and gateway deployment to be healthy. The next full **bragd-rtgs** Sync includes the Bragd 0.6 changes and SQL migrations. No intermediate 0.6 installation is necessary. Keep new submissions paused until the old Bragd pod has terminated and PostSync has finished.

1. Confirm the Bragd API image digest and chart 0.8.2 are available. Verify the Bragd and Heart databases have a recoverable backup before the application upgrade.
2. Run a full Argo CD **Sync** of **bragd-rtgs** with chart 0.8.2. Include hooks. Wait for both deployments and the worker CA, client and server certificates to become Ready. The `bragd-onboarding-definition` PostSync job publishes all five definitions. The worker-based payment verification definition is published before the new parent. Successful hooks disappear. Wait for Sync completion before opening a new case.
3. Confirm the private Heart Service exposes port 3000 for the scoped adapter and port 3001 for the mutual TLS worker connection. Heart authenticates worker requests as `bragd-onboarding-worker` and grants contract 1 of the six Bragd tasks in `bragd-onboarding`. Only the Bragd API pod can reach the worker listener under the Heart ingress policy. Confirm policy enforcement in the cluster and that Heart remains absent from public ingress.
4. Start a new demo case and follow the task guide. Test a missing settlement direction and then reconcile both qualifying directions against the bank ledger. Check that Heart advances the parent once and Bragd records the verified membership. Resume an existing case on its original definitions to verify the upgrade path.

Cert-manager creates and renews the worker credentials inside the namespace. The Bragd container receives the worker client certificate and key through a read-only mount. Heart's worker listener trusts the dedicated worker client CA, and Bragd trusts the existing participant CA for both Heart service ports. Check certificate readiness and worker authentication after rotation.

## FIFTH connectivity and bank cutover

1. Verify the gateway is on `bcad1aa` or its successor. Cloudflare forwards the public route to port 8080. The cluster uses private WSS on port 8443.
2. Check that both containers in the Bragd API pod are running. The bridge reuses the existing settlement signer and database credentials.
3. Check that [the membership directory](https://bragd-rtgs.bjoroy.me/api/v1/fifth/directory) returns a JSON list (initially it can be empty) and [the scheme roots](https://bragd-rtgs.bjoroy.me/api/v1/fifth/roots.pem) return PEM. Check the bridge separately. In the `fifth-bragd` container of the Bragd API pod run `python -c 'from urllib.request import urlopen; print(urlopen("http://127.0.0.1:18191/ready",timeout=3).status)'`. Expect 200 for a signed session. The normal API readiness check only verifies database availability.
4. Pause new interbank transfers and reconcile any in flight. Merge [Minoa #66](https://github.com/hbjoroy/ea-bank-instances/pull/66) and [Isdalen #67](https://github.com/hbjoroy/ea-bank-instances/pull/67) during the same cutover. Both bank apps auto-sync. Check both payment-engine deployments including their connectors. Test a small BRG transfer in each direction and reconcile the customer postings and Bragd settlement before resuming traffic.
5. For a new external bank, check the public WebSocket upgrade and signed challenge on `wss://fifth.bjoroy.me/v1/connect`. The internal cutover does not test the Cloudflare route.

## Onboard a new bank

Open the [portal](https://bragd-rtgs.bjoroy.me/onboarding/) and choose **Onboard a bank**. With the demo setting `managerOnboarding` enabled, both portal users and managers can start directly. Managers who start their own application can perform both roles. An invitation is optional. A separate claimant needs identity confirmation.

Follow the task guide through approval, key registration, account provisioning and manager activation. After test payments, choose **Check settlements**. Report discrepancies before a manager starts a fresh verification attempt. This preserves the opening credit. The one-time credit is limited to 0–10,000 demo BRG. Request both directions for a two-way bank. The case stays open until each required direction has settled and the bank representative confirms the local ledger. Existing Minoa and Isdalen identities do not need new applications.

## What Sync creates

- The `bragd-heart-init` job generates the PostgreSQL passwords and a token scoped to the `bragd-onboarding` Heart namespace. Its service account can only get and patch `bragd-onboarding-heart-db` and `bragd-onboarding-heart-adapter`. It validates and reuses existing credentials. Secret values stay inside Kubernetes.
- PostgreSQL 17 runs privately on the 2 GiB Longhorn claim `bragd-heart-data`. Heart 0.4.5 (chart 0.8.5) migrates its own database as the non-superuser owner. The existing Bragd database configuration stays in place. This demo uses a single database instance with no separate backup job.
- The existing `bragd-rtgs-participant-ca` Issuer signs both Heart HTTPS server certificates. A private worker CA signs the Bragd worker client certificate. Network policies limit Heart API ingress to Bragd and the definition job, Heart worker ingress to Bragd, and database ingress to Heart. Enforcement depends on the cluster network plugin.
- PostSync installs [profile review](files/bragd-onboarding.yaml), [activation](files/bragd-activation.yaml), [payment verification 1.0.0](files/bragd-verification.yaml), [payment verification 2.0.0](files/bragd-payment-check.yaml) and [participant onboarding](files/bragd-participant.yaml). Repeating Sync reuses each unchanged definition.

## Recovery

For a stalled workflow, use its application ID to find `onboarding_applications.heart_instance_id` and the current `verification_id`. Check the matching `onboarding_verifications.child_id`, then inspect Heart history and external jobs in the private API. The adapter releases a waiting task only for the recorded child and ledger decision. Check worker certificate readiness and grant configuration if jobs are unclaimed. Reconcile the accepted effect and its `onboarding_job_receipts` record before any manual recovery. Do not delete a task receipt, replay an opening credit, or mark a failed process verified.

The API records enrollment, authorization and ledger decisions under the acting user's grant when the portal accepts them. A later sign-out or revocation prevents new decisions. It does not undo accepted actions. Suspend an active participant separately if payment access should stop.

For a stalled Sync, inspect the first failing resource in Argo CD. Check the initializer job, Longhorn claim binding, PostgreSQL readiness, certificate status and the definition job in that order. Correct the failed dependency and repeat a full Sync. Keep both Secrets and the data claim together. Regenerating passwords on an existing volume breaks database access.

To suspend new worker-based cases, stop submissions at the portal before syncing with `onboardingHeart.runtimeV2.externalJobs.newWorkEnabled` set to `false`. The hook skips the two worker-based definitions while admission is off. Retain the Bragd 0.8.2 image, both Heart ports, credentials, grants and definitions so accepted jobs can finish. This gate also blocks starts into the worker-based payment child, so check for parent cases that still need to start or retry payment verification before draining. Restore admission when ready to resume starts.

If the new payment path fails, pause transfers. Record the original IDs and reconcile unsettled work before reverting both bank branches together. Keep Bragd and FIFTH available for recovery. Preserve the database, signing material, membership records and pending Heart tasks. Avoid downgrading the Bragd API against a migrated database without checking migration compatibility.
