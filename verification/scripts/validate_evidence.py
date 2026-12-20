"""Command-line entry point for Phase 4.2 evidence validation."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

from .evidence_validator import validate_run


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Validate the metadata and CSV integrity of one completed B0-B3 run. "
            "This command does not modify run evidence or calculate metrics."
        )
    )
    parser.add_argument(
        "run_directory",
        nargs="?",
        type=Path,
        help="completed run directory (legacy positional form)",
    )
    parser.add_argument(
        "--run-dir",
        type=Path,
        help="completed run directory",
    )
    parser.add_argument(
        "--report",
        type=Path,
        help="optional JSON report path outside the run directory (must not exist)",
    )
    arguments = parser.parse_args(argv)
    if arguments.run_directory is not None and arguments.run_dir is not None:
        parser.error("positional run_directory and --run-dir are mutually exclusive")
    run_directory = arguments.run_dir or arguments.run_directory
    if run_directory is None:
        parser.error("one of --run-dir or positional run_directory is required")

    try:
        report = validate_run(run_directory)
        serialized = json.dumps(report.as_dict(), indent=2, sort_keys=True) + "\n"
        if arguments.report is None:
            sys.stdout.write(serialized)
        else:
            report_path = arguments.report.resolve()
            resolved_run_directory = run_directory.resolve()
            if (
                report_path == resolved_run_directory
                or resolved_run_directory in report_path.parents
            ):
                print("Report path must be outside the read-only run directory", file=sys.stderr)
                return 2
            with report_path.open("x", encoding="utf-8", newline="\n") as stream:
                stream.write(serialized)
    except (OSError, ValueError) as exc:
        print(f"Evidence validation could not be completed: {exc}", file=sys.stderr)
        return 2

    return 0 if report.valid else 1


if __name__ == "__main__":
    raise SystemExit(main())
