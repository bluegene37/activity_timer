#!/usr/bin/env python3
"""Unit tests for scripts/ios_sync_live_activity_extension.py."""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import io
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

# Gene - Dec, 26, 2026: cover Live Activity CI signing injection and fallback stripping
SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
REAL_PBXPROJ = REPO_ROOT / "ios" / "Runner.xcodeproj" / "project.pbxproj"

if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import ios_sync_live_activity_extension  # noqa: E402

EXTENSION_BUNDLE_ID = "dev.genexis.activitytimer.liveactivity"


def _write_plist(path: Path, data: dict) -> None:
    with path.open("wb") as fh:
        plistlib.dump(data, fh, fmt=plistlib.FMT_XML)


def _sample_export_options() -> dict:
    return {
        "method": "app-store-connect",
        "teamID": "FAKE123456",
        "signingStyle": "manual",
        "destination": "export",
        "provisioningProfiles": {
            "dev.genexis.activitytimer": "Main App Dist Profile",
        },
        "manageAppVersionAndBuildNumber": False,
    }


class SyncLiveActivityExtensionTests(unittest.TestCase):
    def test_injects_extension_profile_into_export_options_without_touching_pbxproj(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pbxproj = root / "project.pbxproj"
            export_options = root / "ExportOptions.plist"
            profile_plist = root / "live_activity.plist"

            shutil.copy2(REAL_PBXPROJ, pbxproj)
            original_pbx = pbxproj.read_text(encoding="utf-8")
            _write_plist(export_options, _sample_export_options())
            _write_plist(
                profile_plist,
                {
                    "Name": "Synthetic Live Activity Dist Profile",
                    "TeamIdentifier": ["FAKE123456"],
                    "Entitlements": {
                        "application-identifier": (
                            f"FAKE123456.{EXTENSION_BUNDLE_ID}"
                        ),
                    },
                },
            )

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                    "--profile-plist",
                    str(profile_plist),
                ])

            self.assertEqual(code, 0)
            stdout_text = out.getvalue()
            self.assertNotIn("::warning::", stdout_text)
            self.assertNotIn("FAKE123456", stdout_text)
            self.assertEqual(pbxproj.read_text(encoding="utf-8"), original_pbx)

            with export_options.open("rb") as fh:
                updated_export = plistlib.load(fh)
            self.assertEqual(
                updated_export["provisioningProfiles"],
                {
                    "dev.genexis.activitytimer": "Main App Dist Profile",
                    EXTENSION_BUNDLE_ID: "Synthetic Live Activity Dist Profile",
                },
            )

    def test_strips_extension_references_when_profile_missing_and_stays_valid_plist(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pbxproj = root / "project.pbxproj"
            export_options = root / "ExportOptions.plist"

            shutil.copy2(REAL_PBXPROJ, pbxproj)
            _write_plist(export_options, _sample_export_options())

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                ])

            self.assertEqual(code, 0)
            stdout_text = out.getvalue()
            self.assertIn("::warning::", stdout_text)
            self.assertIn(
                "BUILD_LIVE_ACTIVITY_PROVISION_PROFILE_BASE64", stdout_text
            )

            stripped = pbxproj.read_text(encoding="utf-8")
            self.assertNotIn(
                "F26122600000000000000023 /* Embed Foundation Extensions */,",
                stripped,
            )
            self.assertNotIn(
                "F26122600000000000000021 /* PBXTargetDependency */,",
                stripped,
            )
            self.assertNotIn(
                "F26122600000000000000019 /* ActivityTimerLiveActivity */,",
                stripped,
            )
            # Runner files remain intact so LiveActivityBridge still compiles
            self.assertIn(
                "F26122600000000000000004 /* LiveActivityBridge.swift in Sources */,",
                stripped,
            )

            # Verify stripped project.pbxproj parses cleanly via plutil on macOS
            if shutil.which("plutil"):
                lint = subprocess.run(
                    ["plutil", "-lint", str(pbxproj)],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(
                    lint.returncode, 0, msg=lint.stdout + lint.stderr
                )

            # Second run is idempotent
            out_second = io.StringIO()
            with redirect_stdout(out_second):
                code_second = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                ])
            self.assertEqual(code_second, 0)
            self.assertEqual(pbxproj.read_text(encoding="utf-8"), stripped)

    def test_strips_stale_extension_entry_from_export_options_when_missing(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pbxproj = root / "project.pbxproj"
            export_options = root / "ExportOptions.plist"

            shutil.copy2(REAL_PBXPROJ, pbxproj)
            opts = _sample_export_options()
            opts["provisioningProfiles"][EXTENSION_BUNDLE_ID] = "Stale Profile"
            _write_plist(export_options, opts)

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                ])

            self.assertEqual(code, 0)
            with export_options.open("rb") as fh:
                updated_export = plistlib.load(fh)
            self.assertNotIn(
                EXTENSION_BUNDLE_ID, updated_export["provisioningProfiles"]
            )

    def test_fails_when_profile_bundle_id_does_not_match_extension(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pbxproj = root / "project.pbxproj"
            export_options = root / "ExportOptions.plist"
            profile_plist = root / "wrong_profile.plist"

            shutil.copy2(REAL_PBXPROJ, pbxproj)
            _write_plist(export_options, _sample_export_options())
            _write_plist(
                profile_plist,
                {
                    "Name": "Wrong App Profile",
                    "TeamIdentifier": ["FAKE123456"],
                    "Entitlements": {
                        "application-identifier": (
                            "FAKE123456.dev.genexis.activitytimer"
                        ),
                    },
                },
            )

            out = io.StringIO()
            err = io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                    "--profile-plist",
                    str(profile_plist),
                ])
            self.assertNotEqual(code, 0)
            self.assertIn("does not match", err.getvalue())
            self.assertNotIn("FAKE123456", err.getvalue())

    def test_accepts_direct_profile_name_flag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pbxproj = root / "project.pbxproj"
            export_options = root / "ExportOptions.plist"

            shutil.copy2(REAL_PBXPROJ, pbxproj)
            _write_plist(export_options, _sample_export_options())

            out = io.StringIO()
            with redirect_stdout(out):
                code = ios_sync_live_activity_extension.main([
                    "--pbxproj",
                    str(pbxproj),
                    "--export-options",
                    str(export_options),
                    "--profile-name",
                    "Direct Profile Name",
                ])

            self.assertEqual(code, 0)
            with export_options.open("rb") as fh:
                updated = plistlib.load(fh)
            self.assertEqual(
                updated["provisioningProfiles"][EXTENSION_BUNDLE_ID],
                "Direct Profile Name",
            )


if __name__ == "__main__":
    unittest.main()
