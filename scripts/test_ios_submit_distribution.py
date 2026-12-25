#!/usr/bin/env python3
"""Unit tests for scripts/ios_submit_distribution.py."""

from __future__ import annotations

import io
import json
import os
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ios_submit_distribution as dist  # noqa: E402


class TestWhatsNewExtraction(unittest.TestCase):
    # Gene - Dec, 25, 2026: test 1.0.6 changelog extraction and match fallback assertion to latest 1.0.6 heading
    def test_extracts_repo_changelog_1_0_6_cleanly(self) -> None:
        text = dist.extract_whats_new(str(REPO_ROOT / "CHANGELOG.md"), "1.0.6")
        self.assertTrue(text)
        self.assertLessEqual(len(text), dist.MAX_WHATS_NEW_LENGTH)
        self.assertNotIn("<!--", text)
        self.assertNotIn("**", text)
        self.assertNotIn("`", text)
        self.assertIn("Added:", text)
        self.assertIn("• ", text)
        self.assertIn("Settings Developer Link", text)

    def test_extracts_repo_changelog_1_0_5_cleanly(self) -> None:
        text = dist.extract_whats_new(str(REPO_ROOT / "CHANGELOG.md"), "1.0.5")
        self.assertTrue(text)
        self.assertLessEqual(len(text), dist.MAX_WHATS_NEW_LENGTH)
        self.assertNotIn("<!--", text)
        self.assertNotIn("**", text)
        self.assertNotIn("`", text)
        self.assertIn("Added:", text)
        self.assertIn("• ", text)
        self.assertIn("Empty Custom Phases", text)

    def test_falls_back_to_latest_section_when_version_missing(self) -> None:
        text = dist.extract_whats_new(str(REPO_ROOT / "CHANGELOG.md"), "1.0.99")
        # self.assertIn("Empty Custom Phases", text)
        self.assertIn("Settings Developer Link", text)

    def test_override_is_used_and_truncated_to_4000_chars(self) -> None:
        long_text = "x" * 4500
        res = dist.extract_whats_new("missing.md", "1.0.5", override=long_text)
        self.assertEqual(len(res), dist.MAX_WHATS_NEW_LENGTH)


class TestBuildPollingAndVersionEnsure(unittest.TestCase):
    def test_wait_for_valid_build_polls_until_valid(self) -> None:
        calls: list[str] = []
        sleeps: list[float] = []
        responses = [
            {"data": [{"id": "b-65", "attributes": {"processingState": "PROCESSING"}}]},
            {"data": [{"id": "b-65", "attributes": {"processingState": "VALID"}}]},
        ]

        def fake_req(method: str, url: str, body=None) -> dict:
            calls.append(f"{method} {url}")
            return responses.pop(0)

        build_id = dist.wait_for_valid_build(
            "6820154948",
            "1.0.5",
            "65",
            fake_req,
            poll_interval=2.0,
            timeout_seconds=30.0,
            sleep_fn=sleeps.append,
        )
        self.assertEqual(build_id, "b-65")
        self.assertEqual(len(calls), 2)
        self.assertEqual(sleeps, [2.0])

    def test_wait_for_valid_build_fails_on_invalid_or_failed(self) -> None:
        def fake_req(method: str, url: str, body=None) -> dict:
            return {"data": [{"id": "b-65", "attributes": {"processingState": "INVALID"}}]}

        with self.assertRaises(RuntimeError):
            dist.wait_for_valid_build("6820154948", "1.0.5", "65", fake_req)

    def test_wait_for_valid_build_times_out(self) -> None:
        def fake_req(method: str, url: str, body=None) -> dict:
            return {"data": []}

        with (
            mock.patch.object(dist.time, "monotonic", side_effect=[0.0, 5.0, 11.0]),
            self.assertRaises(TimeoutError),
        ):
            dist.wait_for_valid_build(
                "6820154948",
                "1.0.5",
                "65",
                fake_req,
                poll_interval=5.0,
                timeout_seconds=10.0,
                sleep_fn=lambda _: None,
            )

    def test_ensure_app_store_version_creates_when_only_released_exists(self) -> None:
        recorded: list[tuple[str, str, dict | None]] = []

        def fake_req(method: str, url: str, body=None) -> dict:
            recorded.append((method, url, body))
            if method == "GET":
                return {
                    "data": [
                        {
                            "id": "v-live",
                            "attributes": {
                                "versionString": "1.0.0",
                                "appVersionState": "READY_FOR_DISTRIBUTION",
                            },
                        }
                    ],
                    "links": {},
                }
            return {"data": {"id": "v-105"}}

        version_id, action = dist.ensure_app_store_version(
            "6820154948",
            "1.0.5",
            "AFTER_APPROVAL",
            fake_req,
        )
        self.assertEqual((version_id, action), ("v-105", "created"))
        self.assertEqual(recorded[1][0], "POST")
        self.assertEqual(
            recorded[1][2]["data"]["attributes"],
            {
                "platform": "IOS",
                "versionString": "1.0.5",
                "releaseType": "AFTER_APPROVAL",
            },
        )

    def test_ensure_app_store_version_reuses_and_patches_editable(self) -> None:
        recorded: list[tuple[str, str, dict | None]] = []

        def fake_req(method: str, url: str, body=None) -> dict:
            recorded.append((method, url, body))
            if method == "GET":
                return {
                    "data": [
                        {
                            "id": "v-edit",
                            "attributes": {
                                "versionString": "1.0.4",
                                "releaseType": "MANUAL",
                                "appVersionState": "PREPARE_FOR_SUBMISSION",
                            },
                        }
                    ],
                    "links": {},
                }
            return {"data": {"id": "v-edit"}}

        version_id, action = dist.ensure_app_store_version(
            "6820154948",
            "1.0.5",
            "AFTER_APPROVAL",
            fake_req,
        )
        self.assertEqual((version_id, action), ("v-edit", "updated"))
        self.assertEqual(recorded[1][0], "PATCH")
        self.assertEqual(
            recorded[1][2]["data"]["attributes"],
            {"versionString": "1.0.5", "releaseType": "AFTER_APPROVAL"},
        )

    def test_ensure_app_store_version_rejects_when_in_review(self) -> None:
        def fake_req(method: str, url: str, body=None) -> dict:
            return {
                "data": [
                    {
                        "id": "v-rev",
                        "attributes": {
                            "versionString": "1.0.5",
                            "appVersionState": "WAITING_FOR_REVIEW",
                        },
                    }
                ],
                "links": {},
            }

        with self.assertRaises(RuntimeError):
            dist.ensure_app_store_version(
                "6820154948",
                "1.0.5",
                "AFTER_APPROVAL",
                fake_req,
            )


class TestMetadataBuildAndReviewSubmission(unittest.TestCase):
    def test_update_whats_new_and_attach_build(self) -> None:
        calls: list[tuple[str, str, dict | None]] = []

        def fake_req(method: str, url: str, body=None) -> dict:
            calls.append((method, url, body))
            if method == "GET":
                return {
                    "data": [
                        {"id": "loc-en", "attributes": {"locale": "en-US"}},
                        {"id": "loc-fr", "attributes": {"locale": "fr-FR"}},
                    ],
                    "links": {},
                }
            return {}

        locales = dist.update_whats_new("v-105", "New features", fake_req)
        dist.attach_build("v-105", "b-65", fake_req)

        self.assertEqual(locales, ["en-US", "fr-FR"])
        self.assertEqual(calls[1][0], "PATCH")
        self.assertEqual(
            calls[1][2]["data"]["attributes"]["whatsNew"],
            "New features",
        )
        self.assertEqual(calls[3][0], "PATCH")
        self.assertTrue(calls[3][1].endswith("/appStoreVersions/v-105/relationships/build"))
        self.assertEqual(
            calls[3][2],
            {"data": {"type": "builds", "id": "b-65"}},
        )

    def test_submit_for_review_creates_new_submission(self) -> None:
        calls: list[tuple[str, str, dict | None]] = []

        def fake_req(method: str, url: str, body=None) -> dict:
            calls.append((method, url, body))
            if method == "GET" and "/reviewSubmissions?" in url:
                return {"data": []}
            if method == "POST" and url.endswith("/reviewSubmissions"):
                return {"data": {"id": "sub-1"}}
            return {}

        sub_id = dist.submit_for_review("6820154948", "v-105", fake_req)
        self.assertEqual(sub_id, "sub-1")
        self.assertEqual(calls[1][0], "POST")
        self.assertEqual(calls[2][0], "POST")
        self.assertTrue(calls[2][1].endswith("/reviewSubmissionItems"))
        self.assertEqual(calls[3][0], "PATCH")
        self.assertEqual(calls[3][2]["data"]["attributes"], {"submitted": True})

    def test_submit_for_review_reuses_draft_without_duplicate_item(self) -> None:
        calls: list[tuple[str, str, dict | None]] = []

        def fake_req(method: str, url: str, body=None) -> dict:
            calls.append((method, url, body))
            if method == "GET" and "/reviewSubmissions?" in url:
                return {"data": [{"id": "sub-draft"}]}
            if method == "GET" and "/reviewSubmissions/sub-draft/items" in url:
                return {
                    "data": [
                        {
                            "id": "item-1",
                            "relationships": {
                                "appStoreVersion": {"data": {"id": "v-105"}},
                            },
                        }
                    ]
                }
            return {}

        sub_id = dist.submit_for_review("6820154948", "v-105", fake_req)
        self.assertEqual(sub_id, "sub-draft")
        self.assertEqual([c[0] for c in calls], ["GET", "GET", "PATCH"])


class TestTokenProviderHttpAndCli(unittest.TestCase):
    def test_token_provider_refreshes_after_480s(self) -> None:
        now = [1000.0]
        issued: list[int] = []

        def fake_jwt(issuer: str, key: str, pem: str, at: int | None = None) -> str:
            issued.append(int(at or 0))
            return f"jwt-{len(issued)}"

        provider = dist.TokenProvider(
            "iss",
            "kid",
            "pem",
            refresh_seconds=480,
            time_fn=lambda: now[0],
            jwt_fn=fake_jwt,
        )
        self.assertEqual(provider.get_token(), "jwt-1")
        now[0] = 1200.0
        self.assertEqual(provider.get_token(), "jwt-1")
        now[0] = 1480.0
        self.assertEqual(provider.get_token(), "jwt-2")
        self.assertEqual(issued, [1000, 1480])

    def test_asc_request_handles_204_and_403_role_hint(self) -> None:
        class EmptyResp:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self) -> bytes:
                return b""

        with mock.patch.object(dist.urllib.request, "urlopen", return_value=EmptyResp()):
            self.assertEqual(
                dist.asc_request("PATCH", "https://example.test", lambda: "secret-jwt"),
                {},
            )

        err_body = json.dumps({
            "errors": [{"code": "FORBIDDEN_ERROR", "title": "Forbidden", "detail": "Role missing"}],
        }).encode("utf-8")
        http_err = urllib.error.HTTPError(
            "https://api.appstoreconnect.apple.com/v1/appStoreVersions",
            403,
            "Forbidden",
            {},
            io.BytesIO(err_body),
        )
        with (
            mock.patch.object(dist.urllib.request, "urlopen", side_effect=http_err),
            self.assertRaises(dist.AscApiError) as ctx,
        ):
            dist.asc_request("POST", "https://api.appstoreconnect.apple.com/v1/appStoreVersions", lambda: "secret-jwt")

        msg = str(ctx.exception)
        self.assertIn("403", msg)
        self.assertIn("App Manager or Admin", msg)
        self.assertNotIn("secret-jwt", msg)

    def test_main_prepare_and_submit_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            gh_out_prepare = Path(tmpdir) / "prepare.out"
            gh_out_submit = Path(tmpdir) / "submit.out"
            env = {
                **os.environ,
                "APPSTORE_ISSUER_ID": "00000000-0000-0000-0000-000000000000",
                "APPSTORE_KEY_ID": "TESTKEY123",
                "APPSTORE_PRIVATE_KEY": "-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n",
            }
            calls: list[tuple[str, str]] = []

            def fake_asc_request(method: str, url: str, get_jwt, body=None, timeout=30):
                calls.append((method, url))
                if method == "GET" and "/apps?" in url:
                    return {"data": [{"id": "6820154948"}]}
                if method == "GET" and "/builds?" in url:
                    return {"data": [{"id": "b-65", "attributes": {"processingState": "VALID"}}]}
                if method == "GET" and "/appStoreVersions?" in url:
                    return {"data": [], "links": {}}
                if method == "POST" and url.endswith("/appStoreVersions"):
                    return {"data": {"id": "v-105"}}
                if method == "GET" and "/appStoreVersionLocalizations?" in url:
                    return {"data": [{"id": "loc-1", "attributes": {"locale": "en-US"}}], "links": {}}
                if method == "POST" and url.endswith("/reviewSubmissions"):
                    return {"data": {"id": "sub-99"}}
                if method == "GET" and "/reviewSubmissions?" in url:
                    return {"data": []}
                return {}

            with (
                mock.patch.dict(os.environ, env, clear=True),
                mock.patch.object(dist, "asc_request", side_effect=fake_asc_request),
            ):
                rc_prep = dist.main([
                    "--bundle-id", "dev.genexis.activitytimer",
                    "--version", "1.0.5",
                    "--build-number", "65",
                    "--mode", "prepare",
                    "--changelog", str(REPO_ROOT / "CHANGELOG.md"),
                    "--github-output", str(gh_out_prepare),
                ])
                prep_calls = list(calls)
                calls.clear()

                rc_sub = dist.main([
                    "--bundle-id", "dev.genexis.activitytimer",
                    "--version", "1.0.5",
                    "--build-number", "65",
                    "--mode", "submit",
                    "--changelog", str(REPO_ROOT / "CHANGELOG.md"),
                    "--github-output", str(gh_out_submit),
                ])

            self.assertEqual(rc_prep, 0)
            self.assertEqual(rc_sub, 0)
            self.assertFalse(any("reviewSubmissions" in url for _, url in prep_calls))
            self.assertIn("distribution_mode=prepare\n", gh_out_prepare.read_text(encoding="utf-8"))
            self.assertIn("submission_id=\n", gh_out_prepare.read_text(encoding="utf-8"))
            sub_out = gh_out_submit.read_text(encoding="utf-8")
            self.assertIn("distribution_mode=submit\n", sub_out)
            self.assertIn("submission_id=sub-99\n", sub_out)


if __name__ == "__main__":
    unittest.main()
