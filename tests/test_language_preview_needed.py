"""The additional-language preview may be skipped only for unrelated changes."""
import io
import sys
import unittest
from contextlib import redirect_stdout, redirect_stderr
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import language_preview_needed as gate  # noqa: E402


class LanguagePreviewNeededTests(unittest.TestCase):
    def test_translation_ui_and_tooling_changes_need_the_check(self):
        for path in (
            "Resources/Localizations/fr.lproj/Localizable.strings",
            "Sources/Presentation/IEBStatisticsController.m",
            "tests/StatisticsPreview.m",
            "tools/preview-ui.sh",
            "tools/preview-localizations.sh",
            "tools/build-localizations.py",
            ".github/workflows/ci.yml",
        ):
            self.assertTrue(gate.needed(["README.md", path]), path)

    def test_unrelated_changes_skip_it(self):
        self.assertFalse(gate.needed([
            "README.md", "MAINTAINERS.md", "producerprobe/control", "producerprobe/layout/DEBIAN/postinst",
            "tools/build_apt_repo.py", ".github/workflows/pages.yml", "tests/test_install_scripts.py",
        ]))
        self.assertFalse(gate.needed([]))

    def test_prefix_must_match_from_the_start(self):
        self.assertFalse(gate.needed(["docs/Sources/notes.md", "tools/not-preview-ui.sh"]))

    def run_main(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            self.assertEqual(gate.main(argv), 0)
        return out.getvalue().strip()

    def test_missing_base_runs_the_full_check(self):
        self.assertEqual(self.run_main(["gate"]), "true")
        self.assertEqual(self.run_main(["gate", ""]), "true")

    def test_git_error_runs_the_full_check(self):
        self.assertEqual(self.run_main(["gate", "0" * 40]), "true")


if __name__ == "__main__":
    unittest.main()
