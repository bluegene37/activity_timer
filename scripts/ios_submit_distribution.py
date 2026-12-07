#!/usr/bin/env python3
"""Prepare or submit an iOS App Store version via the App Store Connect API."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable

# Gene - Dec, 7, 2026: support opt-in App Store Distribution updates from CI after TestFlight upload
_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

from ios_resolve_version import generate_asc_jwt, normalize_private_key  # noqa: E402

ASC_BASE_URL = "https://api.appstoreconnect.apple.com/v1"
MAX_WHATS_NEW_LENGTH = 4000

EDITABLE_VERSION_STATES = frozenset({
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
    "WAITING_FOR_EXPORT_COMPLIANCE",
})

IN_PROGRESS_REVIEW_STATES = frozenset({
    "WAITING_FOR_REVIEW",
    "IN_REVIEW",
    "PENDING_DEVELOPER_RELEASE",
    "PENDING_APPLE_RELEASE",
    "PROCESSING_FOR_DISTRIBUTION",
    "PROCESSING_FOR_APP_STORE",
    "ACCEPTED",
})


class AscApiError(RuntimeError):
    """Structured error raised on non-2xx App Store Connect API responses."""

    def __init__(self, status: int, details: list[str] | None = None) -> None:
        self.status = status
        self.details = details or []
        parts = [f"App Store Connect API error {status}"]
        if self.details:
            parts.append("; ".join(self.details))
        if status == 403:
            parts.append(
                "Hint: Ensure APPSTORE_KEY_ID has App Manager or Admin role "
                "(Developer keys can only upload to TestFlight)."
            )
        super().__init__(" - ".join(parts))


class TokenProvider:
    """Cache and periodically refresh short-lived App Store Connect ES256 JWTs."""

    def __init__(
        self,
        issuer_id: str,
        key_id: str,
        private_key_pem: str,
        refresh_seconds: int = 480,
        time_fn: Callable[[], float] = time.time,
        jwt_fn: Callable[[str, str, str, int | None], str] = generate_asc_jwt,
    ) -> None:
        self._issuer_id = issuer_id
        self._key_id = key_id
        self._private_key_pem = private_key_pem
        self._refresh_seconds = refresh_seconds
        self._time_fn = time_fn
        self._jwt_fn = jwt_fn
        self._cached_token: str | None = None
        self._issued_at: float = 0.0

    def get_token(self) -> str:
        """Return a valid JWT, refreshing when older than refresh_seconds."""
        now = self._time_fn()
        if (
            self._cached_token is None
            or (now - self._issued_at) >= self._refresh_seconds
        ):
            self._cached_token = self._jwt_fn(
                self._issuer_id,
                self._key_id,
                self._private_key_pem,
                int(now),
            )
            self._issued_at = now
        return self._cached_token

    def __call__(self) -> str:
        return self.get_token()


def _parse_apple_error_details(raw_body: str, status: int, reason: str) -> list[str]:
    try:
        payload = json.loads(raw_body)
    except Exception:
        return [f"HTTP {status} {reason}".strip()]

    errors = payload.get("errors")
    if not isinstance(errors, list) or not errors:
        return [f"HTTP {status} {reason}".strip()]

    details: list[str] = []
    for err in errors:
        if not isinstance(err, dict):
            continue
        code = str(err.get("code") or "").strip()
        title = str(err.get("title") or "").strip()
        detail = str(err.get("detail") or "").strip()
        prefix = f"[{code}] " if code else ""
        text = ": ".join(part for part in (title, detail) if part)
        combined = f"{prefix}{text}".strip()
        if combined:
            details.append(combined)
    return details or [f"HTTP {status} {reason}".strip()]


def asc_request(
    method: str,
    url: str,
    get_jwt: Callable[[], str] | str,
    body: dict[str, Any] | None = None,
    timeout: int = 30,
) -> dict[str, Any]:
    """Perform an authenticated JSON request against App Store Connect."""
    token = get_jwt() if callable(get_jwt) else str(get_jwt)
    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/json",
    }
    data: bytes | None = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode("utf-8")

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read()
            if not raw or not raw.strip():
                return {}
            return json.loads(raw.decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raw_err = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
        details = _parse_apple_error_details(raw_err, exc.code, str(exc.reason or ""))
        raise AscApiError(exc.code, details) from None


def _clean_changelog_section(raw_section: str) -> str:
    cleaned = re.sub(r"<!--.*?-->", "", raw_section, flags=re.DOTALL)
    lines: list[str] = []
    for raw_line in cleaned.splitlines():
        line = raw_line.rstrip()
        if re.match(r"^\s*#{1,6}\s+", line):
            heading = re.sub(r"^\s*#{1,6}\s+", "", line).strip()
            line = f"{heading}:"
        else:
            line = re.sub(r"^(\s*)[-*]\s+", r"\1• ", line)
        line = line.replace("**", "").replace("__", "").replace("`", "")
        lines.append(line)

    text = "\n".join(lines).strip()
    text = re.sub(r"\n{3,}", "\n\n", text)
    if not text:
        return "Bug fixes and improvements."
    return text[:MAX_WHATS_NEW_LENGTH].rstrip()


def extract_whats_new(
    changelog_path: str,
    version: str,
    override: str = "",
) -> str:
    """Extract clean What's New release notes from override text or CHANGELOG.md."""
    if override.strip():
        return override.strip()[:MAX_WHATS_NEW_LENGTH]

    try:
        raw = Path(changelog_path).read_text(encoding="utf-8")
    except OSError:
        return "Bug fixes and improvements."

    section_pattern = re.compile(r"^## \[([^\]]+)\].*$", re.MULTILINE)
    matches = list(section_pattern.finditer(raw))
    if not matches:
        return "Bug fixes and improvements."

    chosen_idx = 0
    for idx, match in enumerate(matches):
        if match.group(1).strip() == version.strip():
            chosen_idx = idx
            break

    start = matches[chosen_idx].end()
    end = (
        matches[chosen_idx + 1].start()
        if chosen_idx + 1 < len(matches)
        else len(raw)
    )
    return _clean_changelog_section(raw[start:end])


def lookup_app_id(
    bundle_id: str,
    request_fn: Callable[..., dict[str, Any]],
) -> str:
    """Resolve the numeric App Store Connect app ID from a bundle identifier."""
    encoded = urllib.parse.quote(bundle_id, safe="")
    resp = request_fn("GET", f"{ASC_BASE_URL}/apps?filter[bundleId]={encoded}&limit=1")
    apps = resp.get("data") or []
    if not apps:
        raise RuntimeError(
            f"App not found in App Store Connect for bundle id {bundle_id}."
        )
    return str(apps[0]["id"])


def wait_for_valid_build(
    app_id: str,
    version_name: str,
    build_number: str,
    request_fn: Callable[..., dict[str, Any]],
    poll_interval: float = 15.0,
    timeout_seconds: float = 900.0,
    sleep_fn: Callable[[float], None] = time.sleep,
) -> str:
    """Wait until the uploaded build finishes Apple processing and reaches VALID."""
    enc_app = urllib.parse.quote(app_id, safe="")
    enc_ver = urllib.parse.quote(version_name, safe="")
    enc_build = urllib.parse.quote(str(build_number), safe="")
    url = (
        f"{ASC_BASE_URL}/builds?filter[app]={enc_app}"
        f"&filter[preReleaseVersion.version]={enc_ver}"
        f"&filter[version]={enc_build}&limit=5"
    )
    deadline = time.monotonic() + timeout_seconds

    while True:
        resp = request_fn("GET", url)
        for item in resp.get("data") or []:
            attrs = item.get("attributes") or {}
            state = str(attrs.get("processingState") or "")
            if state == "VALID":
                return str(item["id"])
            if state in {"FAILED", "INVALID"}:
                raise RuntimeError(
                    f"Build {version_name} ({build_number}) failed Apple processing "
                    f"(state: {state})."
                )

        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError(
                f"Timed out waiting for build {version_name} ({build_number}) "
                f"to become VALID."
            )
        sleep_fn(min(poll_interval, remaining))


def ensure_app_store_version(
    app_id: str,
    version_name: str,
    release_type: str,
    request_fn: Callable[..., dict[str, Any]],
) -> tuple[str, str]:
    """Reuse/update an editable App Store version or create a new iOS version."""
    enc_app = urllib.parse.quote(app_id, safe="")
    next_url: str | None = (
        f"{ASC_BASE_URL}/apps/{enc_app}/appStoreVersions"
        f"?filter[platform]=IOS&limit=200"
    )

    editable_item: dict[str, Any] | None = None
    in_progress_item: dict[str, Any] | None = None

    while next_url:
        resp = request_fn("GET", next_url)
        for item in resp.get("data") or []:
            attrs = item.get("attributes") or {}
            state = str(
                attrs.get("appVersionState") or attrs.get("appStoreState") or ""
            )
            if state in EDITABLE_VERSION_STATES and editable_item is None:
                editable_item = item
            elif state in IN_PROGRESS_REVIEW_STATES and in_progress_item is None:
                in_progress_item = item
        next_url = (resp.get("links") or {}).get("next")

    if editable_item is not None:
        version_id = str(editable_item["id"])
        attrs = editable_item.get("attributes") or {}
        if (
            attrs.get("versionString") != version_name
            or attrs.get("releaseType") != release_type
        ):
            request_fn(
                "PATCH",
                f"{ASC_BASE_URL}/appStoreVersions/{urllib.parse.quote(version_id, safe='')}",
                body={
                    "data": {
                        "type": "appStoreVersions",
                        "id": version_id,
                        "attributes": {
                            "versionString": version_name,
                            "releaseType": release_type,
                        },
                    }
                },
            )
        return version_id, "updated"

    if in_progress_item is not None:
        attrs = in_progress_item.get("attributes") or {}
        active_ver = attrs.get("versionString") or "unknown"
        active_state = (
            attrs.get("appVersionState") or attrs.get("appStoreState") or "unknown"
        )
        raise RuntimeError(
            f"Cannot update App Store Distribution while version {active_ver} "
            f"is active (state: {active_state})."
        )

    created = request_fn(
        "POST",
        f"{ASC_BASE_URL}/appStoreVersions",
        body={
            "data": {
                "type": "appStoreVersions",
                "attributes": {
                    "platform": "IOS",
                    "versionString": version_name,
                    "releaseType": release_type,
                },
                "relationships": {
                    "app": {"data": {"type": "apps", "id": app_id}},
                },
            }
        },
    )
    return str(created["data"]["id"]), "created"


def update_whats_new(
    version_id: str,
    whats_new_text: str,
    request_fn: Callable[..., dict[str, Any]],
) -> list[str]:
    """Update the What's New text on all localizations for an App Store version."""
    enc_ver_id = urllib.parse.quote(version_id, safe="")
    next_url: str | None = (
        f"{ASC_BASE_URL}/appStoreVersions/{enc_ver_id}"
        f"/appStoreVersionLocalizations?limit=50"
    )
    updated_locales: list[str] = []

    while next_url:
        resp = request_fn("GET", next_url)
        for item in resp.get("data") or []:
            loc_id = str(item["id"])
            locale = str(((item.get("attributes") or {}).get("locale")) or loc_id)
            request_fn(
                "PATCH",
                f"{ASC_BASE_URL}/appStoreVersionLocalizations/{urllib.parse.quote(loc_id, safe='')}",
                body={
                    "data": {
                        "type": "appStoreVersionLocalizations",
                        "id": loc_id,
                        "attributes": {"whatsNew": whats_new_text},
                    }
                },
            )
            updated_locales.append(locale)
        next_url = (resp.get("links") or {}).get("next")

    return updated_locales


def attach_build(
    version_id: str,
    build_id: str,
    request_fn: Callable[..., dict[str, Any]],
) -> None:
    """Attach a processed build to an App Store version."""
    enc_ver_id = urllib.parse.quote(version_id, safe="")
    request_fn(
        "PATCH",
        f"{ASC_BASE_URL}/appStoreVersions/{enc_ver_id}/relationships/build",
        body={"data": {"type": "builds", "id": build_id}},
    )


def submit_for_review(
    app_id: str,
    version_id: str,
    request_fn: Callable[..., dict[str, Any]],
) -> str:
    """Attach the App Store version to a review submission and submit to Apple."""
    enc_app = urllib.parse.quote(app_id, safe="")
    drafts_resp = request_fn(
        "GET",
        f"{ASC_BASE_URL}/apps/{enc_app}/reviewSubmissions"
        f"?filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=10",
    )
    drafts = drafts_resp.get("data") or []
    already_attached = False

    if drafts:
        submission_id = str(drafts[0]["id"])
        enc_sub = urllib.parse.quote(submission_id, safe="")
        items_resp = request_fn(
            "GET",
            f"{ASC_BASE_URL}/reviewSubmissions/{enc_sub}/items?limit=50",
        )
        for item in items_resp.get("data") or []:
            ver_ref = (
                ((item.get("relationships") or {}).get("appStoreVersion") or {})
                .get("data")
            )
            if isinstance(ver_ref, dict) and str(ver_ref.get("id") or "") == version_id:
                already_attached = True
                break
    else:
        created_sub = request_fn(
            "POST",
            f"{ASC_BASE_URL}/reviewSubmissions",
            body={
                "data": {
                    "type": "reviewSubmissions",
                    "attributes": {"platform": "IOS"},
                    "relationships": {
                        "app": {"data": {"type": "apps", "id": app_id}},
                    },
                }
            },
        )
        submission_id = str(created_sub["data"]["id"])

    if not already_attached:
        request_fn(
            "POST",
            f"{ASC_BASE_URL}/reviewSubmissionItems",
            body={
                "data": {
                    "type": "reviewSubmissionItems",
                    "relationships": {
                        "reviewSubmission": {
                            "data": {"type": "reviewSubmissions", "id": submission_id},
                        },
                        "appStoreVersion": {
                            "data": {"type": "appStoreVersions", "id": version_id},
                        },
                    },
                }
            },
        )

    enc_sub = urllib.parse.quote(submission_id, safe="")
    request_fn(
        "PATCH",
        f"{ASC_BASE_URL}/reviewSubmissions/{enc_sub}",
        body={
            "data": {
                "type": "reviewSubmissions",
                "id": submission_id,
                "attributes": {"submitted": True},
            }
        },
    )
    return submission_id


def _write_github_output(
    path: str | None,
    version_id: str,
    build_id: str,
    submission_id: str,
    mode: str,
) -> None:
    if not path:
        return
    with open(path, "a", encoding="utf-8") as fh:
        fh.write(f"app_store_version_id={version_id}\n")
        fh.write(f"build_id={build_id}\n")
        fh.write(f"submission_id={submission_id}\n")
        fh.write(f"distribution_mode={mode}\n")


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for App Store Distribution automation."""
    parser = argparse.ArgumentParser(
        description="Update App Store Connect Distribution and optionally submit for review.",
    )
    parser.add_argument("--bundle-id", required=True, help="Apple Bundle ID")
    parser.add_argument("--version", required=True, help="Marketing version (X.Y.Z)")
    parser.add_argument("--build-number", required=True, help="CFBundleVersion build number")
    parser.add_argument(
        "--mode",
        choices=["prepare", "submit"],
        required=True,
        help="prepare updates metadata and build; submit also sends to App Review",
    )
    parser.add_argument(
        "--release-type",
        choices=["AFTER_APPROVAL", "MANUAL"],
        default="AFTER_APPROVAL",
        help="When Apple should release the approved version",
    )
    parser.add_argument("--changelog", default="CHANGELOG.md", help="Path to CHANGELOG.md")
    parser.add_argument("--whats-new", default="", help="Optional What's New override text")
    parser.add_argument(
        "--poll-interval",
        type=float,
        default=15.0,
        help="Seconds between build processing polls",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=900.0,
        help="Max seconds to wait for build processing",
    )
    parser.add_argument("--github-output", help="Path to GITHUB_OUTPUT file")
    args = parser.parse_args(argv)

    issuer_id = os.environ.get("APPSTORE_ISSUER_ID", "").strip()
    key_id = os.environ.get("APPSTORE_KEY_ID", "").strip()
    raw_key = os.environ.get("APPSTORE_PRIVATE_KEY", "").strip()
    if not issuer_id or not key_id or not raw_key:
        print(
            "::error::Missing App Store Connect API credentials "
            "(APPSTORE_ISSUER_ID, APPSTORE_KEY_ID, APPSTORE_PRIVATE_KEY)."
        )
        return 1

    try:
        pem = normalize_private_key(raw_key)
        tokens = TokenProvider(issuer_id, key_id, pem)

        def request_fn(
            method: str,
            url: str,
            body: dict[str, Any] | None = None,
        ) -> dict[str, Any]:
            return asc_request(method, url, tokens, body=body)

        print(f"Looking up App Store Connect app for {args.bundle_id}...")
        app_id = lookup_app_id(args.bundle_id, request_fn)

        print(
            f"Waiting for build {args.version} ({args.build_number}) to reach VALID..."
        )
        build_id = wait_for_valid_build(
            app_id,
            args.version,
            args.build_number,
            request_fn,
            poll_interval=args.poll_interval,
            timeout_seconds=args.timeout,
        )
        print(f"Build ready (id: {build_id}).")

        version_id, action = ensure_app_store_version(
            app_id,
            args.version,
            args.release_type,
            request_fn,
        )
        print(
            f"App Store version {args.version} {action} "
            f"(id: {version_id}, releaseType: {args.release_type})."
        )

        whats_new_text = extract_whats_new(
            args.changelog,
            args.version,
            override=args.whats_new,
        )
        locales = update_whats_new(version_id, whats_new_text, request_fn)
        print(f"Updated What's New for localizations: {', '.join(locales) or 'none'}.")

        attach_build(version_id, build_id, request_fn)
        print(f"Attached build {build_id} to App Store version {version_id}.")

        submission_id = ""
        if args.mode == "submit":
            submission_id = submit_for_review(app_id, version_id, request_fn)
            print(f"Submitted version {args.version} for App Review (submission: {submission_id}).")
        else:
            print(
                f"Prepared version {args.version} in App Store Connect "
                f"(ready for manual submit)."
            )

        _write_github_output(
            args.github_output,
            version_id,
            build_id,
            submission_id,
            args.mode,
        )
        return 0
    except AscApiError as exc:
        print(f"::error::{exc}")
        return 1
    except Exception as exc:
        print(f"::error::App Store Distribution step failed: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
