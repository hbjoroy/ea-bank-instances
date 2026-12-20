import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "stage-bank-bruk.py"


class BankBruk(unittest.TestCase):
    def test_local_grants_and_explicit_population(self):
        for bank, permitted, excluded in [
            ("minoa-bank", "bics_mino", "bics_isda"),
            ("isdalen", "bics_isda", "bics_mino"),
        ]:
            with self.subTest(bank=bank), tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / bank
                subprocess.run([sys.executable, SCRIPT, bank, path], check=True)
                migrations = path / "migrations/agent"
                self.assertEqual({p.name for p in migrations.iterdir()},
                                 {"agent-v1.sql", "fifth_agent.sql", "agent-bics.sql", "bics-worker.sql"})
                migrate = (path / "templates/bank-bruk-migrate.yaml").read_text(encoding="utf-8")
                self.assertIn("-f /migrations/agent-v1.sql -f /migrations/fifth_agent.sql -f /migrations/population.sql", migrate)
                grants = (migrations / "bics-worker.sql").read_text(encoding="utf-8")
                self.assertIn(" TO " + permitted + ";", grants)
                self.assertNotIn(excluded, grants)
                self.assertNotIn("__BICS_WORKER_ROLE__", grants)
                jobs = (path / "templates/bank-bruk.yaml").read_text(encoding="utf-8")
                self.assertIn("http://channel-gateway", jobs)
                self.assertIn("concurrencyPolicy: Forbid", jobs)

    def test_no_overwrite_and_no_arbitrary_roles(self):
        with tempfile.TemporaryDirectory() as tmp:
            for bank, path in [("minoa-bank", tmp), ("other", Path(tmp) / "new")]:
                result = subprocess.run([sys.executable, SCRIPT, bank, path], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
