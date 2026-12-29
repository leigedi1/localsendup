"""Regression cases only use synthetic values. Run with Python 3 from the project root."""
import runpy
import unittest
from pathlib import Path

checks = runpy.run_path(str(Path(__file__).parents[1] / "scripts" / "check_public_tree.py"))


class BoundaryTests(unittest.TestCase):
    def test_private_artifacts(self):
        for path in (".env.production", "local/.env", "secrets/account", "build/debug.log",
                     "app/build/cache/file", "local/server.patch", "data/settings.json",
                     "support/airhandup/source.txt", "tmp/account-server/server.py"):
            self.assertTrue(checks["path_issue"](path))
        self.assertIsNone(checks["path_issue"]("app/lib/widget/online_panel.dart"))

    def test_sensitive_values(self):
        for data in (b"secret " + b"ghp_" + b"a" * 30, b"relay" + b"Host = 'private.invalid'",
                     b"-----BEGIN " + b"PRIVATE KEY-----", b"C:" + b"/Users" + b"/example/file"):
            self.assertTrue(checks["content_issue"]("snippet", data))
        self.assertIsNone(checks["content_issue"]("README.md", b"https://github.com/leigedi1/localsendup/releases"))

    def test_bridge_boundary(self):
        path = "app/lib/util/native/airhand.dart"
        self.assertTrue(checks["content_issue"](path, b"'internal.invalid'"))
        self.assertTrue(checks["content_issue"](path, b"HttpClient()"))
        self.assertIsNone(checks["content_issue"](path, b"'127.0.0.1'"))
        self.assertIsNone(checks["added_issue"](b"+127.0.0.1"))
        self.assertTrue(checks["added_issue"](b"+" + b".".join([b"1"] * 4)))


if __name__ == '__main__':
    unittest.main()
