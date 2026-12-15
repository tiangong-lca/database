"""Regression checks for the frozen scanner and export database fixtures."""

from pathlib import Path
import subprocess
import tempfile
import tomllib
import unittest

from verify_upgrade_prefix import ROOT, SEARCH, source_bytes, verify_prefix


class UpgradePrefixTests(unittest.TestCase):
    def test_frozen_versions(self) -> None:
        for base, version in (
            ("03939b8880f983d494406f0e10b213081b9f900a", "20261011151720"),
            ("f7c0b829dcf41b7b80b903f91fe13773ac2119df", "20261014081710"),
        ):
            with self.subTest(version=version), tempfile.TemporaryDirectory() as folder:
                target = Path(folder)
                path = "supabase/migrations/" + SEARCH
                current = (ROOT / path).read_bytes()
                expected = subprocess.check_output(["git", "show", f"{base}:{path}"], cwd=ROOT)
                verify_prefix(base, version, target)
                self.assertEqual((target / path).read_bytes(), expected)
                self.assertEqual((ROOT / path).read_bytes(), current)
                self.assertEqual((target / "supabase/config.toml").read_bytes(),
                                 (ROOT / "supabase/config.toml").read_bytes())
                config = tomllib.loads((target / "supabase/config.toml").read_text())
                templates = config["auth"]["email"]["template"]
                self.assertIn("recovery", templates)
                for item in templates.values():
                    content = Path(item["content_path"])
                    self.assertFalse(content.is_absolute())
                    self.assertNotIn("..", content.parts)
                    self.assertEqual((target / content).read_bytes(), (ROOT / content).read_bytes())
                self.assertFalse((target / "supabase/seed.sql").exists())
                self.assertFalse((target / "supabase/.temp").exists())
                self.assertEqual(source_bytes(SEARCH, expected, expected), expected)
                for name, candidate, old in [
                    (SEARCH, current + b" ", expected),
                    (SEARCH, current, expected + b" "),
                    ("other.sql", current, expected),
                ]:
                    with self.assertRaisesRegex(ValueError, "Unexpected change"):
                        source_bytes(name, candidate, old)
                with self.assertRaisesRegex(ValueError, "empty upgrade directory"):
                    verify_prefix(base, version, target)
                with self.assertRaisesRegex(ValueError, "inventory or version mismatch"):
                    verify_prefix(base, "20260701000000")


if __name__ == "__main__":
    unittest.main()
