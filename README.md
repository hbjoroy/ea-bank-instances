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
  [fifth-trust](https://github.com/hbjoroy/fifth-network/tree/master/crates/fifth-trust)).
- trust-manager (`argocd/trust-manager.yaml`) publishes the root as the ConfigMap
  `scheme-roots` (key `roots.pem`) in every namespace.

Needs cert-manager (rocket-cluster-infra) and trust-manager.

## Known gap

Any namespace that may create cert-manager `Certificate`s could request a
participant CA from `scheme-root`. Today only Argo CD and cluster admins create
them. The fix is cert-manager approver-policy (only a participant's own
namespace may get its participant CA), and later ea-bank-security holding the
root offline and signing participant CAs for registered participants only.

## Root rotation

Do not delete `scheme-root-ca`. To rotate: create the new root, publish it in
`bundle.additionalRoots`, wait until every participant has the new bundle,
then reissue participant CAs from the new root, and retire the old root last.
