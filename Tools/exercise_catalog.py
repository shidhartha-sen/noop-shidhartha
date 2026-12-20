#!/usr/bin/env python3
"""Build the bundled exercise catalog for workout-motion naming.

Source: free-exercise-db by yuhonas, https://github.com/yuhonas/free-exercise-db, released into the
public domain under the Unlicense. Only names and a few tags are kept: no instructions and no images.
Stretches are dropped, since a stretch has no reps for the matcher to fingerprint.

Usage: python3 Tools/exercise_catalog.py path/to/exercises.json

Writes the same bytes to both platforms, which `test_exercise_catalog.py` checks stay identical:
  Strand/Resources/ExerciseCatalog.json
  android/app/src/main/assets/exercise_catalog.json
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUTS = [
    ROOT / "Strand" / "Resources" / "ExerciseCatalog.json",
    ROOT / "android" / "app" / "src" / "main" / "assets" / "exercise_catalog.json",
]


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def build(source: list) -> str:
    """The catalog file text: one JSON object per line, sorted by name."""
    entries = []
    seen = set()
    for item in source:
        if item.get("category") == "stretching":
            continue
        name = " ".join(item["name"].split())
        ident = slug(item["id"])
        if not ident or ident in seen:
            continue
        seen.add(ident)
        muscles = item.get("primaryMuscles") or []
        entries.append({
            "id": ident,
            "name": name,
            "category": item.get("category") or "",
            "equipment": item.get("equipment") or "",
            "muscle": muscles[0] if muscles else "",
        })
    entries.sort(key=lambda e: (e["name"].lower(), e["id"]))
    lines = [json.dumps(e, ensure_ascii=False, separators=(",", ":")) for e in entries]
    return "[\n" + ",\n".join(lines) + "\n]\n"


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    text = build(json.loads(Path(sys.argv[1]).read_text(encoding="utf-8")))
    for out in OUTPUTS:
        out.write_text(text, encoding="utf-8")
    print(f"wrote {len(json.loads(text))} exercises")
    return 0


if __name__ == "__main__":
    sys.exit(main())
