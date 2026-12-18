"""Initialize only the two empty Heart Secrets declared in this release."""
import base64
import json
from pathlib import Path
import secrets
import ssl
import urllib.request

ACCOUNT = Path("/var/run/secrets/kubernetes.io/serviceaccount")
DATABASE = "bragd-onboarding-heart-db"
ADAPTER = "bragd-onboarding-heart-adapter"


def credentials(token):
    return [{"id": "bragd-onboarding", "token": token,
             "namespaces": ["bragd-onboarding"], "force_release": False}]


def initialize(name, request):
    current = request(name)
    data = current.get("data") or {}
    if data:
        # Never rotate a credential under running workloads. Reject malformed
        # or partially provisioned data without including it in the logs.
        if name == DATABASE:
            for key in ("password", "admin"):
                password = base64.b64decode(data[key], validate=True)
                if len(password) != 64 or any(c not in b"0123456789abcdef" for c in password):
                    raise ValueError("invalid database credential")
        else:
            token = base64.b64decode(data["token"], validate=True).decode("ascii")
            if len(token) < 32 or json.loads(base64.b64decode(data["credentials.json"])) != credentials(token):
                raise ValueError("adapter configuration mismatch")
        return
    if current.get("immutable"):
        raise ValueError("immutable secret is empty")
    if name == DATABASE:
        values = {"admin": secrets.token_hex(32), "password": secrets.token_hex(32)}
    else:
        token = secrets.token_hex(32)
        values = {"token": token, "credentials.json": json.dumps(credentials(token))}
    patch = {
        "metadata": {"resourceVersion": current["metadata"]["resourceVersion"]},
        "data": {key: base64.b64encode(value.encode()).decode() for key, value in values.items()},
        "immutable": True,
    }
    request(name, patch)


def main():
    namespace = (ACCOUNT / "namespace").read_text().strip()
    auth = (ACCOUNT / "token").read_text().strip()
    context = ssl.create_default_context(cafile=str(ACCOUNT / "ca.crt"))
    api = f"https://kubernetes.default.svc/api/v1/namespaces/{namespace}/secrets/"

    def request(name, patch=None):
        req = urllib.request.Request(api + name,
            method="PATCH" if patch else "GET",
            data=json.dumps(patch).encode() if patch else None,
            headers={"Authorization": "Bearer " + auth,
                     "Content-Type": "application/merge-patch+json"})
        with urllib.request.urlopen(req, context=context, timeout=10) as response:
            return json.load(response)

    for name in (DATABASE, ADAPTER):
        try:
            initialize(name, request)
        except Exception as exc:
            raise SystemExit(f"Unable to initialize {name} ({type(exc).__name__})") from None
    print("Heart credentials are ready.")


if __name__ == "__main__":
    main()
