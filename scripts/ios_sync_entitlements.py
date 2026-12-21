#!/usr/bin/env python3
"""Keep optional iOS entitlements aligned with the active provisioning profile."""

from __future__ import annotations

import argparse
from pathlib import Path
import plistlib
import subprocess
import sys
from typing import Any, Sequence

# Gene - Dec, 21, 2026: strip optional iOS entitlements in CI when missing from the provisioning profile
DEFAULT_OPTIONAL_KEYS = (
    "com.apple.developer.usernotifications.time-sensitive",
)


def _load_profile_plist(
    profile_path: Path | None,
    profile_plist_path: Path | None,
) -> dict[str, Any]:
    """Read and parse the provisioning profile plist without printing its contents."""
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
                f"Failed to decode provisioning profile (exit {result.returncode})."
            )
        raw_bytes = result.stdout

    try:
        parsed = plistlib.loads(raw_bytes)
    except Exception as exc:
        raise RuntimeError("Failed to parse provisioning profile plist.") from exc

    if not isinstance(parsed, dict):
        raise RuntimeError("Provisioning profile plist root is not a dict.")
    return parsed


def sync_entitlements(
    entitlements_path: Path,
    profile_path: Path | None = None,
    profile_plist_path: Path | None = None,
    optional_keys: Sequence[str] = DEFAULT_OPTIONAL_KEYS,
) -> list[str]:
    """Remove optional entitlements set to true when the profile lacks them.

    Returns the list of removed keys.
    """
    if not entitlements_path.exists():
        print(f"Entitlements file not found at {entitlements_path}; skipping sync.")
        return []

    profile = _load_profile_plist(profile_path, profile_plist_path)
    raw_profile_entitlements = profile.get("Entitlements")
    profile_entitlements = (
        raw_profile_entitlements if isinstance(raw_profile_entitlements, dict) else {}
    )

    with entitlements_path.open("rb") as fh:
        entitlements = plistlib.load(fh)
    if not isinstance(entitlements, dict):
        raise RuntimeError("Entitlements plist root is not a dict.")

    removed: list[str] = []
    for key in optional_keys:
        if entitlements.get(key) is True:
            if profile_entitlements.get(key) is True:
                print(f"Keeping {key} (enabled in provisioning profile).")
            else:
                del entitlements[key]
                removed.append(key)
                print(
                    f"::warning::Provisioning profile does not include {key}; "
                    "stripped it for this CI build so signing succeeds. "
                    "Enable Time Sensitive Notifications on the App ID and "
                    "update BUILD_PROVISION_PROFILE_BASE64 to turn it on."
                )

    if removed:
        with entitlements_path.open("wb") as fh:
            plistlib.dump(entitlements, fh, fmt=plistlib.FMT_XML)

    return removed


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Sync optional iOS entitlements with a provisioning profile."
    )
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument(
        "--profile",
        type=Path,
        help="Path to the decoded .mobileprovision file.",
    )
    source.add_argument(
        "--profile-plist",
        type=Path,
        help="Path to an already decoded provisioning profile plist XML file.",
    )
    parser.add_argument(
        "--entitlements",
        type=Path,
        required=True,
        help="Path to the Xcode .entitlements file.",
    )
    parser.add_argument(
        "--optional-key",
        action="append",
        dest="optional_keys",
        help="Optional boolean entitlement key to strip if missing (repeatable).",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    keys = args.optional_keys if args.optional_keys else DEFAULT_OPTIONAL_KEYS
    try:
        sync_entitlements(
            entitlements_path=args.entitlements,
            profile_path=args.profile,
            profile_plist_path=args.profile_plist,
            optional_keys=keys,
        )
    except Exception as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
