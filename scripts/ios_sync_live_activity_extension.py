#!/usr/bin/env python3
"""Keep or strip the iOS Live Activity extension based on CI signing secrets."""

from __future__ import annotations

import argparse
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from typing import Any, Sequence

# Gene - Dec, 26, 2026: wire Live Activity profile into ExportOptions or strip extension when absent in CI
DEFAULT_EXTENSION_BUNDLE_ID = "dev.genexis.activitytimer.liveactivity"
EXTENSION_TARGET_ID = "F26122600000000000000019"
EXTENSION_DEPENDENCY_ID = "F26122600000000000000021"
EMBED_EXTENSIONS_PHASE_ID = "F26122600000000000000023"

_STRIP_REFERENCE_PATTERNS = (
    re.compile(
        rf"^[ \t]*{EMBED_EXTENSIONS_PHASE_ID}[ \t]*/\*[^*]*\*/,[ \t]*\r?\n",
        re.MULTILINE,
    ),
    re.compile(
        rf"^[ \t]*{EXTENSION_DEPENDENCY_ID}[ \t]*/\*[^*]*\*/,[ \t]*\r?\n",
        re.MULTILINE,
    ),
    re.compile(
        rf"^[ \t]*{EXTENSION_TARGET_ID}[ \t]*/\*[^*]*\*/,[ \t]*\r?\n",
        re.MULTILINE,
    ),
)


def _load_profile_plist(
    profile_path: Path | None,
    profile_plist_path: Path | None,
) -> dict[str, Any]:
    """Decode and parse a provisioning profile plist without logging secrets."""
    if profile_plist_path is not None:
        raw_bytes = profile_plist_path.read_bytes()
    else:
        assert profile_path is not None
        try:
            result = subprocess.run(
                ["security", "cms", "-D", "-i", str(profile_path)],
                capture_output=True,
                check=False,
            )
        except OSError as exc:
            raise RuntimeError(f"Failed to run security tool: {exc}") from exc
        if result.returncode != 0:
            raise RuntimeError(
                f"Failed to decode Live Activity provisioning profile (exit {result.returncode})."
            )
        raw_bytes = result.stdout

    try:
        parsed = plistlib.loads(raw_bytes)
    except Exception as exc:
        raise RuntimeError(
            "Failed to parse Live Activity provisioning profile plist."
        ) from exc

    if not isinstance(parsed, dict):
        raise RuntimeError("Provisioning profile plist root is not a dict.")
    return parsed


def _extract_profile_name(
    profile: dict[str, Any],
    extension_bundle_id: str,
) -> str:
    name = profile.get("Name")
    if not isinstance(name, str) or not name.strip():
        raise RuntimeError("Provisioning profile is missing a valid Name.")

    entitlements = profile.get("Entitlements")
    if isinstance(entitlements, dict):
        app_id = entitlements.get("application-identifier")
        if isinstance(app_id, str) and app_id:
            suffix = app_id.split(".", 1)[1] if "." in app_id else app_id
            if suffix != extension_bundle_id and suffix != "*":
                raise RuntimeError(
                    "Live Activity provisioning profile application-identifier "
                    f"does not match {extension_bundle_id} (got {suffix})."
                )
    return name.strip()


def _strip_extension_from_pbxproj(pbxproj_path: Path) -> bool:
    if not pbxproj_path.exists():
        raise RuntimeError(f"Xcode project file not found at {pbxproj_path}.")

    original = pbxproj_path.read_text(encoding="utf-8")
    updated = original
    for pattern in _STRIP_REFERENCE_PATTERNS:
        updated = pattern.sub("", updated)

    if updated != original:
        pbxproj_path.write_text(updated, encoding="utf-8")
        return True
    return False


def _update_export_options(
    export_options_path: Path,
    extension_bundle_id: str,
    profile_name: str | None,
) -> None:
    if not export_options_path.exists():
        raise RuntimeError(
            f"ExportOptions.plist not found at {export_options_path}."
        )

    with export_options_path.open("rb") as fh:
        export_options = plistlib.load(fh)
    if not isinstance(export_options, dict):
        raise RuntimeError("ExportOptions.plist root is not a dict.")

    profiles = export_options.get("provisioningProfiles")
    if not isinstance(profiles, dict):
        profiles = {}
        export_options["provisioningProfiles"] = profiles

    changed = False
    if profile_name is not None:
        if profiles.get(extension_bundle_id) != profile_name:
            profiles[extension_bundle_id] = profile_name
            changed = True
    else:
        if extension_bundle_id in profiles:
            del profiles[extension_bundle_id]
            changed = True

    if changed:
        with export_options_path.open("wb") as fh:
            plistlib.dump(export_options, fh, fmt=plistlib.FMT_XML)


def sync_live_activity_extension(
    pbxproj_path: Path,
    export_options_path: Path,
    extension_bundle_id: str = DEFAULT_EXTENSION_BUNDLE_ID,
    profile_path: Path | None = None,
    profile_plist_path: Path | None = None,
    profile_name: str | None = None,
) -> str:
    """Keep and sign the extension when a profile is supplied, else strip it."""
    resolved_name: str | None = None
    if profile_path is not None or profile_plist_path is not None:
        profile = _load_profile_plist(profile_path, profile_plist_path)
        resolved_name = _extract_profile_name(profile, extension_bundle_id)
    elif profile_name is not None and profile_name.strip():
        resolved_name = profile_name.strip()

    if resolved_name is not None:
        _update_export_options(
            export_options_path,
            extension_bundle_id,
            resolved_name,
        )
        print(
            "Keeping ActivityTimerLiveActivity extension for CI signing "
            f"({extension_bundle_id})."
        )
        return "kept"

    _strip_extension_from_pbxproj(pbxproj_path)
    _update_export_options(export_options_path, extension_bundle_id, None)
    print(
        "::warning::BUILD_LIVE_ACTIVITY_PROVISION_PROFILE_BASE64 is not set; "
        "stripped ActivityTimerLiveActivity from this CI build so Runner "
        f"signs cleanly. Register {extension_bundle_id} in Apple Developer "
        "Portal and add BUILD_LIVE_ACTIVITY_PROVISION_PROFILE_BASE64 to "
        "include iOS Lock Screen Live Activities and Dynamic Island."
    )
    return "stripped"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Configure ExportOptions.plist for the Live Activity extension or "
            "strip the extension target when its CI provisioning profile is absent."
        )
    )
    parser.add_argument(
        "--pbxproj",
        type=Path,
        required=True,
        help="Path to ios/Runner.xcodeproj/project.pbxproj.",
    )
    parser.add_argument(
        "--export-options",
        type=Path,
        required=True,
        help="Path to ios/ExportOptions.plist.",
    )
    parser.add_argument(
        "--extension-bundle-id",
        default=DEFAULT_EXTENSION_BUNDLE_ID,
        help="Bundle identifier of the Live Activity extension.",
    )
    source = parser.add_mutually_exclusive_group(required=False)
    source.add_argument(
        "--profile",
        type=Path,
        help="Path to the decoded extension .mobileprovision file.",
    )
    source.add_argument(
        "--profile-plist",
        type=Path,
        help="Path to an already decoded extension provisioning profile plist.",
    )
    source.add_argument(
        "--profile-name",
        help="Direct provisioning profile name for the extension.",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        sync_live_activity_extension(
            pbxproj_path=args.pbxproj,
            export_options_path=args.export_options,
            extension_bundle_id=args.extension_bundle_id,
            profile_path=args.profile,
            profile_plist_path=args.profile_plist,
            profile_name=args.profile_name,
        )
    except Exception as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
