#!/usr/bin/env python3
"""Hold the design baseline in docs/DESIGN_RULES.md: block NEW violations, grandfather old ones.

The rules page is short on purpose so that a reviewer can check it against a diff, but a reviewer
looking at a forty-file UI change does not see a `design: .rounded` or a `fontSize = 13.sp` buried in
it, and that is how the type and the cards drifted apart before the rules were written down. This
gate checks four of them mechanically:

    rounded-font       Swift `design: .rounded`                 rule 1, one typeface
    android-font-size  Kotlin `fontSize = N.sp` in ui/, outside  rule 2, named styles only
                       Theme.kt where NoopType is defined
    card-shadow        `.shadow(` in Apple screen code           rule 10, shadows are for things that float
    card-gradient      a `LinearGradient` painting a card-radius rule 9, cards are flat
                       surface in Apple screen code

Each is a textual heuristic and will have false positives (a shadow under a floating tooltip is
allowed by rule 10). That is why the baseline exists: today's sites, true or false, are grandfathered
per file in Tools/design_lint_baseline.txt, and the gate fails only when a file gains one. It ratchets
DOWN: removing a site prints an IMPROVED line so the allowance can be lowered. A deliberate new
exception is a judgement call for review, so raising an entry needs a reason in the PR, not a habit.

Usage:  python3 Tools/design_lint.py
Exit 0 when no file exceeds its allowance, 1 otherwise (with file:line and the rule for each).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "Tools/design_lint_baseline.txt"
RULES_DOC = "docs/DESIGN_RULES.md"

SKIP_PARTS = ("/build/", "/.build/", "/DerivedData/")

# Apple screen code: where a card is painted. The design package itself defines the surfaces and
# is the one place a gradient or shadow token may legitimately live.
APPLE_SCREEN_GLOBS = ("Strand/Screens/**/*.swift", "Strand/Liquid/**/*.swift", "StrandiOS/**/*.swift")
APPLE_ALL_GLOBS = (
    "Strand/**/*.swift",
    "StrandiOS/**/*.swift",
    "StrandiOSShared/**/*.swift",
    "StrandiOSWidgets/**/*.swift",
    "NOOPWatch*/**/*.swift",
    "Packages/**/*.swift",
)
ANDROID_UI_GLOBS = ("android/app/src/main/java/com/noop/ui/**/*.kt",)
ANDROID_TYPE_HOME = "android/app/src/main/java/com/noop/ui/Theme.kt"

RULES = {
    "rounded-font": (
        "rule 1, one typeface",
        "SF Pro only: drop `design: .rounded` and use a StrandFont style.",
    ),
    "android-font-size": (
        "rule 2, named styles only",
        "use a NoopType style instead of a literal `fontSize = N.sp`.",
    ),
    "card-shadow": (
        "rule 10, shadows are for things that float",
        "a card on the page casts no shadow; only a tooltip, menu or dragged item may.",
    ),
    "card-gradient": (
        "rule 9, cards are flat",
        "paint the card with NoopCard / StrandPalette.cardFlat, not a gradient.",
    ),
}

ROUNDED = re.compile(r"design:\s*\.rounded\b")
FONT_SIZE = re.compile(r"\bfontSize\s*=\s*\d+(?:\.\d+)?f?\.sp\b")
SHADOW = re.compile(r"\.shadow\(")
GRADIENT = re.compile(r"\bLinearGradient\b")
CARD_RADIUS = re.compile(r"\bcardRadius\b")
# How far from a gradient to look for the card-radius shape it fills. A `.background(` or `.fill(`
# that paints a card names the shape and the gradient within a few lines of each other.
GRADIENT_WINDOW = 3


def _code(line: str) -> str:
    """The line with a trailing `//` comment removed; an all-comment line becomes empty."""
    s = line.strip()
    if s.startswith(("//", "/*", "*")):
        return ""
    cut = line.find("//")
    return line if cut < 0 else line[:cut]


def findings(rel: str, text: str) -> list[tuple[int, str]]:
    """(1-indexed line, rule id) for every site in one file. `rel` is the repository-relative path."""
    lines = text.splitlines()
    code = [_code(l) for l in lines]
    out: list[tuple[int, str]] = []
    is_swift = rel.endswith(".swift")
    is_apple_screen = is_swift and rel.startswith(("Strand/Screens/", "Strand/Liquid/", "StrandiOS/"))
    is_android_ui = (rel.endswith(".kt") and rel.startswith("android/app/src/main/java/com/noop/ui/")
                     and rel != ANDROID_TYPE_HOME)
    for i, c in enumerate(code):
        if not c:
            continue
        if is_swift and ROUNDED.search(c):
            out.append((i + 1, "rounded-font"))
        if is_android_ui and FONT_SIZE.search(c):
            out.append((i + 1, "android-font-size"))
        if is_apple_screen and SHADOW.search(c):
            out.append((i + 1, "card-shadow"))
        if is_apple_screen and GRADIENT.search(c):
            lo, hi = max(0, i - GRADIENT_WINDOW), min(len(code), i + GRADIENT_WINDOW + 1)
            if any(CARD_RADIUS.search(code[j]) for j in range(lo, hi)):
                out.append((i + 1, "card-gradient"))
    return out


def scan(root: Path) -> dict[tuple[str, str], list[int]]:
    """`(path, rule) -> [line, …]` over the whole tree under `root`."""
    seen: set[Path] = set()
    out: dict[tuple[str, str], list[int]] = {}
    for glob in APPLE_ALL_GLOBS + APPLE_SCREEN_GLOBS + ANDROID_UI_GLOBS:
        for path in sorted(root.glob(glob)):
            if path in seen or any(p in path.as_posix() for p in SKIP_PARTS) or not path.is_file():
                continue
            seen.add(path)
            # as_posix(): the baseline is written with forward slashes on every platform.
            rel = path.relative_to(root).as_posix()
            for ln, rule in findings(rel, path.read_text(errors="ignore")):
                out.setdefault((rel, rule), []).append(ln)
    return out


def read_baseline(path: Path) -> dict[tuple[str, str], int]:
    """`(path, rule) -> allowed count`. Counts, not line numbers, for the reason doc_comment_lint gives:
    line numbers churn on every edit above them, and a count moves only when a site is added or removed."""
    if not path.exists():
        return {}
    out: dict[tuple[str, str], int] = {}
    for raw in path.read_text().splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        rel, rule, count = line.rsplit(" ", 2)
        out[(rel.strip(), rule)] = int(count)
    return out


def render_baseline(found: dict[tuple[str, str], list[int]]) -> str:
    head = (
        "# Pre-existing design-rule sites, grandfathered so the gate starts green.\n"
        "# Format: <path> <rule> <count>. The gate fails when a file EXCEEDS its count for a rule,\n"
        "# or has any site for a rule not listed here. Ratchet DOWN as sites are fixed, never up.\n"
        f"# Rules and their reasons: Tools/design_lint.py and {RULES_DOC}.\n"
    )
    rows = [f"{rel} {rule} {len(lns)}" for (rel, rule), lns in sorted(found.items())]
    return head + "\n".join(rows) + ("\n" if rows else "")


def run(root: Path, baseline_path: Path, out=sys.stdout) -> int:
    found = scan(root)
    baseline = read_baseline(baseline_path)

    regressions: list[str] = []
    for key, lns in sorted(found.items()):
        allowed = baseline.get(key, 0)
        if len(lns) > allowed:
            rel, rule = key
            ref, fix = RULES[rule]
            for ln in lns:
                regressions.append(f"{rel}:{ln}  [{rule}] {ref}: {fix}")
    improved = [(k, n, len(found.get(k, []))) for k, n in sorted(baseline.items())
                if len(found.get(k, [])) < n]

    for (rel, rule), was, now in improved:
        print(f"IMPROVED {rel} {rule}: {was} -> {now}. Lower it in {baseline_path.name}"
              + (" (or drop the line)." if now == 0 else "."), file=out)

    if regressions:
        print(f"\nFAIL new design-rule site(s) beyond the baseline. A file that gains one lists all of its\n"
              f"sites for that rule; look at what you just added, not at every line named:\n", file=out)
        for r in regressions:
            print(f"  {r}", file=out)
        print(f"\nThe rules and their reasons are in {RULES_DOC}. Fix the new site; do NOT raise the\n"
              f"baseline to make this pass unless the PR says why the exception is right.", file=out)
        return 1

    total = sum(len(v) for v in found.values())
    print(f"OK no NEW design-rule sites ({total} baselined site(s) remaining)", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(run(ROOT, BASELINE))
