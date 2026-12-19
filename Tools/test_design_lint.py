"""Tests for Tools/design_lint.py: each rule fires where it should and nowhere else, and the per-file
baseline fails only on a NEW site."""

from __future__ import annotations

import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import design_lint as dl  # noqa: E402


def rules(rel: str, text: str) -> list[str]:
    return [r for _, r in dl.findings(rel, text)]


class FindingsTest(unittest.TestCase):

    def test_rounded_font_in_any_swift(self):
        src = 'Text("1").font(.system(size: 12, design: .rounded))\n'
        self.assertEqual(rules("Packages/StrandDesign/Sources/StrandDesign/X.swift", src), ["rounded-font"])
        self.assertEqual(rules("StrandiOSWidgets/W.swift", src), ["rounded-font"])

    def test_rounded_font_in_a_comment_is_ignored(self):
        self.assertEqual(rules("Strand/Screens/A.swift", "// was design: .rounded\n"), [])
        self.assertEqual(rules("Strand/Screens/A.swift", 'let a = 1 // design: .rounded\n'), [])

    def test_android_font_size_outside_theme(self):
        src = "Text(\"a\", fontSize = 13.sp)\nText(\"b\", fontSize = 12.5f.sp)\n"
        self.assertEqual(rules("android/app/src/main/java/com/noop/ui/FooScreen.kt", src),
                         ["android-font-size", "android-font-size"])

    def test_android_font_size_in_theme_and_non_ui_are_exempt(self):
        src = "val body = TextStyle(fontSize = 17.sp)\n"
        self.assertEqual(rules(dl.ANDROID_TYPE_HOME, src), [])
        self.assertEqual(rules("android/app/src/main/java/com/noop/widget/W.kt", src), [])

    def test_android_font_size_from_a_token_is_fine(self):
        src = "Text(\"a\", fontSize = NoopType.body.fontSize)\n"
        self.assertEqual(rules("android/app/src/main/java/com/noop/ui/FooScreen.kt", src), [])

    def test_shadow_only_in_apple_screen_code(self):
        src = ".shadow(color: .black, radius: 4)\n"
        self.assertEqual(rules("Strand/Screens/A.swift", src), ["card-shadow"])
        self.assertEqual(rules("Strand/Liquid/B.swift", src), ["card-shadow"])
        self.assertEqual(rules("StrandiOS/C.swift", src), ["card-shadow"])
        self.assertEqual(rules("Packages/StrandDesign/Sources/StrandDesign/NoopVisualStyle.swift", src), [])

    def test_gradient_painting_a_card(self):
        src = (".background(\n"
               "    LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom),\n"
               "    in: RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))\n")
        self.assertEqual(rules("Strand/Screens/A.swift", src), ["card-gradient"])

    def test_gradient_not_near_a_card_is_fine(self):
        src = ("Path { p in }\n"
               ".fill(LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom))\n")
        self.assertEqual(rules("Strand/Screens/Chart.swift", src), [])


class BaselineTest(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.screen = self.root / "Strand/Screens/A.swift"
        self.screen.parent.mkdir(parents=True)
        self.baseline = self.root / "baseline.txt"

    def tearDown(self):
        self.tmp.cleanup()

    def run_lint(self) -> tuple[int, str]:
        buf = io.StringIO()
        code = dl.run(self.root, self.baseline, out=buf)
        return code, buf.getvalue()

    def test_grandfathered_site_passes_and_a_new_one_fails(self):
        self.screen.write_text(".shadow(radius: 1)\n")
        self.baseline.write_text(dl.render_baseline(dl.scan(self.root)))
        self.assertEqual(self.run_lint()[0], 0)

        self.screen.write_text(".shadow(radius: 1)\n.shadow(radius: 2)\n")
        code, out = self.run_lint()
        self.assertEqual(code, 1)
        self.assertIn("Strand/Screens/A.swift:2", out)
        self.assertIn("rule 10", out)
        self.assertIn(dl.RULES_DOC, out)

    def test_unlisted_file_fails_on_its_first_site(self):
        self.baseline.write_text("")
        self.screen.write_text('Text("1").font(.system(size: 9, design: .rounded))\n')
        code, out = self.run_lint()
        self.assertEqual(code, 1)
        self.assertIn("[rounded-font] rule 1", out)

    def test_fixing_a_site_reports_improved(self):
        self.baseline.write_text("Strand/Screens/A.swift card-shadow 2\n")
        self.screen.write_text(".shadow(radius: 1)\n")
        code, out = self.run_lint()
        self.assertEqual(code, 0)
        self.assertIn("IMPROVED Strand/Screens/A.swift card-shadow: 2 -> 1", out)

    def test_checked_in_baseline_is_green(self):
        buf = io.StringIO()
        self.assertEqual(dl.run(dl.ROOT, dl.BASELINE, out=buf), 0, buf.getvalue())


if __name__ == "__main__":
    unittest.main()
