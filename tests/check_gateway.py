"""Server-side dry runs against an isolated cluster with the rendered policy installed."""
import argparse
import copy
import json
import subprocess

import yaml

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--context", required=True, help="Disposable Kubernetes context")
parser.add_argument("manifest", help="Rendered fifth-network Helm manifest")
args = parser.parse_args()
with open(args.manifest, encoding="utf-8") as stream:
    gateway, = [doc for doc in yaml.safe_load_all(stream)
                if doc and doc["kind"] == "Certificate" and
                doc["metadata"]["name"] == "fifth-instant-gateway-internal-tls"]


def check(label, allowed, namespace="fifth-network", name=None, **changes):
    cert = copy.deepcopy(gateway)
    cert["metadata"]["namespace"] = namespace
    if name:
        cert["metadata"]["name"] = name
    cert["spec"].update(changes)
    result = subprocess.run(
        ["kubectl", "--context", args.context, "-n", namespace,
         "create", "--dry-run=server", "-f", "-"],
        input=json.dumps(cert), capture_output=True, text=True, check=False,
    )
    if allowed:
        success = result.returncode == 0
    else:
        success = (result.returncode != 0 and "scheme-participant-cas" in result.stderr
                   and "denied request" in result.stderr and "failed to evaluate" not in result.stderr)
    if not success:
        raise SystemExit(f"{label}: unexpected result {result.stdout} {result.stderr}")
    print("PASS", label)


check("chart gateway", True)
check("normalized durations", True, isCA=False, duration="2160h0m0s", renewBefore="720h0m0s")
check("other namespace", False, namespace="default")
check("gateway in bank namespace", False, namespace="minoa-bank")
check("different certificate", False, name="another-gateway")
check("different secret", False, secretName="another-secret")
check("CA", False, isCA=True)
check("different host", False, dnsNames=["other.fifth-network.svc.cluster.local"])
check("extra DNS", False, dnsNames=gateway["spec"]["dnsNames"] + ["example.org"])
check("IP address", False, ipAddresses=["192.0.2.1"])
check("email", False, emailAddresses=["test@example.org"])
check("participant URI", False, uris=["spiffe://bjoroy.me/participant/MINO"])
check("other SAN", False, otherNames=[{"oid": "1.2.3.4", "utf8Value": "other"}])
check("common name", False, commonName="other")
check("subject", False, subject={"organizations": ["Other"]})
check("literal subject", False, literalSubject="CN=other")
check("client auth", False, usages=["digital signature", "client auth"])
check("additional usage", False, usages=gateway["spec"]["usages"] + ["cert sign"])
check("long lifetime", False, duration="8760h")
check("no rotation", False, privateKey=dict(gateway["spec"]["privateKey"], rotationPolicy="Never"))
gateway["spec"] = {"issuerRef": gateway["spec"]["issuerRef"], "isCA": True,
                   "secretName": "participant-ca"}
for ns, participant in (("minoa-bank", "MINO"), ("isdalen", "ISDA"),
                        ("bragd-rtgs", "BRAGD"), ("merchant", "BEERS14")):
    check(ns + " CA", True, namespace=ns, name="participant-ca",
          uris=["spiffe://bjoroy.me/participant/" + participant])
check("wrong participant", False, namespace="minoa-bank", uris=["spiffe://bjoroy.me/participant/ISDA"])
check("unregistered participant", False, namespace="default", uris=["spiffe://bjoroy.me/participant/TEST"])
check("gateway cannot become a participant", False, uris=["spiffe://bjoroy.me/participant/TEST"])
