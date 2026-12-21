"""Command-line entry point for one fixed Phase 4.2 harness campaign."""

from __future__ import annotations

import argparse
from pathlib import Path
import sys

from .ghdl_runner import CampaignRunError, run_campaign


def _repository_root() -> Path:
    return Path(__file__).resolve().parents[2]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Run one fixed B0-B3 VHDL harness suite; scenario_id labels the suite "
            "and does not select or schedule stimulus."
        )
    )
    parser.add_argument("--config", required=True, type=Path, help="campaign YAML file")
    parser.add_argument(
        "--ghdl-executable",
        default="ghdl",
        help="GHDL executable (default: ghdl)",
    )
    parser.add_argument(
        "--run-id",
        help="optional path-safe run ID; must not already exist",
    )
    parser.add_argument(
        "--results-root",
        type=Path,
        help=(
            "campaign output directory (default: "
            "verification/results/phase42)"
        ),
    )
    parser.add_argument(
        "--matrix-entry",
        help="run one named entry from a sensitivity matrix YAML file",
    )
    arguments = parser.parse_args(argv)

    repository_root = _repository_root()
    results_root = arguments.results_root
    if results_root is not None and not results_root.is_absolute():
        results_root = repository_root / results_root

    try:
        result = run_campaign(
            arguments.config,
            repository_root=repository_root,
            results_root=results_root,
            run_id=arguments.run_id,
            matrix_entry=arguments.matrix_entry,
            ghdl_executable=arguments.ghdl_executable,
        )
    except CampaignRunError as exc:
        print(f"Campaign could not be initialized: {exc}", file=sys.stderr)
        return 2
    except OSError as exc:
        print(f"Campaign I/O failure: {exc}", file=sys.stderr)
        return 2

    print(f"Run ID: {result.run_id}")
    print(f"Status: {result.status}")
    print(f"Run directory: {result.run_directory}")
    return result.exit_code


if __name__ == "__main__":
    raise SystemExit(main())
