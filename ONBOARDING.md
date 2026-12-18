# Onboard a bank in Bragd

## Deploy once

In Argo CD open **bragd-rtgs** and run a **full Sync** of the `bragd-rtgs` branch. Leave all resources selected so the hooks run. Wait for **Succeeded** and **Healthy**, including the `bragd-onboarding-definition` PostSync job. Successful hooks disappear from the resource tree. Bragd 0.5.3 uses the existing Authentik public client, callback and session refresh. No extra sign-in configuration, manual SQL or token exchange is required.

## Use one manager account

1. Open the [portal](https://bragd-rtgs.bjoroy.me/onboarding/) and check for **Signed in as Participant Manager**.
2. Select **Onboard a bank myself**, enter **New bank name** and choose **Start application**. If you already made a code, use **Have a code? Claim an invitation** instead. An unused, unexpired code from that same manager works. A previously rejected claim did not consume it.
3. Fill in the contacts, participant ID, BIC8, sort codes, test window and requested services. Select **Save draft**, then **Submit saved application**.
4. When Heart offers the review, select **Claim task** and **Approve profile**. If you request changes, complete the correction and resubmit the saved profile for a new review.
5. Check that the profile is approved and the identifiers are reserved. Payment activation, funding and live routing remain separate.

This demo enables `bragd-rtgs-chart.onboarding.managerOnboarding`. Only a current manager working on their own self-granted application can do both jobs. If someone else claims the invitation, the usual confirmation and independent review rules apply.

## What Sync creates

- The `bragd-heart-init` job generates the PostgreSQL passwords and a token scoped to the `bragd-onboarding` Heart namespace. Its service account can only get and patch `bragd-onboarding-heart-db` and `bragd-onboarding-heart-adapter`. It validates and reuses existing credentials. Secret values stay inside Kubernetes.
- PostgreSQL 17 runs privately on the 2 GiB Longhorn claim `bragd-heart-data`. Heart 0.4.5 (chart 0.8.5) migrates its own database as the non-superuser owner. The existing Bragd database configuration stays in place. This demo uses a single database instance with no separate backup job.
- The existing `bragd-rtgs-participant-ca` Issuer signs the internal Heart HTTPS certificate. Network policies limit Heart ingress to Bragd and the definition job, and database ingress to Heart. Enforcement depends on the cluster network plugin.
- PostSync installs [the profile review workflow](files/bragd-onboarding.yaml). Repeating Sync with the same definition reuses it.

## Recovery

For a stalled Sync, inspect the first failing resource in Argo CD. Check the initializer job, Longhorn claim binding, PostgreSQL readiness, certificate status and the definition job in that order. Correct the failed dependency and repeat a full Sync. Keep both Secrets and the data claim together. Regenerating passwords on an existing volume breaks database access.

To end self-review, turn off `managerOnboarding` after closing any affected cases. For a full rollback, pause submissions, preserve the database and Secrets, reconcile pending Heart work, then restore the previous Bragd 0.5.2 configuration from `26d6ed0` without pruning. Workflows need Heart to resume.
