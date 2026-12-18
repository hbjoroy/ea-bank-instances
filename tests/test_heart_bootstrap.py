"""Exercise the Sync hook without cluster credentials."""
import base64
from pathlib import Path
import runpy
import unittest

hook = runpy.run_path(str(Path(__file__).resolve().parents[1] / "files/bootstrap-heart.py"))
DB, ADAPTER = hook["DATABASE"], hook["ADAPTER"]


class HeartBootstrapTest(unittest.TestCase):
    def setUp(self):
        self.objects = {k: {"metadata": {"resourceVersion": "42"}} for k in (DB, ADAPTER)}
        self.writes = []

    def request(self, name, patch=None):
        obj = self.objects[name]
        if patch:
            self.assertFalse(obj.get("immutable"))
            self.assertEqual(patch["metadata"]["resourceVersion"], obj["metadata"]["resourceVersion"])
            self.assertTrue(patch["immutable"])
            obj.update(patch)
            self.writes.append(name)
        return obj

    def test_repeated_and_interrupted_sync(self):
        for name in (DB, DB, ADAPTER, DB, ADAPTER):
            hook["initialize"](name, self.request)
        self.assertEqual(self.writes, [DB, ADAPTER])
        passwords = self.objects[DB]["data"]
        self.assertNotEqual(passwords["password"], passwords["admin"])
        self.assertEqual(set(self.objects[ADAPTER]["data"]), {"credentials.json", "token"})

    def test_inconsistent_data_fails_without_rotation(self):
        for name in (DB, ADAPTER):
            hook["initialize"](name, self.request)
        for name, key in ((DB, "password"), (ADAPTER, "token")):
            self.objects[name]["data"][key] = base64.b64encode(b"x" * 64).decode()
            with self.assertRaises(ValueError):
                hook["initialize"](name, self.request)
        self.assertEqual(self.writes, [DB, ADAPTER])


if __name__ == "__main__":
    unittest.main()
