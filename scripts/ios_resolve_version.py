#!/usr/bin/env python3
"""Resolve the next valid iOS marketing version against App Store Connect."""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Callable

# Gene - Dec, 6, 2026: query App Store Connect before iOS CI builds so TestFlight bumps past live versions
CLOSED_VERSION_STATES = frozenset({
    "ACCEPTED",
    "PENDING_APPLE_RELEASE",
    "PENDING_DEVELOPER_RELEASE",
    "PROCESSING_FOR_DISTRIBUTION",
    "PROCESSING_FOR_APP_STORE",
    "READY_FOR_DISTRIBUTION",
    "READY_FOR_SALE",
    "PREORDER_READY_FOR_SALE",
    "REPLACED_WITH_NEW_VERSION",
    "DEVELOPER_REMOVED_FROM_SALE",
    "REMOVED_FROM_SALE",
})

_VERSION_RE = re.compile(r"^\d+(?:\.\d+)*$")


def parse_pubspec_version(pubspec_path: str) -> str:
    """Return the X.Y.Z marketing version from pubspec.yaml."""
    with open(pubspec_path, "r", encoding="utf-8") as fh:
        for raw_line in fh:
            stripped = raw_line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if stripped.startswith("version:"):
                value = stripped.split(":", 1)[1].split("#", 1)[0].strip()
                value = value.strip("'\"")
                marketing = value.split("+", 1)[0].strip()
                parse_version_tuple(marketing)
                return marketing
    raise ValueError(f"Could not find valid version in {pubspec_path}")


def parse_version_tuple(version_str: str) -> tuple[int, ...]:
    """Parse dot-separated numeric version parts into an integer tuple."""
    cleaned = version_str.strip()
    if not _VERSION_RE.match(cleaned):
        raise ValueError(f"Invalid version string: {version_str!r}")
    return tuple(int(part) for part in cleaned.split("."))


def compare_versions(a: str, b: str) -> int:
    """Compare two numeric dot-separated versions (-1, 0, or 1)."""
    ta = parse_version_tuple(a)
    tb = parse_version_tuple(b)
    width = max(len(ta), len(tb))
    pa = ta + (0,) * (width - len(ta))
    pb = tb + (0,) * (width - len(tb))
    if pa < pb:
        return -1
    if pa > pb:
        return 1
    return 0


def increment_patch(version_str: str) -> str:
    """Pad to at least major.minor.patch and increment the last segment by 1."""
    parts = list(parse_version_tuple(version_str))
    while len(parts) < 3:
        parts.append(0)
    parts[-1] += 1
    return ".".join(str(part) for part in parts)


def normalize_private_key(raw_key: str) -> str:
    """Normalize a raw, escaped, or base64-encoded .p8 private key into PEM."""
    cleaned = raw_key.strip()
    if not cleaned:
        raise ValueError("Empty private key")

    if "BEGIN" not in cleaned:
        try:
            decoded = base64.b64decode(cleaned, validate=False).decode("utf-8")
            if "BEGIN" in decoded:
                cleaned = decoded.strip()
        except Exception as exc:
            raise ValueError("Invalid private key encoding") from exc

    cleaned = cleaned.replace("\r\n", "\n").replace("\\r\\n", "\n").replace("\\n", "\n").strip()
    if "BEGIN" not in cleaned or "PRIVATE KEY" not in cleaned:
        raise ValueError("Invalid PEM private key")
    return cleaned + "\n"


def _read_der_length(data: bytes, offset: int) -> tuple[int, int]:
    if offset >= len(data):
        raise ValueError("Truncated DER length")
    first = data[offset]
    offset += 1
    if first < 0x80:
        return first, offset
    num_bytes = first & 0x7F
    if num_bytes == 0 or offset + num_bytes > len(data):
        raise ValueError("Invalid DER length encoding")
    length = int.from_bytes(data[offset : offset + num_bytes], "big")
    return length, offset + num_bytes


def der_to_raw_ecdsa_p256(der_bytes: bytes) -> bytes:
    """Convert an ASN.1 DER ECDSA signature into raw 64-byte R||S format."""
    if not der_bytes or der_bytes[0] != 0x30:
        raise ValueError("Expected DER SEQUENCE tag")
    seq_len, offset = _read_der_length(der_bytes, 1)
    seq_end = offset + seq_len
    if seq_end > len(der_bytes):
        raise ValueError("DER SEQUENCE exceeds buffer")

    coords: list[bytes] = []
    for _ in range(2):
        if offset >= seq_end or der_bytes[offset] != 0x02:
            raise ValueError("Expected DER INTEGER tag")
        int_len, offset = _read_der_length(der_bytes, offset + 1)
        if int_len <= 0 or offset + int_len > seq_end:
            raise ValueError("Invalid DER INTEGER length")
        val = int.from_bytes(der_bytes[offset : offset + int_len], "big")
        offset += int_len
        if val <= 0 or val.bit_length() > 256:
            raise ValueError("ECDSA P-256 coordinate out of range")
        coords.append(val.to_bytes(32, "big"))

    if offset != seq_end:
        raise ValueError("Unexpected trailing bytes in DER signature")
    return coords[0] + coords[1]


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def generate_asc_jwt(
    issuer_id: str,
    key_id: str,
    private_key_pem: str,
    now: int | None = None,
) -> str:
    """Create a short-lived ES256 JWT for the App Store Connect API using openssl."""
    iat = int(time.time()) if now is None else int(now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": iat,
        "exp": iat + 600,
        "aud": "appstoreconnect-v1",
    }
    enc_header = _b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
    enc_payload = _b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    signing_input = f"{enc_header}.{enc_payload}".encode("ascii")

    tmp_path = ""
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            suffix=".p8",
            delete=False,
        ) as tmp_file:
            tmp_path = tmp_file.name
            tmp_file.write(private_key_pem)
        os.chmod(tmp_path, 0o600)

        proc = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", tmp_path],
            input=signing_input,
            capture_output=True,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError("OpenSSL ES256 signing failed")
    finally:
        if tmp_path and os.path.exists(tmp_path):
            os.remove(tmp_path)

    raw_sig = der_to_raw_ecdsa_p256(proc.stdout)
    return f"{enc_header}.{enc_payload}.{_b64url(raw_sig)}"


def asc_get_json(url: str, jwt_token: str, timeout: int = 30) -> dict[str, Any]:
    """Perform an authenticated GET request against App Store Connect."""
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {jwt_token}",
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_closed_versions(
    bundle_id: str,
    jwt_token: str,
    http_get: Callable[[str, str], dict[str, Any]] = asc_get_json,
) -> list[tuple[str, str]]:
    """Return released or accepted iOS versions and attached build trains."""
    encoded_bundle = urllib.parse.quote(bundle_id, safe="")
    apps_url = (
        f"https://api.appstoreconnect.apple.com/v1/apps"
        f"?filter[bundleId]={encoded_bundle}&limit=1"
    )
    apps_resp = http_get(apps_url, jwt_token)
    apps = apps_resp.get("data") or []
    if not apps:
        return []

    app_id = urllib.parse.quote(str(apps[0]["id"]), safe="")
    versions_url: str | None = (
        f"https://api.appstoreconnect.apple.com/v1/apps/{app_id}/appStoreVersions"
        f"?filter[platform]=IOS&include=build&limit=200"
    )

    closed: list[tuple[str, str]] = []
    while versions_url:
        resp = http_get(versions_url, jwt_token)
        for item in resp.get("data") or []:
            attrs = item.get("attributes") or {}
            state = str(attrs.get("appVersionState") or attrs.get("appStoreState") or "")
            if state not in CLOSED_VERSION_STATES:
                continue

            version_str = attrs.get("versionString")
            if version_str:
                closed.append((str(version_str), state))

            build_ref = ((item.get("relationships") or {}).get("build") or {}).get("data")
            if isinstance(build_ref, dict) and build_ref.get("id"):
                build_id = urllib.parse.quote(str(build_ref["id"]), safe="")
                pre_url = (
                    f"https://api.appstoreconnect.apple.com/v1/builds/"
                    f"{build_id}/preReleaseVersion"
                )
                try:
                    pre_resp = http_get(pre_url, jwt_token)
                    train_version = (
                        (pre_resp.get("data") or {}).get("attributes") or {}
                    ).get("version")
                    if train_version:
                        closed.append((str(train_version), f"{state} (build train)"))
                except (
                    urllib.error.HTTPError,
                    urllib.error.URLError,
                    KeyError,
                    ValueError,
                    OSError,
                ) as exc:
                    print(
                        f"::warning::Could not read preReleaseVersion for closed version "
                        f"{version_str or 'unknown'} ({type(exc).__name__}).",
                        file=sys.stderr,
                    )

        versions_url = (resp.get("links") or {}).get("next")

    return closed


def resolve_ios_version(
    pubspec_version: str,
    closed_versions: list[tuple[str, str]],
) -> dict[str, Any]:
    """Bump patch past the highest released version if pubspec is already closed."""
    parse_version_tuple(pubspec_version)

    max_closed = ""
    max_state = ""
    for ver, state in closed_versions:
        try:
            parse_version_tuple(ver)
        except ValueError:
            continue
        if not max_closed or compare_versions(ver, max_closed) > 0:
            max_closed = ver
            max_state = state

    if max_closed and compare_versions(pubspec_version, max_closed) <= 0:
        return {
            "version": increment_patch(max_closed),
            "pubspec_version": pubspec_version,
            "bumped": True,
            "max_released_version": max_closed,
            "max_released_state": max_state,
        }

    return {
        "version": pubspec_version,
        "pubspec_version": pubspec_version,
        "bumped": False,
        "max_released_version": max_closed,
        "max_released_state": max_state,
    }


def _write_ci_files(
    result: dict[str, Any],
    github_output: str | None,
    github_env: str | None,
) -> None:
    if github_output:
        with open(github_output, "a", encoding="utf-8") as fh:
            fh.write(f"version={result['version']}\n")
            fh.write(f"pubspec_version={result['pubspec_version']}\n")
            fh.write(f"bumped={'true' if result['bumped'] else 'false'}\n")
            fh.write(f"max_released_version={result['max_released_version']}\n")
    if github_env:
        with open(github_env, "a", encoding="utf-8") as fh:
            fh.write(f"VERSION={result['version']}\n")


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for resolving the iOS marketing version in CI."""
    parser = argparse.ArgumentParser(
        description="Check App Store Connect for released iOS versions and resolve next version.",
    )
    parser.add_argument("--bundle-id", required=True, help="Apple Bundle ID")
    parser.add_argument("--pubspec", default="pubspec.yaml", help="Path to pubspec.yaml")
    parser.add_argument(
        "--fail-on-bump",
        action="store_true",
        help="Exit non-zero if pubspec.yaml needs a version bump",
    )
    parser.add_argument("--github-output", help="Path to GITHUB_OUTPUT file")
    parser.add_argument("--github-env", help="Path to GITHUB_ENV file")
    args = parser.parse_args(argv)

    pubspec_version = parse_pubspec_version(args.pubspec)
    fallback = {
        "version": pubspec_version,
        "pubspec_version": pubspec_version,
        "bumped": False,
        "max_released_version": "",
        "max_released_state": "",
    }

    issuer_id = os.environ.get("APPSTORE_ISSUER_ID", "").strip()
    key_id = os.environ.get("APPSTORE_KEY_ID", "").strip()
    raw_key = os.environ.get("APPSTORE_PRIVATE_KEY", "").strip()

    if not issuer_id or not key_id or not raw_key:
        print(
            f"::warning::App Store Connect API credentials missing; skipping "
            f"released-version check and using pubspec.yaml version {pubspec_version}."
        )
        _write_ci_files(fallback, args.github_output, args.github_env)
        return 0

    try:
        pem = normalize_private_key(raw_key)
        jwt_token = generate_asc_jwt(issuer_id, key_id, pem)
        closed_versions = fetch_closed_versions(args.bundle_id, jwt_token)
        result = resolve_ios_version(pubspec_version, closed_versions)
    except urllib.error.HTTPError as exc:
        print(
            f"::warning::Failed to query App Store Connect (HTTPError {exc.code}); "
            f"using pubspec.yaml version {pubspec_version}."
        )
        _write_ci_files(fallback, args.github_output, args.github_env)
        return 0
    except Exception as exc:
        print(
            f"::warning::Failed to query App Store Connect ({type(exc).__name__}); "
            f"using pubspec.yaml version {pubspec_version}."
        )
        _write_ci_files(fallback, args.github_output, args.github_env)
        return 0

    _write_ci_files(result, args.github_output, args.github_env)

    if result["bumped"]:
        max_rel = result["max_released_version"]
        max_state = result["max_released_state"]
        next_ver = result["version"]
        if args.fail_on_bump:
            print(
                f"::error::Version {pubspec_version} is already released/accepted on the "
                f"Apple App Store (highest released: {max_rel}, state: {max_state}). "
                f"Bump pubspec.yaml to at least {next_ver} and update the release tag."
            )
            return 1
        print(
            f"::warning::Version {pubspec_version} is already released/accepted on the "
            f"Apple App Store (highest released: {max_rel}, state: {max_state}). "
            f"Auto-bumping iOS TestFlight version to {next_ver}. Sync pubspec.yaml, "
            f"lib/screens/settings_screen.dart, test/settings_screen_test.dart, and "
            f"CHANGELOG.md to {next_ver}."
        )
    else:
        max_rel = result["max_released_version"] or "none"
        print(
            f"Resolved iOS version {result['version']} "
            f"(pubspec: {pubspec_version}, max released on App Store: {max_rel})."
        )

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
