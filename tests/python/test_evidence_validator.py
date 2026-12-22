from __future__ import annotations

import csv
import hashlib
import io
import json
from collections.abc import Callable
from pathlib import Path
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

from verification.scripts.campaign_config import (
    parse_campaign_config,
    parse_sensitivity_matrix,
)
from verification.scripts.evidence_validator import (
    EVENT_HEADER,
    REPLICA_HEADER,
    TRANSACTION_HEADER,
    ValidationReport,
    _validate_observation_associations,
    validate_run,
)
from verification.scripts.ghdl_runner import SOURCE_CLOSURES
from verification.scripts.validate_evidence import main


def _campaign(profile_id: str, *, sensitivity_only: bool = False) -> bytes:
    parameter_text = {
        "B0": "{}",
        "B1": "{w: 2}",
        "B2": "{w: 2, m: 2}",
        "B3": f"{{lane_response_timeout_cycles: 2, mismatch_persistence: 2, "
        f"standby_qualify_samples: {3 if sensitivity_only else 2}}}",
    }[profile_id]
    scenario_id = (
        {
            "B1": "B1_W_SENSITIVITY",
            "B2": "B2_M_SENSITIVITY",
            "B3": "B3_SENSITIVITY",
        }[profile_id]
        if sensitivity_only
        else f"SYNTHETIC_{profile_id}"
    )
    document = (
        "schema_version: 1\n"
        f"profile_id: {profile_id}\n"
        f"scenario_id: {scenario_id}\n"
        "cal_offset: 16\n"
    )
    if sensitivity_only:
        document += "sensitivity_only: true\n"
    document += f"parameters: {parameter_text}\n"
    return document.encode("utf-8")


def _event(
    run_id: str,
    event_index: int,
    event_type: str,
    cycle: int,
    simulation_time_fs: int,
    edge_phase: str,
    *,
    transaction_index: int | str = "NA",
    replica_id: str = "NA",
    response_sequence_id: str = "NA",
    detail_code: str = "NA",
) -> dict[str, str]:
    row = {field: "NA" for field in EVENT_HEADER}
    row.update(
        {
            "run_id": run_id,
            "observation_id": f"OB{event_index:06d}",
            "fault_event_id": "NA",
            "event_index": str(event_index),
            "cycle_index": str(cycle),
            "simulation_time": f"{simulation_time_fs} fs",
            "edge_phase": edge_phase,
            "transaction_index": str(transaction_index),
            "event_type": event_type,
            "replica_id": replica_id,
            "fault_type": "NA",
            "reported_outlier_id": "NA",
            "response_sequence_id": response_sequence_id,
            "detail_code": detail_code,
        }
    )
    return row


def _write_rows(path: Path, header: tuple[str, ...], rows: list[dict[str, str]]) -> None:
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(header)
        for row in rows:
            writer.writerow([row[field] for field in header])


def _refresh_recorded_row_counts(run_directory: Path) -> None:
    metadata_path = run_directory / "run_metadata.json"
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    counts = {}
    for filename in ("transactions.csv", "replica_records.csv", "events.csv"):
        with (run_directory / filename).open(encoding="utf-8", newline="") as stream:
            counts[filename] = max(0, sum(1 for _ in csv.reader(stream)) - 1)
    metadata["output_row_counts"] = counts
    metadata_path.write_text(json.dumps(metadata), encoding="utf-8")


def _reindex_events(rows: list[dict[str, str]]) -> None:
    for index, row in enumerate(rows, start=1):
        row["event_index"] = str(index)
        row["observation_id"] = f"OB{index:06d}"


def _make_run(
    directory: Path,
    profile_id: str,
    *,
    reset_abort: bool = False,
    sensitivity_only: bool = False,
    matrix_entry: str | None = None,
) -> Path:
    if matrix_entry is None:
        raw_config = _campaign(profile_id, sensitivity_only=sensitivity_only)
        config = parse_campaign_config(raw_config)
        run_id = f"synthetic-{profile_id.lower()}"
    else:
        repository_root = Path(__file__).resolve().parents[2]
        raw_config = (repository_root / "configs/phase43-sensitivity-matrix.yaml").read_bytes()
        entry = parse_sensitivity_matrix(raw_config)[matrix_entry]
        config = entry.config
        run_id = entry.run_id
    run_directory = directory / run_id
    run_directory.mkdir(parents=True)
    (run_directory / "ghdl_work").mkdir()
    (run_directory / "campaign.yaml").write_bytes(raw_config)
    top_entity = config.top_entity
    workdir = str(run_directory.resolve() / "ghdl_work")
    compile_command = [
        "ghdl",
        "-a",
        "--std=02",
        f"--workdir={workdir}",
        *[f"/synthetic-repo/{source}" for source in SOURCE_CLOSURES[profile_id]],
    ]
    elaboration_command = [
        "ghdl",
        "-e",
        "--std=02",
        f"--workdir={workdir}",
        top_entity,
    ]
    vhdl_generics = {
        "CAL_OFFSET": "16",
        **{key: str(value) for key, value in config.vhdl_parameters().items()},
        "OUTPUT_DIRECTORY": str(run_directory.resolve()),
        "RUN_ID": run_id,
        "SCENARIO_ID": config.scenario_id,
    }
    if profile_id == "B3":
        vhdl_generics["PROFILE_ID"] = "B3"
    if config.sensitivity_only:
        vhdl_generics["SENSITIVITY_ONLY"] = "true"
    generic_arguments = [
        f"-gCAL_OFFSET={config.cal_offset}",
        *[f"-g{key}={value}" for key, value in config.vhdl_parameters().items()],
        f"-gOUTPUT_DIRECTORY={run_directory.resolve()}",
        f"-gRUN_ID={run_id}",
    ]
    if profile_id == "B3":
        generic_arguments.append("-gPROFILE_ID=B3")
    generic_arguments.append(f"-gSCENARIO_ID={config.scenario_id}")
    if config.sensitivity_only:
        generic_arguments.append("-gSENSITIVITY_ONLY=true")
    run_command = [
        "ghdl",
        "-r",
        "--std=02",
        f"--workdir={workdir}",
        top_entity,
        "--assert-level=error",
        *generic_arguments,
    ]
    metadata = {
        "schema_version": "1.0",
        "run_id": run_id,
        "profile_id": profile_id,
        "scenario_id": config.scenario_id,
        "sensitivity_only": config.sensitivity_only,
        "campaign_matrix_entry": matrix_entry,
        "git_commit": "a" * 40,
        "git_worktree_clean": True,
        "simulator_name": "GHDL",
        "simulator_executable": "ghdl",
        "simulator_version": "GHDL test version",
        "python_version": "3.12.0",
        "vhdl_standard": "2002",
        "top_entity": top_entity,
        "compile_command": compile_command,
        "elaboration_command": elaboration_command,
        "run_command": run_command,
        **config.metadata_parameters(),
        "CAL_OFFSET": 16,
        "vhdl_generics": vhdl_generics,
        "campaign_config_source": "/synthetic/campaign.yaml",
        "campaign_config_sha256": hashlib.sha256(raw_config).hexdigest(),
        "campaign_config": config.as_dict(),
        "random_seed": None,
        "start_timestamp": "2026-12-21T00:00:00Z",
        "end_timestamp": "2026-12-21T00:00:01Z",
        "run_exit_status": 0,
        "assertion_failure_count": 0,
        "fatal_warning_count": None,
        "missing_csv_files": [],
        "status": "SUCCEEDED",
        "stages": {
            "ghdl_version": {"status": "SUCCEEDED", "returncode": 0},
            "compile": {"status": "SUCCEEDED", "returncode": 0},
            "elaboration": {"status": "SUCCEEDED", "returncode": 0},
            "run": {"status": "SUCCEEDED", "returncode": 0},
            "csv_presence": {"status": "SUCCEEDED"},
            "csv_row_counts": {"status": "SUCCEEDED", "returncode": 0},
        },
        "output_row_counts": {},
    }
    (run_directory / "run_metadata.json").write_text(
        json.dumps(metadata, indent=2) + "\n",
        encoding="utf-8",
    )

    lanes = {
        "B0": ("R0",),
        "B1": ("A", "B", "C"),
        "B2": ("A", "B", "C"),
        "B3": ("A", "B", "C", "D"),
    }[profile_id]
    golden_result = "1244"
    accepted_cycle = 1
    close_cycle = 3 if profile_id != "B0" and not reset_abort else None
    production_cycle = close_cycle if close_cycle is not None else (None if reset_abort else 1)
    handshake_cycle = None if reset_abort else (production_cycle + 1)
    transaction = {field: "NA" for field in TRANSACTION_HEADER}
    transaction.update(
        {
            "run_id": run_id,
            "profile_id": profile_id,
            "scenario_id": config.scenario_id,
            "transaction_index": "1",
            "request_sequence_id": "A001",
            "accepted_cycle": str(accepted_cycle),
            "accepted_sample": "1234",
            "golden_result": golden_result,
            "response_produced": "0" if reset_abort else "1",
            "response_production_cycle": "NA" if production_cycle is None else str(production_cycle),
            "response_handshake": "0" if reset_abort else "1",
            "response_handshake_cycle": "NA" if handshake_cycle is None else str(handshake_cycle),
            "response_sequence_id": "NA" if reset_abort else "A001",
            "result_valid": "NA" if reset_abort else "1",
            "result_data": "NA" if reset_abort else golden_result,
            "result_quality": "NA" if reset_abort else "NOMINAL",
            "diagnostic_event": "NA" if profile_id in {"B0", "B1"} or reset_abort else "0",
            "outlier_id_valid": "NA" if profile_id in {"B0", "B1"} or reset_abort else "0",
            "outlier_id": "NA",
            "transaction_close_cycle": "NA" if close_cycle is None else str(close_cycle),
            "reset_aborted": "1" if reset_abort else "0",
            "reset_abort_cycle": "2" if reset_abort else "NA",
            "transaction_terminal_status": (
                "RESET_ABORTED_BEFORE_PRODUCTION" if reset_abort else "RESPONSE_HANDSHAKEN"
            ),
        }
    )
    if profile_id in {"B2", "B3"} and close_cycle is not None:
        transaction.update(
            {
                "pre_close_mode": "TRIPLEX_NOMINAL",
                "post_close_mode": "TRIPLEX_NOMINAL",
                "pre_close_active_mask": "0111",
                "post_close_active_mask": "0111",
                "pre_close_suspect_mask": "0000",
                "post_close_suspect_mask": "0000",
                "pre_close_isolated_mask": "0000",
                "post_close_isolated_mask": "0000",
            }
        )
        if profile_id == "B3":
            transaction["pre_close_standby_ready"] = "0"
            transaction["post_close_standby_ready"] = "0"

    replica_rows = []
    for lane in lanes:
        replica = {field: "NA" for field in REPLICA_HEADER}
        replica.update(
            {
                "run_id": run_id,
                "profile_id": profile_id,
                "scenario_id": config.scenario_id,
                "fault_event_id": "NA",
                "transaction_index": "1",
                "request_sequence_id": "A001",
                "replica_id": lane,
                "replica_present": "1",
                "commanded_fault_type": "NONE",
                "commanded_fault_enabled": "0",
                "commanded_data_xor_mask": "0000",
                "commanded_sequence_xor_mask": "0000",
                "commanded_delay_cycles": "0",
                "raw_record_valid": "1",
                "raw_sequence_id": "A001",
                "raw_data": golden_result,
                "adapted_record_valid": "1",
                "adapted_sequence_id": "A001",
                "adapted_data": golden_result,
                "record_sample_cycle": "1",
                "adapted_valid_assert_cycle": "1",
            }
        )
        replica_rows.append(replica)

    events = [
        _event(run_id, 1, "RUN_START", 0, 0, "PRE_FIRST_RISING"),
        _event(run_id, 2, "RESET_ASSERTED", 0, 10_000_000, "FALLING"),
        _event(run_id, 3, "RESET_DEASSERTED", 1, 20_000_000, "FALLING"),
        _event(run_id, 4, "REQUEST_ACCEPT", 1, 25_000_000, "PRE_RISING", transaction_index=1),
    ]
    for offset, lane in enumerate(lanes, start=5):
        events.append(
            _event(
                run_id,
                offset,
                "ADAPTED_VALID_ASSERT",
                1,
                26_000_000,
                "POST_RISING_SETTLED",
                transaction_index=1,
                replica_id=lane,
            )
        )
    next_index = len(events) + 1
    if reset_abort:
        events.extend(
            [
                _event(run_id, next_index, "RESET_ASSERTED", 1, 30_000_000, "FALLING", transaction_index=1),
                _event(run_id, next_index + 1, "RESET_ABORT", 2, 35_000_000, "PRE_RISING", transaction_index=1, detail_code="RESET_BEFORE_PRODUCTION"),
                _event(run_id, next_index + 2, "RESET_DEASSERTED", 2, 40_000_000, "FALLING"),
                _event(run_id, next_index + 3, "RUN_END", 2, 41_000_000, "BETWEEN_EDGES"),
            ]
        )
    else:
        production_time = 26_000_000 if production_cycle == 1 else 46_000_000
        handshake_time = 35_000_000 if handshake_cycle == 2 else 55_000_000
        events.extend(
            [
                _event(run_id, next_index, "RESPONSE_PRODUCTION", production_cycle, production_time, "POST_RISING_SETTLED", transaction_index=1, response_sequence_id="A001"),
                _event(run_id, next_index + 1, "RESPONSE_HANDSHAKE", handshake_cycle, handshake_time, "PRE_RISING", transaction_index=1, response_sequence_id="A001"),
                _event(run_id, next_index + 2, "RUN_END", handshake_cycle, handshake_time + 1_000_000, "BETWEEN_EDGES"),
            ]
        )

    _write_rows(run_directory / "transactions.csv", TRANSACTION_HEADER, [transaction])
    _write_rows(run_directory / "replica_records.csv", REPLICA_HEADER, replica_rows)
    _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
    metadata["output_row_counts"] = {
        "transactions.csv": 1,
        "replica_records.csv": len(replica_rows),
        "events.csv": len(events),
    }
    (run_directory / "run_metadata.json").write_text(
        json.dumps(metadata, indent=2) + "\n",
        encoding="utf-8",
    )
    return run_directory


class EvidenceValidatorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.root = Path(self.temporary_directory.name)

    def test_accepts_recorded_paths_after_checkout_relocation(self) -> None:
        run_directory = _make_run(self.root / "relocated", "B2")
        metadata_path = run_directory / "run_metadata.json"
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))

        recorded_run_directory = (
            Path("/archived/checkout/verification/results/phase43")
            / run_directory.name
        )
        recorded_work_directory = recorded_run_directory / "ghdl_work"

        metadata["vhdl_generics"]["OUTPUT_DIRECTORY"] = str(
            recorded_run_directory
        )

        for command_name in (
            "compile_command",
            "elaboration_command",
            "run_command",
        ):
            metadata[command_name] = [
                f"--workdir={recorded_work_directory}"
                if argument.startswith("--workdir=")
                else argument
                for argument in metadata[command_name]
            ]

        metadata["run_command"] = [
            f"-gOUTPUT_DIRECTORY={recorded_run_directory}"
            if argument.startswith("-gOUTPUT_DIRECTORY=")
            else argument
            for argument in metadata["run_command"]
        ]

        metadata_path.write_text(
            json.dumps(metadata, indent=2) + "\n",
            encoding="utf-8",
        )

        report = validate_run(run_directory)
        self.assertTrue(
            report.valid,
            [finding.as_dict() for finding in report.findings],
        )

    def test_rejects_inconsistent_or_nonisolated_work_directories(self) -> None:
        for mutation in ("inconsistent-commands", "wrong-run-directory"):
            with self.subTest(mutation=mutation):
                run_directory = _make_run(
                    self.root / mutation,
                    "B2",
                )
                metadata_path = run_directory / "run_metadata.json"
                metadata = json.loads(
                    metadata_path.read_text(encoding="utf-8")
                )

                wrong_work_directory = Path(
                    "/archived/checkout/other-run/ghdl_work"
                )

                command_names = (
                    ("elaboration_command",)
                    if mutation == "inconsistent-commands"
                    else (
                        "compile_command",
                        "elaboration_command",
                        "run_command",
                    )
                )

                for command_name in command_names:
                    metadata[command_name] = [
                        f"--workdir={wrong_work_directory}"
                        if argument.startswith("--workdir=")
                        else argument
                        for argument in metadata[command_name]
                    ]

                metadata_path.write_text(
                    json.dumps(metadata, indent=2) + "\n",
                    encoding="utf-8",
                )

                report = validate_run(run_directory)
                self.assertIn(
                    "metadata-command-workdir",
                    {finding.code for finding in report.findings},
                )

    def test_accepts_valid_synthetic_run_for_each_profile(self) -> None:
        for profile in ("B0", "B1", "B2", "B3"):
            with self.subTest(profile=profile):
                run_directory = _make_run(self.root / profile, profile)
                report = validate_run(run_directory)
                self.assertTrue(report.valid, [finding.as_dict() for finding in report.findings])
                self.assertEqual(report.row_counts["transactions.csv"], 1)
                self.assertEqual(
                    report.row_counts["replica_records.csv"],
                    {"B0": 1, "B1": 3, "B2": 3, "B3": 4}[profile],
                )

    def test_accepts_sensitivity_and_matrix_metadata(self) -> None:
        direct_run = _make_run(
            self.root / "sensitivity-direct",
            "B2",
            sensitivity_only=True,
        )
        direct_report = validate_run(direct_run)
        self.assertTrue(
            direct_report.valid,
            [finding.as_dict() for finding in direct_report.findings],
        )

        matrix_run = _make_run(
            self.root / "sensitivity-matrix",
            "B2",
            matrix_entry="B2-W2-M1",
        )
        matrix_report = validate_run(matrix_run)
        self.assertTrue(
            matrix_report.valid,
            [finding.as_dict() for finding in matrix_report.findings],
        )

    def test_requires_consistent_sensitivity_mode_and_row_count_metadata(self) -> None:
        for mutation, expected_code in (
            ("missing-mode", "metadata-sensitivity-mode"),
            ("wrong-mode", "metadata-sensitivity-mode"),
            ("missing-row-counts", "metadata-row-counts"),
            ("wrong-row-count", "metadata-row-counts"),
        ):
            with self.subTest(mutation=mutation):
                run_directory = _make_run(
                    self.root / mutation,
                    "B2",
                    sensitivity_only=True,
                )
                metadata_path = run_directory / "run_metadata.json"
                metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
                if mutation == "missing-mode":
                    del metadata["sensitivity_only"]
                elif mutation == "wrong-mode":
                    metadata["sensitivity_only"] = False
                elif mutation == "missing-row-counts":
                    del metadata["output_row_counts"]
                else:
                    metadata["output_row_counts"]["events.csv"] += 1
                metadata_path.write_text(json.dumps(metadata), encoding="utf-8")
                report = validate_run(run_directory)
                self.assertIn(expected_code, {finding.code for finding in report.findings})

    def test_accepts_legacy_baseline_metadata_without_mode_or_row_counts(self) -> None:
        run_directory = _make_run(self.root / "legacy", "B2")
        metadata_path = run_directory / "run_metadata.json"
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        metadata.pop("sensitivity_only")
        metadata.pop("campaign_matrix_entry")
        metadata.pop("output_row_counts")
        metadata["stages"].pop("csv_row_counts")
        metadata_path.write_text(json.dumps(metadata), encoding="utf-8")

        report = validate_run(run_directory)
        self.assertTrue(report.valid, [finding.as_dict() for finding in report.findings])

    def test_accepts_consistent_reset_abort_and_rejects_mismatched_cycle(self) -> None:
        run_directory = _make_run(self.root / "abort", "B3", reset_abort=True)
        valid = validate_run(run_directory)
        self.assertTrue(valid.valid, [finding.as_dict() for finding in valid.findings])

        events_path = run_directory / "events.csv"
        with events_path.open(encoding="utf-8", newline="") as stream:
            rows = list(csv.DictReader(stream))
        next(row for row in rows if row["event_type"] == "RESET_ABORT")["cycle_index"] = "3"
        _write_rows(events_path, EVENT_HEADER, rows)
        invalid = validate_run(run_directory)
        self.assertIn("reset-abort-transaction", {finding.code for finding in invalid.findings})

    def test_reset_assertion_transaction_association_matches_pending_state(self) -> None:
        pending_run = _make_run(self.root / "pending-reset", "B3", reset_abort=True)
        pending_report = validate_run(pending_run)
        self.assertTrue(pending_report.valid, [finding.as_dict() for finding in pending_report.findings])
        with (pending_run / "events.csv").open(encoding="utf-8", newline="") as stream:
            pending_events = list(csv.DictReader(stream))
        pending_assertion = next(
            row for row in pending_events
            if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] != "0"
        )
        self.assertEqual(pending_assertion["transaction_index"], "1")

        idle_run = _make_run(self.root / "idle-reset", "B3")
        idle_report = validate_run(idle_run)
        self.assertTrue(idle_report.valid, [finding.as_dict() for finding in idle_report.findings])
        with (idle_run / "events.csv").open(encoding="utf-8", newline="") as stream:
            idle_events = list(csv.DictReader(stream))
        idle_assertion = next(
            row for row in idle_events
            if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] == "0"
        )
        self.assertEqual(idle_assertion["transaction_index"], "NA")

        idle_assertion["transaction_index"] = "1"
        _write_rows(idle_run / "events.csv", EVENT_HEADER, idle_events)
        invalid_idle = validate_run(idle_run)
        self.assertIn("reset-assertion-transaction", {finding.code for finding in invalid_idle.findings})

    def test_reset_assertion_rejects_missing_or_wrong_pending_transaction(self) -> None:
        for scenario, association in (("missing", "NA"), ("wrong", "2")):
            with self.subTest(scenario=scenario):
                run_directory = _make_run(
                    self.root / scenario,
                    "B3",
                    reset_abort=True,
                )
                with (run_directory / "events.csv").open(encoding="utf-8", newline="") as stream:
                    events = list(csv.DictReader(stream))
                assertion = next(
                    row for row in events
                    if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] != "0"
                )
                assertion["transaction_index"] = association
                _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
                report = validate_run(run_directory)
                self.assertIn("reset-assertion-transaction", {finding.code for finding in report.findings})

    def test_reset_assertion_association_after_production_and_handshake(self) -> None:
        produced_run = _make_run(self.root / "produced-reset", "B3")
        with (produced_run / "transactions.csv").open(encoding="utf-8", newline="") as stream:
            transactions = list(csv.DictReader(stream))
        transaction = transactions[0]
        transaction.update(
            {
                "response_handshake": "0",
                "response_handshake_cycle": "NA",
                "reset_aborted": "1",
                "reset_abort_cycle": "4",
                "transaction_terminal_status": (
                    "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE"
                ),
            }
        )
        events_path = produced_run / "events.csv"
        with events_path.open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        events = [
            row for row in events
            if row["event_type"] not in {"RESPONSE_HANDSHAKE", "RUN_END"}
        ]
        events.extend(
            [
                _event(
                    "synthetic-b3",
                    0,
                    "RESET_ASSERTED",
                    3,
                    50_000_000,
                    "FALLING",
                    transaction_index=1,
                ),
                _event(
                    "synthetic-b3",
                    0,
                    "RESET_ABORT",
                    4,
                    55_000_000,
                    "PRE_RISING",
                    transaction_index=1,
                    detail_code="RESET_AFTER_PRODUCTION",
                ),
                _event(
                    "synthetic-b3",
                    0,
                    "RESET_DEASSERTED",
                    4,
                    60_000_000,
                    "FALLING",
                ),
                _event(
                    "synthetic-b3",
                    0,
                    "RUN_END",
                    4,
                    61_000_000,
                    "BETWEEN_EDGES",
                ),
            ]
        )
        _reindex_events(events)
        _write_rows(produced_run / "transactions.csv", TRANSACTION_HEADER, transactions)
        _write_rows(events_path, EVENT_HEADER, events)
        _refresh_recorded_row_counts(produced_run)
        produced_report = validate_run(produced_run)
        self.assertTrue(produced_report.valid, [finding.as_dict() for finding in produced_report.findings])
        produced_assertion = next(
            row for row in events if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] == "3"
        )
        self.assertEqual(produced_assertion["transaction_index"], "1")

        completed_run = _make_run(self.root / "completed-reset", "B3")
        with (completed_run / "events.csv").open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        events = [row for row in events if row["event_type"] != "RUN_END"]
        events.extend(
            [
                _event(
                    "synthetic-b3",
                    0,
                    "RESET_ASSERTED",
                    4,
                    60_000_000,
                    "FALLING",
                ),
                _event(
                    "synthetic-b3",
                    0,
                    "RESET_DEASSERTED",
                    4,
                    65_000_000,
                    "FALLING",
                ),
                _event(
                    "synthetic-b3",
                    0,
                    "RUN_END",
                    4,
                    66_000_000,
                    "BETWEEN_EDGES",
                ),
            ]
        )
        _reindex_events(events)
        _write_rows(completed_run / "events.csv", EVENT_HEADER, events)
        _refresh_recorded_row_counts(completed_run)
        completed_report = validate_run(completed_run)
        self.assertTrue(completed_report.valid, [finding.as_dict() for finding in completed_report.findings])
        completed_assertion = next(
            row for row in events if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] == "4"
        )
        self.assertEqual(completed_assertion["transaction_index"], "NA")

    def test_observation_associations_allow_per_episode_fault_types(self) -> None:
        run_id = "evidence-b3-20261221-bb70190e"
        first = _event(
            run_id,
            212,
            "RESPONSE_PRODUCTION",
            97,
            976_000_000,
            "POST_RISING_SETTLED",
            transaction_index=22,
            replica_id="B",
            response_sequence_id="3A77",
        )
        first.update(
            {
                "observation_id": "OB000202",
                "fault_event_id": "FE000013",
                "fault_type": "DATA_CORRUPTION",
            }
        )
        second = dict(first)
        second.update(
            {
                "event_index": "213",
                "fault_event_id": "FE000012",
                "replica_id": "D",
                "fault_type": "VALID_SUPPRESSION",
            }
        )
        report = ValidationReport(Path("synthetic-observation-group"))
        _validate_observation_associations(
            report,
            {"OB000202": [first, second]},
            {"OB000202": [0, 1]},
        )
        self.assertNotIn("observation-field-mismatch", {finding.code for finding in report.findings})

        second["response_sequence_id"] = "3A78"
        invalid = ValidationReport(Path("synthetic-observation-group"))
        _validate_observation_associations(
            invalid,
            {"OB000202": [first, second]},
            {"OB000202": [0, 1]},
        )
        self.assertIn("observation-field-mismatch", {finding.code for finding in invalid.findings})

    def test_reset_event_order_and_scoped_timestamp_exception(self) -> None:
        run_directory = _make_run(self.root / "reset-order", "B2", reset_abort=True)
        with (run_directory / "events.csv").open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        with (run_directory / "replica_records.csv").open(encoding="utf-8", newline="") as stream:
            replicas = list(csv.DictReader(stream))

        activation = _event(
            "synthetic-b2",
            0,
            "FAULT_ACTIVATION",
            1,
            25_000_000,
            "PRE_RISING",
            transaction_index=1,
            replica_id="A",
        )
        activation.update({"fault_event_id": "FE000001", "fault_type": "DATA_CORRUPTION"})
        acceptance_index = next(i for i, row in enumerate(events) if row["event_type"] == "REQUEST_ACCEPT")
        events.insert(acceptance_index + 1, activation)

        reset_assertion = next(
            row for row in events
            if row["event_type"] == "RESET_ASSERTED" and row["cycle_index"] == "1"
        )
        reset_assertion.update(
            {
                "fault_event_id": "FE000001",
                "replica_id": "A",
                "fault_type": "DATA_CORRUPTION",
            }
        )
        adapted_valid = next(
            row for row in events
            if row["event_type"] == "ADAPTED_VALID_ASSERT" and row["replica_id"] == "A"
        )
        adapted_valid.update(
            {"fault_event_id": "FE000001", "fault_type": "DATA_CORRUPTION"}
        )

        mode_transition = _event(
            "synthetic-b2",
            0,
            "MODE_TRANSITION",
            2,
            36_000_000,
            "POST_RISING_SETTLED",
            transaction_index=1,
            replica_id="A",
        )
        mode_transition.update(
            {
                "fault_event_id": "FE000001",
                "fault_type": "DATA_CORRUPTION",
                "mode_before": "TRIPLEX_NOMINAL",
                "mode_after": "INITIALISING",
                "active_mask_before": "0111",
                "active_mask_after": "0111",
                "suspect_mask_before": "0000",
                "suspect_mask_after": "0000",
                "isolated_mask_before": "0000",
                "isolated_mask_after": "0000",
            }
        )
        termination = _event(
            "synthetic-b2",
            0,
            "FAULT_RESET_TERMINATION",
            2,
            35_000_000,
            "PRE_RISING",
            transaction_index=1,
            replica_id="A",
        )
        termination.update(
            {"fault_event_id": "FE000001", "fault_type": "DATA_CORRUPTION"}
        )
        abort = next(row for row in events if row["event_type"] == "RESET_ABORT")
        abort.update(
            {
                "fault_event_id": "FE000001",
                "replica_id": "A",
                "fault_type": "DATA_CORRUPTION",
            }
        )
        abort_index = events.index(abort)
        events[abort_index:abort_index] = [mode_transition, termination]

        target = next(row for row in replicas if row["replica_id"] == "A")
        target.update(
            {
                "fault_event_id": "FE000001",
                "commanded_fault_type": "DATA_CORRUPTION",
                "commanded_fault_enabled": "1",
                "commanded_data_xor_mask": "0001",
                "adapted_data": f"{int(target['raw_data'], 16) ^ 1:04X}",
            }
        )
        _reindex_events(events)
        _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
        _write_rows(run_directory / "replica_records.csv", REPLICA_HEADER, replicas)
        _refresh_recorded_row_counts(run_directory)

        report = validate_run(run_directory)
        self.assertTrue(report.valid, [finding.as_dict() for finding in report.findings])
        ordered_types = [
            row["event_type"]
            for row in events
            if row["cycle_index"] == "2"
            and row["event_type"] in {
                "MODE_TRANSITION",
                "FAULT_RESET_TERMINATION",
                "RESET_ABORT",
            }
        ]
        self.assertEqual(
            ordered_types,
            ["MODE_TRANSITION", "FAULT_RESET_TERMINATION", "RESET_ABORT"],
        )

        base_events = [dict(row) for row in events]
        base_replicas = [dict(row) for row in replicas]

        def validate_variant(
            name: str,
            mutate: Callable[[list[dict[str, str]]], None],
            *,
            reindex: bool = False,
        ) -> ValidationReport:
            variant = _make_run(self.root / name, "B2", reset_abort=True)
            variant_events = [dict(row) for row in base_events]
            variant_replicas = [dict(row) for row in base_replicas]
            mutate(variant_events)
            if reindex:
                _reindex_events(variant_events)
            _write_rows(variant / "events.csv", EVENT_HEADER, variant_events)
            _write_rows(variant / "replica_records.csv", REPLICA_HEADER, variant_replicas)
            _refresh_recorded_row_counts(variant)
            return validate_run(variant)

        def swap_mode_and_termination(rows: list[dict[str, str]]) -> None:
            mode_index = next(i for i, row in enumerate(rows) if row["event_type"] == "MODE_TRANSITION")
            termination_index = next(i for i, row in enumerate(rows) if row["event_type"] == "FAULT_RESET_TERMINATION")
            rows[mode_index], rows[termination_index] = rows[termination_index], rows[mode_index]

        reordered = validate_variant("reset-order-reversed", swap_mode_and_termination, reindex=True)
        self.assertIn("same-cycle-order", {finding.code for finding in reordered.findings})

        def decrease_unrelated_time(rows: list[dict[str, str]]) -> None:
            next(
                row for row in rows
                if row["event_type"] == "ADAPTED_VALID_ASSERT" and row["replica_id"] == "A"
            )["simulation_time"] = "24000000 fs"

        unrelated_time = validate_variant("reset-order-unrelated-time", decrease_unrelated_time)
        self.assertIn("event-time-order", {finding.code for finding in unrelated_time.findings})

        def decrease_time_after_reset_sequence(rows: list[dict[str, str]]) -> None:
            rows[-1]["simulation_time"] = "35000000 fs"

        after_reset_time = validate_variant(
            "reset-order-after-sequence-time",
            decrease_time_after_reset_sequence,
        )
        self.assertIn("event-time-order", {finding.code for finding in after_reset_time.findings})

        def invalidate_reset_phase(rows: list[dict[str, str]]) -> None:
            next(row for row in rows if row["event_type"] == "FAULT_RESET_TERMINATION")[
                "edge_phase"
            ] = "POST_RISING_SETTLED"

        invalid_phase = validate_variant("reset-order-phase", invalidate_reset_phase)
        phase_codes = {finding.code for finding in invalid_phase.findings}
        self.assertIn("reset-edge-phase", phase_codes)
        self.assertIn("event-time-order", phase_codes)

        def invalidate_reset_cycle(rows: list[dict[str, str]]) -> None:
            next(row for row in rows if row["event_type"] == "FAULT_RESET_TERMINATION")[
                "cycle_index"
            ] = "3"

        invalid_cycle = validate_variant("reset-order-cycle", invalidate_reset_cycle)
        self.assertIn("event-cycle-order", {finding.code for finding in invalid_cycle.findings})

        def invalidate_reset_transaction(rows: list[dict[str, str]]) -> None:
            next(row for row in rows if row["event_type"] == "RESET_ABORT")[
                "transaction_index"
            ] = "2"

        invalid_transaction = validate_variant(
            "reset-order-transaction",
            invalidate_reset_transaction,
        )
        transaction_codes = {finding.code for finding in invalid_transaction.findings}
        self.assertIn("event-transaction-reference", transaction_codes)
        self.assertIn("fault-reset-abort-link", transaction_codes)

        def invalidate_reset_fault(rows: list[dict[str, str]]) -> None:
            next(row for row in rows if row["event_type"] == "RESET_ABORT")[
                "fault_event_id"
            ] = "FE000002"

        invalid_fault = validate_variant("reset-order-fault", invalidate_reset_fault)
        fault_codes = {finding.code for finding in invalid_fault.findings}
        self.assertIn("unknown-fault-event", fault_codes)
        self.assertIn("fault-reset-abort-link", fault_codes)

        def invalidate_event_index(rows: list[dict[str, str]]) -> None:
            next(row for row in rows if row["event_type"] == "MODE_TRANSITION")[
                "event_index"
            ] = "999"

        invalid_index = validate_variant("reset-order-event-index", invalidate_event_index)
        self.assertIn("event-index-order", {finding.code for finding in invalid_index.findings})

    def test_reset_timestamp_exception_without_fault_termination(self) -> None:
        run_directory = _make_run(self.root / "reset-direct-abort", "B3", reset_abort=True)
        with (run_directory / "events.csv").open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        mode_transition = _event(
            "synthetic-b3",
            0,
            "MODE_TRANSITION",
            2,
            36_000_000,
            "POST_RISING_SETTLED",
            transaction_index=1,
        )
        mode_transition.update(
            {
                "mode_before": "TRIPLEX_NOMINAL",
                "mode_after": "INITIALISING",
                "active_mask_before": "0111",
                "active_mask_after": "0111",
                "suspect_mask_before": "0000",
                "suspect_mask_after": "0000",
                "isolated_mask_before": "0000",
                "isolated_mask_after": "0000",
            }
        )
        abort_index = next(i for i, row in enumerate(events) if row["event_type"] == "RESET_ABORT")
        events.insert(abort_index, mode_transition)
        _reindex_events(events)
        _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
        _refresh_recorded_row_counts(run_directory)
        report = validate_run(run_directory)
        self.assertTrue(report.valid, [finding.as_dict() for finding in report.findings])

    def test_rejects_header_width_and_enum_errors(self) -> None:
        run_directory = _make_run(self.root / "schema", "B0")
        transactions_path = run_directory / "transactions.csv"
        original = transactions_path.read_text(encoding="utf-8")
        transactions_path.write_text(original.replace("run_id,profile_id", "wrong,profile_id", 1), encoding="utf-8")
        header_report = validate_run(run_directory)
        self.assertIn("csv-header", {finding.code for finding in header_report.findings})

        run_directory = _make_run(self.root / "width", "B0")
        lines = (run_directory / "transactions.csv").read_text(encoding="utf-8").splitlines()
        (run_directory / "transactions.csv").write_text("\n".join([lines[0], ",".join(lines[1].split(",")[:-1])]) + "\n", encoding="utf-8")
        width_report = validate_run(run_directory)
        self.assertIn("csv-field-count", {finding.code for finding in width_report.findings})

        run_directory = _make_run(self.root / "enum", "B0")
        with (run_directory / "transactions.csv").open(encoding="utf-8", newline="") as stream:
            rows = list(csv.DictReader(stream))
        rows[0]["result_quality"] = "NOT_A_QUALITY"
        _write_rows(run_directory / "transactions.csv", TRANSACTION_HEADER, rows)
        enum_report = validate_run(run_directory)
        self.assertIn("enum-value", {finding.code for finding in enum_report.findings})

    def test_rejects_campaign_hash_and_unapproved_run_arguments(self) -> None:
        run_directory = _make_run(self.root / "provenance-hash", "B0")
        metadata_path = run_directory / "run_metadata.json"
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        metadata["campaign_config_sha256"] = "0" * 64
        metadata_path.write_text(json.dumps(metadata), encoding="utf-8")
        hash_report = validate_run(run_directory)
        self.assertIn("metadata-config-hash", {finding.code for finding in hash_report.findings})

        run_directory = _make_run(self.root / "provenance-args", "B2")
        metadata_path = run_directory / "run_metadata.json"
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        metadata["run_command"].append("-gFAULT_SCHEDULE=custom")
        metadata_path.write_text(json.dumps(metadata), encoding="utf-8")
        args_report = validate_run(run_directory)
        self.assertIn("metadata-run-command", {finding.code for finding in args_report.findings})

    def test_rejects_bad_associations_state_snapshots_and_arithmetic(self) -> None:
        run_directory = _make_run(self.root / "association", "B2")
        with (run_directory / "events.csv").open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        next(row for row in events if row["event_type"] == "RESPONSE_PRODUCTION")["transaction_index"] = "9"
        _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
        association_report = validate_run(run_directory)
        self.assertIn("event-transaction-reference", {finding.code for finding in association_report.findings})

        run_directory = _make_run(self.root / "state", "B2")
        with (run_directory / "transactions.csv").open(encoding="utf-8", newline="") as stream:
            transactions = list(csv.DictReader(stream))
        transactions[0]["post_close_active_mask"] = "0110"
        _write_rows(run_directory / "transactions.csv", TRANSACTION_HEADER, transactions)
        state_report = validate_run(run_directory)
        self.assertIn("missing-state-transition", {finding.code for finding in state_report.findings})

        run_directory = _make_run(self.root / "arithmetic", "B0")
        with (run_directory / "transactions.csv").open(encoding="utf-8", newline="") as stream:
            transactions = list(csv.DictReader(stream))
        transactions[0]["golden_result"] = "FFFF"
        _write_rows(run_directory / "transactions.csv", TRANSACTION_HEADER, transactions)
        arithmetic_report = validate_run(run_directory)
        self.assertIn("golden-result", {finding.code for finding in arithmetic_report.findings})

        run_directory = _make_run(self.root / "fault-association", "B2")
        with (run_directory / "replica_records.csv").open(encoding="utf-8", newline="") as stream:
            replicas = list(csv.DictReader(stream))
        replicas[0]["fault_event_id"] = "FE000099"
        _write_rows(run_directory / "replica_records.csv", REPLICA_HEADER, replicas)
        fault_report = validate_run(run_directory)
        self.assertIn("replica-unknown-fault", {finding.code for finding in fault_report.findings})

    def test_rejects_wrong_same_timestamp_event_order(self) -> None:
        run_directory = _make_run(self.root / "ordering", "B0")
        with (run_directory / "events.csv").open(encoding="utf-8", newline="") as stream:
            events = list(csv.DictReader(stream))
        adapted_index = next(i for i, row in enumerate(events) if row["event_type"] == "ADAPTED_VALID_ASSERT")
        production_index = next(i for i, row in enumerate(events) if row["event_type"] == "RESPONSE_PRODUCTION")
        events[adapted_index], events[production_index] = events[production_index], events[adapted_index]
        for index, event in enumerate(events, start=1):
            event["event_index"] = str(index)
            event["observation_id"] = f"OB{index:06d}"
        _write_rows(run_directory / "events.csv", EVENT_HEADER, events)
        report = validate_run(run_directory)
        self.assertIn("same-cycle-order", {finding.code for finding in report.findings})

    def test_cli_accepts_named_and_legacy_positional_run_directory(self) -> None:
        named_run = _make_run(self.root / "cli-named", "B0")
        with redirect_stdout(io.StringIO()):
            self.assertEqual(main(["--run-dir", str(named_run)]), 0)

        positional_run = _make_run(self.root / "cli-positional", "B0")
        with redirect_stdout(io.StringIO()):
            self.assertEqual(main([str(positional_run)]), 0)

    def test_cli_rejects_missing_or_conflicting_run_directory(self) -> None:
        run_directory = _make_run(self.root / "cli-invalid", "B0")
        cases = (
            ([], "one of --run-dir"),
            (
                [str(run_directory), "--run-dir", str(run_directory)],
                "mutually exclusive",
            ),
        )
        for arguments, expected_error in cases:
            with self.subTest(arguments=arguments):
                stderr = io.StringIO()
                with redirect_stderr(stderr), self.assertRaises(SystemExit) as raised:
                    main(arguments)
                self.assertEqual(raised.exception.code, 2)
                self.assertIn(expected_error, stderr.getvalue())

    def test_cli_writes_report_exclusively_outside_read_only_run(self) -> None:
        run_directory = _make_run(self.root / "cli-report", "B0")
        report_path = self.root / "validation.json"
        with redirect_stdout(io.StringIO()):
            self.assertEqual(
                main(["--run-dir", str(run_directory), "--report", str(report_path)]),
                0,
            )
        self.assertTrue(json.loads(report_path.read_text(encoding="utf-8"))["valid"])
        original_report = report_path.read_text(encoding="utf-8")
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(
                main([str(run_directory), "--report", str(report_path)]),
                2,
            )
        self.assertEqual(report_path.read_text(encoding="utf-8"), original_report)

        legacy_report = self.root / "legacy-validation.json"
        with redirect_stdout(io.StringIO()):
            self.assertEqual(
                main([str(run_directory), "--report", str(legacy_report)]),
                0,
            )
        self.assertTrue(json.loads(legacy_report.read_text(encoding="utf-8"))["valid"])

        for arguments in (
            ["--run-dir", str(run_directory), "--report", str(run_directory / "report.json")],
            [str(run_directory), "--report", str(run_directory / "legacy-report.json")],
        ):
            with self.subTest(arguments=arguments):
                with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                    self.assertEqual(main(arguments), 2)


if __name__ == "__main__":
    unittest.main()
