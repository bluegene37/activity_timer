#!/usr/bin/env python3
"""Unit tests for scripts/check_coverage.py."""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import io
from pathlib import Path
import sys
import tempfile
import unittest

# Gene - Dec, 26, 2026: test LCOV coverage parsing, generated file exclusion, folder summary, and CI gate exit codes
SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_coverage  # noqa: E402


SAMPLE_LCOV = """\
SF:lib/models/timer_sequence.dart
DA:1,1
DA:2,1
DA:3,0
LF:3
LH:2
end_of_record
SF:lib/models/timer_sequence.g.dart
DA:1,0
DA:2,0
DA:3,0
DA:4,0
LF:4
LH:0
end_of_record
SF:lib/services/alarm/alarm_models.dart
DA:10,5
DA:11,2
LF:2
LH:2
end_of_record
SF:lib/main.dart
DA:1,1
DA:2,0
end_of_record
"""


class CheckCoverageTests(unittest.TestCase):
    def test_parses_lcov_and_excludes_generated_dart_files(self) -> None:
        summary = check_coverage.parse_lcov(SAMPLE_LCOV)

        paths = [entry.path for entry in summary.files]
        self.assertEqual(
            paths,
            [
                "lib/models/timer_sequence.dart",
                "lib/services/alarm/alarm_models.dart",
                "lib/main.dart",
            ],
        )
        # 2/3 + 2/2 + 1/2 (fallback to DA lines for main.dart) = 5/7
        self.assertEqual(summary.total_hit, 5)
        self.assertEqual(summary.total_found, 7)
        self.assertAlmostEqual(summary.percent, (5 / 7) * 100.0, places=2)

    def test_groups_folder_totals_by_lib_layer(self) -> None:
        summary = check_coverage.parse_lcov(SAMPLE_LCOV)

        self.assertEqual(summary.folder_totals["lib/models"], (2, 3))
        self.assertEqual(summary.folder_totals["lib/services"], (2, 2))
        self.assertEqual(summary.folder_totals["lib"], (1, 2))

    def test_cli_returns_zero_when_coverage_meets_floor(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lcov_path = Path(tmp) / "lcov.info"
            lcov_path.write_text(SAMPLE_LCOV, encoding="utf-8")

            out = io.StringIO()
            err = io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = check_coverage.main([str(lcov_path), "--min-percent", "70"])

            self.assertEqual(code, 0)
            self.assertIn("lib/models", out.getvalue())
            self.assertIn("71.43%", out.getvalue())
            self.assertEqual(err.getvalue(), "")

    def test_cli_returns_one_and_emits_ci_error_when_below_floor(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lcov_path = Path(tmp) / "lcov.info"
            lcov_path.write_text(SAMPLE_LCOV, encoding="utf-8")

            out = io.StringIO()
            err = io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = check_coverage.main([str(lcov_path), "--min-percent", "80"])

            self.assertEqual(code, 1)
            combined = out.getvalue() + err.getvalue()
            self.assertIn("::error::", combined)
            self.assertIn("71.43%", combined)
            self.assertIn("80.00%", combined)

    def test_cli_fails_cleanly_when_lcov_file_is_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "does_not_exist.info"

            out = io.StringIO()
            err = io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = check_coverage.main([str(missing), "--min-percent", "50"])

            self.assertEqual(code, 2)
            self.assertIn("::error::", err.getvalue())

    def test_cli_fails_when_lcov_contains_no_measured_lines(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lcov_path = Path(tmp) / "empty.info"
            lcov_path.write_text(
                "SF:lib/models/only_generated.g.dart\nLF:10\nLH:0\nend_of_record\n",
                encoding="utf-8",
            )

            out = io.StringIO()
            err = io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = check_coverage.main([str(lcov_path), "--min-percent", "0"])

            self.assertEqual(code, 2)
            self.assertIn("::error::", err.getvalue())


if __name__ == "__main__":
    unittest.main()
