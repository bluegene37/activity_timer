#!/usr/bin/env python3
"""Check Flutter LCOV line coverage against a minimum percentage floor."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import fnmatch
from pathlib import Path
import sys
from typing import Sequence

# Gene - Dec, 26, 2026: enforce CI line coverage floor on hand-written Dart code
DEFAULT_EXCLUDE_PATTERNS: tuple[str, ...] = ("*.g.dart", "*.freezed.dart")


@dataclass(frozen=True)
class FileCoverage:
    path: str
    lines_hit: int
    lines_found: int

    @property
    def percent(self) -> float:
        if self.lines_found <= 0:
            return 0.0
        return (self.lines_hit / self.lines_found) * 100.0


@dataclass(frozen=True)
class CoverageSummary:
    total_hit: int
    total_found: int
    files: tuple[FileCoverage, ...]
    folder_totals: dict[str, tuple[int, int]]

    @property
    def percent(self) -> float:
        if self.total_found <= 0:
            return 0.0
        return (self.total_hit / self.total_found) * 100.0


def _normalize_path(raw_path: str) -> str:
    cleaned = raw_path.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    return cleaned


def _is_excluded(path: str, exclude_patterns: Sequence[str]) -> bool:
    basename = path.rsplit("/", 1)[-1]
    return any(
        fnmatch.fnmatch(path, pattern) or fnmatch.fnmatch(basename, pattern)
        for pattern in exclude_patterns
    )


def _folder_bucket(path: str) -> str:
    parts = [part for part in path.split("/") if part]
    if len(parts) <= 1:
        return "."
    if len(parts) == 2:
        return parts[0]
    return f"{parts[0]}/{parts[1]}"


def parse_lcov(
    lcov_text: str,
    *,
    exclude_patterns: Sequence[str] = DEFAULT_EXCLUDE_PATTERNS,
) -> CoverageSummary:
    """Parse LCOV text into per-file and per-folder coverage totals."""
    files: list[FileCoverage] = []
    folder_totals: dict[str, list[int]] = {}

    current_path: str | None = None
    lf_value: int | None = None
    lh_value: int | None = None
    da_found = 0
    da_hit = 0

    def flush_record() -> None:
        nonlocal current_path, lf_value, lh_value, da_found, da_hit
        if current_path is None:
            return
        if not _is_excluded(current_path, exclude_patterns):
            found = lf_value if lf_value is not None else da_found
            hit = lh_value if lh_value is not None else da_hit
            files.append(
                FileCoverage(path=current_path, lines_hit=hit, lines_found=found)
            )
            bucket = _folder_bucket(current_path)
            totals = folder_totals.setdefault(bucket, [0, 0])
            totals[0] += hit
            totals[1] += found
        current_path = None
        lf_value = None
        lh_value = None
        da_found = 0
        da_hit = 0

    for raw_line in lcov_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("SF:"):
            current_path = _normalize_path(line[3:])
            lf_value = None
            lh_value = None
            da_found = 0
            da_hit = 0
        elif line.startswith("LF:"):
            lf_value = int(line[3:].strip())
        elif line.startswith("LH:"):
            lh_value = int(line[3:].strip())
        elif line.startswith("DA:"):
            parts = line[3:].split(",")
            if len(parts) >= 2:
                da_found += 1
                if int(parts[1].strip()) > 0:
                    da_hit += 1
        elif line == "end_of_record":
            flush_record()

    flush_record()

    total_hit = sum(entry.lines_hit for entry in files)
    total_found = sum(entry.lines_found for entry in files)
    frozen_folders = {
        folder: (totals[0], totals[1])
        for folder, totals in sorted(folder_totals.items())
    }
    return CoverageSummary(
        total_hit=total_hit,
        total_found=total_found,
        files=tuple(files),
        folder_totals=frozen_folders,
    )


def format_summary(summary: CoverageSummary, min_percent: float) -> str:
    """Format a plain per-folder and overall coverage table."""
    lines = ["Coverage summary (generated *.g.dart excluded):"]
    for folder, (hit, found) in summary.folder_totals.items():
        pct = (hit / found) * 100.0 if found > 0 else 0.0
        lines.append(f"  {folder:<22} {hit:>5}/{found:<5} ({pct:6.2f}%)")
    lines.append(
        f"Total: {summary.total_hit}/{summary.total_found} "
        f"({summary.percent:.2f}%), required floor: {min_percent:.2f}%"
    )
    return "\n".join(lines)


def _parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Enforce a minimum line coverage percentage from an LCOV report."
    )
    parser.add_argument("lcov_path", help="Path to coverage/lcov.info")
    parser.add_argument(
        "--min-percent",
        type=float,
        required=True,
        help="Minimum required overall line coverage percentage (0-100)",
    )
    parser.add_argument(
        "--exclude",
        action="append",
        default=[],
        help="Additional fnmatch pattern to exclude (repeatable)",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    args = _parse_args(argv)
    lcov_path = Path(args.lcov_path)
    if not lcov_path.is_file():
        print(
            f"::error::Coverage file not found: {lcov_path}",
            file=sys.stderr,
        )
        return 2

    patterns = (*DEFAULT_EXCLUDE_PATTERNS, *args.exclude)
    summary = parse_lcov(
        lcov_path.read_text(encoding="utf-8"),
        exclude_patterns=patterns,
    )
    if summary.total_found <= 0:
        print(
            f"::error::No instrumented lines found in {lcov_path} after exclusions.",
            file=sys.stderr,
        )
        return 2

    print(format_summary(summary, args.min_percent))
    if summary.percent + 1e-9 < args.min_percent:
        print(
            f"::error::Line coverage {summary.percent:.2f}% is below "
            f"required floor {args.min_percent:.2f}%.",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
