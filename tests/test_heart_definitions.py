"""Check the definition handoff and the PostSync command without cluster access."""
import json
import os
from pathlib import Path
import subprocess
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]

LEGACY = {
    "participant-profile-review": ("bragd-onboarding", "participant-profile-review", "1.0.0"),
    "participant-activation": ("bragd-activation", "participant-activation", "1.0.0"),
    "payment-verification": ("bragd-verification", "payment-verification", "1.0.0"),
}
WORKER = {
    "payment-verification-v2": ("bragd-payment-check", "payment-verification", "2.0.0"),
    "participant-onboarding": ("bragd-participant", "participant-onboarding", "1.0.0"),
}


class HeartDefinitionsTest(unittest.TestCase):
    def test_linked_activation(self):
        template = (ROOT / "templates/onboarding-heart.yaml").read_text()
        definitions = {}
        for key, (filename, name, version) in (LEGACY | WORKER).items():
            definitions[key] = d = json.loads((ROOT / "files" / (filename + ".yaml")).read_text())
            self.assertEqual((d["name"], d["namespace"], d["version"], d["runtime"]),
                             (name, "bragd-onboarding", version, "v2"))
            self.assertIn(key + '.yaml: |\n{{ .Files.Get "files/' + filename + '.yaml" | indent 4 }}', template)
        activation = definitions["participant-activation"]["nodes"]
        self.assertEqual(activation["authorize"]["next"], "await-verification")
        self.assertEqual(activation["await-verification"]["scope_metadata_key"], "application_id")
        verification = definitions["payment-verification"]["nodes"]
        self.assertEqual(verification["start"]["next"], "confirm-payments")
        self.assertEqual(verification["confirm-payments"]["scope_metadata_key"], "application_id")

    def test_worker_grants_and_wait_role(self):
        import re
        definitions = [json.loads((ROOT / "files" / (file + ".yaml")).read_text())
                       for file, _, _ in WORKER.values()]
        required = {node["task_type"] for definition in definitions
                    for node in definition["nodes"].values() if node["type"] == "external-task"}
        template = (ROOT / "templates/heart-worker.yaml").read_text()
        grants = set(re.findall(r'"(bragd-[a-z-]+)"', next(line for line in template.splitlines()
                     if 'range list' in line)))
        self.assertEqual(required, grants)
        self.assertEqual(len(grants), 6)
        parent = next(d["nodes"] for d in definitions if d["name"] == "participant-onboarding")
        self.assertEqual(parent["await-verification"]["candidate_role"], "bragd-verification-adapter")
        self.assertEqual(parent["resolve-exception"]["next"], "start-verification")
        self.assertEqual(parent["verification-result"]["default"], "resolve-exception")

    def test_publish_order_and_drain(self):
        template = (ROOT / "templates/onboarding-heart.yaml").read_text()
        start = template.index("              set -- participant-profile-review")
        script = textwrap.dedent(template[start:template.index("          securityContext:", start)])
        mock = 'curl() { for arg in "$@"; do case "$arg" in @/definition/*) echo "$arg";; esac; done; }\n'
        for admission, expected in (("true", LEGACY | WORKER), ("false", LEGACY)):
            with self.subTest(admission=admission):
                env = dict(os.environ, PUBLISH_WORKER_DEFINITIONS=admission)
                result = subprocess.run(["sh", "-ec", mock + script], capture_output=True,
                                        text=True, check=True, env=env)
                self.assertEqual(result.stdout.splitlines(), ["@/definition/" + n + ".yaml" for n in expected])
        failed = subprocess.run(["sh", "-ec", 'curl() { return 9; }\n' + script],
                                env=dict(os.environ, PUBLISH_WORKER_DEFINITIONS="true"))
        self.assertEqual(failed.returncode, 9)
