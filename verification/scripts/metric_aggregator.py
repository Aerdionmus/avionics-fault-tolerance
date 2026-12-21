"""Deterministic Phase 4.2 metric calculations from validated run evidence."""

from __future__ import annotations

import csv
import hashlib
import json
import platform
from pathlib import Path
import statistics
from typing import Any

from .evidence_validator import EVENT_HEADER, REPLICA_HEADER, TRANSACTION_HEADER
from .ghdl_runner import EXPECTED_CSV_FILES


MANIFEST_SCHEMA_VERSION = "1.0"
METRIC_NAMES = (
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
REPLICA_ID_BITS = {"A": 0, "B": 1, "C": 2, "D": 3}
REPLICA_ID_VALUES = {"A": "00", "B": "01", "C": "10", "D": "11"}
VALID_MANIFEST_STATES = {"ELIGIBLE", "NOT_APPLICABLE", "UNRESOLVED"}
DEGRADED_MODES = {"DEGRADED_DUPLEX", "SPARE_QUALIFYING"}
METRIC_SPEC = "docs/verification/phase-4.2-metric-specification.md"
REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
MANIFEST_FIELDS = {
    "scenario_detection_rate": {"status", "reason", "eligible_events", "ineligible_events"},
    "output_masking_success": {
        "status", "reason", "eligible_transactions", "ineligible_transactions",
    },
    "false_isolation_count": {
        "status", "reason", "eligible_transactions", "ineligible_transactions",
        "target_by_transaction",
    },
    "detection_latency": {"status", "reason", "eligible_events", "ineligible_events"},
    "isolation_latency": {"status", "reason", "eligible_events", "ineligible_events"},
    "standby_promotion_latency": {"status", "reason", "opportunities"},
    "degraded_mode_duration": {"status", "reason"},
    "unsafe_valid_output_count": {"status", "reason", "eligible_transactions"},
    "response_completion": {"status", "reason", "eligible_transactions"},
    "model_service_availability": {"status", "reason", "eligible_transactions"},
}
MANDATORY_MANIFEST_FIELDS = {
    name: fields - {"reason"} for name, fields in MANIFEST_FIELDS.items()
}


class MetricAggregationError(ValueError):
    """Raised when evidence or eligibility cannot support a traceable result."""


def _strict_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise MetricAggregationError(f"duplicate JSON field: {key}")
        result[key] = value
    return result


def _read_json(path: Path) -> dict[str, Any]:
    try:
        with path.open(encoding="utf-8") as stream:
            value = json.load(stream, object_pairs_hook=_strict_object)
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise MetricAggregationError(f"cannot read JSON {path}: {exc}") from exc
    if not isinstance(value, dict):
        raise MetricAggregationError(f"expected a JSON object in {path}")
    return value


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    try:
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
    except OSError as exc:
        raise MetricAggregationError(f"cannot read {path}: {exc}") from exc
    return digest.hexdigest()


def _read_csv(path: Path, expected_header: tuple[str, ...]) -> list[dict[str, str]]:
    try:
        with path.open(encoding="utf-8", newline="") as stream:
            reader = csv.DictReader(stream)
            if tuple(reader.fieldnames or ()) != expected_header:
                raise MetricAggregationError(f"{path.name} header does not match the approved schema")
            rows: list[dict[str, str]] = []
            for line_number, row in enumerate(reader, start=2):
                if None in row or any(value is None for value in row.values()):
                    raise MetricAggregationError(
                        f"{path.name}:{line_number} has an inconsistent field count"
                    )
                rows.append(row)
            return rows
    except (OSError, UnicodeError, csv.Error) as exc:
        raise MetricAggregationError(f"cannot read CSV {path}: {exc}") from exc


def _positive_index(value: str, description: str) -> int:
    if not value.isascii() or not value.isdecimal() or int(value) < 1:
        raise MetricAggregationError(f"{description} must be a positive integer, got {value!r}")
    return int(value)


def _cycle(value: str, description: str) -> int:
    if not value.isascii() or not value.isdecimal():
        raise MetricAggregationError(f"{description} must be a nonnegative integer, got {value!r}")
    return int(value)


def _single_bit(replica_id: str) -> int:
    try:
        return 1 << REPLICA_ID_BITS[replica_id]
    except KeyError as exc:
        raise MetricAggregationError(f"unsupported replica ID: {replica_id!r}") from exc


def _ratio(numerator: int, denominator: int) -> dict[str, Any]:
    if denominator == 0:
        return {
            "status": "NOT_APPLICABLE",
            "numerator": numerator,
            "denominator": 0,
            "value": None,
            "reason": "zero denominator; report N/A",
        }
    return {
        "status": "CALCULATED",
        "numerator": numerator,
        "denominator": denominator,
        "value": numerator / denominator,
    }


def _validate_metric_block(name: str, block: Any) -> dict[str, Any]:
    if not isinstance(block, dict):
        raise MetricAggregationError(f"manifest metric {name} must be an object")
    state = block.get("status")
    if not isinstance(state, str) or state not in VALID_MANIFEST_STATES:
        raise MetricAggregationError(f"manifest metric {name} has invalid status {state!r}")
    if state != "ELIGIBLE" and not (
        isinstance(block.get("reason"), str) and block["reason"].strip()
    ):
        raise MetricAggregationError(f"manifest metric {name} requires a reason for {state}")
    unknown = set(block) - MANIFEST_FIELDS[name]
    missing = MANDATORY_MANIFEST_FIELDS[name] - set(block)
    if unknown or missing:
        raise MetricAggregationError(
            f"manifest metric {name} has unknown fields {sorted(unknown)} "
            f"or missing fields {sorted(missing)}"
        )
    return block


def _validate_event_refs(value: Any, description: str, *, reasons: bool = False) -> list[dict[str, Any]]:
    if not isinstance(value, list):
        raise MetricAggregationError(f"{description} must be a list")
    result: list[dict[str, Any]] = []
    seen: set[tuple[int, str]] = set()
    allowed = {"activation_transaction", "target_replica", "fault_type"}
    for item in value:
        if not isinstance(item, dict):
            raise MetricAggregationError(f"{description} entries must be objects")
        expected = allowed | ({"reason"} if reasons else set())
        if set(item) != expected:
            raise MetricAggregationError(f"{description} entry fields must be {sorted(expected)}")
        tx = _positive_index(str(item["activation_transaction"]), description)
        replica = item["target_replica"]
        fault_type = item["fault_type"]
        if (
            not isinstance(replica, str)
            or replica not in REPLICA_ID_BITS
            or not isinstance(fault_type, str)
            or not fault_type
        ):
            raise MetricAggregationError(f"{description} has an invalid target or fault type")
        key = (tx, replica)
        if key in seen:
            raise MetricAggregationError(f"{description} contains duplicate event reference {key}")
        seen.add(key)
        normalized = {
            "activation_transaction": tx,
            "target_replica": replica,
            "fault_type": fault_type,
        }
        if reasons:
            if not isinstance(item["reason"], str) or not item["reason"].strip():
                raise MetricAggregationError(f"{description} ineligible entries require a reason")
            normalized["reason"] = item["reason"]
        result.append(normalized)
    return result


def _validate_transaction_refs(value: Any, description: str, *, reasons: bool = False) -> list[Any] | str:
    if not isinstance(value, list):
        if value == "ALL_ACCEPTED" and not reasons:
            return value
        raise MetricAggregationError(f"{description} must be a list")
    normalized: list[Any] = []
    seen: set[int] = set()
    for item in value:
        if reasons:
            if not isinstance(item, dict) or set(item) != {"transaction_index", "reason"}:
                raise MetricAggregationError(f"{description} entries need transaction_index and reason")
            tx_value = item["transaction_index"]
            if not isinstance(item["reason"], str) or not item["reason"].strip():
                raise MetricAggregationError(f"{description} entry requires a reason")
        else:
            tx_value = item
        tx = _positive_index(str(tx_value), description)
        if tx in seen:
            raise MetricAggregationError(f"{description} contains duplicate transaction {tx}")
        seen.add(tx)
        normalized.append(
            {"transaction_index": tx, "reason": item["reason"]}
            if reasons else tx
        )
    return normalized


def _validate_manifest_run(manifest: dict[str, Any], run_id: str) -> dict[str, Any]:
    if set(manifest) != {"manifest_schema_version", "manifest_id", "runs"}:
        raise MetricAggregationError("eligibility manifest has unknown or missing top-level fields")
    if manifest.get("manifest_schema_version") != MANIFEST_SCHEMA_VERSION:
        raise MetricAggregationError("unsupported eligibility manifest schema version")
    if not isinstance(manifest.get("manifest_id"), str) or not manifest["manifest_id"]:
        raise MetricAggregationError("eligibility manifest requires manifest_id")
    runs = manifest.get("runs")
    if not isinstance(runs, dict) or run_id not in runs:
        raise MetricAggregationError(f"manifest has no predeclared entry for run {run_id}")
    entry = runs[run_id]
    if not isinstance(entry, dict):
        raise MetricAggregationError(f"manifest entry for {run_id} must be an object")
    if set(entry) != {
        "profile_id",
        "scenario_id",
        "source_basis",
        "transaction_count",
        "metrics",
    }:
        raise MetricAggregationError(f"manifest entry for {run_id} has unknown or missing fields")
    if not isinstance(entry["source_basis"], str) or not entry["source_basis"].strip():
        raise MetricAggregationError("manifest source_basis must be a nonempty string")
    transaction_count = _positive_index(str(entry["transaction_count"]), "transaction_count")
    metrics = entry["metrics"]
    if not isinstance(metrics, dict) or set(metrics) != set(METRIC_NAMES):
        raise MetricAggregationError("manifest must classify every approved metric exactly once")

    for name in METRIC_NAMES:
        block = _validate_metric_block(name, metrics[name])
        if name in {"scenario_detection_rate", "detection_latency", "isolation_latency"}:
            block["eligible_events"] = _validate_event_refs(
                block.get("eligible_events"), f"{name}.eligible_events"
            )
            block["ineligible_events"] = _validate_event_refs(
                block.get("ineligible_events"), f"{name}.ineligible_events", reasons=True
            )
        elif name == "output_masking_success":
            eligible = _validate_transaction_refs(
                block.get("eligible_transactions"), f"{name}.eligible_transactions"
            )
            if eligible == "ALL_ACCEPTED":
                eligible = list(range(1, transaction_count + 1))
            block["eligible_transactions"] = eligible
            block["ineligible_transactions"] = _validate_transaction_refs(
                block.get("ineligible_transactions"), f"{name}.ineligible_transactions", reasons=True
            )
            if set(block["eligible_transactions"]) & {
                item["transaction_index"] for item in block["ineligible_transactions"]
            }:
                raise MetricAggregationError("masking eligible and ineligible transactions must be disjoint")
        elif name == "false_isolation_count":
            eligible = _validate_transaction_refs(
                block.get("eligible_transactions"), f"{name}.eligible_transactions"
            )
            if eligible == "ALL_ACCEPTED":
                eligible = list(range(1, transaction_count + 1))
            block["eligible_transactions"] = eligible
            block["ineligible_transactions"] = _validate_transaction_refs(
                block.get("ineligible_transactions", []),
                f"{name}.ineligible_transactions",
                reasons=True,
            )
            targets = block.get("target_by_transaction")
            if not isinstance(targets, dict) or set(targets) != {"default", "overrides"}:
                raise MetricAggregationError(
                    "false_isolation_count.target_by_transaction requires default and overrides"
                )
            default_targets = targets["default"]
            overrides = targets["overrides"]
            if (
                not isinstance(default_targets, list)
                or any(
                    not isinstance(value, str) or value not in REPLICA_ID_BITS
                    for value in default_targets
                )
                or len(default_targets) > 1
            ):
                raise MetricAggregationError("false-isolation default target must be zero or one replica")
            if not isinstance(overrides, dict):
                raise MetricAggregationError("false-isolation target overrides must be an object")
            normalized_overrides: dict[int, list[str]] = {}
            for key, values in overrides.items():
                tx = _positive_index(str(key), "target_by_transaction key")
                if not isinstance(values, list) or any(
                    not isinstance(value, str) or value not in REPLICA_ID_BITS
                    for value in values
                ):
                    raise MetricAggregationError(f"invalid fault target list for transaction {tx}")
                if len(set(values)) != len(values) or len(values) > 1:
                    raise MetricAggregationError(
                        f"false-isolation target for transaction {tx} must be zero or one replica"
                    )
                normalized_overrides[tx] = values
            eligible_set = set(block["eligible_transactions"])
            if not set(normalized_overrides).issubset(eligible_set):
                raise MetricAggregationError(
                    "false-isolation target overrides must be eligible transactions"
                )
            ineligible_set = {
                item["transaction_index"] for item in block["ineligible_transactions"]
            }
            if eligible_set & ineligible_set:
                raise MetricAggregationError(
                    "false-isolation eligible and ineligible transactions must be disjoint"
                )
            block["target_by_transaction"] = {
                "default": default_targets,
                "overrides": normalized_overrides,
            }
        elif name == "standby_promotion_latency":
            opportunities = block.get("opportunities")
            if not isinstance(opportunities, list):
                raise MetricAggregationError("standby_promotion_latency.opportunities must be a list")
            normalized_opportunities: list[dict[str, Any]] = []
            seen: set[tuple[int, str]] = set()
            for item in opportunities:
                if not isinstance(item, dict) or set(item) != {"isolation_transaction", "target_replica"}:
                    raise MetricAggregationError("promotion opportunities require isolation_transaction and target_replica")
                tx = _positive_index(str(item["isolation_transaction"]), "isolation_transaction")
                replica = item["target_replica"]
                if not isinstance(replica, str) or replica not in {"A", "B", "C"}:
                    raise MetricAggregationError("promotion opportunity target must be an active replica A, B, or C")
                if (tx, replica) in seen:
                    raise MetricAggregationError("duplicate standby promotion opportunity")
                seen.add((tx, replica))
                normalized_opportunities.append({"isolation_transaction": tx, "target_replica": replica})
            block["opportunities"] = normalized_opportunities
        elif name in {
            "unsafe_valid_output_count",
            "response_completion",
            "model_service_availability",
        }:
            eligible = _validate_transaction_refs(
                block.get("eligible_transactions"), f"{name}.eligible_transactions"
            )
            if eligible == "ALL_ACCEPTED":
                eligible = list(range(1, transaction_count + 1))
            block["eligible_transactions"] = eligible
        elif name == "degraded_mode_duration":
            if block["status"] == "ELIGIBLE" and block.get("reason") not in (None, ""):
                raise MetricAggregationError("eligible degraded-mode duration must not carry a blocking reason")
        if block["status"] == "NOT_APPLICABLE":
            eligible_fields = (
                "eligible_events",
                "eligible_transactions",
                "opportunities",
            )
            if any(block.get(field) for field in eligible_fields):
                raise MetricAggregationError(
                    f"NOT_APPLICABLE metric {name} must not declare eligible opportunities"
                )

    detected_set = {
        (item["activation_transaction"], item["target_replica"], item["fault_type"])
        for item in metrics["scenario_detection_rate"]["eligible_events"]
    }
    latency_set = {
        (item["activation_transaction"], item["target_replica"], item["fault_type"])
        for item in metrics["detection_latency"]["eligible_events"]
    }
    if metrics["scenario_detection_rate"]["status"] == "ELIGIBLE" and (
        metrics["detection_latency"]["status"] == "ELIGIBLE"
    ) and (
        detected_set != latency_set
        or {
            (item["activation_transaction"], item["target_replica"], item["fault_type"])
            for item in metrics["scenario_detection_rate"]["ineligible_events"]
        }
        != {
            (item["activation_transaction"], item["target_replica"], item["fault_type"])
            for item in metrics["detection_latency"]["ineligible_events"]
        }
    ):
        raise MetricAggregationError("detection-rate and detection-latency event sets must match")
    if not {
        (item["activation_transaction"], item["target_replica"], item["fault_type"])
        for item in metrics["isolation_latency"]["eligible_events"]
    }.issubset(detected_set):
        raise MetricAggregationError("isolation-latency events must be eligible detection events")
    return entry


def _identity_and_status(
    run_directory: Path,
    validation_report_path: Path,
    manifest_path: Path,
) -> tuple[
    dict[str, Any],
    dict[str, Any],
    dict[str, Any],
    dict[str, str],
    dict[str, list[str]],
]:
    metadata = _read_json(run_directory / "run_metadata.json")
    report = _read_json(validation_report_path)
    manifest = _read_json(manifest_path)
    run_id = metadata.get("run_id")
    if not isinstance(run_id, str) or run_id != run_directory.name:
        raise MetricAggregationError("run metadata run_id does not match the run directory")
    if metadata.get("status") != "SUCCEEDED" or metadata.get("run_exit_status") != 0:
        raise MetricAggregationError("only successfully completed simulations can be aggregated")
    for stage in ("compile", "elaboration", "run"):
        stage_data = metadata.get("stages", {}).get(stage)
        if not isinstance(stage_data, dict) or stage_data.get("status") != "SUCCEEDED":
            raise MetricAggregationError(f"run metadata does not show successful {stage}")
        if stage_data.get("returncode") != 0:
            raise MetricAggregationError(f"run metadata has a nonzero {stage} return code")
    if (
        report.get("report_schema_version") != "1.0"
        or report.get("run_directory") != str(run_directory)
        or report.get("valid") is not True
        or report.get("findings") != []
    ):
        raise MetricAggregationError("the supplied evidence validation report is not a clean PASS")
    for field in ("run_id", "profile_id", "scenario_id"):
        if report.get(field) != metadata.get(field):
            raise MetricAggregationError(f"validation report {field} does not match run metadata")
    if not isinstance(metadata.get("git_commit"), str) or not metadata["git_commit"]:
        raise MetricAggregationError("run metadata is missing its source commit")
    if not isinstance(metadata.get("campaign_config_sha256"), str):
        raise MetricAggregationError("run metadata is missing the campaign configuration hash")
    command_vectors: dict[str, list[str]] = {}
    for metadata_field, output_field in (
        ("compile_command", "compile"),
        ("elaboration_command", "elaboration"),
        ("run_command", "simulation"),
    ):
        command = metadata.get(metadata_field)
        if (
            not isinstance(command, list)
            or not command
            or any(not isinstance(argument, str) or not argument for argument in command)
        ):
            raise MetricAggregationError(f"run metadata is missing its exact {output_field} argv")
        command_vectors[output_field] = command
    campaign_path = run_directory / "campaign.yaml"
    campaign_hash = _sha256(campaign_path)
    if campaign_hash != metadata["campaign_config_sha256"]:
        raise MetricAggregationError("campaign.yaml does not match its recorded SHA-256")

    input_hashes = {
        filename: _sha256(run_directory / filename)
        for filename in EXPECTED_CSV_FILES
    }
    if report.get("input_sha256") != input_hashes:
        raise MetricAggregationError("CSV evidence hashes do not match the validation report")
    if not isinstance(report.get("row_counts"), dict):
        raise MetricAggregationError("validation report is missing row counts")
    entry = _validate_manifest_run(manifest, run_id)
    if entry["profile_id"] != metadata.get("profile_id") or entry["scenario_id"] != metadata.get("scenario_id"):
        raise MetricAggregationError("eligibility manifest profile/scenario does not match the run")
    return metadata, report, manifest, input_hashes, command_vectors


def _load_evidence(run_directory: Path, metadata: dict[str, Any]) -> tuple[
    dict[int, dict[str, str]],
    dict[int, list[dict[str, str]]],
    list[dict[str, str]],
]:
    raw_transactions = _read_csv(run_directory / "transactions.csv", TRANSACTION_HEADER)
    raw_replicas = _read_csv(run_directory / "replica_records.csv", REPLICA_HEADER)
    events = _read_csv(run_directory / "events.csv", EVENT_HEADER)
    transactions: dict[int, dict[str, str]] = {}
    for row in raw_transactions:
        for field in ("run_id", "profile_id", "scenario_id"):
            if row[field] != metadata[field]:
                raise MetricAggregationError(f"transaction row has mismatched {field}")
        index = _positive_index(row["transaction_index"], "transaction_index")
        if index in transactions:
            raise MetricAggregationError(f"duplicate transaction index {index}")
        transactions[index] = row
    replicas: dict[int, list[dict[str, str]]] = {}
    for row in raw_replicas:
        for field in ("run_id", "profile_id", "scenario_id"):
            if row[field] != metadata[field]:
                raise MetricAggregationError(f"replica row has mismatched {field}")
        index = _positive_index(row["transaction_index"], "replica transaction_index")
        replicas.setdefault(index, []).append(row)
    for row in events:
        if row["run_id"] != metadata["run_id"]:
            raise MetricAggregationError("event row has mismatched run_id")
    return transactions, replicas, events


def _require_transactions(indices: list[int], transactions: dict[int, dict[str, str]], description: str) -> None:
    missing = sorted(set(indices) - set(transactions))
    if missing:
        raise MetricAggregationError(f"{description} references missing transaction(s): {missing}")


def _event_index(event: dict[str, str]) -> int:
    return _positive_index(event["event_index"], "event_index")


def _activation_event(
    reference: dict[str, Any],
    events: list[dict[str, str]],
) -> dict[str, str]:
    candidates = [
        row for row in events
        if row["event_type"] == "FAULT_ACTIVATION"
        and row["transaction_index"] == str(reference["activation_transaction"])
        and row["replica_id"] == reference["target_replica"]
        and row["fault_type"] == reference["fault_type"]
    ]
    if len(candidates) != 1:
        raise MetricAggregationError(
            "eligible fault reference does not identify exactly one matching FAULT_ACTIVATION "
            f"(transaction {reference['activation_transaction']}, target {reference['target_replica']})"
        )
    return candidates[0]


def _fault_transaction_rows(
    activation: dict[str, str],
    reference: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    replicas: dict[int, list[dict[str, str]]],
    events: list[dict[str, str]],
) -> list[dict[str, str]]:
    fault_id = activation["fault_event_id"]
    if fault_id == "NA":
        raise MetricAggregationError("FAULT_ACTIVATION is missing fault_event_id")
    target = reference["target_replica"]
    terminal_events = [
        event for event in events
        if event["fault_event_id"] == fault_id
        and event["event_type"] in {"FAULT_RESTORATION", "FAULT_RESET_TERMINATION"}
    ]
    terminal_tx = (
        _positive_index(terminal_events[0]["transaction_index"], "fault terminal transaction")
        if terminal_events else None
    )
    activation_tx = reference["activation_transaction"]
    result: list[dict[str, str]] = []
    for index in sorted(transactions):
        if index < activation_tx or (terminal_tx is not None and index > terminal_tx):
            continue
        if any(
            row["fault_event_id"] == fault_id and row["replica_id"] == target
            for row in replicas.get(index, [])
        ):
            result.append(transactions[index])
    return result


def _event_ref(event: dict[str, str]) -> dict[str, Any]:
    return {
        "event_index": _event_index(event),
        "observation_id": event["observation_id"],
        "fault_event_id": event["fault_event_id"],
        "cycle_index": _cycle(event["cycle_index"], "event cycle_index"),
        "transaction_index": (
            None if event["transaction_index"] == "NA"
            else _positive_index(event["transaction_index"], "event transaction_index")
        ),
    }


def _find_detection(
    reference: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    replicas: dict[int, list[dict[str, str]]],
    events: list[dict[str, str]],
) -> tuple[dict[str, Any], dict[str, str]] | None:
    activation = _activation_event(reference, events)
    fault_rows = _fault_transaction_rows(activation, reference, transactions, replicas, events)
    target_value = REPLICA_ID_VALUES[reference["target_replica"]]
    for transaction in fault_rows:
        if transaction["outlier_id_valid"] == "1" and transaction["outlier_id"] == target_value:
            if transaction["response_produced"] != "1":
                raise MetricAggregationError("reported detection has no produced response record")
            return activation, transaction
    return None


def _response_event_for(
    transaction: dict[str, str],
    events: list[dict[str, str]],
) -> dict[str, str]:
    candidates = [
        event for event in events
        if event["event_type"] == "RESPONSE_PRODUCTION"
        and event["transaction_index"] == transaction["transaction_index"]
    ]
    if len(candidates) != 1:
        raise MetricAggregationError(
            f"transaction {transaction['transaction_index']} detection has no unique response event"
        )
    return candidates[0]


def _latency_stats(rows: list[dict[str, Any]], field: str) -> dict[str, Any]:
    values = [row[field] for row in rows]
    if not values:
        return {"count": 0, "mean": None, "median": None, "minimum": None, "maximum": None}
    return {
        "count": len(values),
        "mean": float(statistics.mean(values)),
        "median": float(statistics.median(values)),
        "minimum": min(values),
        "maximum": max(values),
    }


def _metric_block_status(block: dict[str, Any], metric_name: str) -> dict[str, Any] | None:
    eligibility = {
        key: value
        for key, value in block.items()
        if key not in {"status", "reason"}
    }
    if block["status"] == "NOT_APPLICABLE":
        return {
            "status": "NOT_APPLICABLE",
            "value": None,
            "reason": block["reason"],
            "eligibility": eligibility,
            "specification": metric_name,
        }
    if block["status"] == "UNRESOLVED":
        return {
            "status": "UNRESOLVED",
            "value": None,
            "reason": block["reason"],
            "eligibility": eligibility,
            "specification": metric_name,
        }
    return None


def _compute_detection(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    replicas: dict[int, list[dict[str, str]]],
    events: list[dict[str, str]],
) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    blocked = _metric_block_status(block, "Section 3.2; eligibility Section 5.1")
    if blocked:
        return blocked, []
    detected: list[dict[str, Any]] = []
    undetected: list[dict[str, Any]] = []
    for reference in block["eligible_events"]:
        activation = _activation_event(reference, events)
        found = _find_detection(reference, transactions, replicas, events)
        trace = {**reference, "activation": _event_ref(activation)}
        if found is None:
            undetected.append(trace)
            continue
        activation, transaction = found
        response_event = _response_event_for(transaction, events)
        if response_event["fault_event_id"] != activation["fault_event_id"]:
            raise MetricAggregationError(
                f"detection response for transaction {transaction['transaction_index']} "
                "is not associated with its injected fault event"
            )
        detected.append(
            {
                **trace,
                "detection": _event_ref(response_event),
                "transaction_index": int(transaction["transaction_index"]),
            }
        )
    ratio = _ratio(len(detected), len(block["eligible_events"]))
    ratio.update(
        {
            "eligible_events": block["eligible_events"],
            "ineligible_events": block["ineligible_events"],
            "detected_events": detected,
            "undetected_events": undetected,
            "specification": "Section 3.2; eligibility Section 5.1",
        }
    )
    return ratio, detected


def _compute_detection_latency(
    block: dict[str, Any],
    detected: list[dict[str, Any]],
    events: list[dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.5")
    if blocked:
        return blocked
    by_ref = {
        (item["activation_transaction"], item["target_replica"], item["fault_type"]): item
        for item in detected
    }
    latencies: list[dict[str, Any]] = []
    undetected: list[dict[str, Any]] = []
    for reference in block["eligible_events"]:
        key = (reference["activation_transaction"], reference["target_replica"], reference["fault_type"])
        detection = by_ref.get(key)
        activation_event = _activation_event(reference, events)
        if detection is None:
            undetected.append({**reference, "activation": _event_ref(activation_event)})
            continue
        production_event = next(
            event for event in events
            if event["event_index"] == str(detection["detection"]["event_index"])
        )
        activation_cycle = _cycle(activation_event["cycle_index"], "activation cycle")
        detection_cycle = _cycle(production_event["cycle_index"], "detection cycle")
        activation_tx = reference["activation_transaction"]
        detection_tx = detection["transaction_index"]
        if detection_cycle < activation_cycle or detection_tx < activation_tx:
            raise MetricAggregationError("detection precedes its fault activation")
        latencies.append(
            {
                **reference,
                "activation": _event_ref(activation_event),
                "detection": detection["detection"],
                "cycle_latency": detection_cycle - activation_cycle,
                "transaction_latency": detection_tx - activation_tx + 1,
            }
        )
    return {
        "status": "CALCULATED" if block["eligible_events"] else "NOT_APPLICABLE",
        "eligible_event_count": len(block["eligible_events"]),
        "detected_event_count": len(latencies),
        "undetected_event_count": len(undetected),
        "undetected_events": undetected,
        "ineligible_events": block["ineligible_events"],
        "event_latencies_detected_only": latencies,
        "cycle_latency_summary": _latency_stats(latencies, "cycle_latency"),
        "transaction_latency_summary": _latency_stats(latencies, "transaction_latency"),
        "specification": "Section 3.5; undetected events have no latency",
    }


def _compute_masking(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.3; eligibility Section 5.4-5.5")
    if blocked:
        return blocked
    outcomes: list[dict[str, Any]] = []
    successes = 0
    for index in block["eligible_transactions"]:
        transaction = transactions[index]
        success = (
            transaction["response_produced"] == "1"
            and transaction["result_valid"] == "1"
            and transaction["response_sequence_id"] == transaction["request_sequence_id"]
            and transaction["result_data"] == transaction["golden_result"]
        )
        successes += int(success)
        outcomes.append(
            {
                "transaction_index": index,
                "request_sequence_id": transaction["request_sequence_id"],
                "success": success,
                "response_produced": transaction["response_produced"] == "1",
                "result_valid": transaction["result_valid"],
                "sequence_matches_request": (
                    transaction["response_sequence_id"] == transaction["request_sequence_id"]
                ),
                "data_matches_golden": transaction["result_data"] == transaction["golden_result"],
                "response_production_cycle": transaction["response_production_cycle"],
                "reset_aborted": transaction["reset_aborted"] == "1",
            }
        )
    result = _ratio(successes, len(outcomes))
    result.update(
        {
            "eligible_transactions": outcomes,
            "ineligible_transactions": block["ineligible_transactions"],
            "specification": "Section 3.3; eligibility Section 5.4-5.5",
        }
    )
    return result


def _compute_false_isolation(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.4; eligibility Section 5.5 and 5.7")
    if blocked:
        return blocked
    total = 0
    details: list[dict[str, Any]] = []
    for index in block["eligible_transactions"]:
        transaction = transactions[index]
        before_text = transaction["pre_close_isolated_mask"]
        after_text = transaction["post_close_isolated_mask"]
        if before_text == "NA" or after_text == "NA":
            raise MetricAggregationError(
                f"eligible false-isolation transaction {index} lacks isolated-mask snapshots"
            )
        before, after = int(before_text, 2), int(after_text, 2)
        newly_isolated = after & ~before
        target_mask = 0
        targets = block["target_by_transaction"]
        for target in targets["overrides"].get(index, targets["default"]):
            target_mask |= _single_bit(target)
        false_bits = newly_isolated & ~target_mask
        count = false_bits.bit_count()
        total += count
        details.append(
            {
                "transaction_index": index,
                "newly_isolated_mask": f"{newly_isolated:04b}",
                "injected_target_mask": f"{target_mask:04b}",
                "false_isolation_mask": f"{false_bits:04b}",
                "false_isolation_count": count,
            }
        )
    return {
        "status": "CALCULATED",
        "false_isolation_count": total,
        "eligible_transaction_count": len(details),
        "ineligible_transactions": block["ineligible_transactions"],
        "by_transaction": details,
        "specification": "Section 3.4; eligibility Section 5.5 and 5.7",
    }


def _compute_isolation_latency(
    block: dict[str, Any],
    events: list[dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.6")
    if blocked:
        return blocked
    rows: list[dict[str, Any]] = []
    not_isolated: list[dict[str, Any]] = []
    for reference in block["eligible_events"]:
        activation = _activation_event(reference, events)
        target_bit = _single_bit(reference["target_replica"])
        candidates = [
            event for event in events
            if event["event_type"] == "ISOLATION_TRANSITION"
            and event["fault_event_id"] == activation["fault_event_id"]
            and event["replica_id"] == reference["target_replica"]
            and event["transaction_index"] != "NA"
            and event["isolated_mask_before"] != "NA"
            and event["isolated_mask_after"] != "NA"
            and (int(event["isolated_mask_before"], 2) & target_bit) == 0
            and (int(event["isolated_mask_after"], 2) & target_bit) != 0
        ]
        if not candidates:
            not_isolated.append({**reference, "activation": _event_ref(activation)})
            continue
        isolation = min(candidates, key=_event_index)
        activation_cycle = _cycle(activation["cycle_index"], "activation cycle")
        isolation_cycle = _cycle(isolation["cycle_index"], "isolation cycle")
        activation_tx = reference["activation_transaction"]
        isolation_tx = _positive_index(isolation["transaction_index"], "isolation transaction")
        if isolation_cycle < activation_cycle or isolation_tx < activation_tx:
            raise MetricAggregationError("isolation precedes its fault activation")
        rows.append(
            {
                **reference,
                "activation": _event_ref(activation),
                "isolation": _event_ref(isolation),
                "cycle_latency": isolation_cycle - activation_cycle,
                "transaction_latency": isolation_tx - activation_tx + 1,
            }
        )
    return {
        "status": "CALCULATED" if block["eligible_events"] else "NOT_APPLICABLE",
        "eligible_event_count": len(block["eligible_events"]),
        "isolated_event_count": len(rows),
        "not_isolated_events": not_isolated,
        "ineligible_events": block["ineligible_events"],
        "event_latencies": rows,
        "cycle_latency_summary": _latency_stats(rows, "cycle_latency"),
        "transaction_latency_summary": _latency_stats(rows, "transaction_latency"),
        "specification": "Section 3.6",
    }


def _qualifying_success(
    index: int,
    target: str,
    transactions: dict[int, dict[str, str]],
    replicas: dict[int, list[dict[str, str]]],
) -> bool:
    transaction = transactions[index]
    active_before = transaction["pre_close_active_mask"]
    if active_before == "NA":
        active_before = transaction["post_close_active_mask"]
    if active_before == "NA":
        raise MetricAggregationError(f"qualification transaction {index} lacks active-mask evidence")
    active_value = int(active_before, 2)
    active_replicas = [
        replica for replica in ("A", "B", "C")
        if active_value & _single_bit(replica) and replica != target
    ]
    if len(active_replicas) != 2:
        raise MetricAggregationError(
            f"promotion opportunity at transaction {index} does not identify two surviving active replicas"
        )
    required = [*active_replicas, "D"]
    by_replica = {row["replica_id"]: row for row in replicas.get(index, [])}
    if any(replica not in by_replica for replica in required):
        return False
    records = [by_replica[replica] for replica in required]
    sequence = transaction["request_sequence_id"]
    if any(row["adapted_record_valid"] != "1" or row["adapted_sequence_id"] != sequence for row in records):
        return False
    return len({row["adapted_data"] for row in records}) == 1


def _compute_promotion(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    replicas: dict[int, list[dict[str, str]]],
    events: list[dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.7")
    if blocked:
        return blocked
    opportunities: list[dict[str, Any]] = []
    event_latencies: list[dict[str, Any]] = []
    attempts_total = 0
    successes_total = 0
    run_end_candidates = [row for row in events if row["event_type"] == "RUN_END"]
    if len(run_end_candidates) != 1:
        raise MetricAggregationError("promotion attempt window requires exactly one RUN_END event")
    run_end_tx = max(transactions, default=0)
    for opportunity in block["opportunities"]:
        isolation_tx = opportunity["isolation_transaction"]
        target = opportunity["target_replica"]
        matching_isolations = [
            event for event in events
            if event["event_type"] == "ISOLATION_TRANSITION"
            and event["transaction_index"] == str(isolation_tx)
            and event["replica_id"] == target
            and event["isolated_mask_before"] != "NA"
            and event["isolated_mask_after"] != "NA"
            and (int(event["isolated_mask_before"], 2) & _single_bit(target)) == 0
            and (int(event["isolated_mask_after"], 2) & _single_bit(target)) != 0
        ]
        if len(matching_isolations) != 1:
            raise MetricAggregationError(
                f"promotion opportunity does not identify one isolation transition at transaction {isolation_tx}"
            )
        isolation = matching_isolations[0]
        promotion_candidates = [
            event for event in events
            if event["event_type"] == "PROMOTION_TRANSITION"
            and event["fault_event_id"] == isolation["fault_event_id"]
            and event["transaction_index"] != "NA"
            and _positive_index(event["transaction_index"], "promotion transaction") > isolation_tx
            and event["mode_after"] == "TRIPLEX_RECOVERED"
            and event["active_mask_after"] != "NA"
            and (int(event["active_mask_after"], 2) & _single_bit("D")) != 0
            and event["isolated_mask_after"] != "NA"
            and (int(event["isolated_mask_after"], 2) & _single_bit(target)) != 0
        ]
        promotion = min(promotion_candidates, key=_event_index) if promotion_candidates else None
        isolation_cycle = _cycle(isolation["cycle_index"], "isolation cycle")
        subsequent_reset_cycles = [
            _cycle(event["cycle_index"], "reset mode-transition cycle")
            for event in events
            if event["event_type"] == "MODE_TRANSITION"
            and event["mode_after"] == "INITIALISING"
            and _cycle(event["cycle_index"], "reset mode-transition cycle") > isolation_cycle
        ]
        reset_sample_cycle = min(subsequent_reset_cycles) if subsequent_reset_cycles else None
        end_tx = (
            _positive_index(promotion["transaction_index"], "promotion transaction")
            if promotion else run_end_tx
        )
        attempt_indices = [
            index for index in sorted(transactions)
            if isolation_tx < index <= end_tx
            and transactions[index]["transaction_close_cycle"] != "NA"
            and (
                reset_sample_cycle is None
                or _cycle(transactions[index]["transaction_close_cycle"], "transaction close cycle")
                < reset_sample_cycle
            )
            and (
                transactions[index]["pre_close_mode"] == "SPARE_QUALIFYING"
                or transactions[index]["post_close_mode"] == "SPARE_QUALIFYING"
            )
        ]
        successful_indices = [
            index for index in attempt_indices
            if _qualifying_success(index, target, transactions, replicas)
        ]
        attempts_total += len(attempt_indices)
        successes_total += len(successful_indices)
        item: dict[str, Any] = {
            "target_replica": target,
            "isolation_transaction": isolation_tx,
            "isolation": _event_ref(isolation),
            "reset_sample_cycle": reset_sample_cycle,
            "promotion": _event_ref(promotion) if promotion else None,
            "qualification_attempt_transaction_indices": attempt_indices,
            "successful_qualifying_transaction_indices": successful_indices,
            "qualification_attempt_count": len(attempt_indices),
            "successful_qualifying_transaction_count": len(successful_indices),
        }
        if promotion is not None:
            isolation_cycle = _cycle(isolation["cycle_index"], "isolation cycle")
            promotion_cycle = _cycle(promotion["cycle_index"], "promotion cycle")
            promotion_tx = _positive_index(promotion["transaction_index"], "promotion transaction")
            item["cycle_latency"] = promotion_cycle - isolation_cycle
            item["accepted_transaction_latency"] = promotion_tx - isolation_tx
            event_latencies.append(item)
        else:
            item["cycle_latency"] = None
            item["accepted_transaction_latency"] = None
        opportunities.append(item)
    return {
        "status": "CALCULATED" if opportunities else "NOT_APPLICABLE",
        "opportunity_count": len(opportunities),
        "promotion_count": len(event_latencies),
        "promotion_latencies": event_latencies,
        "opportunities": opportunities,
        "qualification_attempt_count": attempts_total,
        "successful_qualifying_transaction_count": successes_total,
        "specification": "Section 3.7",
    }


def _reset_cycles(events: list[dict[str, str]], end_cycle: int) -> set[int]:
    reset_cycles: set[int] = set()
    opened_at: int | None = None
    for event in sorted(events, key=_event_index):
        if event["event_type"] == "RESET_ASSERTED":
            if opened_at is not None:
                raise MetricAggregationError("overlapping RESET_ASSERTED intervals")
            opened_at = _cycle(event["cycle_index"], "reset assertion cycle")
        elif event["event_type"] == "RESET_DEASSERTED":
            if opened_at is None:
                continue
            deasserted_at = _cycle(event["cycle_index"], "reset deassertion cycle")
            if deasserted_at < opened_at:
                raise MetricAggregationError("reset deassertion precedes assertion")
            reset_cycles.update(range(opened_at + 1, deasserted_at + 1))
            opened_at = None
    if opened_at is not None:
        reset_cycles.update(range(opened_at + 1, end_cycle + 1))
    reset_cycles.update(
        _cycle(event["cycle_index"], "reset abort cycle")
        for event in events if event["event_type"] == "RESET_ABORT"
    )
    return reset_cycles


def _compute_degraded_duration(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    events: list[dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.8")
    if blocked:
        return blocked
    run_end_rows = [event for event in events if event["event_type"] == "RUN_END"]
    if len(run_end_rows) != 1:
        raise MetricAggregationError("degraded duration requires exactly one RUN_END event")
    end_cycle = _cycle(run_end_rows[0]["cycle_index"], "RUN_END cycle")
    transitions: dict[int, set[str]] = {}
    for event in events:
        if event["event_type"] == "MODE_TRANSITION":
            cycle = _cycle(event["cycle_index"], "mode transition cycle")
            transitions.setdefault(cycle, set()).add(event["mode_after"])
    if any(len(modes) > 1 for modes in transitions.values()):
        raise MetricAggregationError("conflicting mode transitions share a cycle")
    reset_cycles = _reset_cycles(events, end_cycle)
    cycle_counts = {mode: 0 for mode in sorted(DEGRADED_MODES)}
    current_mode = "INITIALISING"
    for cycle in range(end_cycle):
        if cycle in transitions:
            current_mode = next(iter(transitions[cycle]))
        if cycle not in reset_cycles and current_mode in cycle_counts:
            cycle_counts[current_mode] += 1
    final_mode = next(iter(transitions[end_cycle])) if end_cycle in transitions else current_mode

    transaction_counts = {mode: 0 for mode in sorted(DEGRADED_MODES)}
    classified_transactions: list[dict[str, Any]] = []
    for index, row in sorted(transactions.items()):
        if row["transaction_close_cycle"] == "NA" or row["response_handshake"] != "1":
            continue
        mode = row["pre_close_mode"]
        if mode in transaction_counts:
            transaction_counts[mode] += 1
            classified_transactions.append(
                {
                    "transaction_index": index,
                    "pre_close_mode": mode,
                    "post_close_mode": row["post_close_mode"],
                    "result_quality": row["result_quality"],
                }
            )
    censored = final_mode in DEGRADED_MODES
    return {
        "status": "CALCULATED",
        "cycle_sampling": {
            "mode_cycles": cycle_counts,
            "combined_mode_cycles": sum(cycle_counts.values()),
            "reset_sampled_cycles_excluded": sorted(reset_cycles),
            "counted_intervals": end_cycle,
            "final_partial_interval_excluded": True,
        },
        "transaction_sampling": {
            "mode_transactions": transaction_counts,
            "combined_mode_transactions": sum(transaction_counts.values()),
            "classified_transactions": classified_transactions,
        },
        "right_censored_at_run_end": censored,
        "final_observed_mode": final_mode,
        "specification": "Section 3.8; pre-close mode classifies transaction processing",
    }


def _compute_unsafe(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Section 3.9")
    if blocked:
        return blocked
    _require_transactions(block["eligible_transactions"], transactions, "unsafe-valid eligibility")
    sequence_mismatches: list[int] = []
    data_mismatches: list[int] = []
    for index in block["eligible_transactions"]:
        row = transactions[index]
        if row["response_produced"] != "1" or row["result_valid"] != "1":
            continue
        if row["response_sequence_id"] != row["request_sequence_id"]:
            sequence_mismatches.append(index)
        if row["result_data"] != row["golden_result"]:
            data_mismatches.append(index)
    unsafe = sorted(set(sequence_mismatches) | set(data_mismatches))
    return {
        "status": "CALCULATED",
        "unsafe_valid_output_count": len(unsafe),
        "sequence_mismatch_count": len(sequence_mismatches),
        "data_mismatch_count": len(data_mismatches),
        "unsafe_transaction_indices": unsafe,
        "sequence_mismatch_transaction_indices": sequence_mismatches,
        "data_mismatch_transaction_indices": data_mismatches,
        "specification": "Section 3.9",
    }


def _eligible_population(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
    description: str,
) -> list[dict[str, str]]:
    _require_transactions(block["eligible_transactions"], transactions, description)
    return [
        transactions[index]
        for index in block["eligible_transactions"]
        if transactions[index]["reset_aborted"] != "1"
    ]


def _compute_response_completion(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Sections 3.10 and 5.3")
    if blocked:
        return blocked
    population = _eligible_population(block, transactions, "response-completion eligibility")
    produced = sum(row["response_produced"] == "1" for row in population)
    handshaken = sum(row["response_handshake"] == "1" for row in population)
    aborted = [
        transactions[index]
        for index in block["eligible_transactions"]
        if transactions[index]["reset_aborted"] == "1"
    ]
    return {
        "status": "CALCULATED",
        "eligible_accepted_requests": len(population),
        "eligible_transaction_indices": [
            int(row["transaction_index"]) for row in population
        ],
        "produced_transaction_indices": [
            int(row["transaction_index"])
            for row in population if row["response_produced"] == "1"
        ],
        "handshaken_transaction_indices": [
            int(row["transaction_index"])
            for row in population if row["response_handshake"] == "1"
        ],
        "reset_aborted_requests_excluded": len(aborted),
        "reset_aborted_after_production": sum(row["response_produced"] == "1" for row in aborted),
        "production_ratio": _ratio(produced, len(population)),
        "handshake_consumption_ratio": _ratio(handshaken, len(population)),
        "excluded_reset_aborted_transaction_indices": [
            int(row["transaction_index"]) for row in aborted
        ],
        "specification": "Section 3.10; denominator exclusions Section 5.3",
    }


def _compute_service(
    block: dict[str, Any],
    transactions: dict[int, dict[str, str]],
) -> dict[str, Any]:
    blocked = _metric_block_status(block, "Sections 3.11 and 5.3")
    if blocked:
        return blocked
    population = _eligible_population(block, transactions, "model-service eligibility")
    quality_names = ("NOMINAL", "DEGRADED", "INVALID", "RESERVED")
    valid_rows = [
        row for row in population
        if row["response_produced"] == "1" and row["result_valid"] == "1"
    ]
    quality_counts = {
        quality: sum(row["result_quality"] == quality for row in valid_rows)
        for quality in quality_names
    }
    correct = sum(
        row["response_sequence_id"] == row["request_sequence_id"]
        and row["result_data"] == row["golden_result"]
        for row in valid_rows
    )
    quality_transactions = {
        quality: [
            int(row["transaction_index"])
            for row in valid_rows if row["result_quality"] == quality
        ]
        for quality in quality_names
    }
    correct_transactions = [
        int(row["transaction_index"])
        for row in valid_rows
        if row["response_sequence_id"] == row["request_sequence_id"]
        and row["result_data"] == row["golden_result"]
    ]
    aborted = [
        transactions[index]
        for index in block["eligible_transactions"]
        if transactions[index]["reset_aborted"] == "1"
    ]
    denominator = len(population)
    return {
        "status": "CALCULATED",
        "eligible_accepted_requests": denominator,
        "reset_aborted_requests_excluded": len(aborted),
        "reset_aborted_after_production": sum(row["response_produced"] == "1" for row in aborted),
        "model_service_ratio": _ratio(sum(quality_counts.values()), denominator),
        "valid_result_quality_counts": quality_counts,
        "valid_result_quality_transaction_indices": quality_transactions,
        "valid_result_quality_ratios": {
            quality: _ratio(count, denominator)
            for quality, count in quality_counts.items()
        },
        "correct_result_availability": _ratio(correct, denominator),
        "correct_result_transaction_indices": correct_transactions,
        "specification": "Section 3.11; denominator exclusions Section 5.3",
    }


def aggregate_run(
    run_directory: Path,
    validation_report_path: Path,
    manifest_path: Path,
) -> dict[str, Any]:
    """Calculate all approved Phase 4.2 metrics for one validated run."""

    run_directory = Path(run_directory).resolve()
    validation_report_path = Path(validation_report_path).resolve()
    manifest_path = Path(manifest_path).resolve()
    if not run_directory.is_dir():
        raise MetricAggregationError(f"run directory does not exist: {run_directory}")
    if validation_report_path == manifest_path:
        raise MetricAggregationError("validation report and eligibility manifest must be different files")
    metadata, report, manifest, input_hashes, command_vectors = _identity_and_status(
        run_directory, validation_report_path, manifest_path
    )
    entry = _validate_manifest_run(manifest, metadata["run_id"])
    transactions, replicas, events = _load_evidence(run_directory, metadata)
    declared_transaction_count = entry["transaction_count"]
    if set(transactions) != set(range(1, declared_transaction_count + 1)):
        raise MetricAggregationError(
            "transaction indices do not match the manifest transaction_count"
        )
    for metric_name in (
        "scenario_detection_rate",
        "detection_latency",
        "isolation_latency",
    ):
        event_block = entry["metrics"][metric_name]
        for reference in (
            *event_block["eligible_events"],
            *event_block["ineligible_events"],
        ):
            _activation_event(reference, events)
    metrics = entry["metrics"]
    for name, block in metrics.items():
        if "eligible_transactions" in block:
            _require_transactions(block["eligible_transactions"], transactions, f"{name} eligibility")
        if "ineligible_transactions" in block:
            _require_transactions(
                [item["transaction_index"] for item in block["ineligible_transactions"]],
                transactions,
                f"{name} ineligible classification",
            )
        if name == "false_isolation_count":
            _require_transactions(
                [item["transaction_index"] for item in block["ineligible_transactions"]],
                transactions,
                f"{name} ineligible classification",
            )
        if name == "false_isolation_count":
            _require_transactions(block["eligible_transactions"], transactions, name)
        if name == "standby_promotion_latency":
            _require_transactions(
                [item["isolation_transaction"] for item in block["opportunities"]],
                transactions,
                name,
            )

    detection_result, detected_events = _compute_detection(
        metrics["scenario_detection_rate"], transactions, replicas, events
    )
    metric_results = {
        "scenario_detection_rate": detection_result,
        "output_masking_success": _compute_masking(
            metrics["output_masking_success"], transactions
        ),
        "false_isolation_count": _compute_false_isolation(
            metrics["false_isolation_count"], transactions
        ),
        "detection_latency": _compute_detection_latency(
            metrics["detection_latency"], detected_events, events
        ),
        "isolation_latency": _compute_isolation_latency(
            metrics["isolation_latency"], events
        ),
        "standby_promotion_latency": _compute_promotion(
            metrics["standby_promotion_latency"], transactions, replicas, events
        ),
        "degraded_mode_duration": _compute_degraded_duration(
            metrics["degraded_mode_duration"], transactions, events
        ),
        "unsafe_valid_output_count": _compute_unsafe(
            metrics["unsafe_valid_output_count"], transactions
        ),
        "response_completion": _compute_response_completion(
            metrics["response_completion"], transactions
        ),
        "model_service_availability": _compute_service(
            metrics["model_service_availability"], transactions
        ),
    }
    row_counts = {
        "transactions.csv": len(transactions),
        "replica_records.csv": sum(len(rows) for rows in replicas.values()),
        "events.csv": len(events),
    }
    if report.get("row_counts") != row_counts:
        raise MetricAggregationError("validation report row counts do not match evidence")
    unresolved = any(
        result.get("status") == "UNRESOLVED"
        for result in metric_results.values()
    )
    return {
        "metrics_schema_version": "1.1",
        "aggregation_status": "PARTIAL" if unresolved else "COMPLETE",
        "run": {
            "run_id": metadata["run_id"],
            "profile_id": metadata["profile_id"],
            "scenario_id": metadata["scenario_id"],
            "top_entity": metadata.get("top_entity"),
            "git_commit": metadata["git_commit"],
            "git_worktree_clean": metadata.get("git_worktree_clean"),
            "campaign_config_sha256": metadata["campaign_config_sha256"],
            "campaign_config": metadata.get("campaign_config"),
            "python_version": metadata.get("python_version"),
            "simulator_name": metadata.get("simulator_name"),
            "simulator_version": metadata.get("simulator_version"),
            "vhdl_standard": metadata.get("vhdl_standard"),
        },
        "provenance": {
            "original_evidence": {
                "run_id": metadata["run_id"],
                "profile_id": metadata["profile_id"],
                "scenario_id": metadata["scenario_id"],
                "git_commit": metadata["git_commit"],
                "git_worktree_clean": metadata.get("git_worktree_clean"),
                "run_python_version": metadata.get("python_version"),
                "run_metadata_sha256": _sha256(run_directory / "run_metadata.json"),
                "campaign_config_path": "campaign.yaml",
                "campaign_config_sha256": _sha256(run_directory / "campaign.yaml"),
                "validation_report_schema_version": report.get("report_schema_version"),
                "validation_report_sha256": _sha256(validation_report_path),
                "csv_sha256": input_hashes,
                "ghdl_argv": command_vectors,
                "row_counts": row_counts,
            },
            "aggregation_implementation": {
                "python_version": platform.python_version(),
                "metric_aggregator_path": "verification/scripts/metric_aggregator.py",
                "metric_aggregator_sha256": _sha256(Path(__file__)),
                "aggregate_metrics_path": "verification/scripts/aggregate_metrics.py",
                "aggregate_metrics_sha256": _sha256(
                    Path(__file__).with_name("aggregate_metrics.py")
                ),
                "metric_specification_path": METRIC_SPEC,
                "metric_specification_sha256": _sha256(
                    REPOSITORY_ROOT / METRIC_SPEC
                ),
                "eligibility_manifest_id": manifest["manifest_id"],
                "eligibility_manifest_path": str(manifest_path),
                "eligibility_manifest_sha256": _sha256(manifest_path),
                "eligibility_source_basis": entry["source_basis"],
            },
        },
        "metrics": metric_results,
    }
