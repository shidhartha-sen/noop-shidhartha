"""The bundled exercise catalog is one file shipped twice: both copies must stay byte-identical."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class ExerciseCatalogTest(unittest.TestCase):
    def test_both_platforms_ship_the_same_bytes(self):
        apple = (ROOT / "Strand" / "Resources" / "ExerciseCatalog.json").read_bytes()
        android = (ROOT / "android" / "app" / "src" / "main" / "assets" / "exercise_catalog.json").read_bytes()
        self.assertEqual(apple, android, "re-run Tools/exercise_catalog.py so both copies match")

    def test_every_entry_has_the_five_string_fields(self):
        entries = json.loads((ROOT / "Strand" / "Resources" / "ExerciseCatalog.json").read_text(encoding="utf-8"))
        for e in entries:
            self.assertEqual(sorted(e), ["category", "equipment", "id", "muscle", "name"])
            self.assertTrue(all(isinstance(v, str) for v in e.values()))


if __name__ == "__main__":
    unittest.main()
