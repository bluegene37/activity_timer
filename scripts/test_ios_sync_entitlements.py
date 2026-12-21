#!/usr/bin/env python3
"""Unit tests for scripts/ios_sync_entitlements.py."""

from __future__ import annotations

from contextlib import redirect_stdout
import io
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest

# Gene - Dec, 21, 2026: cover CI entitlement sync fallback without leaking profile data
SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import ios_sync_entitlements  # noqa: E402

TIME_SENSITIVE_KEY = "com.apple.developer.usernotifications.time-sensitive"


def _write_plist(path: Path, data: dict) -> None:
    with path.open("wb") as fh:
        plistlib.dump(data, fh, fmt=plistlib.FMT_XML)


class SyncEntitlementsTests(unittest.TestCase):
    def test_strips_time_sensitive_when_missing_from_profile(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile_plist = root / "profile.plist"
            entitlements = root / "Runner.entitlements"
            _write_plist(
                profile_plist,
                {
                    "Name": "Synthetic Distribution Profile",
                    "TeamIdentifier": ["FAKE123456"],
                    "Entitlements": {
                        "application-identifier": "FAKE123456.dev.example.app",
                    },
                },
            )
            _write_plist(entitlements, {TIME_SENSITIVE_KEY: True})

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_entitlements.main([
                    "--profile-plist",
                    str(profile_plist),
                    "--entitlements",
                    str(entitlements),
                ])

            self.assertEqual(code, 0)
            stdout_text = out.getvalue()
            self.assertIn("::warning::", stdout_text)
            self.assertIn(TIME_SENSITIVE_KEY, stdout_text)
            self.assertNotIn("FAKE123456", stdout_text)
            self.assertNotIn("Synthetic Distribution Profile", stdout_text)

            with entitlements.open("rb") as fh:
                updated = plistlib.load(fh)
            self.assertEqual(updated, {})

    def test_keeps_time_sensitive_when_present_in_profile(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile_plist = root / "profile.plist"
            entitlements = root / "Runner.entitlements"
            _write_plist(
                profile_plist,
                {
                    "Entitlements": {
                        TIME_SENSITIVE_KEY: True,
                    },
                },
            )
            _write_plist(entitlements, {TIME_SENSITIVE_KEY: True})

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_entitlements.main([
                    "--profile-plist",
                    str(profile_plist),
                    "--entitlements",
                    str(entitlements),
                ])

            self.assertEqual(code, 0)
            stdout_text = out.getvalue()
            self.assertNotIn("::warning::", stdout_text)
            self.assertIn("Keeping", stdout_text)

            with entitlements.open("rb") as fh:
                updated = plistlib.load(fh)
            self.assertEqual(updated, {TIME_SENSITIVE_KEY: True})

    def test_skips_when_entitlements_file_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile_plist = root / "profile.plist"
            missing = root / "Missing.entitlements"
            _write_plist(profile_plist, {"Entitlements": {}})

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_entitlements.main([
                    "--profile-plist",
                    str(profile_plist),
                    "--entitlements",
                    str(missing),
                ])

            self.assertEqual(code, 0)
            self.assertFalse(missing.exists())

    def test_preserves_non_optional_entitlements(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            profile_plist = root / "profile.plist"
            entitlements = root / "Runner.entitlements"
            _write_plist(profile_plist, {"Entitlements": {}})
            _write_plist(
                entitlements,
                {
                    TIME_SENSITIVE_KEY: True,
                    "aps-environment": "production",
                },
            )

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_entitlements.main([
                    "--profile-plist",
                    str(profile_plist),
                    "--entitlements",
                    str(entitlements),
                ])

            self.assertEqual(code, 0)
            with entitlements.open("rb") as fh:
                updated = plistlib.load(fh)
            self.assertEqual(updated, {"aps-environment": "production"})


if __name__ == "__main__":
    unittest.main()
