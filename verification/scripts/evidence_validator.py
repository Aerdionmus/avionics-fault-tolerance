"""Strict, read-only validation of Phase 4.2 run evidence."""

from __future__ import annotations

import csv
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import datetime
import hashlib
import io
import json
from pathlib import Path
import re
from typing import Any

from .campaign_config import (
    CampaignConfig,
    CampaignConfigError,
    parse_campaign_config,
    parse_sensitivity_matrix,
    validate_run_identifier,
)
from .ghdl_runner import EXPECTED_CSV_FILES, SOURCE_CLOSURES


TRANSACTION_HEADER = (
    "run_id",
    "profile_id",
    "scenario_id",
    "transaction_index",
    "request_sequence_id",
    "accepted_cycle",
    "accepted_sample",
    "golden_result",
    "response_produced",
    "response_production_cycle",
    "response_handshake",
    "response_handshake_cycle",
    "response_sequence_id",
    "result_valid",
    "result_data",
    "result_quality",
    "diagnostic_event",
    "outlier_id_valid",
    "outlier_id",
    "transaction_close_cycle",
    "pre_close_mode",
    "post_close_mode",
    "pre_close_active_mask",
    "post_close_active_mask",
    "pre_close_suspect_mask",
    "post_close_suspect_mask",
    "pre_close_isolated_mask",
    "post_close_isolated_mask",
    "pre_close_standby_ready",
    "post_close_standby_ready",
    "reset_aborted",
    "reset_abort_cycle",
    "transaction_terminal_status",
)

REPLICA_HEADER = (
    "run_id",
    "profile_id",
    "scenario_id",
    "fault_event_id",
    "transaction_index",
    "request_sequence_id",
    "replica_id",
    "replica_present",
    "commanded_fault_type",
    "commanded_fault_enabled",
    "commanded_data_xor_mask",
    "commanded_sequence_xor_mask",
    "commanded_delay_cycles",
    "raw_record_valid",
    "raw_sequence_id",
    "raw_data",
    "adapted_record_valid",
    "adapted_sequence_id",
    "adapted_data",
    "record_sample_cycle",
    "adapted_valid_assert_cycle",
)

EVENT_HEADER = (
    "run_id",
    "observation_id",
    "fault_event_id",
    "event_index",
    "cycle_index",
    "simulation_time",
    "edge_phase",
    "transaction_index",
    "event_type",
    "replica_id",
    "fault_type",
    "reported_outlier_id",
    "response_sequence_id",
    "mode_before",
    "mode_after",
    "active_mask_before",
    "active_mask_after",
    "suspect_mask_before",
    "suspect_mask_after",
    "isolated_mask_before",
    "isolated_mask_after",
    "detail_code",
)

HEADERS = {
    "transactions.csv": TRANSACTION_HEADER,
    "replica_records.csv": REPLICA_HEADER,
    "events.csv": EVENT_HEADER,
}

TERMINAL_STATUSES = {
    "RESPONSE_HANDSHAKEN",
    "RESET_ABORTED_BEFORE_PRODUCTION",
    "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE",
    "PRODUCED_UNCONSUMED_AT_RUN_END",
    "NO_RESPONSE_AT_RUN_END",
}
MODES = {
    "INITIALISING",
    "TRIPLEX_NOMINAL",
    "TRIPLEX_SUSPECT",
    "DEGRADED_DUPLEX",
    "SPARE_QUALIFYING",
    "TRIPLEX_RECOVERED",
}
QUALITIES = {"NOMINAL", "DEGRADED", "INVALID", "RESERVED"}
COMMAND_FAULT_TYPES = {
    "NONE",
    "DATA_CORRUPTION",
    "VALID_SUPPRESSION",
    "STALE_SEQUENCE",
}
LOGICAL_FAULT_TYPES = COMMAND_FAULT_TYPES | {
    "DELAYED_VALIDITY",
    "COMBINED",
}
EVENT_TYPES = {
    "RUN_START",
    "REQUEST_ACCEPT",
    "FAULT_ACTIVATION",
    "FAULT_RESTORATION",
    "FAULT_RESET_TERMINATION",
    "RESPONSE_PRODUCTION",
    "RESPONSE_HANDSHAKE",
    "DIAGNOSTIC_EVENT",
    "OUTLIER_REPORTED",
    "ISOLATION_TRANSITION",
    "PROMOTION_TRANSITION",
    "MODE_TRANSITION",
    "ADAPTED_VALID_ASSERT",
    "RESET_ASSERTED",
    "RESET_DEASSERTED",
    "RESET_ABORT",
    "RUN_END",
}
EDGE_PHASES = {
    "PRE_FIRST_RISING",
    "PRE_RISING",
    "POST_RISING_SETTLED",
    "FALLING",
    "BETWEEN_EDGES",
}
DETAIL_CODES = {
    "NA",
    "DELAY_ONLY",
    "COMBINED_CONTROL",
    "RESET_BEFORE_PRODUCTION",
    "RESET_AFTER_PRODUCTION",
    "MODE_AND_MASK_CHANGED",
}
STATE_EVENT_TYPES = {
    "ISOLATION_TRANSITION",
    "PROMOTION_TRANSITION",
    "MODE_TRANSITION",
    "RESET_ASSERTED",
    "RESET_DEASSERTED",
}
RESET_EVENT_TYPES = {"RESET_ASSERTED", "RESET_DEASSERTED"}
RESET_ABORT_TERMINALS = {
    "RESET_ABORTED_BEFORE_PRODUCTION",
    "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE",
}
STATE_TRANSACTION_FIELDS = (
    ("pre_close_mode", "post_close_mode", "mode_before", "mode_after"),
    (
        "pre_close_active_mask",
        "post_close_active_mask",
        "active_mask_before",
        "active_mask_after",
    ),
    (
        "pre_close_suspect_mask",
        "post_close_suspect_mask",
        "suspect_mask_before",
        "suspect_mask_after",
    ),
    (
        "pre_close_isolated_mask",
        "post_close_isolated_mask",
        "isolated_mask_before",
        "isolated_mask_after",
    ),
)
EVENT_STATE_FIELDS = tuple(
    field_name
    for fields in STATE_TRANSACTION_FIELDS
    for field_name in fields[2:]
)

_HEX4_RE = re.compile(r"[0-9A-F]{4}\Z")
_BITS2_RE = re.compile(r"[01]{2}\Z")
_BITS4_RE = re.compile(r"[01]{4}\Z")
_OBSERVATION_ID_RE = re.compile(r"OB([0-9]{6,})\Z")
_FAULT_ID_RE = re.compile(r"FE([0-9]{6,})\Z")
_GIT_HASH_RE = re.compile(r"(?:[0-9a-f]{40}|[0-9a-f]{64})\Z")
_TIME_RE = re.compile(r"([0-9]+) (fs|ps|ns|us|ms|sec)\Z")
_TIME_TO_FS = {
    "fs": 1,
    "ps": 1_000,
    "ns": 1_000_000,
    "us": 1_000_000_000,
    "ms": 1_000_000_000_000,
    "sec": 1_000_000_000_000_000,
}


@dataclass(frozen=True)
class Finding:
    code: str
    message: str
    file: str | None = None
    row: int | None = None

    def as_dict(self) -> dict[str, Any]:
        value: dict[str, Any] = {"code": self.code, "message": self.message}
        if self.file is not None:
            value["file"] = self.file
        if self.row is not None:
            value["row"] = self.row
        return value


@dataclass
class ValidationReport:
    run_directory: Path
    profile_id: str | None = None
    run_id: str | None = None
    scenario_id: str | None = None
    row_counts: dict[str, int] = field(default_factory=dict)
    input_sha256: dict[str, str] = field(default_factory=dict)
    findings: list[Finding] = field(default_factory=list)

    @property
    def valid(self) -> bool:
        return not self.findings

    def as_dict(self) -> dict[str, Any]:
        return {
            "report_schema_version": "1.0",
            "valid": self.valid,
            "run_directory": str(self.run_directory),
            "run_id": self.run_id,
            "profile_id": self.profile_id,
            "scenario_id": self.scenario_id,
            "row_counts": dict(self.row_counts),
            "input_sha256": dict(self.input_sha256),
            "findings": [finding.as_dict() for finding in self.findings],
        }


@dataclass(frozen=True)
class _RunContext:
    config: CampaignConfig
    metadata: dict[str, Any]
    run_id: str


def _add(
    report: ValidationReport,
    code: str,
    message: str,
    *,
    file: str | None = None,
    row: int | None = None,
) -> None:
    report.findings.append(Finding(code, message, file, row))


def _read_json_no_duplicates(path: Path) -> dict[str, Any]:
    def unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate JSON key {key!r}")
            result[key] = value
        return result

    value = json.loads(
        path.read_text(encoding="utf-8"),
        object_pairs_hook=unique_object,
        parse_constant=lambda token: (_ for _ in ()).throw(
            ValueError(f"invalid JSON constant {token}")
        ),
    )
    if not isinstance(value, dict):
        raise ValueError("metadata root must be a JSON object")
    return value


def _metadata_timestamp(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None or parsed.utcoffset() is None:
        return None
    return parsed


def _read_csv(
    report: ValidationReport,
    run_directory: Path,
    filename: str,
) -> list[dict[str, str]]:
    path = run_directory / filename
    expected_header = HEADERS[filename]
    try:
        raw = path.read_bytes()
    except OSError as exc:
        _add(report, "csv-read-failed", str(exc), file=filename)
        return []

    report.input_sha256[filename] = hashlib.sha256(raw).hexdigest()
    if raw.startswith(b"\xef\xbb\xbf"):
        _add(report, "csv-bom", "UTF-8 BOM is not permitted", file=filename)
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        _add(report, "csv-encoding", f"not valid UTF-8: {exc}", file=filename)
        return []

    try:
        records = list(csv.reader(io.StringIO(text, newline=""), strict=True))
    except csv.Error as exc:
        _add(report, "csv-parse", f"malformed CSV: {exc}", file=filename)
        return []

    if not records:
        _add(report, "csv-empty", "CSV has no header row", file=filename)
        return []
    if tuple(records[0]) != expected_header:
        _add(
            report,
            "csv-header",
            "header does not exactly match the approved schema",
            file=filename,
            row=1,
        )
        return []

    rows: list[dict[str, str]] = []
    for row_number, values in enumerate(records[1:], start=2):
        if len(values) != len(expected_header):
            _add(
                report,
                "csv-field-count",
                f"expected {len(expected_header)} fields, found {len(values)}",
                file=filename,
                row=row_number,
            )
            continue
        if any(value == "" for value in values):
            _add(
                report,
                "csv-empty-field",
                "empty fields are invalid; use the exact token NA when applicable",
                file=filename,
                row=row_number,
            )
        if any("\r" in value or "\n" in value for value in values):
            _add(
                report,
                "csv-line-break",
                "embedded line breaks are not valid in evidence fields",
                file=filename,
                row=row_number,
            )
        rows.append(dict(zip(expected_header, values, strict=True)))
    report.row_counts[filename] = len(rows)
    return rows


def _int_value(
    report: ValidationReport,
    row: dict[str, str],
    field_name: str,
    *,
    filename: str,
    row_number: int,
    allow_na: bool = False,
    minimum: int = 0,
) -> int | None:
    value = row[field_name]
    if allow_na and value == "NA":
        return None
    if not value.isascii() or not value.isdecimal():
        _add(
            report,
            "integer-encoding",
            f"{field_name} must be a base-10 integer"
            + (" or NA" if allow_na else ""),
            file=filename,
            row=row_number,
        )
        return None
    parsed = int(value)
    if parsed < minimum:
        _add(
            report,
            "integer-range",
            f"{field_name} must be at least {minimum}",
            file=filename,
            row=row_number,
        )
        return None
    return parsed


def _expect_enum(
    report: ValidationReport,
    value: str,
    field_name: str,
    allowed: set[str],
    *,
    filename: str,
    row_number: int,
    allow_na: bool = False,
) -> None:
    if value == "NA" and allow_na:
        return
    if value not in allowed:
        _add(
            report,
            "enum-value",
            f"{field_name} has unsupported value {value!r}",
            file=filename,
            row=row_number,
        )


def _check_bool(
    report: ValidationReport,
    value: str,
    field_name: str,
    *,
    filename: str,
    row_number: int,
    allow_na: bool = False,
) -> None:
    if value == "NA" and allow_na:
        return
    if value not in {"0", "1"}:
        _add(
            report,
            "boolean-encoding",
            f"{field_name} must be 0 or 1"
            + (" or NA" if allow_na else ""),
            file=filename,
            row=row_number,
        )


def _check_pattern(
    report: ValidationReport,
    value: str,
    field_name: str,
    pattern: re.Pattern[str],
    *,
    filename: str,
    row_number: int,
    allow_na: bool = False,
) -> None:
    if value == "NA" and allow_na:
        return
    if pattern.fullmatch(value) is None:
        _add(
            report,
            "field-encoding",
            f"{field_name} has invalid encoding {value!r}",
            file=filename,
            row=row_number,
        )


def _row_identities(
    report: ValidationReport,
    rows: list[dict[str, str]],
    filename: str,
    context: _RunContext,
) -> None:
    for row_number, row in enumerate(rows, start=2):
        expected = {
            "run_id": context.run_id,
            "profile_id": context.config.profile_id,
            "scenario_id": context.config.scenario_id,
        }
        for field_name, expected_value in expected.items():
            if row[field_name] != expected_value:
                _add(
                    report,
                    "identity-mismatch",
                    f"{field_name} does not match run metadata/configuration",
                    file=filename,
                    row=row_number,
                )


def _validate_metadata(
    report: ValidationReport,
    run_directory: Path,
) -> _RunContext | None:
    metadata_path = run_directory / "run_metadata.json"
    config_path = run_directory / "campaign.yaml"
    try:
        metadata = _read_json_no_duplicates(metadata_path)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError, ValueError) as exc:
        _add(report, "metadata-read", str(exc), file="run_metadata.json")
        return None

    try:
        raw_config = config_path.read_bytes()
        matrix_entry_id = metadata.get("campaign_matrix_entry")
        matrix_entry = None
        if matrix_entry_id is None:
            config = parse_campaign_config(raw_config)
        elif isinstance(matrix_entry_id, str):
            matrix = parse_sensitivity_matrix(raw_config)
            matrix_entry = matrix.get(matrix_entry_id)
            if matrix_entry is None:
                raise CampaignConfigError(
                    f"unknown sensitivity matrix entry: {matrix_entry_id}"
                )
            config = matrix_entry.config
        else:
            raise CampaignConfigError(
                "campaign_matrix_entry must be a string or null"
            )
    except (OSError, CampaignConfigError) as exc:
        _add(report, "campaign-config", str(exc), file="campaign.yaml")
        return None

    run_id = metadata.get("run_id")
    report.run_id = run_id if isinstance(run_id, str) else None
    report.profile_id = config.profile_id
    report.scenario_id = config.scenario_id

    def require(condition: bool, code: str, message: str) -> None:
        if not condition:
            _add(report, code, message, file="run_metadata.json")

    try:
        validate_run_identifier(run_id, "run_id")
        valid_run_id = True
    except CampaignConfigError:
        valid_run_id = False
    require(valid_run_id, "metadata-run-id-format", "run_id is not a valid path-safe identifier")
    require(run_id == run_directory.name, "metadata-run-id", "run_id must match the run directory name")
    require(metadata.get("schema_version") == "1.0", "metadata-schema-version", "run metadata schema_version must be 1.0")
    require(metadata.get("status") == "SUCCEEDED", "metadata-status", "run metadata status is not SUCCEEDED")
    require(metadata.get("profile_id") == config.profile_id, "metadata-profile", "profile_id disagrees with campaign.yaml")
    require(metadata.get("scenario_id") == config.scenario_id, "metadata-scenario", "scenario_id disagrees with campaign.yaml")
    require(metadata.get("campaign_config") == config.as_dict(), "metadata-config", "campaign_config disagrees with campaign.yaml")
    if "sensitivity_only" in metadata:
        require(
            type(metadata["sensitivity_only"]) is bool
            and metadata["sensitivity_only"] == config.sensitivity_only,
            "metadata-sensitivity-mode",
            "sensitivity_only disagrees with campaign.yaml",
        )
        require(
            isinstance(metadata.get("output_row_counts"), dict),
            "metadata-row-counts",
            "output_row_counts is required for current run metadata",
        )
    else:
        require(
            not config.sensitivity_only and not config.sensitivity_only_configured,
            "metadata-sensitivity-mode",
            "sensitivity mode metadata is required for explicitly configured campaigns",
        )
    if matrix_entry is not None:
        require(
            run_id == matrix_entry.run_id,
            "metadata-matrix-run-id",
            "run_id does not match the selected sensitivity matrix entry",
        )
    require(metadata.get("CAL_OFFSET") == config.cal_offset, "metadata-cal-offset", "CAL_OFFSET disagrees with campaign.yaml")
    require(metadata.get("top_entity") == config.top_entity, "metadata-top-entity", "top_entity does not match the selected harness")
    require(metadata.get("vhdl_standard") == "2002", "metadata-vhdl-standard", "vhdl_standard must be 2002")
    require(
        isinstance(metadata.get("campaign_config_source"), str)
        and bool(metadata.get("campaign_config_source")),
        "metadata-config-source",
        "campaign_config_source is missing",
    )

    expected_hash = hashlib.sha256(raw_config).hexdigest()
    require(
        metadata.get("campaign_config_sha256") == expected_hash,
        "metadata-config-hash",
        "campaign_config_sha256 does not match campaign.yaml",
    )
    config_hash = metadata.get("git_commit")
    require(
        isinstance(config_hash, str) and _GIT_HASH_RE.fullmatch(config_hash) is not None,
        "metadata-git-commit",
        "git_commit must be a full 40- or 64-character hexadecimal hash",
    )
    require(isinstance(metadata.get("git_worktree_clean"), bool), "metadata-git-status", "git_worktree_clean must be a JSON boolean")
    require(isinstance(metadata.get("python_version"), str) and bool(metadata.get("python_version")), "metadata-python-version", "python_version is missing")
    require(metadata.get("simulator_name") == "GHDL", "metadata-simulator", "simulator_name must be GHDL")
    require(isinstance(metadata.get("simulator_executable"), str) and bool(metadata.get("simulator_executable")), "metadata-simulator-executable", "simulator_executable is missing")
    require(isinstance(metadata.get("simulator_version"), str) and bool(metadata.get("simulator_version")), "metadata-simulator-version", "simulator_version is missing")
    require(metadata.get("run_exit_status") == 0, "metadata-run-exit", "run_exit_status must be zero")
    require(metadata.get("missing_csv_files") == [], "metadata-missing-csv", "successful run metadata must not list missing CSV files")
    require(type(metadata.get("assertion_failure_count")) is int and metadata.get("assertion_failure_count") == 0, "metadata-assertions", "successful run must record zero assertion failures")
    require(metadata.get("fatal_warning_count") is None, "metadata-warning-count", "fatal_warning_count must remain JSON null until a policy is defined")
    require(metadata.get("random_seed") is None, "metadata-random-seed", "random_seed must be JSON null for the fixed deterministic suites")
    start_time = _metadata_timestamp(metadata.get("start_timestamp"))
    end_time = _metadata_timestamp(metadata.get("end_timestamp"))
    require(start_time is not None, "metadata-start-time", "start_timestamp must be an ISO-8601 timestamp with timezone")
    require(end_time is not None, "metadata-end-time", "end_timestamp must be an ISO-8601 timestamp with timezone")
    if start_time is not None and end_time is not None:
        require(end_time >= start_time, "metadata-time-order", "end_timestamp precedes start_timestamp")

    expected_params = config.metadata_parameters()
    for field_name, expected_value in expected_params.items():
        require(metadata.get(field_name) == expected_value, "metadata-parameter", f"{field_name} disagrees with campaign.yaml")

    recorded_vhdl_generics = metadata.get("vhdl_generics")
    recorded_output_directory = (
        recorded_vhdl_generics.get("OUTPUT_DIRECTORY")
        if isinstance(recorded_vhdl_generics, dict)
        else None
    )
    recorded_output_path = (
        Path(recorded_output_directory)
        if isinstance(recorded_output_directory, str)
        else None
    )
    recorded_output_directory_valid = (
        isinstance(run_id, str)
        and recorded_output_path is not None
        and recorded_output_path.is_absolute()
        and recorded_output_path.name == run_id
        and str(recorded_output_path) == recorded_output_directory
        and not any(part in {".", ".."} for part in recorded_output_path.parts)
    )
    require(
        recorded_output_directory_valid,
        "metadata-generics-output-directory",
        "OUTPUT_DIRECTORY must be a normalized absolute path ending in the recorded run_id",
    )

    expected_generics = {
        "CAL_OFFSET": str(config.cal_offset),
        **{key: str(value) for key, value in config.vhdl_parameters().items()},
        "OUTPUT_DIRECTORY": (
            recorded_output_directory
            if recorded_output_directory_valid
            else str(run_directory.resolve())
        ),
        "RUN_ID": run_id if isinstance(run_id, str) else "",
        "SCENARIO_ID": config.scenario_id,
    }
    if config.profile_id == "B3":
        expected_generics["PROFILE_ID"] = "B3"
    if config.sensitivity_only:
        expected_generics["SENSITIVITY_ONLY"] = "true"
    require(metadata.get("vhdl_generics") == expected_generics, "metadata-generics", "vhdl_generics do not match the campaign and run directory")

    stages = metadata.get("stages")
    require(isinstance(stages, dict), "metadata-stages", "stages must be a JSON object")
    if isinstance(stages, dict):
        required_stages = [
            "ghdl_version",
            "compile",
            "elaboration",
            "run",
            "csv_presence",
        ]
        if "sensitivity_only" in metadata or "output_row_counts" in metadata:
            required_stages.append("csv_row_counts")
        for stage_name in required_stages:
            stage = stages.get(stage_name)
            require(
                isinstance(stage, dict) and stage.get("status") == "SUCCEEDED",
                "metadata-stage",
                f"{stage_name} stage is not marked SUCCEEDED",
            )
            if isinstance(stage, dict) and stage_name != "csv_presence":
                require(stage.get("returncode") == 0, "metadata-stage-exit", f"{stage_name} returncode must be zero")

    commands_well_formed = True
    for key in ("compile_command", "elaboration_command", "run_command"):
        value = metadata.get(key)
        well_formed = (
            isinstance(value, list)
            and bool(value)
            and all(isinstance(item, str) for item in value)
        )
        commands_well_formed = commands_well_formed and well_formed
        require(well_formed, "metadata-command", f"{key} must be a non-empty argument vector of strings")
    if commands_well_formed:
        compile_command = metadata["compile_command"]
        elaboration_command = metadata["elaboration_command"]
        run_command = metadata["run_command"]
        expected_sources = SOURCE_CLOSURES[config.profile_id]
        source_args = [arg for arg in compile_command if arg.lower().endswith(".vhd")]
        require(
            len(source_args) == len(expected_sources)
            and all(
                Path(actual).as_posix().endswith(expected)
                for actual, expected in zip(source_args, expected_sources, strict=True)
            ),
            "metadata-source-closure",
            "compile_command does not match the audited harness source closure",
        )
        command_workdirs = [
            [arg for arg in command if arg.startswith("--workdir=")]
            for command in (compile_command, elaboration_command, run_command)
        ]
        one_workdir_each = all(len(arguments) == 1 for arguments in command_workdirs)
        same_workdir = (
            one_workdir_each
            and len({arguments[0] for arguments in command_workdirs}) == 1
        )
        recorded_workdir_argument = (
            command_workdirs[0][0] if one_workdir_each else ""
        )
        recorded_workdir_value = recorded_workdir_argument.partition("=")[2]
        recorded_workdir_path = (
            Path(recorded_workdir_value) if recorded_workdir_value else None
        )
        recorded_workdir_valid = (
            same_workdir
            and recorded_workdir_path is not None
            and recorded_workdir_path.is_absolute()
            and recorded_workdir_path.name == "ghdl_work"
            and recorded_output_path is not None
            and recorded_workdir_path.parent == recorded_output_path
            and str(recorded_workdir_path) == recorded_workdir_value
            and not any(
                part in {".", ".."} for part in recorded_workdir_path.parts
            )
        )
        require(
            recorded_workdir_valid,
            "metadata-command-workdir",
            "GHDL commands must use one consistent isolated absolute work directory under the recorded run directory",
        )
        workdir_argument = (
            recorded_workdir_argument
            if recorded_workdir_valid
            else f"--workdir={run_directory.resolve() / 'ghdl_work'}"
        )

        expected_compile = [
            metadata.get("simulator_executable"),
            "-a",
            "--std=02",
            workdir_argument,
            *source_args,
        ]
        require(compile_command == expected_compile, "metadata-compile-command", "compile_command contains unexpected or reordered arguments")
        expected_elaboration = [
            metadata.get("simulator_executable"),
            "-e",
            "--std=02",
            workdir_argument,
            config.top_entity,
        ]
        require(elaboration_command == expected_elaboration, "metadata-elaboration-command", "elaboration_command does not match the configured build")
        generic_arguments = [
            f"-gCAL_OFFSET={config.cal_offset}",
            *[
                f"-g{name}={value}"
                for name, value in config.vhdl_parameters().items()
            ],
            f"-gOUTPUT_DIRECTORY={expected_generics['OUTPUT_DIRECTORY']}",
            f"-gRUN_ID={run_id}",
        ]
        if config.profile_id == "B3":
            generic_arguments.append("-gPROFILE_ID=B3")
        generic_arguments.append(f"-gSCENARIO_ID={config.scenario_id}")
        if config.sensitivity_only:
            generic_arguments.append("-gSENSITIVITY_ONLY=true")
        expected_run = [
            metadata.get("simulator_executable"),
            "-r",
            "--std=02",
            workdir_argument,
            config.top_entity,
            "--assert-level=error",
            *generic_arguments,
        ]
        require(run_command == expected_run, "metadata-run-command", "run_command does not match the configured simulation")
        for command in (compile_command, elaboration_command, run_command):
            require(
                command[0] == metadata.get("simulator_executable"),
                "metadata-command-executable",
                "command executable does not match simulator_executable",
            )
            require("--std=02" in command, "metadata-command-standard", "GHDL command does not select VHDL-2002")
            workdirs = [arg for arg in command if arg.startswith("--workdir=")]
            require(
                workdirs == [workdir_argument],
                "metadata-command-workdir",
                "GHDL command work directory is not isolated under this run",
            )
        require(config.top_entity in elaboration_command, "metadata-elaboration-entity", "elaboration command does not name the configured top entity")
        require(config.top_entity in run_command, "metadata-run-entity", "simulation command does not name the configured top entity")
        actual_generics = {}
        for argument in run_command:
            if argument.startswith("-g") and "=" in argument:
                name, value = argument[2:].split("=", 1)
                if name in actual_generics:
                    _add(report, "metadata-command-generic", f"run_command repeats generic {name}", file="run_metadata.json")
                actual_generics[name] = value
        require(actual_generics == expected_generics, "metadata-command-generics", "run_command generic arguments disagree with metadata")

    context = _RunContext(config, metadata, run_id if isinstance(run_id, str) else "")
    return context


def _validate_transactions(
    report: ValidationReport,
    rows: list[dict[str, str]],
    context: _RunContext,
) -> dict[int, dict[str, str]]:
    filename = "transactions.csv"
    _row_identities(report, rows, filename, context)
    transactions: dict[int, dict[str, str]] = {}
    seen_sequences: set[str] = set()
    previous_cycle = -1
    width = context.metadata.get("W")
    if context.config.profile_id == "B3":
        width = context.config.parameters["lane_response_timeout_cycles"]
    elif context.config.profile_id == "B1":
        width = context.config.parameters["w"]
    elif context.config.profile_id == "B2":
        width = context.config.parameters["w"]
    else:
        width = None
    cal_offset = context.config.cal_offset
    profile = context.config.profile_id

    for row_number, row in enumerate(rows, start=2):
        index = _int_value(report, row, "transaction_index", filename=filename, row_number=row_number, minimum=1)
        accepted = _int_value(report, row, "accepted_cycle", filename=filename, row_number=row_number)
        sample = row["accepted_sample"]
        golden = row["golden_result"]
        _check_pattern(report, sample, "accepted_sample", _HEX4_RE, filename=filename, row_number=row_number)
        _check_pattern(report, golden, "golden_result", _HEX4_RE, filename=filename, row_number=row_number)
        if _HEX4_RE.fullmatch(sample) and _HEX4_RE.fullmatch(golden):
            calculated = min(int(sample, 16) + cal_offset, 0xFFFF)
            if golden != f"{calculated:04X}":
                _add(report, "golden-result", "golden_result does not equal saturating sample plus CAL_OFFSET", file=filename, row=row_number)
        if row["request_sequence_id"] in seen_sequences:
            _add(report, "duplicate-sequence", "request_sequence_id is repeated within the run", file=filename, row=row_number)
        seen_sequences.add(row["request_sequence_id"])
        _check_pattern(report, row["request_sequence_id"], "request_sequence_id", _HEX4_RE, filename=filename, row_number=row_number)
        if index is not None:
            expected_index = len(transactions) + 1
            if index != expected_index:
                _add(report, "transaction-order", f"transaction_index must be {expected_index}", file=filename, row=row_number)
            if index in transactions:
                _add(report, "duplicate-transaction", "transaction_index is duplicated", file=filename, row=row_number)
            transactions[index] = row
        if accepted is not None:
            if accepted <= previous_cycle:
                _add(report, "accepted-cycle-order", "accepted_cycle must strictly increase", file=filename, row=row_number)
            previous_cycle = accepted

        for bool_field in ("response_produced", "response_handshake", "reset_aborted"):
            _check_bool(report, row[bool_field], bool_field, filename=filename, row_number=row_number)
        for field_name in ("response_production_cycle", "response_handshake_cycle", "transaction_close_cycle", "reset_abort_cycle"):
            _int_value(report, row, field_name, filename=filename, row_number=row_number, allow_na=True)
        _expect_enum(report, row["transaction_terminal_status"], "transaction_terminal_status", TERMINAL_STATUSES, filename=filename, row_number=row_number)

        produced = row["response_produced"] == "1"
        handshake = row["response_handshake"] == "1"
        aborted = row["reset_aborted"] == "1"
        production_cycle = _int_value(report, row, "response_production_cycle", filename=filename, row_number=row_number, allow_na=True)
        handshake_cycle = _int_value(report, row, "response_handshake_cycle", filename=filename, row_number=row_number, allow_na=True)
        abort_cycle = _int_value(report, row, "reset_abort_cycle", filename=filename, row_number=row_number, allow_na=True)
        close_cycle = _int_value(report, row, "transaction_close_cycle", filename=filename, row_number=row_number, allow_na=True)
        response_fields = (
            "response_sequence_id",
            "result_valid",
            "result_data",
            "result_quality",
            "diagnostic_event",
            "outlier_id_valid",
            "outlier_id",
        )
        if not produced:
            for field_name in ("response_production_cycle", *response_fields):
                if row[field_name] != "NA":
                    _add(report, "missing-response-encoding", f"{field_name} must be NA when no response was produced", file=filename, row=row_number)
        else:
            if production_cycle is None:
                _add(report, "response-production-cycle", "produced response requires response_production_cycle", file=filename, row=row_number)
            _check_pattern(report, row["response_sequence_id"], "response_sequence_id", _HEX4_RE, filename=filename, row_number=row_number)
            _check_bool(report, row["result_valid"], "result_valid", filename=filename, row_number=row_number)
            _check_pattern(report, row["result_data"], "result_data", _HEX4_RE, filename=filename, row_number=row_number)
            _expect_enum(report, row["result_quality"], "result_quality", QUALITIES, filename=filename, row_number=row_number)
            _check_bool(report, row["diagnostic_event"], "diagnostic_event", filename=filename, row_number=row_number, allow_na=profile in {"B0", "B1"})
            _check_bool(report, row["outlier_id_valid"], "outlier_id_valid", filename=filename, row_number=row_number, allow_na=profile in {"B0", "B1"})
            if profile in {"B0", "B1"} and any(row[key] != "NA" for key in ("diagnostic_event", "outlier_id_valid", "outlier_id")):
                _add(report, "profile-unavailable-field", "diagnostic and outlier fields must be NA for this profile", file=filename, row=row_number)
            elif row["outlier_id_valid"] == "1":
                _check_pattern(report, row["outlier_id"], "outlier_id", _BITS2_RE, filename=filename, row_number=row_number)
            elif row["outlier_id_valid"] == "0" and row["outlier_id"] != "NA":
                _add(report, "outlier-id-na", "outlier_id must be NA when outlier_id_valid is 0", file=filename, row=row_number)

        if not handshake and row["response_handshake_cycle"] != "NA":
            _add(report, "handshake-cycle-na", "response_handshake_cycle must be NA without a handshake", file=filename, row=row_number)
        if handshake:
            if not produced:
                _add(report, "handshake-without-production", "a handshake requires a produced response", file=filename, row=row_number)
            if handshake_cycle is None:
                _add(report, "handshake-cycle", "handshake requires response_handshake_cycle", file=filename, row=row_number)
            if production_cycle is not None and handshake_cycle is not None and handshake_cycle <= production_cycle:
                _add(report, "handshake-order", "handshake must occur after response production", file=filename, row=row_number)
        if aborted != (row["reset_abort_cycle"] != "NA"):
            _add(report, "reset-abort-cycle", "reset_abort_cycle must be present iff reset_aborted is 1", file=filename, row=row_number)
        if aborted and handshake:
            _add(report, "reset-after-handshake", "a handshaken transaction cannot be marked reset-aborted", file=filename, row=row_number)
        terminal = row["transaction_terminal_status"]
        expected_terminal = {
            "RESPONSE_HANDSHAKEN": produced and handshake and not aborted,
            "RESET_ABORTED_BEFORE_PRODUCTION": aborted and not produced and not handshake,
            "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE": aborted and produced and not handshake,
            "PRODUCED_UNCONSUMED_AT_RUN_END": produced and not handshake and not aborted,
            "NO_RESPONSE_AT_RUN_END": not produced and not handshake and not aborted,
        }
        if terminal in expected_terminal and not expected_terminal[terminal]:
            _add(report, "terminal-status", "transaction_terminal_status disagrees with response/reset fields", file=filename, row=row_number)

        if profile == "B0":
            if close_cycle is not None:
                _add(report, "profile-close-cycle", "transaction_close_cycle must be NA for B0", file=filename, row=row_number)
            if any(row[key] != "NA" for key in (
                "pre_close_mode", "post_close_mode", "pre_close_active_mask", "post_close_active_mask",
                "pre_close_suspect_mask", "post_close_suspect_mask", "pre_close_isolated_mask",
                "post_close_isolated_mask", "pre_close_standby_ready", "post_close_standby_ready",
            )):
                _add(report, "profile-state-na", "mode, masks, and standby fields must be NA for B0", file=filename, row=row_number)
        elif profile == "B1":
            if close_cycle is None:
                close_not_reached_at_run_end = (
                    row["transaction_terminal_status"] == "NO_RESPONSE_AT_RUN_END"
                )
                close_not_reached_at_reset = (
                    aborted
                    and accepted is not None
                    and abort_cycle is not None
                    and width is not None
                    and abort_cycle <= accepted + width
                )
                if not close_not_reached_at_run_end and not close_not_reached_at_reset:
                    _add(report, "profile-close-cycle", "B1 may omit transaction_close_cycle only when the close was not reached", file=filename, row=row_number)
            elif width is not None and accepted is not None and close_cycle != accepted + width:
                _add(report, "close-cycle", "transaction_close_cycle does not equal accepted_cycle plus configured W", file=filename, row=row_number)
            if production_cycle is not None and close_cycle is not None and production_cycle != close_cycle:
                _add(report, "production-close-cycle", "observed response production cycle differs from the close cycle", file=filename, row=row_number)
            if any(row[key] != "NA" for key in (
                "pre_close_mode", "post_close_mode", "pre_close_active_mask", "post_close_active_mask",
                "pre_close_suspect_mask", "post_close_suspect_mask", "pre_close_isolated_mask",
                "post_close_isolated_mask", "pre_close_standby_ready", "post_close_standby_ready",
            )):
                _add(report, "profile-state-na", "mode, masks, and standby fields must be NA for B1", file=filename, row=row_number)
        elif close_cycle is None:
            if any(row[key] != "NA" for key in (
                "pre_close_mode", "post_close_mode", "pre_close_active_mask", "post_close_active_mask",
                "pre_close_suspect_mask", "post_close_suspect_mask", "pre_close_isolated_mask",
                "post_close_isolated_mask", "pre_close_standby_ready", "post_close_standby_ready",
            )):
                _add(report, "close-snapshot-na", "close snapshots must be NA when no close edge was observed", file=filename, row=row_number)
        else:
            if width is not None and accepted is not None and close_cycle != accepted + width:
                _add(report, "close-cycle", "transaction_close_cycle does not equal accepted_cycle plus configured W", file=filename, row=row_number)
            if production_cycle is not None and production_cycle != close_cycle:
                _add(report, "production-close-cycle", "observed response production cycle differs from the close cycle", file=filename, row=row_number)
            for before, after, _, _ in STATE_TRANSACTION_FIELDS:
                if before.endswith("mode") or after.endswith("mode"):
                    _expect_enum(report, row[before], before, MODES, filename=filename, row_number=row_number)
                    _expect_enum(report, row[after], after, MODES, filename=filename, row_number=row_number)
                else:
                    _check_pattern(report, row[before], before, _BITS4_RE, filename=filename, row_number=row_number)
                    _check_pattern(report, row[after], after, _BITS4_RE, filename=filename, row_number=row_number)
            if profile == "B2":
                if row["pre_close_standby_ready"] != "NA" or row["post_close_standby_ready"] != "NA":
                    _add(report, "profile-standby-na", "standby qualification fields must be NA for B2", file=filename, row=row_number)
            else:
                _check_bool(report, row["pre_close_standby_ready"], "pre_close_standby_ready", filename=filename, row_number=row_number)
                _check_bool(report, row["post_close_standby_ready"], "post_close_standby_ready", filename=filename, row_number=row_number)
        if profile in {"B0", "B1"} and produced and any(row[key] != "NA" for key in ("diagnostic_event", "outlier_id_valid", "outlier_id")):
            _add(report, "profile-unavailable-field", "diagnostic and outlier fields must be NA for B0/B1", file=filename, row=row_number)

    return transactions


def _logical_fault_type(row: dict[str, str]) -> str:
    if row["commanded_delay_cycles"] != "0":
        if row["commanded_fault_enabled"] == "1" and row["commanded_fault_type"] != "NONE":
            return "COMBINED"
        return "DELAYED_VALIDITY"
    if row["commanded_fault_enabled"] != "1" or row["commanded_fault_type"] == "NONE":
        return "NONE"
    return row["commanded_fault_type"]


def _validate_replicas(
    report: ValidationReport,
    rows: list[dict[str, str]],
    transactions: dict[int, dict[str, str]],
    context: _RunContext,
) -> dict[tuple[int, str], dict[str, str]]:
    filename = "replica_records.csv"
    _row_identities(report, rows, filename, context)
    profile_lanes = {
        "B0": ("R0",),
        "B1": ("A", "B", "C"),
        "B2": ("A", "B", "C"),
        "B3": ("A", "B", "C", "D"),
    }[context.config.profile_id]
    keyed_rows: dict[tuple[int, str], dict[str, str]] = {}

    for row_number, row in enumerate(rows, start=2):
        transaction_index = _int_value(report, row, "transaction_index", filename=filename, row_number=row_number, minimum=1)
        if transaction_index is None:
            continue
        transaction = transactions.get(transaction_index)
        if transaction is None:
            _add(report, "replica-transaction-reference", f"unknown transaction_index {transaction_index}", file=filename, row=row_number)
            continue
        lane = row["replica_id"]
        if lane not in profile_lanes:
            _add(report, "replica-profile-lane", f"replica_id {lane!r} is not present in {context.config.profile_id}", file=filename, row=row_number)
        key = (transaction_index, lane)
        if key in keyed_rows:
            _add(report, "duplicate-replica-row", "duplicate (transaction_index, replica_id) row", file=filename, row=row_number)
        keyed_rows[key] = row
        if row["request_sequence_id"] != transaction["request_sequence_id"]:
            _add(report, "replica-sequence", "replica request_sequence_id disagrees with its transaction", file=filename, row=row_number)
        if row["replica_present"] != "1":
            _add(report, "replica-presence", "emitted replica rows must have replica_present=1", file=filename, row=row_number)
        _expect_enum(report, row["commanded_fault_type"], "commanded_fault_type", COMMAND_FAULT_TYPES, filename=filename, row_number=row_number)
        _check_bool(report, row["commanded_fault_enabled"], "commanded_fault_enabled", filename=filename, row_number=row_number)
        _check_bool(report, row["raw_record_valid"], "raw_record_valid", filename=filename, row_number=row_number)
        _check_bool(report, row["adapted_record_valid"], "adapted_record_valid", filename=filename, row_number=row_number)
        for field_name in ("commanded_data_xor_mask", "commanded_sequence_xor_mask", "raw_sequence_id", "raw_data", "adapted_sequence_id", "adapted_data"):
            _check_pattern(report, row[field_name], field_name, _HEX4_RE, filename=filename, row_number=row_number)
        delay = _int_value(report, row, "commanded_delay_cycles", filename=filename, row_number=row_number)
        record_cycle = _int_value(report, row, "record_sample_cycle", filename=filename, row_number=row_number)
        assert_cycle = _int_value(report, row, "adapted_valid_assert_cycle", filename=filename, row_number=row_number, allow_na=True)
        accepted_cycle = _parse_nonnegative_index(transaction["accepted_cycle"])
        if accepted_cycle is not None and record_cycle is not None and record_cycle < accepted_cycle:
            _add(report, "replica-sample-cycle", "record_sample_cycle precedes request acceptance", file=filename, row=row_number)
        if accepted_cycle is not None and assert_cycle is not None and assert_cycle < accepted_cycle:
            _add(report, "adapted-valid-cycle", "adapted_valid_assert_cycle precedes request acceptance", file=filename, row=row_number)
        if row["raw_record_valid"] == "1":
            if row["raw_sequence_id"] != transaction["request_sequence_id"]:
                _add(report, "raw-sequence", "valid raw record sequence does not match the accepted request", file=filename, row=row_number)
            if row["raw_data"] != transaction["golden_result"]:
                _add(report, "raw-data", "processing-replica raw data does not match the golden result", file=filename, row=row_number)

        fault_type = row["commanded_fault_type"]
        enabled = row["commanded_fault_enabled"] == "1"
        data_mask = int(row["commanded_data_xor_mask"], 16) if _HEX4_RE.fullmatch(row["commanded_data_xor_mask"]) else 0
        sequence_mask = int(row["commanded_sequence_xor_mask"], 16) if _HEX4_RE.fullmatch(row["commanded_sequence_xor_mask"]) else 0
        if _HEX4_RE.fullmatch(row["raw_data"]) and _HEX4_RE.fullmatch(row["adapted_data"]):
            expected_data = int(row["raw_data"], 16) ^ (data_mask if enabled and fault_type == "DATA_CORRUPTION" else 0)
            if int(row["adapted_data"], 16) != expected_data:
                _add(report, "adapted-data", "adapted_data does not match the captured corruption command", file=filename, row=row_number)
        if _HEX4_RE.fullmatch(row["raw_sequence_id"]) and _HEX4_RE.fullmatch(row["adapted_sequence_id"]):
            expected_sequence = int(row["raw_sequence_id"], 16) ^ (sequence_mask if enabled and fault_type == "STALE_SEQUENCE" else 0)
            if int(row["adapted_sequence_id"], 16) != expected_sequence:
                _add(report, "adapted-sequence", "adapted_sequence_id does not match the captured sequence command", file=filename, row=row_number)
        if enabled and fault_type == "VALID_SUPPRESSION":
            if row["adapted_record_valid"] != "0" or assert_cycle is not None:
                _add(report, "suppression-validity", "VALID_SUPPRESSION must suppress adapted validity", file=filename, row=row_number)
        elif row["raw_record_valid"] == "1" and delay == 0:
            if row["adapted_record_valid"] != "1" or assert_cycle != accepted_cycle:
                _add(report, "adapted-validity", "undelayed valid raw records must be observed valid at acceptance", file=filename, row=row_number)
        elif row["raw_record_valid"] == "1" and delay is not None and accepted_cycle is not None and assert_cycle is not None:
            if assert_cycle != accepted_cycle + delay:
                _add(report, "adapted-valid-delay", "observed adapted-valid assertion does not match the adapter's configured delay", file=filename, row=row_number)

    expected_keys = {
        (transaction_index, lane)
        for transaction_index in transactions
        for lane in profile_lanes
    }
    for missing in sorted(expected_keys - keyed_rows.keys()):
        _add(report, "missing-replica-row", f"missing replica row for transaction {missing[0]} lane {missing[1]}", file=filename)
    for extra in sorted(keyed_rows.keys() - expected_keys):
        _add(report, "unexpected-replica-row", f"unexpected replica row for transaction {extra[0]} lane {extra[1]}", file=filename)
    return keyed_rows


def _parse_time(value: str) -> int | None:
    match = _TIME_RE.fullmatch(value)
    if match is None:
        return None
    return int(match.group(1)) * _TIME_TO_FS[match.group(2)]


def _event_order_rank(event_type: str) -> int:
    if event_type in RESET_EVENT_TYPES:
        return 0
    if event_type == "REQUEST_ACCEPT":
        return 1
    if event_type in {"FAULT_ACTIVATION", "FAULT_RESTORATION"}:
        return 2
    if event_type == "RESPONSE_HANDSHAKE":
        return 3
    if event_type == "ADAPTED_VALID_ASSERT":
        return 4
    if event_type in {"RESPONSE_PRODUCTION", "DIAGNOSTIC_EVENT", "OUTLIER_REPORTED"}:
        return 5
    if event_type in {"ISOLATION_TRANSITION", "PROMOTION_TRANSITION", "MODE_TRANSITION"}:
        return 6
    if event_type == "FAULT_RESET_TERMINATION":
        return 7
    if event_type == "RESET_ABORT":
        return 8
    if event_type == "RUN_START":
        return -1
    return 9


def _is_reset_timestamp_decrease_allowed(
    rows: list[dict[str, str]],
    row_index: int,
) -> bool:
    if row_index == 0:
        return False
    current = rows[row_index]
    current_cycle = _parse_nonnegative_index(current["cycle_index"])
    current_time = _parse_time(current["simulation_time"])
    current_transaction = _parse_positive_index(current["transaction_index"])
    if (
        current["event_type"] not in {"FAULT_RESET_TERMINATION", "RESET_ABORT"}
        or current["edge_phase"] != "PRE_RISING"
        or current_time is None
        or current_cycle is None
        or current_transaction is None
    ):
        return False

    sequence_start = row_index - 1
    while (
        sequence_start >= 0
        and rows[sequence_start]["event_type"]
        in {"FAULT_RESET_TERMINATION", "RESET_ABORT"}
    ):
        sequence_start -= 1
    if sequence_start < 0:
        return False
    mode_transition = rows[sequence_start]
    mode_cycle = _parse_nonnegative_index(mode_transition["cycle_index"])
    mode_time = _parse_time(mode_transition["simulation_time"])
    mode_transaction = _parse_positive_index(mode_transition["transaction_index"])
    if (
        mode_transition["event_type"] != "MODE_TRANSITION"
        or mode_transition["edge_phase"] != "POST_RISING_SETTLED"
        or mode_cycle != current_cycle
        or mode_time is None
        or current_time >= mode_time
        or mode_transaction != current_transaction
    ):
        return False

    reset_rows = rows[sequence_start + 1 : row_index + 1]
    if not reset_rows or any(
        row["event_type"] not in {"FAULT_RESET_TERMINATION", "RESET_ABORT"}
        or row["edge_phase"] != "PRE_RISING"
        or _parse_nonnegative_index(row["cycle_index"]) != current_cycle
        or _parse_time(row["simulation_time"]) != current_time
        or _parse_positive_index(row["transaction_index"]) != current_transaction
        for row in reset_rows
    ):
        return False

    terminations = [
        row for row in reset_rows
        if row["event_type"] == "FAULT_RESET_TERMINATION"
    ]
    if current["event_type"] == "RESET_ABORT":
        if terminations:
            return any(
                row["fault_event_id"] == current["fault_event_id"]
                and row["replica_id"] == current["replica_id"]
                for row in terminations
            )
        return current["fault_event_id"] == "NA" and not any(
            row["event_type"] == "FAULT_RESET_TERMINATION"
            and _parse_nonnegative_index(row["cycle_index"]) == current_cycle
            for row in rows
        )

    if current["fault_event_id"] == "NA" or current["replica_id"] == "NA":
        return False
    for candidate in rows[row_index + 1 :]:
        if candidate["event_type"] not in {"FAULT_RESET_TERMINATION", "RESET_ABORT"}:
            break
        if (
            _parse_nonnegative_index(candidate["cycle_index"]) != current_cycle
            or _parse_time(candidate["simulation_time"]) != current_time
            or candidate["edge_phase"] != "PRE_RISING"
            or _parse_positive_index(candidate["transaction_index"]) != current_transaction
        ):
            break
        if (
            candidate["event_type"] == "RESET_ABORT"
            and candidate["fault_event_id"] == current["fault_event_id"]
            and candidate["replica_id"] == current["replica_id"]
        ):
            return True
    return False


def _validate_events(
    report: ValidationReport,
    rows: list[dict[str, str]],
    transactions: dict[int, dict[str, str]],
    context: _RunContext,
) -> dict[int, list[dict[str, str]]]:
    filename = "events.csv"
    events_by_transaction: dict[int, list[dict[str, str]]] = defaultdict(list)
    profile_lanes = {
        "B0": ("R0",),
        "B1": ("A", "B", "C"),
        "B2": ("A", "B", "C"),
        "B3": ("A", "B", "C", "D"),
    }[context.config.profile_id]
    seen_observations: dict[str, list[dict[str, str]]] = {}
    observation_positions: dict[str, list[int]] = defaultdict(list)
    previous_cycle = -1
    previous_time = -1
    previous_time_event: dict[str, str] | None = None
    previous_rank_by_time: dict[tuple[int, int], int] = {}
    previous_rank_by_rising_edge: dict[int, int] = {}
    seen_start = 0
    seen_end = 0

    for row_index, row in enumerate(rows):
        row_number = row_index + 2
        if row["run_id"] != context.run_id:
            _add(report, "identity-mismatch", "run_id does not match run metadata", file=filename, row=row_number)
        observation_match = _OBSERVATION_ID_RE.fullmatch(row["observation_id"])
        if observation_match is None:
            _add(report, "observation-id", "observation_id must be OB plus at least six decimal digits", file=filename, row=row_number)
        else:
            seen_observations.setdefault(row["observation_id"], []).append(row)
            observation_positions[row["observation_id"]].append(row_number - 2)
        event_index = _int_value(report, row, "event_index", filename=filename, row_number=row_number, minimum=1)
        cycle = _int_value(report, row, "cycle_index", filename=filename, row_number=row_number)
        if event_index is not None and event_index != row_number - 1:
            _add(report, "event-index-order", "event_index must be contiguous and match CSV row order", file=filename, row=row_number)
        if cycle is not None:
            if cycle < previous_cycle:
                _add(report, "event-cycle-order", "cycle_index decreases in event_index order", file=filename, row=row_number)
            previous_cycle = cycle
        simulation_time = _parse_time(row["simulation_time"])
        if simulation_time is None:
            _add(report, "event-time", "simulation_time must be an integer VHDL time literal", file=filename, row=row_number)
        elif simulation_time < previous_time:
            if not _is_reset_timestamp_decrease_allowed(rows, row_index):
                prior = previous_time_event or {}
                _add(
                    report,
                    "event-time-order",
                    "simulation_time decreases in event_index order: "
                    f"event {prior.get('event_index', 'NA')} "
                    f"{prior.get('event_type', 'NA')} at {prior.get('simulation_time', 'NA')} "
                    f"precedes event {row['event_index']} {row['event_type']} "
                    f"at {row['simulation_time']}",
                    file=filename,
                    row=row_number,
                )
        else:
            previous_time = simulation_time
            previous_time_event = row
        _expect_enum(report, row["edge_phase"], "edge_phase", EDGE_PHASES, filename=filename, row_number=row_number)
        _expect_enum(report, row["event_type"], "event_type", EVENT_TYPES, filename=filename, row_number=row_number)
        _expect_enum(report, row["fault_type"], "fault_type", LOGICAL_FAULT_TYPES, filename=filename, row_number=row_number, allow_na=True)
        _expect_enum(report, row["detail_code"], "detail_code", DETAIL_CODES, filename=filename, row_number=row_number)
        lane = row["replica_id"]
        if lane != "NA" and lane not in profile_lanes:
            _add(report, "event-profile-lane", f"replica_id {lane!r} is not present in {context.config.profile_id}", file=filename, row=row_number)
        if row["reported_outlier_id"] != "NA":
            _check_pattern(report, row["reported_outlier_id"], "reported_outlier_id", _BITS2_RE, filename=filename, row_number=row_number)
        if row["response_sequence_id"] != "NA":
            _check_pattern(report, row["response_sequence_id"], "response_sequence_id", _HEX4_RE, filename=filename, row_number=row_number)
        if context.config.profile_id in {"B0", "B1"}:
            if any(row[field_name] != "NA" for field_name in EVENT_STATE_FIELDS):
                _add(report, "profile-event-state-na", "state snapshots must be NA for B0/B1", file=filename, row=row_number)
        elif row["event_type"] not in STATE_EVENT_TYPES and any(row[field_name] != "NA" for field_name in EVENT_STATE_FIELDS):
            _add(report, "event-state-applicability", "state snapshot fields are only applicable to public state events", file=filename, row=row_number)
        else:
            for field_name in ("mode_before", "mode_after"):
                _expect_enum(report, row[field_name], field_name, MODES, filename=filename, row_number=row_number, allow_na=True)
            for field_name in (
                "active_mask_before", "active_mask_after", "suspect_mask_before",
                "suspect_mask_after", "isolated_mask_before", "isolated_mask_after",
            ):
                _check_pattern(report, row[field_name], field_name, _BITS4_RE, filename=filename, row_number=row_number, allow_na=True)

        event_type = row["event_type"]
        transaction_required = {
            "REQUEST_ACCEPT",
            "FAULT_ACTIVATION",
            "FAULT_RESTORATION",
            "FAULT_RESET_TERMINATION",
            "RESPONSE_PRODUCTION",
            "RESPONSE_HANDSHAKE",
            "DIAGNOSTIC_EVENT",
            "OUTLIER_REPORTED",
            "ADAPTED_VALID_ASSERT",
            "RESET_ABORT",
        }
        if event_type in transaction_required and row["transaction_index"] == "NA":
            _add(report, "event-transaction-required", f"{event_type} requires a transaction association", file=filename, row=row_number)
        if event_type in {"RUN_START", "RUN_END"} and row["transaction_index"] != "NA":
            _add(report, "run-event-transaction", f"{event_type} must be a run-level event with transaction_index=NA", file=filename, row=row_number)
        if row["fault_event_id"] == "NA" and row["fault_type"] != "NA":
            _add(report, "unassociated-fault-type", "fault_type must be NA without a fault_event_id", file=filename, row=row_number)
        if row["fault_event_id"] != "NA" and row["fault_type"] == "NA":
            _add(report, "missing-associated-fault-type", "fault-associated event requires a logical fault_type", file=filename, row=row_number)
        if event_type in {"FAULT_ACTIVATION", "FAULT_RESTORATION", "FAULT_RESET_TERMINATION"} and row["fault_event_id"] == "NA":
            _add(report, "fault-lifecycle-id", f"{event_type} requires a fault_event_id", file=filename, row=row_number)
        if event_type == "RUN_START":
            seen_start += 1
        if event_type == "RUN_END":
            seen_end += 1
        if event_type == "REQUEST_ACCEPT" and row["fault_event_id"] != "NA":
            _add(report, "request-accept-fault", "REQUEST_ACCEPT must have fault_event_id=NA", file=filename, row=row_number)
        if event_type in {"OUTLIER_REPORTED"} and row["reported_outlier_id"] == "NA":
            _add(report, "event-outlier-id", "OUTLIER_REPORTED requires reported_outlier_id", file=filename, row=row_number)
        if event_type != "OUTLIER_REPORTED" and row["reported_outlier_id"] != "NA":
            _add(report, "event-outlier-applicability", "reported_outlier_id is only valid for OUTLIER_REPORTED", file=filename, row=row_number)
        if event_type in {"RESPONSE_PRODUCTION", "RESPONSE_HANDSHAKE", "DIAGNOSTIC_EVENT", "OUTLIER_REPORTED"}:
            if row["response_sequence_id"] == "NA":
                _add(report, "event-response-sequence", f"{event_type} requires response_sequence_id", file=filename, row=row_number)
        elif row["response_sequence_id"] != "NA":
            _add(report, "event-response-applicability", "response_sequence_id is not applicable to this event type", file=filename, row=row_number)

        if event_type in RESET_EVENT_TYPES and row["edge_phase"] != "FALLING":
            _add(report, "reset-edge-phase", f"{event_type} must use FALLING", file=filename, row=row_number)
        expected_phase = {
            "RUN_START": "PRE_FIRST_RISING",
            "REQUEST_ACCEPT": "PRE_RISING",
            "FAULT_ACTIVATION": "PRE_RISING",
            "FAULT_RESTORATION": "PRE_RISING",
            "RESPONSE_HANDSHAKE": "PRE_RISING",
            "ADAPTED_VALID_ASSERT": "POST_RISING_SETTLED",
            "RESPONSE_PRODUCTION": "POST_RISING_SETTLED",
            "DIAGNOSTIC_EVENT": "POST_RISING_SETTLED",
            "OUTLIER_REPORTED": "POST_RISING_SETTLED",
        }.get(event_type)
        if expected_phase is not None and row["edge_phase"] != expected_phase:
            _add(report, "event-edge-phase", f"{event_type} must use {expected_phase}", file=filename, row=row_number)
        if event_type == "RESET_ABORT" and row["edge_phase"] != "PRE_RISING":
            _add(report, "reset-edge-phase", "RESET_ABORT must use PRE_RISING", file=filename, row=row_number)
        if event_type == "FAULT_RESET_TERMINATION" and row["edge_phase"] != "PRE_RISING":
            _add(report, "reset-edge-phase", "FAULT_RESET_TERMINATION must use PRE_RISING", file=filename, row=row_number)
        if event_type in {"MODE_TRANSITION", "ISOLATION_TRANSITION", "PROMOTION_TRANSITION"} and row["edge_phase"] != "POST_RISING_SETTLED":
            _add(report, "state-edge-phase", f"{event_type} must use POST_RISING_SETTLED", file=filename, row=row_number)
        if event_type == "MODE_TRANSITION" and row["mode_after"] == "NA":
            _add(report, "mode-transition-state", "MODE_TRANSITION requires a post-transition mode", file=filename, row=row_number)
        if event_type == "MODE_TRANSITION" and row["mode_before"] != "NA" and row["mode_before"] == row["mode_after"]:
            _add(report, "mode-transition-no-change", "MODE_TRANSITION does not record a mode change", file=filename, row=row_number)
        if event_type == "ISOLATION_TRANSITION":
            before, after = row["isolated_mask_before"], row["isolated_mask_after"]
            if before == "NA" or after == "NA" or before == after:
                _add(report, "isolation-transition-state", "ISOLATION_TRANSITION requires a changed isolated mask", file=filename, row=row_number)
            elif (
                _BITS4_RE.fullmatch(before)
                and _BITS4_RE.fullmatch(after)
                and any(left == "0" and right == "1" for left, right in zip(before, after, strict=True))
            ):
                pass
            elif _BITS4_RE.fullmatch(before) and _BITS4_RE.fullmatch(after):
                _add(report, "isolation-transition-direction", "ISOLATION_TRANSITION must add an isolated bit", file=filename, row=row_number)
        if event_type == "PROMOTION_TRANSITION" and row["mode_after"] != "TRIPLEX_RECOVERED":
            _add(report, "promotion-transition-state", "PROMOTION_TRANSITION must end in TRIPLEX_RECOVERED", file=filename, row=row_number)

        if cycle is not None and simulation_time is not None:
            cycle_time = (cycle, simulation_time)
            rank = _event_order_rank(event_type)
            prior_rank = previous_rank_by_time.get(cycle_time, -1)
            if rank < prior_rank:
                _add(report, "same-cycle-order", "events observed at the same cycle and simulation time do not follow the approved tie order", file=filename, row=row_number)
            previous_rank_by_time[cycle_time] = rank
            if row["edge_phase"] in {"PRE_RISING", "POST_RISING_SETTLED"}:
                prior_edge_rank = previous_rank_by_rising_edge.get(cycle, -1)
                if rank < prior_edge_rank:
                    _add(report, "same-cycle-order", "events on the same rising edge do not follow the approved tie order", file=filename, row=row_number)
                previous_rank_by_rising_edge[cycle] = rank
        transaction_index = _int_value(report, row, "transaction_index", filename=filename, row_number=row_number, allow_na=True)
        if transaction_index is not None:
            if transaction_index not in transactions:
                _add(report, "event-transaction-reference", f"unknown transaction_index {transaction_index}", file=filename, row=row_number)
            else:
                events_by_transaction[transaction_index].append(row)
        if row["fault_event_id"] != "NA" and _FAULT_ID_RE.fullmatch(row["fault_event_id"]) is None:
            _add(report, "fault-id", "fault_event_id must be FE plus at least six decimal digits or NA", file=filename, row=row_number)

    if seen_start != 1:
        _add(report, "run-start-count", f"expected exactly one RUN_START observation, found {seen_start}", file=filename)
    if seen_end != 1:
        _add(report, "run-end-count", f"expected exactly one RUN_END observation, found {seen_end}", file=filename)

    first_seen_observation_ids = list(seen_observations)
    for expected_number, observation_id in enumerate(first_seen_observation_ids, start=1):
        match = _OBSERVATION_ID_RE.fullmatch(observation_id)
        if match is None or int(match.group(1)) != expected_number:
            _add(report, "observation-id-order", "observation IDs must be allocated consecutively in first-observation order", file=filename)
            break

    _validate_observation_associations(report, seen_observations, observation_positions)

    return events_by_transaction


def _validate_observation_associations(
    report: ValidationReport,
    seen_observations: dict[str, list[dict[str, str]]],
    observation_positions: dict[str, list[int]],
) -> None:
    filename = "events.csv"
    association_fields = {"event_index", "replica_id", "fault_event_id", "fault_type"}
    lane_order = {lane: index for index, lane in enumerate(("A", "B", "C", "D", "R0"))}
    for observation_id, associated_rows in seen_observations.items():
        positions = observation_positions[observation_id]
        if positions and positions != list(range(min(positions), max(positions) + 1)):
            _add(report, "observation-adjacency", f"association rows for {observation_id} are not adjacent", file=filename)
        targets = [row["replica_id"] for row in associated_rows]
        expected_targets = sorted(targets, key=lambda target: lane_order.get(target, 99))
        if targets != expected_targets:
            _add(report, "observation-target-order", f"association rows for {observation_id} are not in target order", file=filename)
        if len({row["fault_event_id"] for row in associated_rows}) != len(associated_rows):
            _add(report, "observation-duplicate-association", f"observation {observation_id} repeats a fault association", file=filename)
        reference = associated_rows[0]
        # fault_type belongs to each episode association and may differ by target.
        comparable_fields = tuple(field for field in EVENT_HEADER if field not in association_fields)
        differing_fields = sorted(
            {
                field
                for row in associated_rows[1:]
                for field in comparable_fields
                if row[field] != reference[field]
            }
        )
        if differing_fields:
            _add(
                report,
                "observation-field-mismatch",
                f"association rows for {observation_id} disagree on underlying fields: "
                + ", ".join(differing_fields),
                file=filename,
            )

def _validate_fault_lifecycles(
    report: ValidationReport,
    event_rows: list[dict[str, str]],
    transactions: dict[int, dict[str, str]],
    replicas: dict[tuple[int, str], dict[str, str]],
) -> dict[str, tuple[str, int, int | None, str | None, str]]:
    filename = "events.csv"
    by_id: dict[str, list[dict[str, str]]] = defaultdict(list)
    lifecycle_groups: dict[tuple[str, str, str], list[dict[str, str]]] = defaultdict(list)
    for row in event_rows:
        if row["event_type"] in {"FAULT_ACTIVATION", "FAULT_RESTORATION"}:
            lifecycle_groups[
                (row["cycle_index"], row["transaction_index"], row["event_type"])
            ].append(row)
        if row["fault_event_id"] != "NA":
            by_id[row["fault_event_id"]].append(row)
    target_order = {lane: index for index, lane in enumerate(("A", "B", "C", "D", "R0"))}
    for (cycle, transaction_index, event_type), grouped_rows in lifecycle_groups.items():
        targets = [row["replica_id"] for row in grouped_rows]
        if targets != sorted(targets, key=lambda lane: target_order.get(lane, 99)):
            _add(
                report,
                "fault-lifecycle-target-order",
                f"{event_type} targets at cycle {cycle}, transaction {transaction_index} "
                "must follow A/B/C/D/R0 order",
                file=filename,
            )
    episodes: dict[str, tuple[str, int, int | None, str | None, str]] = {}
    activation_order: list[str] = []
    terminal_kinds = {"FAULT_RESTORATION", "FAULT_RESET_TERMINATION"}
    reset_abort_positions = {
        (row["cycle_index"], row["transaction_index"], row["fault_event_id"]): index
        for index, row in enumerate(event_rows, start=1)
        if row["event_type"] == "RESET_ABORT"
    }
    for fault_id, linked_rows in by_id.items():
        activations = [row for row in linked_rows if row["event_type"] == "FAULT_ACTIVATION"]
        terminals = [row for row in linked_rows if row["event_type"] in terminal_kinds]
        if len(activations) != 1:
            _add(report, "fault-activation-count", f"{fault_id} must have exactly one FAULT_ACTIVATION", file=filename)
            continue
        activation = activations[0]
        target = activation["replica_id"]
        activation_tx = _parse_positive_index(activation["transaction_index"])
        if activation_tx is None:
            _add(report, "fault-activation-transaction", f"{fault_id} activation requires a transaction index", file=filename)
            continue
        if len(terminals) > 1:
            _add(report, "fault-terminal-count", f"{fault_id} has more than one restoration/reset termination", file=filename)
        terminal = terminals[0] if terminals else None
        terminal_type = terminal["event_type"] if terminal else None
        terminal_tx = _parse_positive_index(terminal["transaction_index"]) if terminal else None
        logical_type = activation["fault_type"]
        if target == "NA":
            _add(report, "fault-target", f"{fault_id} activation requires a target replica", file=filename)
        if terminal is not None:
            if terminal["replica_id"] != target:
                _add(report, "fault-terminal-target", f"{fault_id} terminal event targets a different replica", file=filename)
            if terminal["fault_type"] != logical_type:
                _add(report, "fault-terminal-type", f"{fault_id} terminal event changes the logical fault type", file=filename)
            if terminal_tx is None or terminal_tx < activation_tx:
                _add(report, "fault-terminal-transaction", f"{fault_id} terminal event has an invalid transaction index", file=filename)
        episodes[fault_id] = (target, activation_tx, terminal_tx, terminal_type, logical_type)
        activation_order.append(fault_id)

    numeric_ids: list[int] = []
    for fault_id in activation_order:
        match = _FAULT_ID_RE.fullmatch(fault_id)
        if match is not None:
            numeric_ids.append(int(match.group(1)))
    if numeric_ids != list(range(1, len(numeric_ids) + 1)):
        _add(report, "fault-id-order", "fault IDs must be allocated consecutively in activation order", file=filename)

    for row_number, event in enumerate(event_rows, start=2):
        fault_id = event["fault_event_id"]
        if fault_id == "NA":
            continue
        episode = episodes.get(fault_id)
        if episode is None:
            _add(report, "unknown-fault-event", f"event references {fault_id} without a valid activation", file=filename, row=row_number)
            continue
        target, activation_tx, terminal_tx, terminal_type, logical_type = episode
        if event["replica_id"] != target:
            _add(report, "fault-association-target", f"{fault_id} must be associated with target {target}", file=filename, row=row_number)
        if event["fault_type"] != logical_type:
            _add(report, "fault-association-type", f"{fault_id} event type disagrees with the linked episode", file=filename, row=row_number)
        if event["event_type"] in terminal_kinds and event["event_type"] != terminal_type:
            _add(report, "fault-terminal-kind", f"{fault_id} has inconsistent terminal event kinds", file=filename, row=row_number)
        if event["transaction_index"] != "NA":
            transaction_index = _parse_positive_index(event["transaction_index"])
            if transaction_index is not None and event["event_type"] not in terminal_kinds and event["event_type"] != "FAULT_ACTIVATION":
                causal_state_event = event["event_type"] in {
                    "MODE_TRANSITION",
                    "ISOLATION_TRANSITION",
                    "PROMOTION_TRANSITION",
                }
                after_restoration = (
                    terminal_type == "FAULT_RESTORATION"
                    and causal_state_event
                    and terminal_tx is not None
                    and transaction_index >= terminal_tx
                )
                if not activation_tx <= transaction_index or (
                    terminal_tx is not None
                    and transaction_index > terminal_tx
                    and not after_restoration
                ):
                    _add(report, "fault-association-range", f"{fault_id} association is outside its active episode", file=filename, row=row_number)
        if event["event_type"] == "FAULT_RESET_TERMINATION":
            abort_row_number = reset_abort_positions.get(
                (event["cycle_index"], event["transaction_index"], fault_id)
            )
            if abort_row_number is None:
                _add(report, "fault-reset-abort-link", f"{fault_id} reset termination has no same-cycle RESET_ABORT association", file=filename, row=row_number)
            else:
                terminal_index = _parse_positive_index(event["event_index"])
                abort_index = _parse_positive_index(event_rows[abort_row_number - 1]["event_index"])
                if terminal_index is not None and abort_index is not None and terminal_index >= abort_index:
                    _add(report, "fault-reset-event-order", "FAULT_RESET_TERMINATION must precede its RESET_ABORT association", file=filename, row=row_number)

    for fault_id, (target, activation_tx, terminal_tx, terminal_type, logical_type) in episodes.items():
        activation_row = replicas.get((activation_tx, target))
        if activation_row is None:
            _add(report, "fault-replica-activation", f"{fault_id} has no target replica row on activation transaction", file="replica_records.csv")
            continue
        if activation_row["fault_event_id"] != fault_id:
            _add(report, "fault-replica-activation-id", f"{fault_id} is missing from its target activation row", file="replica_records.csv")
        if _logical_fault_type(activation_row) != logical_type:
            _add(report, "fault-command-type", f"{fault_id} logical type disagrees with its captured adapter command", file="replica_records.csv")
        command = tuple(
            activation_row[field]
            for field in (
                "commanded_fault_type",
                "commanded_fault_enabled",
                "commanded_data_xor_mask",
                "commanded_sequence_xor_mask",
                "commanded_delay_cycles",
            )
        )
        last_transaction = terminal_tx if terminal_tx is not None else max(transactions, default=0)
        if terminal_type == "FAULT_RESTORATION":
            last_transaction = (terminal_tx or activation_tx) - 1
            restored_row = replicas.get((terminal_tx or -1, target))
            if restored_row is None or _logical_fault_type(restored_row) != "NONE":
                _add(report, "fault-restoration-profile", f"{fault_id} restoration must capture the normal profile on its transaction", file="replica_records.csv")
        elif terminal_type == "FAULT_RESET_TERMINATION":
            last_transaction = terminal_tx or activation_tx
        for transaction_index in range(activation_tx, last_transaction + 1):
            replica_row = replicas.get((transaction_index, target))
            if replica_row is None:
                continue
            if replica_row["fault_event_id"] != fault_id:
                _add(report, "fault-replica-episode", f"{fault_id} must remain on target {target} rows throughout its active episode", file="replica_records.csv")
            current_command = tuple(
                replica_row[field]
                for field in (
                    "commanded_fault_type",
                    "commanded_fault_enabled",
                    "commanded_data_xor_mask",
                    "commanded_sequence_xor_mask",
                    "commanded_delay_cycles",
                )
            )
            if current_command != command:
                _add(report, "fault-command-continuity", f"{fault_id} target command changes without an intervening normal-profile restoration", file="replica_records.csv")
        if terminal_type is None:
            run_end_ids = {row["fault_event_id"] for row in event_rows if row["event_type"] == "RUN_END"}
            if fault_id not in run_end_ids:
                _add(report, "fault-censored-run-end", f"active episode {fault_id} must remain associated with RUN_END", file=filename)
        episodes[fault_id] = (target, activation_tx, terminal_tx, terminal_type, logical_type)

    for (transaction_index, lane), replica_row in replicas.items():
        fault_id = replica_row["fault_event_id"]
        if fault_id == "NA":
            if _logical_fault_type(replica_row) != "NONE":
                _add(report, "fault-row-unassociated", f"non-normal command for {lane} transaction {transaction_index} has no fault_event_id", file="replica_records.csv")
            continue
        if fault_id not in episodes:
            _add(report, "replica-unknown-fault", f"replica row references unknown {fault_id}", file="replica_records.csv")
            continue
        if episodes[fault_id][0] != lane:
            _add(report, "replica-fault-target", f"{fault_id} is attached to the wrong replica row", file="replica_records.csv")
    return episodes


def _parse_positive_index(value: str) -> int | None:
    if value == "NA" or not value.isascii() or not value.isdecimal():
        return None
    parsed = int(value)
    return parsed if parsed > 0 else None


def _parse_nonnegative_index(value: str) -> int | None:
    if value == "NA" or not value.isascii() or not value.isdecimal():
        return None
    return int(value)


def _validate_event_transaction_links(
    report: ValidationReport,
    events_by_transaction: dict[int, list[dict[str, str]]],
    transactions: dict[int, dict[str, str]],
    replicas: dict[tuple[int, str], dict[str, str]],
    context: _RunContext,
) -> None:
    for transaction_index, transaction in transactions.items():
        linked = events_by_transaction.get(transaction_index, [])
        unique = lambda event_type: {
            event["observation_id"] for event in linked if event["event_type"] == event_type
        }
        requests = [event for event in linked if event["event_type"] == "REQUEST_ACCEPT"]
        if len(requests) != 1:
            _add(report, "request-accept-count", f"transaction {transaction_index} requires exactly one REQUEST_ACCEPT", file="events.csv")
        elif requests[0]["cycle_index"] != transaction["accepted_cycle"]:
            _add(report, "request-accept-cycle", f"transaction {transaction_index} REQUEST_ACCEPT cycle disagrees with accepted_cycle", file="events.csv")

        for event_type, expected in (
            ("RESPONSE_PRODUCTION", transaction["response_produced"] == "1"),
            ("RESPONSE_HANDSHAKE", transaction["response_handshake"] == "1"),
            ("RESET_ABORT", transaction["reset_aborted"] == "1"),
        ):
            actual = unique(event_type)
            if len(actual) != int(expected):
                _add(report, "transaction-event-count", f"transaction {transaction_index} expects {int(expected)} underlying {event_type} observations, found {len(actual)}", file="events.csv")
        if transaction["diagnostic_event"] in {"0", "1"}:
            actual = unique("DIAGNOSTIC_EVENT")
            if len(actual) != int(transaction["diagnostic_event"] == "1"):
                _add(report, "diagnostic-event-count", f"transaction {transaction_index} DIAGNOSTIC_EVENT disagrees with diagnostic_event", file="events.csv")
        if transaction["outlier_id_valid"] in {"0", "1"}:
            actual = unique("OUTLIER_REPORTED")
            if len(actual) != int(transaction["outlier_id_valid"] == "1"):
                _add(report, "outlier-event-count", f"transaction {transaction_index} OUTLIER_REPORTED disagrees with outlier_id_valid", file="events.csv")

        production_cycle = transaction["response_production_cycle"]
        handshake_cycle = transaction["response_handshake_cycle"]
        for event in linked:
            expected_cycle = {
                "RESPONSE_PRODUCTION": production_cycle,
                "RESPONSE_HANDSHAKE": handshake_cycle,
                "RESET_ABORT": transaction["reset_abort_cycle"],
            }.get(event["event_type"])
            if expected_cycle is not None and expected_cycle != "NA" and event["cycle_index"] != expected_cycle:
                _add(report, "transaction-event-cycle", f"{event['event_type']} cycle disagrees with transaction record", file="events.csv")
            if event["event_type"] in {"RESPONSE_PRODUCTION", "RESPONSE_HANDSHAKE", "DIAGNOSTIC_EVENT", "OUTLIER_REPORTED"}:
                if event["response_sequence_id"] != transaction["response_sequence_id"]:
                    _add(report, "transaction-event-sequence", f"{event['event_type']} sequence disagrees with transaction record", file="events.csv")
            if event["event_type"] == "OUTLIER_REPORTED" and event["reported_outlier_id"] != transaction["outlier_id"]:
                _add(report, "transaction-event-outlier", "OUTLIER_REPORTED ID disagrees with transaction record", file="events.csv")

        profile = context.config.profile_id
        for lane in (("R0",) if profile == "B0" else ("A", "B", "C", "D") if profile == "B3" else ("A", "B", "C")):
            replica = replicas.get((transaction_index, lane))
            if replica is None:
                continue
            assertion = replica["adapted_valid_assert_cycle"]
            matches = [
                event
                for event in linked
                if event["event_type"] == "ADAPTED_VALID_ASSERT" and event["replica_id"] == lane
            ]
            expected_count = int(assertion != "NA")
            if len({event["observation_id"] for event in matches}) != expected_count:
                _add(report, "adapted-valid-event-count", f"transaction {transaction_index} lane {lane} adapted-valid observation count disagrees with replica record", file="events.csv")
            for event in matches:
                if event["cycle_index"] != assertion or event["fault_event_id"] != replica["fault_event_id"]:
                    _add(report, "adapted-valid-event-link", f"transaction {transaction_index} lane {lane} adapted-valid event disagrees with replica record", file="events.csv")

        for event_type in ("RESPONSE_PRODUCTION", "RESPONSE_HANDSHAKE", "DIAGNOSTIC_EVENT", "OUTLIER_REPORTED", "RESET_ABORT"):
            observations: dict[str, set[str]] = defaultdict(set)
            for event in linked:
                if event["event_type"] == event_type:
                    observations[event["observation_id"]].add(event["fault_event_id"])
            expected_fault_ids = {
                row["fault_event_id"]
                for (tx_index, _), row in replicas.items()
                if tx_index == transaction_index and row["fault_event_id"] != "NA"
            }
            for observation_id, actual_fault_ids in observations.items():
                actual_fault_ids.discard("NA")
                if actual_fault_ids != expected_fault_ids:
                    _add(report, "event-fault-associations", f"{event_type} observation {observation_id} does not associate all and only active transaction fault IDs", file="events.csv")


def _validate_state_snapshots(
    report: ValidationReport,
    event_rows: list[dict[str, str]],
    transactions: dict[int, dict[str, str]],
    context: _RunContext,
) -> None:
    if context.config.profile_id not in {"B2", "B3"}:
        return
    transition_events = [
        row
        for row in event_rows
        if row["event_type"] in {"MODE_TRANSITION", "ISOLATION_TRANSITION", "PROMOTION_TRANSITION"}
    ]
    transitions_by_transaction: dict[int, list[dict[str, str]]] = defaultdict(list)
    for event in transition_events:
        if event["transaction_index"] == "NA":
            continue
        transaction_index = _parse_positive_index(event["transaction_index"])
        if transaction_index is None or transaction_index not in transactions:
            continue
        transaction = transactions[transaction_index]
        if transaction["transaction_close_cycle"] == "NA" or event["cycle_index"] != transaction["transaction_close_cycle"]:
            continue
        for before_key, after_key, event_before, event_after in STATE_TRANSACTION_FIELDS:
            expected_before = transaction[before_key]
            expected_after = transaction[after_key]
            if event[event_before] != expected_before or event[event_after] != expected_after:
                _add(report, "state-snapshot-mismatch", f"{event['event_type']} does not match transaction {transaction_index} pre/post snapshots", file="events.csv")
        transitions_by_transaction[transaction_index].append(event)

    for transaction_index, transaction in transactions.items():
        close_cycle = transaction["transaction_close_cycle"]
        if close_cycle == "NA":
            continue
        changed = any(
            transaction[before] != transaction[after]
            for before, after, _, _ in STATE_TRANSACTION_FIELDS
        )
        if changed and not transitions_by_transaction.get(transaction_index):
            _add(report, "missing-state-transition", f"transaction {transaction_index} snapshots change without a matching state-transition event", file="events.csv")


def _validate_reset_links(
    report: ValidationReport,
    event_rows: list[dict[str, str]],
    transactions: dict[int, dict[str, str]],
) -> None:
    filename = "events.csv"
    active_reset: bool | None = None
    last_assertion: dict[str, str] | None = None
    for row_number, event in enumerate(event_rows, start=2):
        if event["event_type"] == "RESET_ASSERTED":
            reset_cycle = _parse_nonnegative_index(event["cycle_index"])
            pending = []
            if reset_cycle is not None:
                for transaction_index, transaction in transactions.items():
                    accepted_cycle = _parse_nonnegative_index(transaction["accepted_cycle"])
                    handshake_cycle = _parse_nonnegative_index(transaction["response_handshake_cycle"])
                    abort_cycle = _parse_nonnegative_index(transaction["reset_abort_cycle"])
                    if (
                        accepted_cycle is not None
                        and accepted_cycle <= reset_cycle
                        and transaction["response_handshake"] == "0"
                        and (abort_cycle is None or abort_cycle >= reset_cycle)
                        and (handshake_cycle is None or handshake_cycle > reset_cycle)
                    ):
                        pending.append((accepted_cycle, transaction_index))
            expected_transaction = max(pending)[1] if pending else None
            actual_transaction = _parse_positive_index(event["transaction_index"])
            if expected_transaction is None and event["transaction_index"] != "NA":
                _add(report, "reset-assertion-transaction", "RESET_ASSERTED has a transaction association but no request is outstanding", file=filename, row=row_number)
            elif expected_transaction is not None and actual_transaction != expected_transaction:
                _add(report, "reset-assertion-transaction", f"RESET_ASSERTED must reference outstanding transaction {expected_transaction}", file=filename, row=row_number)
            if active_reset is True:
                _add(report, "reset-transition-order", "RESET_ASSERTED observed while reset was already asserted", file=filename, row=row_number)
            active_reset = True
            last_assertion = event
        elif event["event_type"] == "RESET_DEASSERTED":
            if active_reset is False:
                _add(report, "reset-transition-order", "RESET_DEASSERTED observed without a preceding RESET_ASSERTED", file=filename, row=row_number)
            active_reset = False
        elif event["event_type"] == "RESET_ABORT":
            transaction_index = _parse_positive_index(event["transaction_index"])
            if transaction_index is None or transaction_index not in transactions:
                continue
            transaction = transactions[transaction_index]
            if transaction["reset_aborted"] != "1" or transaction["reset_abort_cycle"] != event["cycle_index"]:
                _add(report, "reset-abort-transaction", "RESET_ABORT does not match an aborted transaction and reset_abort_cycle", file=filename, row=row_number)
            if active_reset is not True:
                _add(report, "reset-abort-without-assertion", "RESET_ABORT is not preceded by an active reset assertion", file=filename, row=row_number)
            if last_assertion is not None and last_assertion["cycle_index"] > event["cycle_index"]:
                _add(report, "reset-assertion-cycle", "RESET_ASSERTED occurs after RESET_ABORT", file=filename, row=row_number)
            if last_assertion is not None and last_assertion["cycle_index"] == event["cycle_index"]:
                _add(report, "reset-assertion-cycle", "RESET_ABORT must be sampled on a rising edge after the reset assertion transition", file=filename, row=row_number)
            expected_detail = (
                "RESET_BEFORE_PRODUCTION"
                if transaction["transaction_terminal_status"] == "RESET_ABORTED_BEFORE_PRODUCTION"
                else "RESET_AFTER_PRODUCTION"
            )
            if event["detail_code"] != expected_detail:
                _add(report, "reset-abort-detail", f"RESET_ABORT detail_code must be {expected_detail}", file=filename, row=row_number)
    expected_aborts = {
        index for index, row in transactions.items() if row["reset_aborted"] == "1"
    }
    actual_aborts = {
        _parse_positive_index(row["transaction_index"])
        for row in event_rows
        if row["event_type"] == "RESET_ABORT"
    }
    if actual_aborts != expected_aborts:
        _add(report, "reset-abort-set", "RESET_ABORT event transactions do not exactly match reset-aborted transaction rows", file=filename)


def validate_run(run_directory: Path) -> ValidationReport:
    """Validate metadata and CSV integrity without changing run evidence."""

    run_directory = Path(run_directory).resolve()
    report = ValidationReport(run_directory=run_directory)
    context = _validate_metadata(report, run_directory)
    if context is None:
        return report

    csv_rows = {
        filename: _read_csv(report, run_directory, filename)
        for filename in EXPECTED_CSV_FILES
    }
    transactions = _validate_transactions(report, csv_rows["transactions.csv"], context)
    replicas = _validate_replicas(report, csv_rows["replica_records.csv"], transactions, context)
    events_by_transaction = _validate_events(report, csv_rows["events.csv"], transactions, context)
    if "output_row_counts" in context.metadata:
        expected_counts = {
            filename: report.row_counts.get(filename)
            for filename in EXPECTED_CSV_FILES
        }
        recorded_counts = context.metadata["output_row_counts"]
        counts_valid = (
            isinstance(recorded_counts, dict)
            and set(recorded_counts) == set(EXPECTED_CSV_FILES)
            and all(
                type(recorded_counts.get(filename)) is int
                and recorded_counts[filename] == expected_counts[filename]
                for filename in EXPECTED_CSV_FILES
            )
        )
        if not counts_valid:
            _add(
                report,
                "metadata-row-counts",
                "output_row_counts do not match the CSV evidence",
                file="run_metadata.json",
            )
    event_rows = csv_rows["events.csv"]
    _validate_fault_lifecycles(report, event_rows, transactions, replicas)
    _validate_event_transaction_links(report, events_by_transaction, transactions, replicas, context)
    _validate_state_snapshots(report, event_rows, transactions, context)
    _validate_reset_links(report, event_rows, transactions)
    return report
