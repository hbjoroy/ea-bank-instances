# scheme-trust

The FIFTH scheme's root of trust, deployed by Argo CD (`argocd/scheme-trust.yaml`
on `master`) into the `cert-manager` namespace.

```
scheme root (this chart, ClusterIssuer scheme-root, 10 years)
 └─ participant CA per participant (bank charts, 90 days, same key on renewal)
     └─ service certificates (72 h, renewed daily) and signing certificates (30 days)
```

- Identities are SPIFFE URIs: `spiffe://bjoroy.me/participant/<ID>` for a
  participant CA, `spiffe://bjoroy.me/participant/<ID>/<service>` for a service.
  A participant CA can only vouch for its own participant (checked by
  [fifth-trust](https://github.com/hbjoroy/fifth-trust)).
- trust-manager (`argocd/trust-manager.yaml`) publishes the root as the ConfigMap
  `scheme-roots` (key `roots.pem`) in every namespace.

Needs cert-manager (rocket-cluster-infra) and trust-manager.

## Who may get a participant CA

`values.yaml` holds the participant registry (namespace → participant id). Two
ValidatingAdmissionPolicies enforce it at the Kubernetes API:

- `scheme-participant-cas`: a Certificate issued by `scheme-root` must be in a
  registered namespace, be a CA, and carry exactly
  `spiffe://bjoroy.me/participant/<its ID>`, with no DNS names, IPs or e-mail
  addresses.
- `scheme-root-requests`: only cert-manager itself may create
  CertificateRequests for `scheme-root`, so nobody can hand-craft a CSR.

A participant can therefore only get its own participant CA, and adding a
participant is a reviewed change to this branch. Next step: ea-bank-security
holds the root offline and signs participant CAs from its registry.

## Root rotation

Do not delete `scheme-root-ca`. To rotate: create the new root, publish it in
`bundle.additionalRoots`, wait until every participant has the new bundle,
then reissue participant CAs from the new root, and retire the old root last.
