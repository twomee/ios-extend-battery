#!/usr/bin/env python3
"""Decide whether a pull request needs the full additional-language preview.

The English and Hebrew previews run on every change. The other languages only
need checking when something that can change their rendering changed:
translations, the UI and statistics sources the preview compiles, or the
preview tooling itself. Prints "true" or "false"; any error prints "true", so
an unexpected state runs the full check instead of skipping it.
"""
import subprocess
import sys

RELEVANT_PREFIXES = (
    "Resources/Localizations/",
    "Sources/",
    "tests/StatisticsPreview.m",
    "tools/preview-",
    "tools/build-localizations.py",
    "tools/validate-localizations.py",
    "tools/language_preview_needed.py",
    ".github/workflows/ci.yml",
)


def needed(paths):
    return any(path.startswith(RELEVANT_PREFIXES) for path in paths)


def changed_paths(base):
    output = subprocess.run(
        ["git", "diff", "--name-only", base, "HEAD"], check=True, capture_output=True, text=True
    ).stdout
    return [line for line in output.splitlines() if line]


def main(argv):
    if len(argv) != 2 or not argv[1]:
        print("true")
        return 0
    try:
        print("true" if needed(changed_paths(argv[1])) else "false")
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"language_preview_needed: {error}; running the full check", file=sys.stderr)
        print("true")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
