#!/usr/bin/env python3
"""Unit tests for scripts/ios_resolve_version.py."""

from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ios_resolve_version as resolver  # noqa: E402


def _b64url_decode(data: str) -> bytes:
    padding = "=" * ((4 - len(data) % 4) % 4)
    return base64.urlsafe_b64decode(data + padding)


def _raw_ecdsa_p256_to_der(raw_sig: bytes) -> bytes:
    """Encode raw 64-byte R||S back into ASN.1 DER for openssl verification."""
    assert len(raw_sig) == 64

    def encode_int(coord: bytes) -> bytes:
        trimmed = coord.lstrip(b"\x00") or b"\x00"
        if trimmed[0] & 0x80:
            trimmed = b"\x00" + trimmed
        return bytes([0x02, len(trimmed)]) + trimmed

    body = encode_int(raw_sig[:32]) + encode_int(raw_sig[32:])
    return bytes([0x30, len(body)]) + body


class TestVersionParsingAndMath(unittest.TestCase):
    def test_parse_repo_pubspec_version(self) -> None:
        # Gene - Dec, 25, 2026: update expected repo marketing version to 1.0.6
        # self.assertEqual(
        #     resolver.parse_pubspec_version(str(REPO_ROOT / "pubspec.yaml")),
        #     "1.0.5",
        # )
        self.assertEqual(
            resolver.parse_pubspec_version(str(REPO_ROOT / "pubspec.yaml")),
            "1.0.6",
        )

    def test_parse_pubspec_ignores_comments_and_quotes(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            pubspec = Path(tmpdir) / "pubspec.yaml"
            pubspec.write_text(
                "# version: 1.0.0+1\n"
                "name: sample\n"
                "version: '1.2.3+9' # release\n",
                encoding="utf-8",
            )
            self.assertEqual(resolver.parse_pubspec_version(str(pubspec)), "1.2.3")

    def test_compare_and_increment_patch(self) -> None:
        self.assertEqual(resolver.compare_versions("1.0", "1.0.0"), 0)
        self.assertEqual(resolver.compare_versions("1.0.4", "1.0.5"), -1)
        self.assertEqual(resolver.compare_versions("1.0.10", "1.0.9"), 1)
        self.assertEqual(resolver.increment_patch("1.0"), "1.0.1")
        self.assertEqual(resolver.increment_patch("1.0.4"), "1.0.5")
        self.assertEqual(resolver.increment_patch("1.2.9"), "1.2.10")

    def test_normalize_private_key_variants(self) -> None:
        sample_pem = "-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n"
        escaped = "-----BEGIN PRIVATE KEY-----\\nABC\\n-----END PRIVATE KEY-----"
        b64 = base64.b64encode(sample_pem.encode("utf-8")).decode("ascii")
        self.assertEqual(resolver.normalize_private_key(escaped), sample_pem)
        self.assertEqual(resolver.normalize_private_key(b64), sample_pem)


class TestResolveIosVersion(unittest.TestCase):
    def test_bumps_when_build_train_already_released(self) -> None:
        closed = [
            ("1.0.0", "READY_FOR_DISTRIBUTION"),
            ("1.0.4", "READY_FOR_DISTRIBUTION (build train)"),
        ]
        res = resolver.resolve_ios_version("1.0.4", closed)
        self.assertTrue(res["bumped"])
        self.assertEqual(res["version"], "1.0.5")
        self.assertEqual(res["max_released_version"], "1.0.4")

    def test_keeps_version_when_ahead_of_released(self) -> None:
        closed = [
            ("1.0.0", "READY_FOR_DISTRIBUTION"),
            ("1.0.4", "READY_FOR_DISTRIBUTION (build train)"),
        ]
        res = resolver.resolve_ios_version("1.0.5", closed)
        self.assertFalse(res["bumped"])
        self.assertEqual(res["version"], "1.0.5")
        self.assertEqual(res["max_released_version"], "1.0.4")

    def test_bumps_past_pending_developer_release(self) -> None:
        closed = [("1.0.5", "PENDING_DEVELOPER_RELEASE")]
        res = resolver.resolve_ios_version("1.0.5", closed)
        self.assertTrue(res["bumped"])
        self.assertEqual(res["version"], "1.0.6")

    def test_empty_closed_versions_keeps_pubspec(self) -> None:
        res = resolver.resolve_ios_version("1.0.5", [])
        self.assertFalse(res["bumped"])
        self.assertEqual(res["version"], "1.0.5")


class TestFetchClosedVersions(unittest.TestCase):
    def test_extracts_closed_versions_build_train_and_pagination(self) -> None:
        responses = {
            "https://api.appstoreconnect.apple.com/v1/apps?filter[bundleId]=dev.genexis.activitytimer&limit=1": {
                "data": [{"id": "6820154948", "type": "apps"}],
            },
            "https://api.appstoreconnect.apple.com/v1/apps/6820154948/appStoreVersions?filter[platform]=IOS&include=build&limit=200": {
                "data": [
                    {
                        "id": "ver-1",
                        "attributes": {
                            "versionString": "1.0.0",
                            "appVersionState": "READY_FOR_DISTRIBUTION",
                        },
                        "relationships": {
                            "build": {"data": {"id": "build-62", "type": "builds"}},
                        },
                    },
                    {
                        "id": "ver-open",
                        "attributes": {
                            "versionString": "1.0.5",
                            "appVersionState": "PREPARE_FOR_SUBMISSION",
                        },
                    },
                    {
                        "id": "ver-rej",
                        "attributes": {
                            "versionString": "1.0.6",
                            "appVersionState": "REJECTED",
                        },
                    },
                ],
                "links": {
                    "next": "https://api.appstoreconnect.apple.com/v1/apps/6820154948/appStoreVersions?page=2",
                },
            },
            "https://api.appstoreconnect.apple.com/v1/builds/build-62/preReleaseVersion": {
                "data": {
                    "id": "pre-104",
                    "attributes": {"version": "1.0.4"},
                },
            },
            "https://api.appstoreconnect.apple.com/v1/apps/6820154948/appStoreVersions?page=2": {
                "data": [
                    {
                        "id": "ver-legacy",
                        "attributes": {
                            "versionString": "0.9.0",
                            "appStoreState": "READY_FOR_SALE",
                        },
                    },
                    {
                        "id": "ver-review",
                        "attributes": {
                            "versionString": "1.0.7",
                            "appVersionState": "IN_REVIEW",
                        },
                    },
                ],
                "links": {},
            },
        }

        def fake_get(url: str, token: str) -> dict:
            self.assertEqual(token, "jwt-token")
            return responses[url]

        closed = resolver.fetch_closed_versions(
            "dev.genexis.activitytimer",
            "jwt-token",
            http_get=fake_get,
        )
        self.assertEqual(
            closed,
            [
                ("1.0.0", "READY_FOR_DISTRIBUTION"),
                ("1.0.4", "READY_FOR_DISTRIBUTION (build train)"),
                ("0.9.0", "READY_FOR_SALE"),
            ],
        )


class TestJwtSigningAndCli(unittest.TestCase):
    def test_generate_asc_jwt_signs_verifiable_es256_token(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            priv_path = Path(tmpdir) / "priv.pem"
            pub_path = Path(tmpdir) / "pub.pem"
            sig_path = Path(tmpdir) / "sig.der"
            msg_path = Path(tmpdir) / "msg.txt"

            subprocess.run(
                [
                    "openssl",
                    "ecparam",
                    "-name",
                    "prime256v1",
                    "-genkey",
                    "-noout",
                    "-out",
                    str(priv_path),
                ],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [
                    "openssl",
                    "pkey",
                    "-in",
                    str(priv_path),
                    "-pubout",
                    "-out",
                    str(pub_path),
                ],
                check=True,
                capture_output=True,
            )

            pem = priv_path.read_text(encoding="utf-8")
            jwt_token = resolver.generate_asc_jwt(
                "00000000-0000-0000-0000-000000000000",
                "TESTKEY123",
                pem,
                now=1700000000,
            )

            parts = jwt_token.split(".")
            self.assertEqual(len(parts), 3)
            header = json.loads(_b64url_decode(parts[0]))
            payload = json.loads(_b64url_decode(parts[1]))
            raw_sig = _b64url_decode(parts[2])

            self.assertEqual(header, {"alg": "ES256", "kid": "TESTKEY123", "typ": "JWT"})
            self.assertEqual(
                payload,
                {
                    "iss": "00000000-0000-0000-0000-000000000000",
                    "iat": 1700000000,
                    "exp": 1700000600,
                    "aud": "appstoreconnect-v1",
                },
            )
            self.assertEqual(len(raw_sig), 64)

            msg_path.write_bytes(f"{parts[0]}.{parts[1]}".encode("ascii"))
            sig_path.write_bytes(_raw_ecdsa_p256_to_der(raw_sig))

            verify = subprocess.run(
                [
                    "openssl",
                    "dgst",
                    "-sha256",
                    "-verify",
                    str(pub_path),
                    "-signature",
                    str(sig_path),
                    str(msg_path),
                ],
                capture_output=True,
                check=False,
            )
            self.assertEqual(verify.returncode, 0, msg=verify.stderr.decode("utf-8"))

    def test_main_missing_credentials_falls_back_to_pubspec(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            pubspec = Path(tmpdir) / "pubspec.yaml"
            pubspec.write_text("version: 1.0.5+8\n", encoding="utf-8")
            gh_out = Path(tmpdir) / "out.txt"
            gh_env = Path(tmpdir) / "env.txt"

            clean_env = {
                k: v
                for k, v in os.environ.items()
                if k not in {"APPSTORE_ISSUER_ID", "APPSTORE_KEY_ID", "APPSTORE_PRIVATE_KEY"}
            }
            with mock.patch.dict(os.environ, clean_env, clear=True):
                rc = resolver.main([
                    "--bundle-id",
                    "dev.genexis.activitytimer",
                    "--pubspec",
                    str(pubspec),
                    "--github-output",
                    str(gh_out),
                    "--github-env",
                    str(gh_env),
                ])

            self.assertEqual(rc, 0)
            out_text = gh_out.read_text(encoding="utf-8")
            self.assertIn("version=1.0.5\n", out_text)
            self.assertIn("bumped=false\n", out_text)
            self.assertIn("VERSION=1.0.5\n", gh_env.read_text(encoding="utf-8"))

    def test_main_fail_on_bump_exits_nonzero(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            pubspec = Path(tmpdir) / "pubspec.yaml"
            pubspec.write_text("version: 1.0.4+7\n", encoding="utf-8")
            gh_out = Path(tmpdir) / "out.txt"

            env = {
                **os.environ,
                "APPSTORE_ISSUER_ID": "00000000-0000-0000-0000-000000000000",
                "APPSTORE_KEY_ID": "TESTKEY123",
                "APPSTORE_PRIVATE_KEY": "-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n",
            }
            with (
                mock.patch.dict(os.environ, env, clear=True),
                mock.patch.object(resolver, "generate_asc_jwt", return_value="jwt"),
                mock.patch.object(
                    resolver,
                    "fetch_closed_versions",
                    return_value=[("1.0.4", "READY_FOR_DISTRIBUTION")],
                ),
            ):
                rc_fail = resolver.main([
                    "--bundle-id",
                    "dev.genexis.activitytimer",
                    "--pubspec",
                    str(pubspec),
                    "--fail-on-bump",
                    "--github-output",
                    str(gh_out),
                ])
                rc_ok = resolver.main([
                    "--bundle-id",
                    "dev.genexis.activitytimer",
                    "--pubspec",
                    str(pubspec),
                    "--github-output",
                    str(gh_out),
                ])

            self.assertEqual(rc_fail, 1)
            self.assertEqual(rc_ok, 0)
            out_text = gh_out.read_text(encoding="utf-8")
            self.assertIn("version=1.0.5\n", out_text)
            self.assertIn("bumped=true\n", out_text)


if __name__ == "__main__":
    unittest.main()
