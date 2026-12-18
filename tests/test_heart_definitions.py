"""Check the definition handoff and the PostSync command without cluster access."""
import json
from pathlib import Path
import subprocess
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]


class HeartDefinitionsTest(unittest.TestCase):
    def test_linked_activation(self):
        expected = {
            "participant-profile-review": "bragd-onboarding",
            "participant-activation": "bragd-activation",
            "payment-verification": "bragd-verification",
        }
        template = (ROOT / "templates/onboarding-heart.yaml").read_text()
        definitions = {}
        for name, filename in expected.items():
            definitions[name] = d = json.loads((ROOT / "files" / (filename + ".yaml")).read_text())
            self.assertEqual((d["name"], d["namespace"], d["version"], d["runtime"]),
                             (name, "bragd-onboarding", "1.0.0", "v2"))
            self.assertIn(name + '.yaml: |\n{{ .Files.Get "files/' + filename + '.yaml" | indent 4 }}', template)
        activation = definitions["participant-activation"]["nodes"]
        self.assertEqual(activation["authorize"]["next"], "await-verification")
        self.assertEqual(activation["await-verification"]["scope_metadata_key"], "application_id")
        verification = definitions["payment-verification"]["nodes"]
        self.assertEqual(verification["start"]["next"], "confirm-payments")
        self.assertEqual(verification["confirm-payments"]["scope_metadata_key"], "application_id")

        start = template.index("              for definition in ")
        script = textwrap.dedent(template[start:template.index("          securityContext:", start)])
        mock = 'curl() { for arg in "$@"; do case "$arg" in @/definition/*) echo "$arg";; esac; done; }\n'
        result = subprocess.run(["sh", "-ec", mock + script], capture_output=True, text=True, check=True)
        self.assertEqual(result.stdout.splitlines(), ["@/definition/" + n + ".yaml" for n in expected])
        failed = subprocess.run(["sh", "-ec", 'curl() { return 9; }\n' + script])
        self.assertEqual(failed.returncode, 9)
