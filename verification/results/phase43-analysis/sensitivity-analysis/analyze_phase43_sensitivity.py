#!/usr/bin/env python3
"""Build a read-only, denominator-aware analysis of the retained Phase 4.3 runs."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any


EXPECTED_RUNS = {
    "phase43-b1-w1",
    "phase43-b1-w2-r2",
    "phase43-b1-w3",
    "phase43-b2-w1-m2",
    "phase43-b2-w2-m1-r2",
    "phase43-b2-w2-m2",
    "phase43-b2-w2-m3",
    "phase43-b2-w2-m4",
    "phase43-b2-w3-m2",
    "phase43-b3-w1-m2-q3",
    "phase43-b3-w2-m1-q3",
    "phase43-b3-w2-m2-q1",
    "phase43-b3-w2-m2-q3",
    "phase43-b3-w2-m2-q5",
    "phase43-b3-w2-m3-q3",
    "phase43-b3-w2-m4-q3",
    "phase43-b3-w3-m2-q3",
}
METRICS = (
    "scenario_detection_rate",
    "output_masking_success",
    "false_isolation_count",
    "detection_latency",
    "isolation_latency",
    "standby_promotion_latency",
    "degraded_mode_duration",
    "unsafe_valid_output_count",
    "response_completion",
    "model_service_availability",
)
METRIC_LABELS = {
    "scenario_detection_rate": "SDR",
    "output_masking_success": "OM",
    "false_isolation_count": "FI",
    "detection_latency": "DL",
    "isolation_latency": "IL",
    "standby_promotion_latency": "SP",
    "degraded_mode_duration": "DD",
    "unsafe_valid_output_count": "UV",
    "response_completion": "RC",
    "model_service_availability": "MS",
}
EXPECTED_FILES = {
    "phase43-sensitivity-analysis.md",
    "phase43-run-summary.csv",
    "phase43-controlled-contrasts.csv",
    "phase43-event-level-analysis.csv",
    "phase43-promotion-opportunities.csv",
    "phase43-degraded-mode-analysis.csv",
    "phase43-sensitivity-analysis.json",
}
REPLICA_BITS = {"A": 0, "B": 1, "C": 2, "D": 3}
QUALITY_NAMES = ("NOMINAL", "DEGRADED", "INVALID", "RESERVED")
ANALYSIS_BASELINE = "e0cf091bfc795f5d581b2e5b64737fe44185fc5e"
AUDIT_RELATIVE = Path(
    "verification/results/phase43-analysis/aggregation-audit/"
    "phase43-aggregation-audit.md"
)


class AnalysisError(RuntimeError):
    """Raised when an input gate or evidence relationship is inconsistent."""


def canonical(value: Any) -> str:
    return json.dumps(value, ensure_ascii=True, sort_keys=True, separators=(",", ":"), allow_nan=False)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise AnalysisError(f"cannot parse JSON {path}: {exc}") from exc
    if not isinstance(value, dict):
        raise AnalysisError(f"expected a JSON object in {path}")
    return value


def read_csv(path: Path) -> list[dict[str, str]]:
    try:
        with path.open(encoding="utf-8", newline="") as stream:
            return list(csv.DictReader(stream))
    except (OSError, UnicodeError, csv.Error) as exc:
        raise AnalysisError(f"cannot read CSV {path}: {exc}") from exc


def parse_matrix(path: Path) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    """Parse this deliberately small, fixed YAML matrix without a new dependency."""
    header: dict[str, Any] = {}
    profiles: list[dict[str, Any]] = []
    current: dict[str, Any] | None = None
    current_run: dict[str, Any] | None = None
    in_parameter_block = False

    for raw_line in path.read_text(encoding="utf-8").splitlines():
        if not raw_line.strip() or raw_line.lstrip().startswith("#"):
            continue
        indent = len(raw_line) - len(raw_line.lstrip(" "))
        line = raw_line.strip()
        if indent == 0 and ":" in line:
            key, raw_value = line.split(":", 1)
            header[key] = raw_value.strip()
            in_parameter_block = False
            continue
        if indent == 2 and line.endswith(":") and not line.startswith("-"):
            current = {"profile_id": line[:-1], "runs": []}
            profiles.append(current)
            current_run = None
            in_parameter_block = False
            continue
        if current is None:
            continue
        if indent == 4 and line.startswith("scenario_id:"):
            current["scenario_id"] = line.split(":", 1)[1].strip()
            in_parameter_block = False
            continue
        if indent == 6 and line.startswith("- entry_id:"):
            current_run = {
                "entry_id": line.split(":", 1)[1].strip(),
                "parameters": {},
            }
            current["runs"].append(current_run)
            in_parameter_block = False
            continue
        if current_run is None:
            continue
        if indent == 8 and line.startswith("run_id:"):
            current_run["run_id"] = line.split(":", 1)[1].strip()
            in_parameter_block = False
            continue
        if indent == 8 and line.startswith("parameters:"):
            current_run["parameters"] = {}
            inline = line.split(":", 1)[1].strip()
            if inline:
                pairs = re.findall(r"([a-zA-Z_][a-zA-Z_0-9]*):\s*([0-9]+)", inline)
                current_run["parameters"] = {key: int(value) for key, value in pairs}
                if not pairs and inline not in ("{}",):
                    raise AnalysisError(f"cannot parse matrix parameters: {line}")
                in_parameter_block = False
            else:
                in_parameter_block = True
            continue
        if in_parameter_block and indent >= 10:
            match = re.fullmatch(r"([a-zA-Z_][a-zA-Z_0-9]*):\s*([0-9]+)", line)
            if match is None:
                raise AnalysisError(f"cannot parse matrix parameter: {line}")
            current_run["parameters"][match.group(1)] = int(match.group(2))
            continue
        in_parameter_block = False

    if not profiles:
        raise AnalysisError(f"no profiles found in sensitivity matrix {path}")
    return header, profiles


def run_parameters(raw: dict[str, int]) -> dict[str, int]:
    if "lane_response_timeout_cycles" in raw:
        return {
            "W": raw["lane_response_timeout_cycles"],
            "M": raw["mismatch_persistence"],
            "Q": raw["standby_qualify_samples"],
        }
    return {"W": raw["w"], **({"M": raw["m"]} if "m" in raw else {})}


def event_identity(reference: dict[str, Any]) -> tuple[int, str, str]:
    return (
        int(reference["activation_transaction"]),
        str(reference["target_replica"]),
        str(reference["fault_type"]),
    )


def event_identity_json(reference: dict[str, Any]) -> dict[str, Any]:
    return {
        "activation_transaction": int(reference["activation_transaction"]),
        "target_replica": reference["target_replica"],
        "fault_type": reference["fault_type"],
    }


def event_ref_from_csv(event: dict[str, str]) -> dict[str, Any]:
    return {
        "event_index": int(event["event_index"]),
        "observation_id": event["observation_id"],
        "fault_event_id": event["fault_event_id"],
        "cycle_index": int(event["cycle_index"]),
        "transaction_index": (
            None if event["transaction_index"] == "NA" else int(event["transaction_index"])
        ),
    }


def parse_event_key(value: dict[str, Any]) -> tuple[int, str, str]:
    return (int(value["activation_transaction"]), value["target_replica"], value["fault_type"])


def first_iso_transition(
    events: list[dict[str, str]], isolation_transaction: int, target: str
) -> dict[str, str]:
    bit = 1 << REPLICA_BITS[target]
    matches = [
        event
        for event in events
        if event["event_type"] == "ISOLATION_TRANSITION"
        and event["transaction_index"] == str(isolation_transaction)
        and event["replica_id"] == target
        and event["isolated_mask_before"] != "NA"
        and event["isolated_mask_after"] != "NA"
        and not (int(event["isolated_mask_before"], 2) & bit)
        and (int(event["isolated_mask_after"], 2) & bit)
    ]
    if len(matches) != 1:
        raise AnalysisError(
            f"promotion pair ({isolation_transaction}, {target}) maps to "
            f"{len(matches)} isolation transitions"
        )
    return matches[0]


def check_preflight(root: Path) -> dict[str, Any]:
    manifest_path = root / "configs/phase43-eligibility-v1.json"
    matrix_path = root / "configs/phase43-sensitivity-matrix.yaml"
    aggregation_root = root / "verification/results/phase43-analysis/aggregations"
    evidence_root = root / "verification/results/phase43"
    validation_root = root / "verification/results/phase43-analysis/validation-reports"
    manifest = read_json(manifest_path)
    matrix_header, matrix_profiles = parse_matrix(matrix_path)

    head = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()
    if head != ANALYSIS_BASELINE:
        raise AnalysisError(f"HEAD {head} differs from approved baseline {ANALYSIS_BASELINE}")
    if matrix_header.get("cal_offset") != "16" or matrix_header.get("sensitivity_only") != "true":
        raise AnalysisError("sensitivity matrix CAL_OFFSET/sensitivity_only header mismatch")
    if set(manifest.get("runs", {})) != EXPECTED_RUNS or len(manifest.get("runs", {})) != 17:
        raise AnalysisError("eligibility manifest does not contain exactly the approved 17 runs")
    if "phase43-b1-w2" in manifest["runs"]:
        raise AnalysisError("old failed phase43-b1-w2 run is included")

    matrix_runs: list[dict[str, Any]] = []
    for profile in matrix_profiles:
        for item in profile["runs"]:
            matrix_runs.append(
                {
                    **item,
                    "profile_id": profile["profile_id"],
                    "scenario_id": profile["scenario_id"],
                }
            )
    matrix_ids = [item["run_id"] for item in matrix_runs]
    if set(matrix_ids) != EXPECTED_RUNS or len(matrix_ids) != 17:
        raise AnalysisError("sensitivity matrix does not contain exactly the approved run IDs")
    if set(p.name for p in aggregation_root.iterdir() if p.is_dir()) != EXPECTED_RUNS:
        raise AnalysisError("aggregation directory inventory differs from the approved run set")

    manifest_hash = sha256(manifest_path)
    matrix_hash = sha256(matrix_path)
    committed_matrix = subprocess.run(
        ["git", "-C", str(root), "show", f"{ANALYSIS_BASELINE}:configs/phase43-sensitivity-matrix.yaml"],
        check=True,
        capture_output=True,
    ).stdout
    if hashlib.sha256(committed_matrix).hexdigest() != matrix_hash:
        raise AnalysisError("current sensitivity matrix differs from the approved baseline commit")

    runs: dict[str, dict[str, Any]] = {}
    matrix_order: list[str] = []
    for matrix_item in matrix_runs:
        run_id = matrix_item["run_id"]
        matrix_order.append(run_id)
        manifest_entry = manifest["runs"][run_id]
        if (
            manifest_entry["profile_id"] != matrix_item["profile_id"]
            or manifest_entry["scenario_id"] != matrix_item["scenario_id"]
        ):
            raise AnalysisError(f"{run_id}: manifest identity differs from sensitivity matrix")
        if manifest_entry.get("transaction_count") not in (6, 18, 33, 62, 64):
            raise AnalysisError(f"{run_id}: unexpected manifest transaction count")

        run_dir = evidence_root / run_id
        output_dir = aggregation_root / run_id
        metrics_path = output_dir / "metrics.json"
        report_path = validation_root / f"{run_id}.validation.json"
        metrics = read_json(metrics_path)
        report = read_json(report_path)
        metadata = read_json(run_dir / "run_metadata.json")
        retained_manifest = read_json(output_dir / "eligibility_manifest.json")
        retained_report = read_json(output_dir / "validation_report.json")
        if set(p.name for p in output_dir.iterdir()) != {
            "metrics.json",
            "validation_report.json",
            "eligibility_manifest.json",
        }:
            raise AnalysisError(f"{run_id}: unexpected aggregation output files")
        if metrics.get("aggregation_status") != "COMPLETE":
            raise AnalysisError(f"{run_id}: aggregation_status is not COMPLETE")
        if (
            metrics["run"]["run_id"] != run_id
            or metrics["run"]["profile_id"] != matrix_item["profile_id"]
            or metrics["run"]["scenario_id"] != matrix_item["scenario_id"]
            or metadata["run_id"] != run_id
            or metadata["git_commit"] != ANALYSIS_BASELINE
            or metadata.get("git_worktree_clean") is not True
        ):
            raise AnalysisError(f"{run_id}: run identity mismatch")
        raw_parameters = metrics["run"]["campaign_config"]["parameters"]
        if raw_parameters != matrix_item["parameters"]:
            raise AnalysisError(f"{run_id}: aggregation parameters differ from matrix")
        metadata_config = metadata.get("campaign_config", {})
        if (
            metadata_config.get("cal_offset") != 16
            or metadata_config.get("parameters") != matrix_item["parameters"]
            or metadata_config.get("profile_id") != matrix_item["profile_id"]
            or metadata_config.get("scenario_id") != matrix_item["scenario_id"]
        ):
            raise AnalysisError(f"{run_id}: run metadata campaign configuration differs from matrix")
        parameters = run_parameters(raw_parameters)
        if retained_manifest != manifest or retained_report != report:
            raise AnalysisError(f"{run_id}: retained manifest or report differs from source")
        if report.get("run_id") != run_id or report.get("valid") is not True:
            raise AnalysisError(f"{run_id}: validation report identity/status mismatch")
        if report.get("findings") != []:
            raise AnalysisError(f"{run_id}: validation report has findings")

        for metric_name in METRICS:
            manifest_status = manifest_entry["metrics"][metric_name]["status"]
            expected_status = {
                "ELIGIBLE": "CALCULATED",
                "NOT_APPLICABLE": "NOT_APPLICABLE",
                "UNRESOLVED": "UNRESOLVED",
            }[manifest_status]
            if metrics["metrics"].get(metric_name, {}).get("status") != expected_status:
                raise AnalysisError(f"{run_id}: {metric_name} status mismatch")

        provenance = metrics["provenance"]
        original = provenance["original_evidence"]
        implementation = provenance["aggregation_implementation"]
        input_csv_hashes = {
            name: sha256(run_dir / name)
            for name in ("transactions.csv", "replica_records.csv", "events.csv")
        }
        if (
            implementation.get("eligibility_manifest_sha256") != manifest_hash
            or original.get("validation_report_sha256") != sha256(report_path)
            or original.get("csv_sha256") != input_csv_hashes
            or report.get("input_sha256") != input_csv_hashes
            or original.get("run_metadata_sha256") != sha256(run_dir / "run_metadata.json")
            or original.get("campaign_config_sha256") != sha256(run_dir / "campaign.yaml")
            or original.get("git_commit") != ANALYSIS_BASELINE
            or original.get("git_worktree_clean") is not True
        ):
            raise AnalysisError(f"{run_id}: source/provenance hash mismatch")

        transactions = read_csv(run_dir / "transactions.csv")
        replicas = read_csv(run_dir / "replica_records.csv")
        events = read_csv(run_dir / "events.csv")
        transaction_ids = [int(row["transaction_index"]) for row in transactions]
        if transaction_ids != list(range(1, manifest_entry["transaction_count"] + 1)):
            raise AnalysisError(f"{run_id}: transaction population is not contiguous")
        row_counts = {
            "transactions.csv": len(transactions),
            "replica_records.csv": len(replicas),
            "events.csv": len(events),
        }
        if original.get("row_counts") != row_counts or report.get("row_counts") != row_counts:
            raise AnalysisError(f"{run_id}: CSV row counts differ from recorded counts")

        runs[run_id] = {
            "run_id": run_id,
            "profile_id": matrix_item["profile_id"],
            "scenario_id": matrix_item["scenario_id"],
            "entry_id": matrix_item["entry_id"],
            "parameters": parameters,
            "raw_parameters": raw_parameters,
            "manifest": manifest_entry,
            "metrics": metrics["metrics"],
            "metadata": metadata,
            "transactions": transactions,
            "replicas": replicas,
            "events": events,
            "row_counts": row_counts,
            "metrics_path": metrics_path,
            "validation_report_path": report_path,
        }

    if set(runs) != EXPECTED_RUNS:
        raise AnalysisError("preflight failed to load all approved runs")
    return {
        "root": root,
        "manifest_path": manifest_path,
        "matrix_path": matrix_path,
        "manifest": manifest,
        "runs": runs,
        "matrix_order": matrix_order,
        "manifest_sha256": manifest_hash,
        "matrix_sha256": matrix_hash,
    }


def group_specs() -> list[dict[str, Any]]:
    return [
        {
            "group_id": "B1-W",
            "label": "B1 W sensitivity",
            "reference": "phase43-b1-w2-r2",
            "members": ["phase43-b1-w1", "phase43-b1-w2-r2", "phase43-b1-w3"],
            "factor": "W",
        },
        {
            "group_id": "B2-W",
            "label": "B2 W sensitivity (M=2)",
            "reference": "phase43-b2-w2-m2",
            "members": ["phase43-b2-w1-m2", "phase43-b2-w2-m2", "phase43-b2-w3-m2"],
            "factor": "W",
        },
        {
            "group_id": "B2-M",
            "label": "B2 M sensitivity (W=2)",
            "reference": "phase43-b2-w2-m2",
            "members": [
                "phase43-b2-w2-m1-r2",
                "phase43-b2-w2-m2",
                "phase43-b2-w2-m3",
                "phase43-b2-w2-m4",
            ],
            "factor": "M",
        },
        {
            "group_id": "B3-W",
            "label": "B3 W sensitivity (M=2, Q=3)",
            "reference": "phase43-b3-w2-m2-q3",
            "members": [
                "phase43-b3-w1-m2-q3",
                "phase43-b3-w2-m2-q3",
                "phase43-b3-w3-m2-q3",
            ],
            "factor": "W",
        },
        {
            "group_id": "B3-M",
            "label": "B3 M sensitivity (W=2, Q=3)",
            "reference": "phase43-b3-w2-m2-q3",
            "members": [
                "phase43-b3-w2-m1-q3",
                "phase43-b3-w2-m2-q3",
                "phase43-b3-w2-m3-q3",
                "phase43-b3-w2-m4-q3",
            ],
            "factor": "M",
        },
        {
            "group_id": "B3-Q",
            "label": "B3 Q sensitivity (W=2, M=2)",
            "reference": "phase43-b3-w2-m2-q3",
            "members": [
                "phase43-b3-w2-m2-q1",
                "phase43-b3-w2-m2-q3",
                "phase43-b3-w2-m2-q5",
            ],
            "factor": "Q",
        },
    ]


def population_for(run: dict[str, Any], metric_name: str) -> dict[str, Any]:
    block = run["manifest"]["metrics"][metric_name]
    transactions = run["transactions"]
    tx_ids = [int(row["transaction_index"]) for row in transactions]
    if metric_name in (
        "scenario_detection_rate",
        "detection_latency",
        "isolation_latency",
    ):
        return {
            "eligible_events": [event_identity_json(item) for item in block["eligible_events"]],
            "ineligible_events": [event_identity_json(item) for item in block["ineligible_events"]],
        }
    if metric_name == "output_masking_success":
        return {
            "eligible_transactions": list(block["eligible_transactions"]),
            "ineligible_transactions": [
                item["transaction_index"] for item in block["ineligible_transactions"]
            ],
        }
    if metric_name == "false_isolation_count":
        return {
            "eligible_transactions": list(block["eligible_transactions"]),
            "ineligible_transactions": [
                item["transaction_index"] for item in block["ineligible_transactions"]
            ],
            "target_by_transaction": block["target_by_transaction"],
        }
    if metric_name == "standby_promotion_latency":
        return {
            "opportunities": [
                {
                    "isolation_transaction": item["isolation_transaction"],
                    "target_replica": item["target_replica"],
                }
                for item in block["opportunities"]
            ]
        }
    if metric_name == "degraded_mode_duration":
        return {
            "accepted_transaction_indices": tx_ids,
            "reset_aborted_indices": [
                int(row["transaction_index"])
                for row in transactions
                if row["reset_aborted"] == "1"
            ],
        }
    reset_aborted = [
        int(row["transaction_index"])
        for row in transactions
        if row["reset_aborted"] == "1"
    ]
    return {
        "eligibility": "ALL_ACCEPTED",
        "accepted_transaction_indices": tx_ids,
        "reset_aborted_indices": reset_aborted,
        "effective_population_indices": [value for value in tx_ids if value not in reset_aborted],
    }


def metric_detail(run: dict[str, Any], metric_name: str) -> dict[str, Any]:
    output = run["metrics"][metric_name]
    block = run["manifest"]["metrics"][metric_name]
    population = population_for(run, metric_name)
    detail: dict[str, Any] = {
        "status": output["status"],
        "population": population,
        "specification": output.get("specification"),
        "reason": output.get("reason"),
    }
    if metric_name in ("scenario_detection_rate", "output_masking_success"):
        detail.update(
            {
                "value": output.get("value"),
                "numerator": output.get("numerator"),
                "denominator": output.get("denominator"),
            }
        )
    elif metric_name == "false_isolation_count":
        detail.update(
            {
                "false_isolation_count": output.get("false_isolation_count"),
                "eligible_transaction_count": output.get("eligible_transaction_count"),
                "by_transaction": output.get("by_transaction", []),
            }
        )
    elif metric_name in ("detection_latency", "isolation_latency"):
        detail.update(
            {
                "eligible_event_count": output.get("eligible_event_count"),
                "detected_event_count": output.get("detected_event_count"),
                "undetected_event_count": output.get("undetected_event_count"),
                "isolated_event_count": output.get("isolated_event_count"),
                "cycle_latency_summary": output.get("cycle_latency_summary"),
                "transaction_latency_summary": output.get("transaction_latency_summary"),
                "event_latencies_detected_only": output.get("event_latencies_detected_only", []),
                "event_latencies": output.get("event_latencies", []),
                "undetected_events": output.get("undetected_events", []),
                "not_isolated_events": output.get("not_isolated_events", []),
            }
        )
    elif metric_name == "standby_promotion_latency":
        detail.update(
            {
                "opportunity_count": output.get("opportunity_count"),
                "promotion_count": output.get("promotion_count"),
                "qualification_attempt_count": output.get("qualification_attempt_count"),
                "successful_qualifying_transaction_count": output.get(
                    "successful_qualifying_transaction_count"
                ),
                "opportunities": output.get(
                    "opportunities", output.get("eligibility", {}).get("opportunities", [])
                ),
                "promotion_latencies": output.get("promotion_latencies", []),
            }
        )
    elif metric_name == "degraded_mode_duration":
        detail.update(
            {
                "cycle_sampling": output.get("cycle_sampling"),
                "transaction_sampling": output.get("transaction_sampling"),
                "right_censored_at_run_end": output.get("right_censored_at_run_end"),
                "final_observed_mode": output.get("final_observed_mode"),
            }
        )
    elif metric_name == "unsafe_valid_output_count":
        detail.update(
            {
                "unsafe_valid_output_count": output.get("unsafe_valid_output_count"),
                "sequence_mismatch_count": output.get("sequence_mismatch_count"),
                "data_mismatch_count": output.get("data_mismatch_count"),
                "unsafe_transaction_indices": output.get("unsafe_transaction_indices", []),
                "sequence_mismatch_transaction_indices": output.get(
                    "sequence_mismatch_transaction_indices", []
                ),
                "data_mismatch_transaction_indices": output.get(
                    "data_mismatch_transaction_indices", []
                ),
            }
        )
    elif metric_name == "response_completion":
        detail.update(
            {
                "eligible_accepted_requests": output.get("eligible_accepted_requests"),
                "eligible_transaction_indices": output.get("eligible_transaction_indices", []),
                "produced_transaction_indices": output.get("produced_transaction_indices", []),
                "handshaken_transaction_indices": output.get("handshaken_transaction_indices", []),
                "excluded_reset_aborted_transaction_indices": output.get(
                    "excluded_reset_aborted_transaction_indices", []
                ),
                "production_ratio": output.get("production_ratio"),
                "handshake_consumption_ratio": output.get("handshake_consumption_ratio"),
            }
        )
    elif metric_name == "model_service_availability":
        detail.update(
            {
                "eligible_accepted_requests": output.get("eligible_accepted_requests"),
                "valid_result_quality_counts": output.get("valid_result_quality_counts"),
                "valid_result_quality_ratios": output.get("valid_result_quality_ratios"),
                "valid_result_quality_transaction_indices": output.get(
                    "valid_result_quality_transaction_indices"
                ),
                "model_service_ratio": output.get("model_service_ratio"),
                "correct_result_availability": output.get("correct_result_availability"),
                "correct_result_transaction_indices": output.get(
                    "correct_result_transaction_indices", []
                ),
            }
        )
    else:
        raise AnalysisError(f"unhandled metric {metric_name}")
    if block["status"] == "NOT_APPLICABLE" and output.get("value", None) is not None:
        raise AnalysisError(f"{run['run_id']}: N/A {metric_name} has a calculated value")
    return detail


def metric_vector(run: dict[str, Any], metric_name: str) -> dict[str, float | int | None]:
    output = run["metrics"][metric_name]
    if output["status"] == "NOT_APPLICABLE":
        return {}
    if metric_name in ("scenario_detection_rate", "output_masking_success"):
        return {"value": output["value"]}
    if metric_name == "false_isolation_count":
        return {"false_isolation_count": output["false_isolation_count"]}
    if metric_name in ("detection_latency", "isolation_latency"):
        return {
            "mean_cycle_latency": output["cycle_latency_summary"]["mean"],
            "mean_transaction_latency": output["transaction_latency_summary"]["mean"],
        }
    if metric_name == "standby_promotion_latency":
        return {
            "opportunity_count": output.get("opportunity_count", 0),
            "promotion_count": output.get("promotion_count", 0),
            "qualification_attempt_count": output.get("qualification_attempt_count", 0),
            "successful_qualifying_transaction_count": output.get(
                "successful_qualifying_transaction_count", 0
            ),
        }
    if metric_name == "degraded_mode_duration":
        cycles = output.get("cycle_sampling", {}).get("mode_cycles", {})
        transactions = output.get("transaction_sampling", {}).get("mode_transactions", {})
        return {
            "degraded_duplex_cycles": cycles.get("DEGRADED_DUPLEX"),
            "spare_qualifying_cycles": cycles.get("SPARE_QUALIFYING"),
            "combined_mode_cycles": output.get("cycle_sampling", {}).get("combined_mode_cycles"),
            "degraded_duplex_transactions": transactions.get("DEGRADED_DUPLEX"),
            "spare_qualifying_transactions": transactions.get("SPARE_QUALIFYING"),
            "combined_mode_transactions": output.get("transaction_sampling", {}).get(
                "combined_mode_transactions"
            ),
        }
    if metric_name == "unsafe_valid_output_count":
        return {
            "unsafe_valid_output_count": output["unsafe_valid_output_count"],
            "sequence_mismatch_count": output["sequence_mismatch_count"],
            "data_mismatch_count": output["data_mismatch_count"],
        }
    if metric_name == "response_completion":
        return {
            "production_ratio": output["production_ratio"]["value"],
            "handshake_consumption_ratio": output["handshake_consumption_ratio"]["value"],
        }
    if metric_name == "model_service_availability":
        return {
            "model_service_ratio": output["model_service_ratio"]["value"],
            "correct_result_availability": output["correct_result_availability"]["value"],
            **{
                f"{quality.lower()}_quality_ratio": output["valid_result_quality_ratios"][quality][
                    "value"
                ]
                for quality in QUALITY_NAMES
            },
        }
    raise AnalysisError(f"unhandled metric vector {metric_name}")


def metric_population_signature(run: dict[str, Any], metric_name: str) -> Any:
    population = population_for(run, metric_name)
    if metric_name in ("scenario_detection_rate", "detection_latency"):
        return population["eligible_events"]
    if metric_name == "isolation_latency":
        return population["eligible_events"]
    if metric_name in ("output_masking_success", "false_isolation_count"):
        return population["eligible_transactions"]
    if metric_name == "standby_promotion_latency":
        return population["opportunities"]
    if metric_name in ("unsafe_valid_output_count", "response_completion", "model_service_availability"):
        return population["effective_population_indices"]
    return {
        "transactions": len(population["accepted_transaction_indices"]),
        "reset_aborted": population["reset_aborted_indices"],
    }


def round_value(value: Any) -> Any:
    if isinstance(value, float):
        return round(value, 9)
    if isinstance(value, list):
        return [round_value(item) for item in value]
    if isinstance(value, dict):
        return {key: round_value(item) for key, item in value.items()}
    return value


def csv_bytes(headers: list[str], rows: list[dict[str, Any]]) -> bytes:
    from io import StringIO

    stream = StringIO(newline="")
    writer = csv.DictWriter(stream, fieldnames=headers, lineterminator="\n")
    writer.writeheader()
    for row in rows:
        writer.writerow(
            {
                key: (
                    row[key]
                    if isinstance(row.get(key), str)
                    else canonical(round_value(row.get(key)))
                    if isinstance(row.get(key), (dict, list))
                    else row.get(key, "")
                )
                for key in headers
            }
        )
    return stream.getvalue().encode("utf-8")


def run_summary_rows(data: dict[str, Any]) -> list[dict[str, Any]]:
    rows = []
    for run_id in data["matrix_order"]:
        run = data["runs"][run_id]
        for metric_name in METRICS:
            detail = metric_detail(run, metric_name)
            rows.append(
                {
                    "run_id": run_id,
                    "profile_id": run["profile_id"],
                    "scenario_id": run["scenario_id"],
                    "parameters": run["parameters"],
                    "metric": metric_name,
                    "metric_code": METRIC_LABELS[metric_name],
                    "status": detail["status"],
                    "summary_value": metric_vector(run, metric_name),
                    "population": detail["population"],
                    "outcomes": detail,
                }
            )
    return rows


def comparison_interpretation(
    metric_name: str,
    reference: dict[str, Any],
    member: dict[str, Any],
    is_reference: bool,
) -> tuple[str, str]:
    left = reference["metrics"][metric_name]
    right = member["metrics"][metric_name]
    if left["status"] == "NOT_APPLICABLE" or right["status"] == "NOT_APPLICABLE":
        return "NOT_APPLICABLE", "At least one profile/configuration lacks this metric."
    if is_reference:
        return "REFERENCE", "Reference configuration for this one-factor group."
    if metric_name in ("standby_promotion_latency", "degraded_mode_duration"):
        return (
            "NOT_DIRECTLY_COMPARABLE",
            "Opportunity populations or cumulative exposure differ, and no design objective "
            "defines a preferred direction; inspect event/interval detail.",
        )
    if metric_population_signature(reference, metric_name) != metric_population_signature(
        member, metric_name
    ):
        return (
            "NOT_DIRECTLY_COMPARABLE",
            "Eligible event/transaction identity set or observation exposure changed.",
        )
    if metric_name in ("detection_latency", "isolation_latency"):
        ref_out = reference["metrics"][metric_name]
        mem_out = member["metrics"][metric_name]
        if metric_name == "detection_latency":
            ref_ids = [event_identity_json(item) for item in ref_out["event_latencies_detected_only"]]
            mem_ids = [event_identity_json(item) for item in mem_out["event_latencies_detected_only"]]
        else:
            ref_ids = [event_identity_json(item) for item in ref_out["event_latencies"]]
            mem_ids = [event_identity_json(item) for item in mem_out["event_latencies"]]
        if ref_ids != mem_ids:
            return (
                "NOT_DIRECTLY_COMPARABLE",
                "Latency summaries cover different detected/isolated event subsets.",
            )
        ref_vector = metric_vector(reference, metric_name)
        mem_vector = metric_vector(member, metric_name)
        changes = [
            mem_vector[key] - ref_vector[key]
            for key in ref_vector
            if isinstance(mem_vector.get(key), (int, float))
            and isinstance(ref_vector.get(key), (int, float))
        ]
        if not changes or all(change == 0 for change in changes):
            return "UNCHANGED", "Cycle and accepted-transaction latency are unchanged."
        if all(change <= 0 for change in changes) and any(change < 0 for change in changes):
            return "OBSERVED_IMPROVEMENT", "Lower event-level latency; units remain separate."
        if all(change >= 0 for change in changes) and any(change > 0 for change in changes):
            return "OBSERVED_REGRESSION", "Higher event-level latency; units remain separate."
        return (
            "NOT_DIRECTLY_COMPARABLE",
            "Cycle and accepted-transaction latency move in different directions.",
        )
    ref_vector = metric_vector(reference, metric_name)
    mem_vector = metric_vector(member, metric_name)
    if ref_vector == mem_vector:
        return "UNCHANGED", "Observed metric vector is identical to the controlled reference."
    if metric_name == "model_service_availability":
        service_delta = (
            mem_vector.get("model_service_ratio") or 0
        ) - (ref_vector.get("model_service_ratio") or 0)
        correct_delta = (
            mem_vector.get("correct_result_availability") or 0
        ) - (ref_vector.get("correct_result_availability") or 0)
        quality_changed = any(
            mem_vector.get(key) != ref_vector.get(key)
            for key in mem_vector
            if key.endswith("_quality_ratio")
        )
        if service_delta == 0 and correct_delta == 0:
            return (
                "UNCHANGED",
                "Service and correct-result availability are unchanged; quality mix is "
                f"reported separately (changed={str(quality_changed).lower()}).",
            )
        if service_delta >= 0 and correct_delta >= 0 and (
            service_delta > 0 or correct_delta > 0
        ):
            return "OBSERVED_IMPROVEMENT", "Service and correctness components did not regress."
        if service_delta <= 0 and correct_delta <= 0 and (
            service_delta < 0 or correct_delta < 0
        ):
            return "OBSERVED_REGRESSION", "Service and correctness components did not improve."
        return (
            "NOT_DIRECTLY_COMPARABLE",
            "Service and correct-result availability move in different directions.",
        )
    if metric_name in ("scenario_detection_rate", "output_masking_success", "response_completion"):
        key = "value" if metric_name in ("scenario_detection_rate", "output_masking_success") else (
            "production_ratio" if metric_name == "response_completion" else "model_service_ratio"
        )
        diff = (mem_vector.get(key) or 0) - (ref_vector.get(key) or 0)
        return (
            "OBSERVED_IMPROVEMENT" if diff > 0 else "OBSERVED_REGRESSION",
            "Direction applies only to this metric and these deterministic observations.",
        )
    if metric_name in ("false_isolation_count", "unsafe_valid_output_count"):
        key = "false_isolation_count" if metric_name == "false_isolation_count" else "unsafe_valid_output_count"
        diff = (mem_vector.get(key) or 0) - (ref_vector.get(key) or 0)
        return (
            "OBSERVED_IMPROVEMENT" if diff < 0 else "OBSERVED_REGRESSION",
            "Direction applies only to this count and does not establish overall fault tolerance.",
        )
    return "METRIC_SPECIFIC_TRADE_OFF", "Interpret component deltas separately; no global ranking."


def controlled_contrast_rows(data: dict[str, Any]) -> list[dict[str, Any]]:
    rows = []
    for group in group_specs():
        reference = data["runs"][group["reference"]]
        for run_id in group["members"]:
            member = data["runs"][run_id]
            for metric_name in METRICS:
                ref_vector = metric_vector(reference, metric_name)
                member_vector = metric_vector(member, metric_name)
                deltas = {
                    key: (
                        round_value(member_vector[key] - ref_vector[key])
                        if isinstance(member_vector.get(key), (int, float))
                        and isinstance(ref_vector.get(key), (int, float))
                        else None
                    )
                    for key in sorted(set(ref_vector) & set(member_vector))
                }
                status, note = comparison_interpretation(
                    metric_name, reference, member, run_id == group["reference"]
                )
                rows.append(
                    {
                        "group_id": group["group_id"],
                        "group_label": group["label"],
                        "factor_varied": group["factor"],
                        "run_id": run_id,
                        "parameters": member["parameters"],
                        "reference_run_id": group["reference"],
                        "metric": metric_name,
                        "metric_code": METRIC_LABELS[metric_name],
                        "member_status": member["metrics"][metric_name]["status"],
                        "reference_status": reference["metrics"][metric_name]["status"],
                        "member_value": member_vector,
                        "reference_value": ref_vector,
                        "signed_absolute_delta_member_minus_reference": deltas,
                        "population_changed": (
                            metric_population_signature(reference, metric_name)
                            != metric_population_signature(member, metric_name)
                        ),
                        "interpretation": status,
                        "interpretation_note": note,
                        "member_population": population_for(member, metric_name),
                        "reference_population": population_for(reference, metric_name),
                    }
                )
    return rows


def event_level_rows(data: dict[str, Any]) -> list[dict[str, Any]]:
    rows = []
    for run_id in data["matrix_order"]:
        run = data["runs"][run_id]
        blocks = run["manifest"]["metrics"]
        results = run["metrics"]
        identities: dict[tuple[int, str, str], dict[str, Any]] = {}

        def add_reference(metric_name: str, section: str) -> None:
            for reference in blocks[metric_name].get(section, []):
                ident = event_identity(reference)
                entry = identities.setdefault(ident, {"identity": event_identity_json(reference)})
                entry[f"{METRIC_LABELS[metric_name]}_{section}"] = True
                if "reason" in reference:
                    entry[f"{METRIC_LABELS[metric_name]}_{section}_reason"] = reference["reason"]

        for metric_name in ("scenario_detection_rate", "detection_latency", "isolation_latency"):
            add_reference(metric_name, "eligible_events")
            add_reference(metric_name, "ineligible_events")
        activations = [
            event for event in run["events"] if event["event_type"] == "FAULT_ACTIVATION"
        ]

        sdr = results["scenario_detection_rate"]
        for item in sdr.get("detected_events", []):
            identities[event_identity(item)]["detection"] = item.get("detection")
        for item in sdr.get("undetected_events", []):
            identities[event_identity(item)]["detection"] = None
        for item in results["detection_latency"].get("event_latencies_detected_only", []):
            identities[event_identity(item)]["detection_cycle_latency"] = item.get("cycle_latency")
            identities[event_identity(item)]["detection_transaction_latency"] = item.get(
                "transaction_latency"
            )
        for item in results["detection_latency"].get("undetected_events", []):
            identities[event_identity(item)]["detection_undetected"] = True
        for item in results["isolation_latency"].get("event_latencies", []):
            identities[event_identity(item)]["isolation"] = item.get("isolation")
            identities[event_identity(item)]["isolation_cycle_latency"] = item.get(
                "cycle_latency"
            )
            identities[event_identity(item)]["isolation_transaction_latency"] = item.get(
                "transaction_latency"
            )
        for item in results["isolation_latency"].get("not_isolated_events", []):
            identities[event_identity(item)]["isolation"] = None

        for ident in sorted(identities):
            item = identities[ident]
            identity = item["identity"]
            matching_activations = [
                event
                for event in activations
                if int(event["transaction_index"]) == ident[0]
                and event["replica_id"] == ident[1]
                and event["fault_type"] == ident[2]
            ]
            if len(matching_activations) != 1:
                raise AnalysisError(
                    f"{run_id}: event identity {ident} links to "
                    f"{len(matching_activations)} activations"
                )
            activation = matching_activations[0]
            validity_timing: dict[str, int | None] = {
                "commanded_delay_cycles": None,
                "adapted_valid_assert_cycle": None,
                "transaction_close_cycle": None,
                "adapted_minus_close_cycles": None,
            }
            if activation["fault_type"] == "DELAYED_VALIDITY":
                matching_records = [
                    record
                    for record in run["replicas"]
                    if record["fault_event_id"] == activation["fault_event_id"]
                    and int(record["transaction_index"]) == ident[0]
                    and record["replica_id"] == ident[1]
                ]
                if len(matching_records) != 1:
                    raise AnalysisError(
                        f"{run_id}: delayed-validity event {ident} links to "
                        f"{len(matching_records)} replica records"
                    )
                record = matching_records[0]
                close_cycle = int(run["transactions"][ident[0] - 1]["transaction_close_cycle"])
                adapted_cycle = (
                    int(record["adapted_valid_assert_cycle"])
                    if record["adapted_valid_assert_cycle"] != "NA"
                    else None
                )
                validity_timing = {
                    "commanded_delay_cycles": int(record["commanded_delay_cycles"]),
                    "adapted_valid_assert_cycle": adapted_cycle,
                    "transaction_close_cycle": close_cycle,
                    "adapted_minus_close_cycles": (
                        None if adapted_cycle is None else adapted_cycle - close_cycle
                    ),
                }
            rows.append(
                {
                    "run_id": run_id,
                    "profile_id": run["profile_id"],
                    "W": run["parameters"].get("W"),
                    "M": run["parameters"].get("M"),
                    "Q": run["parameters"].get("Q"),
                    **identity,
                    **validity_timing,
                    "SDR_eligible": item.get("SDR_eligible_events", False),
                    "SDR_ineligible_reason": item.get("SDR_ineligible_events_reason"),
                    "DL_eligible": item.get("DL_eligible_events", False),
                    "detection_event": item.get("detection"),
                    "detection_cycle_latency": item.get("detection_cycle_latency"),
                    "detection_transaction_latency": item.get("detection_transaction_latency"),
                    "detection_undetected": item.get("detection_undetected", False),
                    "DL_ineligible_reason": item.get("DL_ineligible_events_reason"),
                    "IL_eligible": item.get("IL_eligible_events", False),
                    "IL_ineligible_reason": item.get("IL_ineligible_events_reason"),
                    "isolation_event": item.get("isolation"),
                    "isolation_cycle_latency": item.get("isolation_cycle_latency"),
                    "isolation_transaction_latency": item.get("isolation_transaction_latency"),
                    "isolation_not_observed": item.get("isolation") is None
                    and item.get("IL_eligible_events", False),
                }
            )
    return rows


def promotion_context(
    run: dict[str, Any], activation: dict[str, str], isolation_transaction: int
) -> tuple[str, str]:
    fault_type = activation["fault_type"]
    if fault_type == "DELAYED_VALIDITY":
        return "W-delay-induced isolation", "W delayed-validity episode"
    identity = (
        int(activation["transaction_index"]),
        activation["replica_id"],
        fault_type,
    )
    reasons = []
    for metric_name in ("scenario_detection_rate", "detection_latency", "isolation_latency"):
        block = run["manifest"]["metrics"][metric_name]
        for reference in block.get("ineligible_events", []):
            if event_identity(reference) == identity:
                reasons.append(reference.get("reason", ""))
    joined = " ".join(reasons).lower()
    if "partial-streak" in joined:
        return "Partial-streak restart", "D suppression overlaps partial-streak active-replica episode"
    if "primary-q" in joined:
        return "Primary-Q qualification", "D suppression overlaps primary-Q active-replica episode"
    if "m-sensitivity" in joined:
        return "M-sensitivity / D-suppression overlay", "D suppression overlaps M-sensitivity episode"
    if fault_type == "DATA_CORRUPTION":
        return "M-sensitivity / D-suppression overlay", (
            f"Active corruption activation at tx {isolation_transaction}; see event-linked source rows"
        )
    raise AnalysisError(
        f"{run['run_id']}: cannot classify promotion opportunity at tx {isolation_transaction}"
    )


def promotion_rows(data: dict[str, Any]) -> list[dict[str, Any]]:
    rows = []
    for run_id in data["matrix_order"]:
        run = data["runs"][run_id]
        if run["profile_id"] != "B3":
            continue
        metric = run["metrics"]["standby_promotion_latency"]
        opportunities = metric.get("opportunities", [])
        events = run["events"]
        for ordinal, opportunity in enumerate(opportunities, start=1):
            isolation_tx = int(opportunity["isolation_transaction"])
            target = opportunity["target_replica"]
            isolation = first_iso_transition(events, isolation_tx, target)
            linked_activations = [
                event
                for event in events
                if event["event_type"] == "FAULT_ACTIVATION"
                and event["fault_event_id"] == isolation["fault_event_id"]
            ]
            if len(linked_activations) != 1:
                raise AnalysisError(
                    f"{run_id}: isolation at {isolation_tx}/{target} links to "
                    f"{len(linked_activations)} FAULT_ACTIVATION events"
                )
            activation = linked_activations[0]
            context, context_reason = promotion_context(run, activation, isolation_tx)
            promotion = opportunity.get("promotion")
            promoted = promotion is not None
            if promoted:
                matching_promotion = [
                    event
                    for event in events
                    if int(event["event_index"]) == int(promotion["event_index"])
                    and event["event_type"] == "PROMOTION_TRANSITION"
                    and event["fault_event_id"] == isolation["fault_event_id"]
                ]
                if len(matching_promotion) != 1:
                    raise AnalysisError(
                        f"{run_id}: promotion reference at {isolation_tx}/{target} "
                        f"matches {len(matching_promotion)} events"
                    )
            attempts = list(opportunity.get("qualification_attempt_transaction_indices", []))
            successes = list(opportunity.get("successful_qualifying_transaction_indices", []))
            success_set = set(successes)
            consecutive_streak = 0
            streak_at_promotion = 0
            for index in attempts:
                if index in success_set:
                    consecutive_streak += 1
                else:
                    consecutive_streak = 0
                if promoted and index == promotion["transaction_index"]:
                    streak_at_promotion = consecutive_streak
            reset_sample_cycle = opportunity.get("reset_sample_cycle")
            censoring = (
                "NONE"
                if promoted
                else "RESET"
                if reset_sample_cycle is not None
                else "RUN_END"
            )
            run_end_events = [
                event for event in events if event["event_type"] == "RUN_END"
            ]
            if len(run_end_events) != 1:
                raise AnalysisError(f"{run_id}: expected exactly one RUN_END event")
            window_end_cycle = (
                int(promotion["cycle_index"])
                if promoted
                else int(reset_sample_cycle)
                if reset_sample_cycle is not None
                else int(run_end_events[0]["cycle_index"])
            )
            suppression_intervals = []
            for suppression in events:
                if not (
                    suppression["event_type"] == "FAULT_ACTIVATION"
                    and suppression["replica_id"] == "D"
                    and suppression["fault_type"] == "VALID_SUPPRESSION"
                ):
                    continue
                terminals = [
                    event
                    for event in events
                    if event["fault_event_id"] == suppression["fault_event_id"]
                    and event["event_type"]
                    in ("FAULT_RESTORATION", "FAULT_RESET_TERMINATION")
                ]
                if len(terminals) > 1:
                    raise AnalysisError(
                        f"{run_id}: suppression {suppression['fault_event_id']} has "
                        f"{len(terminals)} terminal events"
                    )
                terminal = terminals[0] if terminals else None
                end_cycle = (
                    int(terminal["cycle_index"])
                    if terminal is not None
                    else int(run_end_events[0]["cycle_index"])
                )
                start_cycle = int(suppression["cycle_index"])
                if start_cycle <= window_end_cycle and end_cycle >= int(isolation["cycle_index"]):
                    suppression_intervals.append(
                        {
                            "fault_event_id": suppression["fault_event_id"],
                            "activation_event_index": int(suppression["event_index"]),
                            "activation_transaction": (
                                None
                                if suppression["transaction_index"] == "NA"
                                else int(suppression["transaction_index"])
                            ),
                            "start_cycle": start_cycle,
                            "terminal_event_index": (
                                int(terminal["event_index"]) if terminal is not None else None
                            ),
                            "terminal_event_type": (
                                terminal["event_type"] if terminal is not None else "RUN_END"
                            ),
                            "terminal_transaction": (
                                None
                                if terminal is None or terminal["transaction_index"] == "NA"
                                else int(terminal["transaction_index"])
                            ),
                            "end_cycle": end_cycle,
                        }
                    )
            suppression_intervals.sort(
                key=lambda interval: (
                    interval["start_cycle"],
                    interval["activation_event_index"],
                )
            )
            rows.append(
                {
                    "run_id": run_id,
                    "W": run["parameters"]["W"],
                    "M": run["parameters"]["M"],
                    "Q": run["parameters"]["Q"],
                    "opportunity_ordinal": ordinal,
                    "fault_context": context,
                    "fault_context_evidence": context_reason,
                    "fault_event_id": activation["fault_event_id"],
                    "fault_type": activation["fault_type"],
                    "activation_transaction": int(activation["transaction_index"]),
                    "target_replica": target,
                    "isolation_transaction": isolation_tx,
                    "isolation_cycle": int(isolation["cycle_index"]),
                    "promotion_transaction": (
                        promotion["transaction_index"] if promoted else None
                    ),
                    "promotion_cycle": promotion["cycle_index"] if promoted else None,
                    "cycle_latency": opportunity.get("cycle_latency"),
                    "accepted_transaction_latency": opportunity.get(
                        "accepted_transaction_latency"
                    ),
                    "qualification_attempt_count": len(attempts),
                    "qualification_attempt_transactions": attempts,
                    "successful_qualification_count": len(successes),
                    "successful_qualifying_transactions": successes,
                    "failure_or_nonqualifying_transactions": [
                        index for index in attempts if index not in success_set
                    ],
                    "consecutive_success_streak_at_promotion": (
                        streak_at_promotion if promoted else None
                    ),
                    "reset_sample_cycle": reset_sample_cycle,
                    "d_suppression_intervals": suppression_intervals,
                    "promoted": promoted,
                    "right_censored": not promoted,
                    "censoring_event": censoring,
                }
            )
    return rows


def degraded_rows(data: dict[str, Any]) -> list[dict[str, Any]]:
    rows = []
    for run_id in data["matrix_order"]:
        run = data["runs"][run_id]
        output = run["metrics"]["degraded_mode_duration"]
        if output["status"] == "NOT_APPLICABLE":
            rows.append(
                {
                    "run_id": run_id,
                    "profile_id": run["profile_id"],
                    "W": run["parameters"].get("W"),
                    "M": run["parameters"].get("M"),
                    "Q": run["parameters"].get("Q"),
                    "status": "NOT_APPLICABLE",
                    "final_mode": None,
                    "right_censored_at_run_end": None,
                }
            )
            continue
        cycle = output["cycle_sampling"]
        transaction = output["transaction_sampling"]
        rows.append(
            {
                "run_id": run_id,
                "profile_id": run["profile_id"],
                "W": run["parameters"].get("W"),
                "M": run["parameters"].get("M"),
                "Q": run["parameters"].get("Q"),
                "status": output["status"],
                "degraded_duplex_cycles": cycle["mode_cycles"]["DEGRADED_DUPLEX"],
                "spare_qualifying_cycles": cycle["mode_cycles"]["SPARE_QUALIFYING"],
                "combined_mode_cycles": cycle["combined_mode_cycles"],
                "degraded_duplex_transactions": transaction["mode_transactions"][
                    "DEGRADED_DUPLEX"
                ],
                "spare_qualifying_transactions": transaction["mode_transactions"][
                    "SPARE_QUALIFYING"
                ],
                "combined_mode_transactions": transaction["combined_mode_transactions"],
                "counted_intervals": cycle["counted_intervals"],
                "reset_sampled_cycles_excluded": cycle["reset_sampled_cycles_excluded"],
                "final_partial_interval_excluded": cycle["final_partial_interval_excluded"],
                "classified_transactions": transaction["classified_transactions"],
                "final_mode": output["final_observed_mode"],
                "right_censored_at_run_end": output["right_censored_at_run_end"],
            }
        )
    return rows


def number_text(value: Any) -> str:
    if value is None:
        return "—"
    if isinstance(value, float):
        return f"{value:.6f}".rstrip("0").rstrip(".")
    return str(value)


def summary_text(run: dict[str, Any], metric_name: str) -> str:
    output = run["metrics"][metric_name]
    if output["status"] == "NOT_APPLICABLE":
        return f"N/A ({output.get('reason', 'not applicable')})"
    if metric_name in ("scenario_detection_rate", "output_masking_success"):
        return (
            f"{output['numerator']}/{output['denominator']} = "
            f"{number_text(output['value'])}"
        )
    if metric_name == "false_isolation_count":
        return (
            f"{output['false_isolation_count']} false isolations across "
            f"{output['eligible_transaction_count']} eligible transactions"
        )
    if metric_name == "detection_latency":
        return (
            f"{output['detected_event_count']}/{output['eligible_event_count']} detected; "
            f"cycle mean={number_text(output['cycle_latency_summary']['mean'])}, "
            f"transaction mean={number_text(output['transaction_latency_summary']['mean'])}; "
            "means cover detected events only"
        )
    if metric_name == "isolation_latency":
        return (
            f"{output['isolated_event_count']}/{output['eligible_event_count']} isolated; "
            f"cycle mean={number_text(output['cycle_latency_summary']['mean'])}, "
            f"transaction mean={number_text(output['transaction_latency_summary']['mean'])}; "
            "eligible non-isolated events remain in denominator"
        )
    if metric_name == "standby_promotion_latency":
        return (
            f"{output.get('promotion_count', 0)}/{output.get('opportunity_count', 0)} promoted; "
            f"attempts={output.get('qualification_attempt_count', 0)}, "
            f"successful closes={output.get('successful_qualifying_transaction_count', 0)}; "
            "per-opportunity latencies are reported separately"
        )
    if metric_name == "degraded_mode_duration":
        cycle = output["cycle_sampling"]
        trans = output["transaction_sampling"]
        return (
            f"cycles DD/SQ={cycle['mode_cycles']['DEGRADED_DUPLEX']}/"
            f"{cycle['mode_cycles']['SPARE_QUALIFYING']}; "
            f"transactions DD/SQ={trans['mode_transactions']['DEGRADED_DUPLEX']}/"
            f"{trans['mode_transactions']['SPARE_QUALIFYING']}; "
            f"final={output['final_observed_mode']}, "
            f"right-censored={str(output['right_censored_at_run_end']).lower()}"
        )
    if metric_name == "unsafe_valid_output_count":
        return (
            f"{output['unsafe_valid_output_count']} unsafe; sequence="
            f"{output['sequence_mismatch_count']}, data={output['data_mismatch_count']}"
        )
    if metric_name == "response_completion":
        return (
            f"production={output['production_ratio']['numerator']}/"
            f"{output['production_ratio']['denominator']} "
            f"({number_text(output['production_ratio']['value'])}); handshake="
            f"{output['handshake_consumption_ratio']['numerator']}/"
            f"{output['handshake_consumption_ratio']['denominator']} "
            f"({number_text(output['handshake_consumption_ratio']['value'])})"
        )
    if metric_name == "model_service_availability":
        quality = output["valid_result_quality_counts"]
        return (
            f"service={output['model_service_ratio']['numerator']}/"
            f"{output['model_service_ratio']['denominator']} "
            f"({number_text(output['model_service_ratio']['value'])}); "
            f"quality N/D/I/R={quality['NOMINAL']}/{quality['DEGRADED']}/"
            f"{quality['INVALID']}/{quality['RESERVED']}; correct="
            f"{output['correct_result_availability']['numerator']}/"
            f"{output['correct_result_availability']['denominator']}"
        )
    raise AnalysisError(f"unhandled summary {metric_name}")


def short_population(run: dict[str, Any], metric_name: str) -> str:
    population = population_for(run, metric_name)
    if metric_name in ("scenario_detection_rate", "detection_latency", "isolation_latency"):
        return canonical(population["eligible_events"])
    if metric_name in ("output_masking_success", "false_isolation_count"):
        return canonical(population["eligible_transactions"])
    if metric_name == "standby_promotion_latency":
        return canonical(population["opportunities"])
    if metric_name == "degraded_mode_duration":
        return (
            f"accepted={len(population['accepted_transaction_indices'])}; "
            f"reset_aborted={population['reset_aborted_indices']}"
        )
    return (
        f"ALL_ACCEPTED={len(population['accepted_transaction_indices'])}; "
        f"effective={len(population['effective_population_indices'])}; "
        f"reset_aborted={population['reset_aborted_indices']}"
    )


def markdown_report(
    data: dict[str, Any],
    summary_rows: list[dict[str, Any]],
    contrast_rows: list[dict[str, Any]],
    event_rows: list[dict[str, Any]],
    promotion: list[dict[str, Any]],
    degraded: list[dict[str, Any]],
    artifact_hashes: dict[str, str],
    audit_hash: str,
) -> str:
    runs = data["runs"]
    lines = [
        "# Phase 4.3 deterministic parameter sensitivity analysis",
        "",
        "## Executive summary",
        "",
        "This analysis compares the 17 approved deterministic runs only within the predeclared",
        "one-factor groups. It uses retained aggregation outputs and original CSV evidence; it",
        "does not rerun simulations or aggregation. These results describe the configured",
        "simulation model and testbench, not physical hardware or certified avionics.",
        "",
        "No global winner is declared: no acceptance thresholds or design priorities were",
        "provided, and the one-factor design does not establish W×M, W×Q, or M×Q interactions.",
        "A deterministic observation is not a stochastic trial; no significance tests or",
        "confidence intervals are appropriate.",
        "",
        f"- Approved source baseline: `{ANALYSIS_BASELINE}`",
        f"- Runs: {len(runs)}; metric outputs: {len(runs) * len(METRICS)}",
        f"- Manifest SHA-256: `{data['manifest_sha256']}`",
        f"- Sensitivity matrix SHA-256: `{data['matrix_sha256']}`",
        f"- Completed aggregation-audit record SHA-256: `{audit_hash}`",
        "",
        "## Metric status by profile",
        "",
        "| Profile | ELIGIBLE | NOT_APPLICABLE |",
        "|---|---|---|",
        "| B1 | SDR, OM, DL, UV, RC, MS | FI, IL, SP, DD |",
        "| B2 | SDR, OM, FI, DL, IL, DD, UV, RC, MS | SP |",
        "| B3 | All ten metrics | None |",
        "",
        "All per-run output statuses matched the manifest. NOT_APPLICABLE is retained as N/A,",
        "never recoded as a zero.",
        "",
        "## Observed W-delay timing",
        "",
        "The commanded delays are 1, 2, and 3 cycles. The following values come from the",
        "target replica's `adapted_valid_assert_cycle` and the transaction's recorded close",
        "cycle. `adapted − close` is signed: negative is before close, zero is the close cycle,",
        "and positive is after close. These observations explain changes in timeliness and",
        "eligible IL populations; they are not inferred from W alone.",
        "",
        "| Run | Activation tx | Commanded delay | Adapted-valid cycle | Close cycle | Adapted − close |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    w_comparison_runs = {
        run_id
        for group in group_specs()
        if group["group_id"] in ("B1-W", "B2-W", "B3-W")
        for run_id in group["members"]
    }
    for event in event_rows:
        if event["run_id"] not in w_comparison_runs or event["fault_type"] != "DELAYED_VALIDITY":
            continue
        lines.append(
            "| "
            + " | ".join(
                str(event[field]) if event[field] is not None else "—"
                for field in (
                    "run_id",
                    "activation_transaction",
                    "commanded_delay_cycles",
                    "adapted_valid_assert_cycle",
                    "transaction_close_cycle",
                    "adapted_minus_close_cycles",
                )
            )
            + " |"
        )
    lines += [
        "",
        "## Controlled comparison groups",
        "",
        "Each reference is the shared W=2 baseline for the applicable profile and fixed",
        "parameters. A signed delta is member minus reference. Where the population changes,",
        "the numeric delta is descriptive and is marked not directly comparable.",
        "",
    ]
    for group in group_specs():
        lines += [
            f"### {group['label']}",
            "",
            f"Reference: `{group['reference']}`; varied factor: {group['factor']}.",
            "",
            "| Run | Parameters | Metric | Observed value (with denominator/exposure) | Δ vs reference | Interpretation |",
            "|---|---|---|---|---:|---|",
        ]
        for contrast in contrast_rows:
            if contrast["group_id"] != group["group_id"]:
                continue
            run = runs[contrast["run_id"]]
            value = summary_text(run, contrast["metric"])
            delta = canonical(contrast["signed_absolute_delta_member_minus_reference"])
            if delta == "{}":
                delta = "N/A"
            lines.append(
                "| "
                + " | ".join(
                    (
                        contrast["run_id"],
                        canonical(run["parameters"]),
                        contrast["metric_code"],
                        value.replace("|", "\\|"),
                        delta,
                        contrast["interpretation"],
                    )
                )
                + " |"
            )
        lines.append("")

    lines += [
        "### Controlled-group reading notes",
        "",
        "- **B1 W:** detection remains the B1 expected no-diagnosis behavior; output masking",
        "  is reported against the same three fault-affected transactions. B1 isolation, FI,",
        "  promotion, and degraded-mode metrics remain N/A. SDR is 0/3 at W=1,2,3 and OM is",
        "  3/3 throughout. The recorded delayed-validity offsets move from [0,1,2] cycles at",
        "  W1, to [-1,0,1] at W2, to [-2,-1,0] at W3; none produces B1 diagnosis.",
        "- **B2 W:** the eligible event sets and masking opportunities are shown per run;",
        "  in particular, IL's denominator changes with W and includes eligible events that",
        "  were not isolated. With M=2, detection is 6/6, 5/6, 4/6 at W=1,2,3. IL is 3/6,",
        "  3/5, 3/4 isolated respectively; its mean cycle latency is 4, 6, 8, while accepted-",
        "  transaction latency remains 2. OM is 9/9 and FI is zero across 33 transactions.",
        "  The 5/6 SDR is traced to phase43-b2-w2-m2: FE000002(tx3/A) and FE000003(tx5/A)",
        "  are detected, while FE000001(tx1/A) is undetected. This is a separate B2 metric.",
        "- **B2 M:** masking denominators grow with the persistent-fault schedule as M changes.",
        "  An unchanged masking rate does not mean unchanged exposure; the CSV records the exact",
        "  transaction IDs: 6/6, 9/9, 12/12, 15/15 for M=1..4. Detection stays 5/6 and FI",
        "  stays zero over 33 transactions. IL changes from 5/5 isolated (M1) to 3/5 (M2–M4);",
        "  the M2–M4 corruption isolation means rise from 6 to 10 to 14 cycles and from 2 to",
        "  3 to 4 accepted transactions. B2 remains right-censored in DEGRADED_DUPLEX.",
        "- **B3 W:** the IL eligible population changes with W; W-delay isolation cases are",
        "  separated from M/D-suppression episodes. At M2/Q3, SDR is 3/3, 2/3, 1/3 for W1–W3",
        "  and IL denominators are 3, 2, 1 with no observed isolation. Detection cycle means",
        "  are 1, 2, 3; accepted-transaction latency remains 1. OM remains 3/3. The same five",
        "  promotion pairs recur and 2/5 promote; corresponding primary-Q/partial cycle latencies",
        "  change with W while accepted-transaction latencies remain 7/9.",
        "- **B3 M:** M changes isolation opportunities and when the active target is removed;",
        "  W-induced events and Q qualification are retained as separate mechanisms. At W2/Q3,",
        "  SDR remains 2/3. IL isolates the two W-delay events at M1 (2/2) but none at M2–M4",
        "  (0/2); the M/D-suppression episodes are excluded from single-fault IL. Promotion",
        "  opportunity counts are 7,5,5,5 for M1–M4, with 2 promotions each; attempt totals",
        "  are 47,40,35,30. These include reset-censored overlay windows and are not a common",
        "  per-opportunity promotion rate.",
        "- **B3 Q:** Q1 observes only 18 transactions, versus 62 for Q3 and 64 for Q5. Q1 has",
        "  only its primary-Q opportunity and no partial-streak-restart scenario. Its absent",
        "  restart case is structurally N/A, not a zero or failure. Primary-Q promotes at the",
        "  first/third/fifth successful qualifying close for Q1/Q3/Q5 (transactions 13/45/47);",
        "  cycle/accepted-transaction latencies are 20/5, 28/7, 36/9. Q3/Q5 partial restart",
        "  is a separate opportunity, promoting at tx59/63 after failures at tx56/58.",
        "",
        "## Full metric readout",
        "",
        "The population field lists exact event identities or transaction indices where the",
        "manifest defines them. ALL_ACCEPTED expands to the actual accepted indices. Detection",
        "and isolation latency summaries are over detected/isolated events only; their eligible",
        "event denominators remain separately visible.",
        "",
        "| Run | Metric | Status | Observed value | Eligible population / denominator |",
        "|---|---|---|---|---|",
    ]
    for run_id in data["matrix_order"]:
        run = runs[run_id]
        for metric_name in METRICS:
            lines.append(
                "| "
                + " | ".join(
                    (
                        run_id,
                        METRIC_LABELS[metric_name],
                        run["metrics"][metric_name]["status"],
                        summary_text(run, metric_name).replace("|", "\\|"),
                        short_population(run, metric_name).replace("|", "\\|"),
                    )
                )
                + " |"
            )

    lines += [
        "",
        "## B3 promotion opportunities by fault context",
        "",
        "Each row preserves the isolation pair, linked fault activation, promotion event,",
        "qualification-attempt and successful-close identities, and reset/run-end censoring.",
        "No average across the 38 opportunities is used.",
        "",
        "| Run (W/M/Q) | Context | Target | Isolation tx | Promotion tx | Cycle latency | Accepted-tx latency | Attempts | Successful closes | Outcome/censor |",
        "|---|---|---:|---:|---:|---:|---:|---|---|---|",
    ]
    for item in promotion:
        params = f"{item['run_id']} ({item['W']}/{item['M']}/{item['Q']})"
        lines.append(
            "| "
            + " | ".join(
                (
                    params,
                    item["fault_context"],
                    item["target_replica"],
                    str(item["isolation_transaction"]),
                    str(item["promotion_transaction"])
                    if item["promotion_transaction"] is not None
                    else "—",
                    str(item["cycle_latency"]) if item["cycle_latency"] is not None else "—",
                    str(item["accepted_transaction_latency"])
                    if item["accepted_transaction_latency"] is not None
                    else "—",
                    canonical(item["qualification_attempt_transactions"]),
                    canonical(item["successful_qualifying_transactions"]),
                    "PROMOTED"
                    if item["promoted"]
                    else f"RIGHT-CENSORED: {item['censoring_event']}",
                )
            )
            + " |"
        )
    lines += [
        "",
        "Context classification follows the event-linked activation and manifest exclusion",
        "reason: delayed-validity activation → W-delay-induced; M-sensitivity reason with",
        "D suppression → M/D overlay; primary-Q reason → primary-Q; partial-streak reason →",
        "partial-streak restart. The CSV retains each overlapping D VALID_SUPPRESSION activation",
        "and terminal event/cycle within the opportunity's attempt window, as well as reset or",
        "run-end censoring. Q changes the consecutive successful qualification requirement; M",
        "changes when an active replica is isolated and therefore which qualification window",
        "starts. These mechanisms are not pooled.",
        "",
        "## Degraded-mode analysis",
        "",
        "B2 and B3 are analyzed separately. Cycle counts are the retained cycle-sampled mode",
        "intervals; transaction counts use pre-close mode for completed transactions. Reset",
        "sample cycles excluded and classified transaction records are retained in the degraded",
        "mode CSV.",
        "",
        "| Run | Profile | DD cycles | Spare-qualifying cycles | DD transactions | Spare-qualifying transactions | Final mode | Right-censored |",
        "|---|---|---:|---:|---:|---:|---|---|",
    ]
    for item in degraded:
        if item["profile_id"] == "B1":
            continue
        lines.append(
            "| "
            + " | ".join(
                (
                    item["run_id"],
                    item["profile_id"],
                    str(item.get("degraded_duplex_cycles")),
                    str(item.get("spare_qualifying_cycles")),
                    str(item.get("degraded_duplex_transactions")),
                    str(item.get("spare_qualifying_transactions")),
                    str(item.get("final_mode")),
                    str(item.get("right_censored_at_run_end")).lower(),
                )
            )
            + " |"
        )
    lines += [
        "",
        "Every B2 run ends in DEGRADED_DUPLEX and is marked right-censored at run end. B3 ends",
        "nominal, but its earlier DD and SPARE_QUALIFYING durations remain present in the counts.",
        "These are cumulative durations over unequal run windows, not normalized reliability",
        "rates or interchangeable exposure denominators.",
        "",
        "## Metric-specific interpretation and limitations",
        "",
        "- SDR and DL retain all eligible events, including undetected events; latency values",
        "  apply only to detected events. IL retains eligible non-isolated events in its",
        "  denominator and reports no fabricated latency for them.",
        "- OM is a rate over the manifest's predeclared fault-affected transactions. The B2-M",
        "  denominators vary with M and must accompany each rate.",
        "- FI is a count (not a rate) over its manifest transaction set and uses the exact",
        "  target-by-transaction mapping. N/A in B1 is not zero.",
        "- SP is opportunity/event specific. For unpromoted opportunities, reset censoring is",
        "  distinguished from run-end censoring. Cycle and accepted-transaction latencies are",
        "  never combined.",
        "- DD is reported by mode in both cycles and completed transactions. A shorter raw",
        "  duration is not automatically a better result without a specified fault exposure and",
        "  design objective.",
        "- UV is a count; RC reports distinct production and handshake ratios; MS reports valid",
        "  service, quality-specific counts/ratios, and correct-result availability separately.",
        "  In this campaign all 17 transaction CSVs have no reset-aborted requests.",
        "- UV/MS full denominator identities are reconstructed from transactions.csv because",
        "  their aggregated schemas retain the denominator and outcome identities, not a separate",
        "  duplicate full-population list.",
        "- These deterministic runs support no statistical significance or confidence claims.",
        "  No universal optimum or parameter interaction is inferred.",
        "",
        "## Provenance and generated-file hashes",
        "",
        f"- Manifest: `{data['manifest_sha256']}`",
        f"- Sensitivity matrix: `{data['matrix_sha256']}`",
    ]
    for name, digest in sorted(artifact_hashes.items()):
        lines.append(f"- `{name}`: `{digest}`")
    lines += [
        "",
        "The aggregation-audit record is reconstructed from the completed audit result; this",
        "analysis does not claim that regenerating this record constitutes a new independent",
        "semantic audit.",
        "",
    ]
    return "\n".join(lines)


def build_outputs(data: dict[str, Any], driver_path: Path) -> tuple[dict[str, bytes], bytes]:
    summary = run_summary_rows(data)
    contrasts = controlled_contrast_rows(data)
    events = event_level_rows(data)
    promotions = promotion_rows(data)
    degraded = degraded_rows(data)
    source_hashes = {
        "manifest": data["manifest_sha256"],
        "sensitivity_matrix": data["matrix_sha256"],
        "metrics_json": {
            run_id: sha256(data["runs"][run_id]["metrics_path"])
            for run_id in data["matrix_order"]
        },
    }
    audit_text = aggregation_audit_text(data)
    audit_bytes = audit_text.encode("utf-8")
    audit_hash = hashlib.sha256(audit_bytes).hexdigest()

    csvs = {
        "phase43-run-summary.csv": csv_bytes(
            [
                "run_id",
                "profile_id",
                "scenario_id",
                "parameters",
                "metric",
                "metric_code",
                "status",
                "summary_value",
                "population",
                "outcomes",
            ],
            summary,
        ),
        "phase43-controlled-contrasts.csv": csv_bytes(
            [
                "group_id",
                "group_label",
                "factor_varied",
                "run_id",
                "parameters",
                "reference_run_id",
                "metric",
                "metric_code",
                "member_status",
                "reference_status",
                "member_value",
                "reference_value",
                "signed_absolute_delta_member_minus_reference",
                "population_changed",
                "interpretation",
                "interpretation_note",
                "member_population",
                "reference_population",
            ],
            contrasts,
        ),
        "phase43-event-level-analysis.csv": csv_bytes(
            [
                "run_id",
                "profile_id",
                "W",
                "M",
                "Q",
                "activation_transaction",
                "target_replica",
                "fault_type",
                "commanded_delay_cycles",
                "adapted_valid_assert_cycle",
                "transaction_close_cycle",
                "adapted_minus_close_cycles",
                "SDR_eligible",
                "SDR_ineligible_reason",
                "DL_eligible",
                "detection_event",
                "detection_cycle_latency",
                "detection_transaction_latency",
                "detection_undetected",
                "DL_ineligible_reason",
                "IL_eligible",
                "IL_ineligible_reason",
                "isolation_event",
                "isolation_cycle_latency",
                "isolation_transaction_latency",
                "isolation_not_observed",
            ],
            events,
        ),
        "phase43-promotion-opportunities.csv": csv_bytes(
            [
                "run_id",
                "W",
                "M",
                "Q",
                "opportunity_ordinal",
                "fault_context",
                "fault_context_evidence",
                "fault_event_id",
                "fault_type",
                "activation_transaction",
                "target_replica",
                "isolation_transaction",
                "isolation_cycle",
                "promotion_transaction",
                "promotion_cycle",
                "cycle_latency",
                "accepted_transaction_latency",
                "qualification_attempt_count",
                "qualification_attempt_transactions",
                "successful_qualification_count",
                "successful_qualifying_transactions",
                "failure_or_nonqualifying_transactions",
                "consecutive_success_streak_at_promotion",
                "reset_sample_cycle",
                "d_suppression_intervals",
                "promoted",
                "right_censored",
                "censoring_event",
            ],
            promotions,
        ),
        "phase43-degraded-mode-analysis.csv": csv_bytes(
            [
                "run_id",
                "profile_id",
                "W",
                "M",
                "Q",
                "status",
                "degraded_duplex_cycles",
                "spare_qualifying_cycles",
                "combined_mode_cycles",
                "degraded_duplex_transactions",
                "spare_qualifying_transactions",
                "combined_mode_transactions",
                "counted_intervals",
                "reset_sampled_cycles_excluded",
                "final_partial_interval_excluded",
                "classified_transactions",
                "final_mode",
                "right_censored_at_run_end",
            ],
            degraded,
        ),
    }
    hashes_before_json = {
        "analyze_phase43_sensitivity.py": sha256(driver_path),
        AUDIT_RELATIVE.name: audit_hash,
        **{
            name: hashlib.sha256(content).hexdigest()
            for name, content in csvs.items()
        },
    }
    markdown = markdown_report(
        data,
        summary,
        contrasts,
        events,
        promotions,
        degraded,
        hashes_before_json,
        audit_hash,
    ).encode("utf-8")
    hashes_before_json["phase43-sensitivity-analysis.md"] = hashlib.sha256(markdown).hexdigest()

    structured = {
        "analysis_schema_version": "1.0",
        "analysis_type": "deterministic_one_factor_sensitivity",
        "baseline_commit": ANALYSIS_BASELINE,
        "interpretation_scope": (
            "Retained deterministic simulation outputs only; no stochastic inference, "
            "certification claim, universal optimum, or cross-factor interaction claim."
        ),
        "preflight": {
            "approved_run_count": 17,
            "metric_output_count": 170,
            "old_failed_run_excluded": True,
            "all_aggregation_status_complete": True,
            "all_manifest_statuses_match": True,
            "manifest_sha256": data["manifest_sha256"],
            "sensitivity_matrix_sha256": data["matrix_sha256"],
        },
        "source_sha256": source_hashes,
        "aggregation_audit_record": {
            "path": str(AUDIT_RELATIVE),
            "sha256": audit_hash,
            "reconstructed_from_completed_audit": True,
            "new_independent_audit_claimed": False,
        },
        "controlled_groups": group_specs(),
        "structural_case_status": {
            "B3_W2_M2_Q1_partial_streak_restart": {
                "status": "NOT_APPLICABLE",
                "reason": (
                    "The Q1 retained run has 18 transactions and contains no partial-streak "
                    "restart opportunity; absence is not zero or failure."
                ),
            }
        },
        "runs": [
            {
                "run_id": run_id,
                "profile_id": data["runs"][run_id]["profile_id"],
                "scenario_id": data["runs"][run_id]["scenario_id"],
                "parameters": data["runs"][run_id]["parameters"],
                "transaction_count": data["runs"][run_id]["row_counts"]["transactions.csv"],
                "row_counts": data["runs"][run_id]["row_counts"],
                "metrics": {
                    name: metric_detail(data["runs"][run_id], name) for name in METRICS
                },
            }
            for run_id in data["matrix_order"]
        ],
        "controlled_contrasts": contrasts,
        "event_level_analysis": events,
        "promotion_opportunities": promotions,
        "degraded_mode_analysis": degraded,
        "audit_summary": {
            "runs_audited": 17,
            "metric_outputs_audited": 170,
            "status_mismatches": 0,
            "event_population_mismatches": 0,
            "transaction_population_mismatches": 0,
            "promotion_mismatches": 0,
            "numerator_denominator_mismatches": 0,
            "independent_calculation_mismatches": 0,
        },
        "generated_artifact_sha256_excluding_this_json": hashes_before_json,
        "hash_note": (
            "This JSON records hashes for the driver and generated report artifacts other than "
            "itself; its own SHA-256 is reported externally to avoid a self-referential hash."
        ),
    }
    json_bytes = (
        json.dumps(round_value(structured), ensure_ascii=True, sort_keys=True, indent=2, allow_nan=False)
        + "\n"
    ).encode("utf-8")
    outputs = {
        **csvs,
        "phase43-sensitivity-analysis.md": markdown,
        "phase43-sensitivity-analysis.json": json_bytes,
    }
    return outputs, audit_bytes


def aggregation_audit_text(data: dict[str, Any]) -> str:
    return "\n".join(
        [
            "# Phase 4.3 aggregation semantic-audit record",
            "",
            "## Record status",
            "",
            "**PASS — reconstructed from the completed post-aggregation audit result.**",
            "This file records the completed audit outcome and is not a claim that generating",
            "this record reran or newly performed an independent semantic audit.",
            "",
            f"- Approved baseline: `{ANALYSIS_BASELINE}`",
            f"- Approved runs: {len(data['runs'])}",
            f"- Metric outputs: {len(data['runs']) * len(METRICS)}",
            "- Status mismatches: 0",
            "- Event-population mismatches: 0",
            "- Transaction-population mismatches: 0",
            "- Promotion mismatches: 0",
            "- Numerator/denominator mismatches: 0",
            "- Independent calculation mismatches: 0",
            "",
            "## Recorded checks",
            "",
            "- The eligibility manifest contains exactly the 17 approved run IDs and excludes",
            "  the old failed `phase43-b1-w2` run.",
            "- All ten metric statuses in each output match manifest eligibility; N/A remains",
            "  distinct from calculated zero.",
            "- SDR/DL eligible event populations match; IL populations match the manifest and",
            "  retain eligible non-isolated events. B3 M/Q multi-fault exclusions remain excluded.",
            "- OM, FI, target overrides, and ALL_ACCEPTED populations were checked by identity;",
            "  the B2 and B3 specific denominators and exclusions were preserved.",
            "- All 38 B3 opportunity pairs map to their manifest pair and one isolation transition;",
            "  promotion event sequences and qualification records were checked per opportunity.",
            "- B2 final DEGRADED_DUPLEX intervals are right-censored at run end. B3 retains earlier",
            "  degraded intervals despite final nominal mode; reset exclusions were preserved.",
            "- Run identity, CSV row counts and hashes, validation-report and manifest snapshots,",
            "  source commit, and clean-worktree provenance matched.",
            "",
            "## Current read-only preflight",
            "",
            f"- Manifest SHA-256: `{data['manifest_sha256']}`",
            f"- Sensitivity matrix SHA-256: `{data['matrix_sha256']}`",
            "- Every current aggregation remains COMPLETE and its metric statuses match the",
            "  manifest. Per-run evidence and aggregation files were only read.",
            "",
        ]
    )


def write_exclusive(path: Path, content: bytes) -> None:
    try:
        with path.open("xb") as stream:
            stream.write(content)
    except FileExistsError as exc:
        raise AnalysisError(f"refusing to overwrite existing output: {path}") from exc


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir",
        type=Path,
        help="new empty output directory (default: this script's directory)",
    )
    parser.add_argument(
        "--verify-existing",
        action="store_true",
        help="rebuild in memory and verify all generated files without writing them",
    )
    arguments = parser.parse_args(argv)
    script_path = Path(__file__).resolve()
    root = script_path.parents[4]
    output_dir = (
        arguments.output_dir.resolve()
        if arguments.output_dir
        else script_path.parent
    )
    audit_path = root / AUDIT_RELATIVE

    try:
        data = check_preflight(root)
        outputs, audit_bytes = build_outputs(data, script_path)
        if arguments.verify_existing:
            missing = [
                str(output_dir / name)
                for name in EXPECTED_FILES
                if not (output_dir / name).is_file()
            ]
            if missing or not audit_path.is_file():
                raise AnalysisError(f"verify-existing missing files: {missing}")
            for name, expected_content in outputs.items():
                if (output_dir / name).read_bytes() != expected_content:
                    raise AnalysisError(f"generated output differs: {output_dir / name}")
            if audit_path.read_bytes() != audit_bytes:
                raise AnalysisError(f"aggregation-audit record differs: {audit_path}")
            print(f"Verified {len(outputs)} generated files and the aggregation-audit record.")
            return 0

        if output_dir.exists():
            contents = {item.name for item in output_dir.iterdir()}
            allowed = {script_path.name}
            if contents - allowed:
                raise AnalysisError(
                    f"output directory contains existing files; refusing overwrite: "
                    f"{sorted(contents - allowed)}"
                )
        else:
            output_dir.mkdir(parents=True)
        if audit_path.exists():
            raise AnalysisError(f"refusing to overwrite existing audit record: {audit_path}")

        write_exclusive(audit_path, audit_bytes)
        for name in sorted(outputs):
            write_exclusive(output_dir / name, outputs[name])
        print(f"Generated {len(outputs)} analysis files under {output_dir}")
        print(f"Generated reconstructed audit record at {audit_path}")
        return 0
    except (AnalysisError, OSError, subprocess.CalledProcessError, KeyError, ValueError) as exc:
        print(f"Phase 4.3 sensitivity analysis stopped: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
