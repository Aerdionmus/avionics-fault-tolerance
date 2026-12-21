from __future__ import annotations

import csv
import hashlib
import json
import platform
from pathlib import Path
import tempfile
import unittest
from contextlib import redirect_stderr
from io import StringIO

from verification.scripts.evidence_validator import EVENT_HEADER, REPLICA_HEADER, TRANSACTION_HEADER
from verification.scripts.metric_aggregator import (
    MetricAggregationError,
    _compute_promotion,
    aggregate_run,
)
from verification.scripts.aggregate_metrics import main as aggregate_main


def _row(header: tuple[str, ...], values: dict[str, str]) -> dict[str, str]:
    row = {field: "NA" for field in header}
    row.update(values)
    return row


def _write_csv(path: Path, header: tuple[str, ...], rows: list[dict[str, str]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(header)
        writer.writerows([[row[field] for field in header] for row in rows])


def _transaction(
    index: int,
    *,
    profile: str,
    scenario: str,
    produced: bool = True,
    handshake: bool = True,
    reset_aborted: bool = False,
    valid: bool = True,
    data: str | None = None,
    sequence: str | None = None,
    outlier: str = "NA",
    pre_mode: str = "TRIPLEX_NOMINAL",
    post_mode: str = "TRIPLEX_NOMINAL",
    pre_isolated: str = "0000",
    post_isolated: str = "0000",
    pre_active: str = "0111",
    post_active: str = "0111",
    pre_standby: str = "0",
    post_standby: str = "0",
    close_cycle: int | None = None,
    production_cycle: int | None = None,
    handshake_cycle: int | None = None,
    reset_abort_cycle: int | None = None,
) -> dict[str, str]:
    request_sequence = f"000{index}"
    golden = f"{0x1000 + index:04X}"
    row = _row(
        TRANSACTION_HEADER,
        {
            "run_id": "synthetic-run",
            "profile_id": profile,
            "scenario_id": f"SYNTHETIC_{profile}",
            "transaction_index": str(index),
            "request_sequence_id": request_sequence,
            "accepted_cycle": str(index * 2),
            "accepted_sample": f"{0x0100 + index:04X}",
            "golden_result": golden,
            "response_produced": "1" if produced else "0",
            "response_production_cycle": (
                str(production_cycle if production_cycle is not None else (close_cycle or index * 2 + 1))
                if produced else "NA"
            ),
            "response_handshake": "1" if handshake else "0",
            "response_handshake_cycle": (
                str(handshake_cycle if handshake_cycle is not None else (close_cycle or index * 2 + 1) + 1)
                if handshake else "NA"
            ),
            "response_sequence_id": sequence if sequence is not None else (request_sequence if produced else "NA"),
            "result_valid": ("1" if valid else "0") if produced else "NA",
            "result_data": data if data is not None else (golden if produced else "NA"),
            "result_quality": ("NOMINAL" if valid else "INVALID") if produced else "NA",
            "diagnostic_event": "1" if outlier != "NA" else "0",
            "outlier_id_valid": "1" if outlier != "NA" else "0",
            "outlier_id": outlier,
            "transaction_close_cycle": str(close_cycle) if close_cycle is not None else "NA",
            "pre_close_mode": pre_mode if close_cycle is not None else "NA",
            "post_close_mode": post_mode if close_cycle is not None else "NA",
            "pre_close_active_mask": pre_active if close_cycle is not None else "NA",
            "post_close_active_mask": post_active if close_cycle is not None else "NA",
            "pre_close_suspect_mask": "0000" if close_cycle is not None else "NA",
            "post_close_suspect_mask": "0000" if close_cycle is not None else "NA",
            "pre_close_isolated_mask": pre_isolated if close_cycle is not None else "NA",
            "post_close_isolated_mask": post_isolated if close_cycle is not None else "NA",
            "pre_close_standby_ready": pre_standby if close_cycle is not None else "NA",
            "post_close_standby_ready": post_standby if close_cycle is not None else "NA",
            "reset_aborted": "1" if reset_aborted else "0",
            "reset_abort_cycle": (
                str(reset_abort_cycle if reset_abort_cycle is not None else close_cycle)
                if reset_aborted and (reset_abort_cycle is not None or close_cycle is not None)
                else "NA"
            ),
            "transaction_terminal_status": (
                "RESET_ABORTED_BEFORE_PRODUCTION" if reset_aborted and not produced
                else "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE" if reset_aborted and produced and not handshake
                else "RESPONSE_HANDSHAKEN" if handshake
                else "PRODUCED_UNCONSUMED_AT_RUN_END"
            ),
        },
    )
    return row


def _replica(
    tx: int,
    replica_id: str,
    sequence: str,
    data: str,
    *,
    profile: str,
    fault_id: str = "NA",
    fault_type: str = "NONE",
    valid: bool = True,
) -> dict[str, str]:
    return _row(
        REPLICA_HEADER,
        {
            "run_id": "synthetic-run",
            "profile_id": profile,
            "scenario_id": f"SYNTHETIC_{profile}",
            "fault_event_id": fault_id,
            "transaction_index": str(tx),
            "request_sequence_id": sequence,
            "replica_id": replica_id,
            "replica_present": "1",
            "commanded_fault_type": fault_type,
            "commanded_fault_enabled": "1" if fault_id != "NA" else "0",
            "commanded_data_xor_mask": "0001" if fault_type == "DATA_CORRUPTION" else "0000",
            "commanded_sequence_xor_mask": "0000",
            "commanded_delay_cycles": "0",
            "raw_record_valid": "1",
            "raw_sequence_id": sequence,
            "raw_data": data,
            "adapted_record_valid": "1" if valid else "0",
            "adapted_sequence_id": sequence,
            "adapted_data": data,
            "record_sample_cycle": str(tx * 2),
            "adapted_valid_assert_cycle": str(tx * 2),
        },
    )


def _event(
    index: int,
    event_type: str,
    cycle: int,
    *,
    transaction: int | str = "NA",
    phase: str = "POST_RISING_SETTLED",
    replica: str = "NA",
    fault_id: str = "NA",
    fault_type: str = "NA",
    mode_before: str = "NA",
    mode_after: str = "NA",
    active_before: str = "NA",
    active_after: str = "NA",
    isolated_before: str = "NA",
    isolated_after: str = "NA",
) -> dict[str, str]:
    return _row(
        EVENT_HEADER,
        {
            "run_id": "synthetic-run",
            "observation_id": f"OB{index:06d}",
            "fault_event_id": fault_id,
            "event_index": str(index),
            "cycle_index": str(cycle),
            "simulation_time": f"{cycle * 10} ns",
            "edge_phase": phase,
            "transaction_index": str(transaction),
            "event_type": event_type,
            "replica_id": replica,
            "fault_type": fault_type,
            "reported_outlier_id": "NA",
            "response_sequence_id": "NA",
            "mode_before": mode_before,
            "mode_after": mode_after,
            "active_mask_before": active_before,
            "active_mask_after": active_after,
            "suspect_mask_before": "0000" if mode_before != "NA" else "NA",
            "suspect_mask_after": "0000" if mode_after != "NA" else "NA",
            "isolated_mask_before": isolated_before,
            "isolated_mask_after": isolated_after,
            "detail_code": "NA",
        },
    )


def _metric(status: str = "NOT_APPLICABLE", reason: str = "not applicable") -> dict[str, object]:
    return {"status": status, "reason": reason}


def _manifest_entry(
    profile: str,
    *,
    tx_indices: list[int],
    detection_events: list[dict[str, object]] | None = None,
    mask_indices: list[int] | None = None,
    false_targets: dict[str, list[str]] | None = None,
    isolation_events: list[dict[str, object]] | None = None,
    promotion_opportunities: list[dict[str, object]] | None = None,
) -> dict[str, object]:
    detection_events = detection_events or []
    isolation_events = isolation_events or []
    mask_indices = mask_indices or []
    false_targets = false_targets or {}
    promotion_opportunities = promotion_opportunities or []
    no_events: list[dict[str, object]] = []
    metrics: dict[str, dict[str, object]] = {
        "scenario_detection_rate": {
            "status": "ELIGIBLE" if detection_events else "NOT_APPLICABLE",
            **({"reason": "no eligible event"} if not detection_events else {}),
            "eligible_events": detection_events,
            "ineligible_events": no_events,
        },
        "output_masking_success": {
            "status": "ELIGIBLE" if mask_indices else "NOT_APPLICABLE",
            **({"reason": "no eligible transaction"} if not mask_indices else {}),
            "eligible_transactions": mask_indices,
            "ineligible_transactions": [],
        },
        "false_isolation_count": {
            "status": "ELIGIBLE" if false_targets else "NOT_APPLICABLE",
            **({"reason": "profile has no isolation capability"} if not false_targets else {}),
            "eligible_transactions": [int(key) for key in false_targets],
            "ineligible_transactions": [],
            "target_by_transaction": {"default": [], "overrides": false_targets},
        },
        "detection_latency": {
            "status": "ELIGIBLE" if detection_events else "NOT_APPLICABLE",
            **({"reason": "no eligible event"} if not detection_events else {}),
            "eligible_events": detection_events,
            "ineligible_events": no_events,
        },
        "isolation_latency": {
            "status": "ELIGIBLE" if isolation_events else "NOT_APPLICABLE",
            **({"reason": "no eligible isolation event"} if not isolation_events else {}),
            "eligible_events": isolation_events,
            "ineligible_events": no_events,
        },
        "standby_promotion_latency": {
            "status": "ELIGIBLE" if promotion_opportunities else "NOT_APPLICABLE",
            **({"reason": "profile has no standby promotion"} if not promotion_opportunities else {}),
            "opportunities": promotion_opportunities,
        },
        "degraded_mode_duration": (
            {"status": "ELIGIBLE"}
            if profile in {"B2", "B3"}
            else {"status": "NOT_APPLICABLE", "reason": "profile has no degraded mode"}
        ),
        "unsafe_valid_output_count": {
            "status": "ELIGIBLE",
            "eligible_transactions": tx_indices,
        },
        "response_completion": {
            "status": "ELIGIBLE",
            "eligible_transactions": tx_indices,
        },
        "model_service_availability": {
            "status": "ELIGIBLE",
            "eligible_transactions": tx_indices,
        },
    }
    return {
        "profile_id": profile,
        "scenario_id": f"SYNTHETIC_{profile}",
        "source_basis": "Synthetic fixed test schedule, MET-AVFT-001 Sections 3 and 5.",
        "transaction_count": max(tx_indices, default=1),
        "metrics": metrics,
    }


def _make_inputs(
    root: Path,
    profile: str,
    transactions: list[dict[str, str]],
    replicas: list[dict[str, str]],
    events: list[dict[str, str]],
    entry: dict[str, object],
) -> tuple[Path, Path, Path]:
    run_directory = root / "synthetic-run"
    run_directory.mkdir()
    run_directory_id = "synthetic-run"
    campaign = b"synthetic campaign configuration\n"
    (run_directory / "campaign.yaml").write_bytes(campaign)
    _write_csv(run_directory / "transactions.csv", TRANSACTION_HEADER, transactions)
    _write_csv(run_directory / "replica_records.csv", REPLICA_HEADER, replicas)
    _write_csv(run_directory / "events.csv", EVENT_HEADER, events)
    metadata = {
        "run_id": run_directory_id,
        "profile_id": profile,
        "scenario_id": f"SYNTHETIC_{profile}",
        "status": "SUCCEEDED",
        "run_exit_status": 0,
        "stages": {
            name: {"status": "SUCCEEDED", "returncode": 0}
            for name in ("compile", "elaboration", "run")
        },
        "git_commit": "a" * 40,
        "git_worktree_clean": True,
        "campaign_config_sha256": hashlib.sha256(campaign).hexdigest(),
        "compile_command": ["ghdl", "-a", "--std=02"],
        "elaboration_command": ["ghdl", "-e", "--std=02", f"tb_{profile.lower()}"],
        "run_command": ["ghdl", "-r", "--std=02", f"tb_{profile.lower()}"],
        "campaign_config": {"profile_id": profile},
        "top_entity": f"tb_{profile.lower()}",
        "python_version": "3.12.0",
        "simulator_name": "GHDL",
        "simulator_version": "test GHDL",
        "vhdl_standard": "2002",
    }
    (run_directory / "run_metadata.json").write_text(json.dumps(metadata), encoding="utf-8")
    hashes = {
        filename: hashlib.sha256((run_directory / filename).read_bytes()).hexdigest()
        for filename in ("transactions.csv", "replica_records.csv", "events.csv")
    }
    report_path = root / "validation.json"
    report_path.write_text(
        json.dumps(
            {
                "report_schema_version": "1.0",
                "valid": True,
                "run_directory": str(run_directory.resolve()),
                "run_id": run_directory_id,
                "profile_id": profile,
                "scenario_id": f"SYNTHETIC_{profile}",
                "row_counts": {
                    "transactions.csv": len(transactions),
                    "replica_records.csv": len(replicas),
                    "events.csv": len(events),
                },
                "input_sha256": hashes,
                "findings": [],
            }
        ),
        encoding="utf-8",
    )
    manifest_path = root / "manifest.json"
    manifest_path.write_text(
        json.dumps(
            {
                "manifest_schema_version": "1.0",
                "manifest_id": "synthetic-test-manifest",
                "runs": {run_directory_id: entry},
            }
        ),
        encoding="utf-8",
    )
    return run_directory, report_path, manifest_path


class MetricAggregatorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.root = Path(self.temporary_directory.name)

    def test_hand_calculated_b3_metrics_and_promotion(self) -> None:
        profile = "B3"
        tx1 = _transaction(1, profile=profile, scenario="SYNTHETIC_B3", close_cycle=2)
        tx2 = _transaction(
            2,
            profile=profile,
            scenario="SYNTHETIC_B3",
            data="1003",
            outlier="00",
            pre_mode="TRIPLEX_NOMINAL",
            post_mode="DEGRADED_DUPLEX",
            pre_isolated="0000",
            post_isolated="0001",
            close_cycle=4,
            production_cycle=4,
            handshake_cycle=5,
        )
        tx3 = _transaction(
            3,
            profile=profile,
            scenario="SYNTHETIC_B3",
            pre_mode="SPARE_QUALIFYING",
            post_mode="TRIPLEX_RECOVERED",
            pre_isolated="0001",
            post_isolated="0001",
            pre_active="0110",
            post_active="1110",
            close_cycle=6,
            production_cycle=6,
            handshake_cycle=7,
        )
        tx4 = _transaction(
            4,
            profile=profile,
            scenario="SYNTHETIC_B3",
            sequence="FFFF",
            close_cycle=8,
            production_cycle=8,
            handshake_cycle=9,
        )
        transactions = [tx1, tx2, tx3, tx4]
        replicas: list[dict[str, str]] = []
        for row in transactions:
            tx = int(row["transaction_index"])
            seq = row["request_sequence_id"]
            golden = row["golden_result"]
            for replica in ("A", "B", "C", "D"):
                faulted = tx == 2 and replica == "A"
                data = "1003" if faulted else golden
                replicas.append(
                    _replica(
                        tx,
                        replica,
                        seq,
                        data,
                        profile=profile,
                        fault_id="FE000001" if faulted or (tx == 3 and replica == "A") else "NA",
                        fault_type="DATA_CORRUPTION" if faulted or (tx == 3 and replica == "A") else "NONE",
                    )
                )
        events = [
            _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
            _event(2, "FAULT_ACTIVATION", 3, transaction=2, phase="PRE_RISING", replica="A", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(3, "RESPONSE_PRODUCTION", 4, transaction=2, replica="NA", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(
                4,
                "ISOLATION_TRANSITION",
                4,
                transaction=2,
                replica="A",
                fault_id="FE000001",
                fault_type="DATA_CORRUPTION",
                mode_before="TRIPLEX_SUSPECT",
                mode_after="DEGRADED_DUPLEX",
                active_before="0111",
                active_after="0110",
                isolated_before="0000",
                isolated_after="0001",
            ),
            _event(5, "MODE_TRANSITION", 4, transaction=2, fault_id="FE000001", fault_type="DATA_CORRUPTION", mode_before="TRIPLEX_SUSPECT", mode_after="DEGRADED_DUPLEX", active_before="0111", active_after="0110", isolated_before="0000", isolated_after="0001"),
            _event(6, "MODE_TRANSITION", 5, transaction=3, mode_before="DEGRADED_DUPLEX", mode_after="SPARE_QUALIFYING", active_before="0110", active_after="0110", isolated_before="0001", isolated_after="0001"),
            _event(
                7,
                "PROMOTION_TRANSITION",
                6,
                transaction=3,
                replica="A",
                fault_id="FE000001",
                fault_type="DATA_CORRUPTION",
                mode_before="SPARE_QUALIFYING",
                mode_after="TRIPLEX_RECOVERED",
                active_before="0110",
                active_after="1110",
                isolated_before="0001",
                isolated_after="0001",
            ),
            _event(8, "MODE_TRANSITION", 6, transaction=3, mode_before="SPARE_QUALIFYING", mode_after="TRIPLEX_RECOVERED", active_before="0110", active_after="1110", isolated_before="0001", isolated_after="0001"),
            _event(9, "FAULT_RESTORATION", 8, transaction=4, phase="PRE_RISING", replica="A", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(10, "RESPONSE_PRODUCTION", 6, transaction=3),
            _event(11, "RESPONSE_PRODUCTION", 8, transaction=4),
            _event(12, "RUN_END", 9, phase="BETWEEN_EDGES"),
        ]
        event_ref = {
            "activation_transaction": 2,
            "target_replica": "A",
            "fault_type": "DATA_CORRUPTION",
        }
        entry = _manifest_entry(
            profile,
            tx_indices=[1, 2, 3, 4],
            detection_events=[event_ref],
            mask_indices=[2],
            false_targets={"1": [], "2": ["A"], "3": [], "4": []},
            isolation_events=[event_ref],
            promotion_opportunities=[{"isolation_transaction": 2, "target_replica": "A"}],
        )
        run, report, manifest = _make_inputs(
            self.root, profile, transactions, replicas, events, entry
        )
        result = aggregate_run(run, report, manifest)
        repeated = aggregate_run(run, report, manifest)
        self.assertEqual(
            json.dumps(result, sort_keys=True, allow_nan=False),
            json.dumps(repeated, sort_keys=True, allow_nan=False),
        )
        metrics = result["metrics"]
        self.assertEqual(metrics["scenario_detection_rate"]["value"], 1.0)
        self.assertEqual(metrics["detection_latency"]["event_latencies_detected_only"][0]["transaction_latency"], 1)
        self.assertEqual(metrics["isolation_latency"]["event_latencies"][0]["cycle_latency"], 1)
        self.assertEqual(metrics["standby_promotion_latency"]["promotion_latencies"][0]["accepted_transaction_latency"], 1)
        opportunity = metrics["standby_promotion_latency"]["opportunities"][0]
        self.assertEqual(opportunity["qualification_attempt_count"], 1)
        self.assertEqual(opportunity["successful_qualifying_transaction_count"], 1)
        self.assertEqual(metrics["output_masking_success"]["value"], 0.0)
        self.assertEqual(metrics["false_isolation_count"]["false_isolation_count"], 0)
        self.assertEqual(metrics["unsafe_valid_output_count"]["unsafe_valid_output_count"], 2)
        self.assertEqual(metrics["unsafe_valid_output_count"]["sequence_mismatch_count"], 1)
        self.assertEqual(metrics["response_completion"]["production_ratio"]["value"], 1.0)
        self.assertEqual(metrics["model_service_availability"]["model_service_ratio"]["value"], 1.0)
        self.assertEqual(metrics["model_service_availability"]["correct_result_availability"]["value"], 0.5)
        self.assertEqual(
            metrics["degraded_mode_duration"]["transaction_sampling"]["mode_transactions"]["SPARE_QUALIFYING"],
            1,
        )
        provenance = result["provenance"]
        evidence = provenance["original_evidence"]
        implementation = provenance["aggregation_implementation"]
        self.assertEqual(
            evidence["run_metadata_sha256"],
            hashlib.sha256((run / "run_metadata.json").read_bytes()).hexdigest(),
        )
        self.assertEqual(
            evidence["campaign_config_sha256"],
            hashlib.sha256((run / "campaign.yaml").read_bytes()).hexdigest(),
        )
        self.assertEqual(
            evidence["validation_report_sha256"],
            hashlib.sha256(report.read_bytes()).hexdigest(),
        )
        self.assertEqual(
            evidence["csv_sha256"]["transactions.csv"],
            hashlib.sha256((run / "transactions.csv").read_bytes()).hexdigest(),
        )
        self.assertEqual(evidence["git_worktree_clean"], True)
        self.assertEqual(implementation["python_version"], platform.python_version())
        repository_root = Path(__file__).resolve().parents[2]
        for key, path in (
            ("metric_aggregator_sha256", repository_root / "verification/scripts/metric_aggregator.py"),
            ("aggregate_metrics_sha256", repository_root / "verification/scripts/aggregate_metrics.py"),
            ("metric_specification_sha256", repository_root / "docs/verification/phase-4.2-metric-specification.md"),
            ("eligibility_manifest_sha256", manifest),
        ):
            with self.subTest(provenance_field=key):
                self.assertEqual(implementation[key], hashlib.sha256(path.read_bytes()).hexdigest())

    def test_reset_aborted_request_is_masking_failure_but_excluded_from_service_denominator(self) -> None:
        profile = "B2"
        tx1 = _transaction(1, profile=profile, scenario="SYNTHETIC_B2", close_cycle=2)
        tx2 = _transaction(
            2,
            profile=profile,
            scenario="SYNTHETIC_B2",
            data="1003",
            outlier="00",
            pre_mode="TRIPLEX_NOMINAL",
            post_mode="DEGRADED_DUPLEX",
            pre_isolated="0000",
            post_isolated="0001",
            close_cycle=4,
            production_cycle=4,
            handshake_cycle=5,
        )
        tx3 = _transaction(
            3,
            profile=profile,
            scenario="SYNTHETIC_B2",
            produced=False,
            handshake=False,
            reset_aborted=True,
            valid=False,
            pre_mode="NA",
            post_mode="NA",
            pre_isolated="NA",
            post_isolated="NA",
            pre_active="NA",
            post_active="NA",
            pre_standby="NA",
            post_standby="NA",
        )
        transactions = [tx1, tx2, tx3]
        replicas = []
        for row in transactions:
            tx = int(row["transaction_index"])
            seq = row["request_sequence_id"]
            golden = row["golden_result"]
            for replica in ("A", "B", "C"):
                faulted = tx in {2, 3} and replica == "A"
                replicas.append(
                    _replica(
                        tx,
                        replica,
                        seq,
                        "1003" if tx == 2 and replica == "A" else golden,
                        profile=profile,
                        fault_id="FE000001" if faulted else "NA",
                        fault_type="DATA_CORRUPTION" if faulted else "NONE",
                    )
                )
        events = [
            _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
            _event(2, "FAULT_ACTIVATION", 3, transaction=2, phase="PRE_RISING", replica="A", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(3, "RESPONSE_PRODUCTION", 4, transaction=2, fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(4, "ISOLATION_TRANSITION", 4, transaction=2, replica="A", fault_id="FE000001", fault_type="DATA_CORRUPTION", mode_before="TRIPLEX_NOMINAL", mode_after="DEGRADED_DUPLEX", active_before="0111", active_after="0110", isolated_before="0000", isolated_after="0001"),
            _event(5, "MODE_TRANSITION", 4, transaction=2, mode_before="TRIPLEX_NOMINAL", mode_after="DEGRADED_DUPLEX", active_before="0111", active_after="0110", isolated_before="0000", isolated_after="0001"),
            _event(6, "RESET_ASSERTED", 5, transaction=3, phase="FALLING"),
            _event(7, "MODE_TRANSITION", 6, transaction=3, fault_id="FE000001", fault_type="DATA_CORRUPTION", mode_before="DEGRADED_DUPLEX", mode_after="INITIALISING", active_before="0110", active_after="0111", isolated_before="0001", isolated_after="0000"),
            _event(8, "FAULT_RESET_TERMINATION", 6, transaction=3, phase="PRE_RISING", replica="A", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(9, "RESET_ABORT", 6, transaction=3, phase="PRE_RISING", fault_id="FE000001", fault_type="DATA_CORRUPTION"),
            _event(10, "RESET_DEASSERTED", 6, phase="FALLING"),
            _event(11, "MODE_TRANSITION", 7, mode_before="INITIALISING", mode_after="TRIPLEX_NOMINAL", active_before="0111", active_after="0111", isolated_before="0000", isolated_after="0000"),
            _event(12, "RUN_END", 8, phase="BETWEEN_EDGES"),
        ]
        event_ref = {
            "activation_transaction": 2,
            "target_replica": "A",
            "fault_type": "DATA_CORRUPTION",
        }
        entry = _manifest_entry(
            profile,
            tx_indices=[1, 2, 3],
            detection_events=[event_ref],
            mask_indices=[2, 3],
            false_targets={"1": [], "2": ["A"]},
            isolation_events=[event_ref],
        )
        entry["metrics"]["false_isolation_count"]["eligible_transactions"] = [1, 2]
        run, report, manifest = _make_inputs(
            self.root, profile, transactions, replicas, events, entry
        )
        result = aggregate_run(run, report, manifest)["metrics"]
        completion = result["response_completion"]
        service = result["model_service_availability"]
        self.assertEqual(result["output_masking_success"]["value"], 0.0)
        self.assertEqual(completion["eligible_accepted_requests"], 2)
        self.assertEqual(completion["reset_aborted_requests_excluded"], 1)
        self.assertEqual(completion["reset_aborted_after_production"], 0)
        self.assertEqual(completion["production_ratio"]["value"], 1.0)
        self.assertEqual(service["model_service_ratio"]["value"], 1.0)
        self.assertEqual(service["correct_result_availability"]["value"], 0.5)
        self.assertEqual(result["unsafe_valid_output_count"]["unsafe_valid_output_count"], 1)

    def test_reset_aborted_after_production_is_excluded_from_completion_and_service(self) -> None:
        profile = "B2"
        tx1 = _transaction(1, profile=profile, scenario="SYNTHETIC_B2", close_cycle=2)
        tx2 = _transaction(
            2,
            profile=profile,
            scenario="SYNTHETIC_B2",
            reset_aborted=True,
            handshake=False,
            close_cycle=4,
            production_cycle=4,
            reset_abort_cycle=5,
        )
        transactions = [tx1, tx2]
        replicas = [
            _replica(
                int(row["transaction_index"]),
                replica,
                row["request_sequence_id"],
                row["golden_result"],
                profile=profile,
            )
            for row in transactions
            for replica in ("A", "B", "C")
        ]
        events = [
            _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
            _event(2, "RESET_ASSERTED", 4, transaction=2, phase="FALLING"),
            _event(3, "RESET_ABORT", 5, transaction=2, phase="PRE_RISING"),
            _event(4, "RESET_DEASSERTED", 5, phase="FALLING"),
            _event(5, "RUN_END", 7, phase="BETWEEN_EDGES"),
        ]
        entry = _manifest_entry(
            profile,
            tx_indices=[1, 2],
            false_targets={"1": [], "2": []},
        )
        run, report, manifest = _make_inputs(
            self.root, profile, transactions, replicas, events, entry
        )
        result = aggregate_run(run, report, manifest)["metrics"]
        completion = result["response_completion"]
        service = result["model_service_availability"]
        self.assertEqual(completion["reset_aborted_requests_excluded"], 1)
        self.assertEqual(completion["reset_aborted_after_production"], 1)
        self.assertEqual(completion["production_ratio"]["value"], 1.0)
        self.assertEqual(completion["handshake_consumption_ratio"]["value"], 1.0)
        self.assertEqual(service["eligible_accepted_requests"], 1)
        self.assertEqual(service["model_service_ratio"]["value"], 1.0)

    def test_qualification_attempts_stop_at_reset_termination(self) -> None:
        transactions = {
            2: {
                "transaction_index": "2",
                "transaction_close_cycle": "4",
                "pre_close_mode": "TRIPLEX_SUSPECT",
                "post_close_mode": "DEGRADED_DUPLEX",
                "pre_close_active_mask": "0111",
                "post_close_active_mask": "0110",
                "request_sequence_id": "0002",
            },
            3: {
                "transaction_index": "3",
                "transaction_close_cycle": "6",
                "pre_close_mode": "SPARE_QUALIFYING",
                "post_close_mode": "SPARE_QUALIFYING",
                "pre_close_active_mask": "0110",
                "post_close_active_mask": "0110",
                "request_sequence_id": "0003",
            },
            4: {
                "transaction_index": "4",
                "transaction_close_cycle": "10",
                "pre_close_mode": "SPARE_QUALIFYING",
                "post_close_mode": "SPARE_QUALIFYING",
                "pre_close_active_mask": "0110",
                "post_close_active_mask": "0110",
                "request_sequence_id": "0004",
            },
        }
        replicas = {
            index: [
                {
                    "replica_id": replica,
                    "adapted_record_valid": "1",
                    "adapted_sequence_id": f"000{index}",
                    "adapted_data": "1234",
                }
                for replica in ("B", "C", "D")
            ]
            for index in (3, 4)
        }
        events = [
            _event(
                1,
                "ISOLATION_TRANSITION",
                4,
                transaction=2,
                replica="A",
                mode_before="TRIPLEX_SUSPECT",
                mode_after="DEGRADED_DUPLEX",
                active_before="0111",
                active_after="0110",
                isolated_before="0000",
                isolated_after="0001",
            ),
            _event(
                2,
                "MODE_TRANSITION",
                8,
                mode_before="SPARE_QUALIFYING",
                mode_after="INITIALISING",
            ),
            _event(3, "RUN_END", 12, phase="BETWEEN_EDGES"),
        ]
        block = {
            "status": "ELIGIBLE",
            "opportunities": [{"isolation_transaction": 2, "target_replica": "A"}],
        }
        result = _compute_promotion(block, transactions, replicas, events)
        opportunity = result["opportunities"][0]
        self.assertEqual(opportunity["reset_sample_cycle"], 8)
        self.assertEqual(opportunity["qualification_attempt_transaction_indices"], [3])
        self.assertEqual(opportunity["successful_qualifying_transaction_indices"], [3])

    def test_zero_eligible_detection_denominator_is_not_applicable(self) -> None:
        profile = "B1"
        transaction = _transaction(1, profile=profile, scenario="SYNTHETIC_B1", close_cycle=2)
        entry = _manifest_entry(profile, tx_indices=[1])
        entry["metrics"]["scenario_detection_rate"] = {
            "status": "ELIGIBLE",
            "eligible_events": [],
            "ineligible_events": [],
        }
        entry["metrics"]["detection_latency"] = {
            "status": "ELIGIBLE",
            "eligible_events": [],
            "ineligible_events": [],
        }
        run, report, manifest = _make_inputs(
            self.root,
            profile,
            [transaction],
            [
                _replica(1, replica, transaction["request_sequence_id"], transaction["golden_result"], profile=profile)
                for replica in ("A", "B", "C")
            ],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        result = aggregate_run(run, report, manifest)["metrics"]["scenario_detection_rate"]
        self.assertEqual(result["status"], "NOT_APPLICABLE")
        self.assertIsNone(result["value"])
        self.assertEqual(result["denominator"], 0)

    def test_invalid_handshaken_response_counts_as_completion_not_service(self) -> None:
        profile = "B1"
        transaction = _transaction(
            1,
            profile=profile,
            scenario="SYNTHETIC_B1",
            valid=False,
            close_cycle=2,
        )
        entry = _manifest_entry(profile, tx_indices=[1])
        run, report, manifest = _make_inputs(
            self.root,
            profile,
            [transaction],
            [
                _replica(
                    1,
                    replica,
                    transaction["request_sequence_id"],
                    transaction["golden_result"],
                    profile=profile,
                )
                for replica in ("A", "B", "C")
            ],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        result = aggregate_run(run, report, manifest)["metrics"]
        self.assertEqual(result["response_completion"]["production_ratio"]["value"], 1.0)
        self.assertEqual(result["response_completion"]["handshake_consumption_ratio"]["value"], 1.0)
        self.assertEqual(result["model_service_availability"]["model_service_ratio"]["value"], 0.0)
        self.assertEqual(result["model_service_availability"]["valid_result_quality_counts"]["INVALID"], 0)
        self.assertEqual(result["unsafe_valid_output_count"]["unsafe_valid_output_count"], 0)

    def test_cli_writes_exclusively_outside_run_and_marks_unresolved_partial(self) -> None:
        profile = "B0"
        transaction = _transaction(1, profile=profile, scenario="SYNTHETIC_B0", close_cycle=2)
        entry = _manifest_entry(profile, tx_indices=[1])
        run, report, manifest = _make_inputs(
            self.root,
            profile,
            [transaction],
            [_replica(1, "A", transaction["request_sequence_id"], transaction["golden_result"], profile=profile)],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        analysis_root = self.root / "analysis"
        output = analysis_root / "synthetic-run" / "metrics.json"
        arguments = [
            "--run-dir", str(run),
            "--validation-report", str(report),
            "--eligibility-manifest", str(manifest),
            "--analysis-root", str(analysis_root),
        ]
        self.assertEqual(aggregate_main(arguments), 0)
        generated = json.loads(output.read_text(encoding="utf-8"))
        self.assertEqual(generated["aggregation_status"], "COMPLETE")
        self.assertEqual((output.parent / "validation_report.json").read_bytes(), report.read_bytes())
        self.assertEqual((output.parent / "eligibility_manifest.json").read_bytes(), manifest.read_bytes())
        self.assertEqual(
            generated["retained_artifacts"]["validation_report"]["sha256"],
            hashlib.sha256(report.read_bytes()).hexdigest(),
        )
        with redirect_stderr(StringIO()):
            self.assertEqual(aggregate_main(arguments), 1)

        protected_output = run / "synthetic-run" / "metrics.json"
        with redirect_stderr(StringIO()):
            self.assertEqual(
                aggregate_main(
                    [
                        "--run-dir", str(run),
                        "--validation-report", str(report),
                        "--eligibility-manifest", str(manifest),
                        "--output", str(protected_output),
                    ]
                ),
                2,
            )
        self.assertFalse(protected_output.exists())

        partial_manifest = json.loads(manifest.read_text(encoding="utf-8"))
        partial_manifest["runs"]["synthetic-run"]["metrics"]["output_masking_success"] = {
            "status": "UNRESOLVED",
            "reason": "synthetic unresolved eligibility",
            "eligible_transactions": [],
            "ineligible_transactions": [],
        }
        manifest.write_text(json.dumps(partial_manifest), encoding="utf-8")
        partial_output = self.root / "partial-analysis" / "synthetic-run" / "metrics.json"
        with redirect_stderr(StringIO()):
            self.assertEqual(
                aggregate_main(
                    [
                        "--run-dir", str(run),
                        "--validation-report", str(report),
                        "--eligibility-manifest", str(manifest),
                        "--output", str(partial_output),
                    ]
                ),
                1,
            )
        partial = json.loads(partial_output.read_text(encoding="utf-8"))
        self.assertEqual(partial["aggregation_status"], "PARTIAL")
        self.assertEqual(partial["metrics"]["output_masking_success"]["status"], "UNRESOLVED")

    def test_b3_false_isolation_manifest_excludes_standby_and_multifault_cases(self) -> None:
        repository_root = Path(__file__).resolve().parents[2]
        manifest_path = repository_root / "configs/phase42-eligibility-v1.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        metrics = manifest["runs"]["b3-reset-associated-20261221-010832"]["metrics"]
        false_isolation = metrics["false_isolation_count"]
        excluded = {14, 21, 22, 23, 24, 25, 26, 27, 29}
        eligible = set(false_isolation["eligible_transactions"])
        ineligible = {
            entry["transaction_index"]: entry["reason"]
            for entry in false_isolation["ineligible_transactions"]
        }
        self.assertTrue(excluded.isdisjoint(eligible))
        self.assertTrue(excluded.issubset(ineligible))
        self.assertTrue(all(ineligible[index] for index in excluded))
        self.assertEqual(
            set(false_isolation["target_by_transaction"]["overrides"]),
            {
                str(index)
                for index in eligible
                if index
                in {
                    4, 6, 8, 12, 19, 20, 28, 30, 33, 38, 39, 40, 41, 42,
                    44, 46, 54, 55, 57, 58,
                }
            },
        )
        masking = metrics["output_masking_success"]
        masking_eligible = set(masking["eligible_transactions"])
        self.assertTrue({14, 21, 23, 24, 25, 26, 27, 29}.issubset(masking_eligible))
        self.assertIn(22, {
            entry["transaction_index"] for entry in masking["ineligible_transactions"]
        })

    def test_rejects_changed_evidence_after_validation(self) -> None:
        profile = "B0"
        transaction = _transaction(1, profile=profile, scenario="SYNTHETIC_B0", close_cycle=2)
        entry = _manifest_entry(profile, tx_indices=[1])
        run, report, manifest = _make_inputs(
            self.root,
            profile,
            [transaction],
            [_replica(1, "A", transaction["request_sequence_id"], transaction["golden_result"], profile=profile)],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        with (run / "transactions.csv").open("a", encoding="utf-8") as stream:
            stream.write("\n")
        with self.assertRaisesRegex(MetricAggregationError, "hashes"):
            aggregate_run(run, report, manifest)

    def test_rejects_unknown_metric_and_manifest_run_mismatch(self) -> None:
        profile = "B0"
        transaction = _transaction(1, profile=profile, scenario="SYNTHETIC_B0", close_cycle=2)
        entry = _manifest_entry(profile, tx_indices=[1])
        run, report, manifest_path = _make_inputs(
            self.root,
            profile,
            [transaction],
            [_replica(1, "A", transaction["request_sequence_id"], transaction["golden_result"], profile=profile)],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["runs"]["synthetic-run"]["metrics"]["unapproved_metric"] = {}
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        with self.assertRaisesRegex(MetricAggregationError, "every approved metric"):
            aggregate_run(run, report, manifest_path)

    def test_rejects_manifest_reference_to_missing_transaction(self) -> None:
        profile = "B0"
        transaction = _transaction(1, profile=profile, scenario="SYNTHETIC_B0", close_cycle=2)
        entry = _manifest_entry(profile, tx_indices=[1])
        run, report, manifest_path = _make_inputs(
            self.root,
            profile,
            [transaction],
            [_replica(1, "A", transaction["request_sequence_id"], transaction["golden_result"], profile=profile)],
            [
                _event(1, "RUN_START", 0, phase="PRE_FIRST_RISING"),
                _event(2, "RUN_END", 3, phase="BETWEEN_EDGES"),
            ],
            entry,
        )
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["runs"]["synthetic-run"]["metrics"]["unsafe_valid_output_count"][
            "eligible_transactions"
        ] = [1, 2]
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        with self.assertRaisesRegex(MetricAggregationError, "missing transaction"):
            aggregate_run(run, report, manifest_path)


if __name__ == "__main__":
    unittest.main()
