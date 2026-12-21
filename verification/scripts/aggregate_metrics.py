"""Command-line entry point for deterministic Phase 4.2 metric aggregation."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import sys

from .metric_aggregator import MetricAggregationError, aggregate_run


DEFAULT_ANALYSIS_ROOT = Path("verification/results/phase42-analysis")


def _write_snapshot(source: Path, destination: Path, expected_sha256: str) -> None:
    try:
        content = source.read_bytes()
    except OSError as exc:
        raise MetricAggregationError(f"cannot read retention input {source}: {exc}") from exc
    actual_sha256 = hashlib.sha256(content).hexdigest()
    if actual_sha256 != expected_sha256:
        raise MetricAggregationError(f"{source.name} changed while preparing analysis retention")
    try:
        with destination.open("xb") as stream:
            stream.write(content)
    except OSError as exc:
        raise MetricAggregationError(f"cannot create retained artifact {destination}: {exc}") from exc


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Aggregate approved Phase 4.2 metrics for one successfully validated run. "
            "The command does not alter source evidence."
        )
    )
    parser.add_argument("--run-dir", type=Path, required=True, help="completed run directory")
    parser.add_argument(
        "--validation-report",
        type=Path,
        required=True,
        help="clean JSON report produced by validate_evidence",
    )
    parser.add_argument(
        "--eligibility-manifest",
        type=Path,
        required=True,
        help="versioned, predeclared JSON metric eligibility manifest",
    )
    parser.add_argument(
        "--analysis-root",
        type=Path,
        help=(
            "durable analysis root; output is stored exclusively under "
            "<analysis-root>/<run_id>/"
        ),
    )
    parser.add_argument(
        "--output",
        type=Path,
        help=(
            "optional explicit metrics path; must be <new-run-id-directory>/metrics.json. "
            "By default the durable analysis root is used."
        ),
    )
    arguments = parser.parse_args(argv)

    run_directory = arguments.run_dir.resolve()
    validation_report = arguments.validation_report.resolve()
    manifest_path = arguments.eligibility_manifest.resolve()

    try:
        metrics = aggregate_run(run_directory, validation_report, manifest_path)
        run_id = metrics["run"]["run_id"]
        if arguments.output is not None and arguments.analysis_root is not None:
            print("--output and --analysis-root cannot be supplied together", file=sys.stderr)
            return 2
        if arguments.output is not None:
            output_path = arguments.output.resolve()
            analysis_directory = output_path.parent
            if output_path.name != "metrics.json" or analysis_directory.name != run_id:
                print(
                    "explicit output must be <new-run-id-directory>/metrics.json",
                    file=sys.stderr,
                )
                return 2
        else:
            analysis_root = (
                arguments.analysis_root.resolve()
                if arguments.analysis_root is not None
                else DEFAULT_ANALYSIS_ROOT.resolve()
            )
            analysis_directory = analysis_root / run_id
            output_path = analysis_directory / "metrics.json"

        if (
            analysis_directory == run_directory
            or run_directory in analysis_directory.parents
        ):
            print("analysis output must be outside the read-only run directory", file=sys.stderr)
            return 2
        if (
            analysis_directory in validation_report.parents
            or analysis_directory in manifest_path.parents
        ):
            print("analysis output directory must not contain an input file", file=sys.stderr)
            return 2

        analysis_directory.mkdir(parents=True, exist_ok=False)
        provenance = metrics["provenance"]
        evidence_provenance = provenance["original_evidence"]
        implementation_provenance = provenance["aggregation_implementation"]
        validation_snapshot = analysis_directory / "validation_report.json"
        manifest_snapshot = analysis_directory / "eligibility_manifest.json"
        _write_snapshot(
            validation_report,
            validation_snapshot,
            evidence_provenance["validation_report_sha256"],
        )
        _write_snapshot(
            manifest_path,
            manifest_snapshot,
            implementation_provenance["eligibility_manifest_sha256"],
        )
        metrics["retained_artifacts"] = {
            "validation_report": {
                "path": validation_snapshot.name,
                "sha256": evidence_provenance["validation_report_sha256"],
            },
            "eligibility_manifest": {
                "path": manifest_snapshot.name,
                "sha256": implementation_provenance["eligibility_manifest_sha256"],
            },
        }
        serialized = json.dumps(metrics, indent=2, sort_keys=True, allow_nan=False) + "\n"
        with output_path.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(serialized)
    except (MetricAggregationError, OSError, ValueError) as exc:
        print(f"Metric aggregation could not be completed: {exc}", file=sys.stderr)
        return 1
    if metrics["aggregation_status"] == "PARTIAL":
        print("Metric aggregation produced explicit unresolved results", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
