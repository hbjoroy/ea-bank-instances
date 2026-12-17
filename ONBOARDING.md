# Shared Bragd onboarding acceptance

The [OIDC stage](https://github.com/hbjoroy/ea-bank-instances/pull/62) adds the callback and sign-in to the shared installation. The [Bragd portal](https://bragd-rtgs.bjoroy.me/onboarding/) uses the public OAuth client staged in [Bragd #6](https://github.com/hbjoroy/ea-bragd-rtgs/issues/6#issuecomment-7804814785). This release exercises the invitation, application, correction and approval workflow. Profile approval reserves identifiers inside Bragd. Participant registration and payment provisioning are a later release.

## Prepare the Bragd namespace

1. Use the verified Bragd ARM64 image and chart from #62 and Heart app 0.4.5 with chart 0.8.5. Both images are pinned to their published manifest digests. Render this parent chart to verify the pins, the HTTPS Heart probes and the exact callback URI.
2. Confirm that the existing Bragd host routes the portal and callback paths to the Bragd service, preserves the incoming host and leaves HTTPS in front of the browser. Coordinate the interactive test window with the Authentik operator. Keep Authentik admission denied until the callback routes to this release.
3. Provision the PostgreSQL database and login role `bragd_onboarding_heart` on the existing server. The dedicated role owns its database and can initialize the Heart schema. Deliver its password in key `password` of `bragd-onboarding-heart-db` in namespace `bragd-rtgs`. The Heart container applies its migrations on startup.
4. Provision `bragd-onboarding-heart-adapter` in the same namespace. Provide one generated high-entropy service token in key `token`. Key `credentials.json` holds the Heart adapter entry below, using the same token. Keep actual credential values in the cluster's authorized secret store.

```json
[
  {
    "id": "bragd-onboarding",
    "token": "<same value as the token key>",
    "namespaces": ["bragd-onboarding"],
    "force_release": false
  }
]
```

5. Confirm the existing `bragd-rtgs-participant-ca` Issuer is ready and its public certificate is available as `tls.crt` in the corresponding Secret. Heart receives its own server certificate for `bragd-onboarding-heart.bragd-rtgs.svc`. Bragd and the definition Job mount only the public CA certificate.

## Sync and test

After the prerequisites and the OIDC sign-in are verified, enable `bragd-rtgs-chart.onboarding.heart.enabled` and `onboardingHeart.enabled` in the reviewed configuration. Perform a full Sync of the existing **bragd-rtgs** Argo CD application. The PostSync Job deploys the immutable profile-review definition. Bragd resolves and verifies that definition before starting cases, so no generated UUID needs to be copied into Git.

Check the running image digests, Ready certificates, HTTPS Heart readiness and PostSync result. Confirm the OIDC route initiates authorization and the callback is handled by the backend. The Authentik operator then enables admission for the designated test identities. Complete the [interactive identity checks](https://github.com/hbjoroy/ea-bragd-rtgs/blob/feat/participant-onboarding/docs/onboarding/authentik.md) and exercise one case through two correction rounds. Verify the existing mTLS and FITS clients can still reach their routes using their own credentials.

If the callback or role tests fail, deny new Authentik access, invalidate affected sessions and pause case intake. If the workflow is already in use, reconcile pending commands and preserve its database while restoring compatible configuration.
