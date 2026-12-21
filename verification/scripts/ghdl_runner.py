"""GHDL command construction, run provenance, and staged execution."""

from __future__ import annotations

import csv
from dataclasses import dataclass
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from typing import Any, Callable
import uuid

from .campaign_config import (
    CampaignConfig,
    CampaignConfigError,
    parse_campaign_config,
    parse_sensitivity_matrix,
    validate_run_identifier,
)


SOURCE_CLOSURES = {
    "B0": (
        "rtl/common/avft_types_pkg.vhd",
        "rtl/channels/processing_replica.vhd",
        "testbench/integration/tb_record_fault_adapter.vhd",
        "testbench/integration/tb_b0_single_replica.vhd",
    ),
    "B1": (
        "rtl/common/avft_types_pkg.vhd",
        "rtl/channels/processing_replica.vhd",
        "rtl/top/transaction_controller.vhd",
        "rtl/voting/consensus_unit.vhd",
        "testbench/integration/tb_record_fault_adapter.vhd",
        "testbench/integration/tb_b1_static_tmr.vhd",
    ),
    "B2": (
        "rtl/common/avft_types_pkg.vhd",
        "rtl/channels/processing_replica.vhd",
        "rtl/top/transaction_controller.vhd",
        "rtl/voting/active_set_voter.vhd",
        "rtl/monitoring/mismatch_monitor.vhd",
        "rtl/management/management_unit.vhd",
        "rtl/top/response_supervisor.vhd",
        "testbench/integration/tb_record_fault_adapter.vhd",
        "testbench/integration/tb_b2_diagnosis_isolation.vhd",
    ),
    "B3": (
        "rtl/common/avft_types_pkg.vhd",
        "rtl/channels/processing_replica.vhd",
        "rtl/top/transaction_controller.vhd",
        "rtl/voting/active_set_voter.vhd",
        "rtl/monitoring/mismatch_monitor.vhd",
        "rtl/management/management_unit.vhd",
        "rtl/recovery/standby_qualifier.vhd",
        "rtl/top/response_supervisor.vhd",
        "rtl/top/avft_core.vhd",
        "testbench/integration/tb_record_fault_adapter.vhd",
        "testbench/integration/tb_avft_core.vhd",
    ),
}

EXPECTED_CSV_FILES = (
    "transactions.csv",
    "replica_records.csv",
    "events.csv",
)
_ASSERTION_FAILURE_RE = re.compile(
    r"\(assertion (?:error|failure)\):",
    re.IGNORECASE,
)

ProcessRunner = Callable[..., subprocess.CompletedProcess[str]]


@dataclass(frozen=True)
class RunResult:
    run_id: str
    run_directory: Path
    status: str
    exit_code: int


class CampaignRunError(RuntimeError):
    """Raised when a run cannot be safely initialized."""


def _timestamp() -> str:
    return (
        datetime.now(timezone.utc)
        .isoformat(timespec="seconds")
        .replace("+00:00", "Z")
    )


def _generated_run_id() -> str:
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return f"run-{timestamp}-{uuid.uuid4().hex[:10]}"


def _create_run_directory(
    results_root: Path,
    requested_run_id: str | None,
) -> tuple[str, Path]:
    results_root.mkdir(parents=True, exist_ok=True)
    if requested_run_id is not None:
        try:
            run_id = validate_run_identifier(requested_run_id, "run_id")
        except CampaignConfigError as exc:
            raise CampaignRunError(str(exc)) from exc
        run_directory = results_root / run_id
        try:
            run_directory.mkdir()
        except FileExistsError as exc:
            raise CampaignRunError(
                f"run directory already exists; refusing to overwrite: {run_directory}"
            ) from exc
        return run_id, run_directory

    for _ in range(10):
        run_id = _generated_run_id()
        run_directory = results_root / run_id
        try:
            run_directory.mkdir()
        except FileExistsError:
            continue
        return run_id, run_directory
    raise CampaignRunError("could not allocate a unique run directory after 10 attempts")


def _write_metadata(path: Path, metadata: dict[str, Any]) -> None:
    temporary_path = path.with_name(f".{path.name}.{uuid.uuid4().hex}.tmp")
    try:
        temporary_path.write_text(
            json.dumps(metadata, indent=2, sort_keys=True, allow_nan=False) + "\n",
            encoding="utf-8",
        )
        temporary_path.replace(path)
    except OSError:
        if temporary_path.exists():
            temporary_path.unlink()
        raise


def _append_log(log_path: Path, stage: str, command: list[str], *,
                stdout: str = "", stderr: str = "",
                launch_error: str | None = None) -> None:
    with log_path.open("a", encoding="utf-8") as log_file:
        log_file.write(f"\n===== {stage} =====\n")
        log_file.write(f"argv: {json.dumps(command, ensure_ascii=True)}\n")
        if launch_error is not None:
            log_file.write(f"launch_error: {launch_error}\n")
        if stdout:
            log_file.write("stdout:\n")
            log_file.write(stdout)
            if not stdout.endswith("\n"):
                log_file.write("\n")
        if stderr:
            log_file.write("stderr:\n")
            log_file.write(stderr)
            if not stderr.endswith("\n"):
                log_file.write("\n")


def _invoke(
    command: list[str],
    *,
    cwd: Path,
    process_runner: ProcessRunner,
) -> subprocess.CompletedProcess[str]:
    return process_runner(
        command,
        cwd=str(cwd),
        shell=False,
        check=False,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )


def _assertion_failure_count(output: str) -> int:
    return sum(
        1
        for line in output.splitlines()
        if _ASSERTION_FAILURE_RE.search(line) is not None
    )


def _command_vectors(
    config: CampaignConfig,
    repo_root: Path,
    run_directory: Path,
    executable: str,
) -> dict[str, list[str]]:
    work_directory = run_directory / "ghdl_work"
    common = [
        executable,
        "--std=02",
        f"--workdir={work_directory}",
    ]
    compile_command = [executable, "-a", *common[1:]]
    compile_command.extend(
        str(repo_root / source) for source in SOURCE_CLOSURES[config.profile_id]
    )
    elaboration_command = [
        executable,
        "-e",
        *common[1:],
        config.top_entity,
    ]

    generics: dict[str, str | int] = {
        "CAL_OFFSET": config.cal_offset,
    }
    generics.update(config.vhdl_parameters())
    generics["OUTPUT_DIRECTORY"] = str(run_directory)
    generics["RUN_ID"] = run_directory.name
    if config.profile_id == "B3":
        generics["PROFILE_ID"] = "B3"
    generics["SCENARIO_ID"] = config.scenario_id
    if config.sensitivity_only:
        generics["SENSITIVITY_ONLY"] = "true"

    run_command = [
        executable,
        "-r",
        *common[1:],
        config.top_entity,
        "--assert-level=error",
    ]
    run_command.extend(f"-g{name}={value}" for name, value in generics.items())
    return {
        "compile": compile_command,
        "elaboration": elaboration_command,
        "run": run_command,
    }


def _initial_metadata(
    run_id: str,
    raw_config: bytes,
    config_source: Path,
) -> dict[str, Any]:
    return {
        "schema_version": "1.0",
        "run_id": run_id,
        "profile_id": None,
        "scenario_id": None,
        "git_commit": None,
        "git_worktree_clean": None,
        "simulator_name": "GHDL",
        "simulator_executable": None,
        "simulator_version": None,
        "python_version": sys.version,
        "vhdl_standard": "2002",
        "top_entity": None,
        "compile_command": [],
        "elaboration_command": [],
        "run_command": [],
        "W": None,
        "M": None,
        "Q": None,
        "CAL_OFFSET": None,
        "sensitivity_only": False,
        "campaign_matrix_entry": None,
        "vhdl_generics": {},
        "output_row_counts": {},
        "random_seed": None,
        "start_timestamp": _timestamp(),
        "end_timestamp": None,
        "run_exit_status": None,
        "assertion_failure_count": 0,
        "fatal_warning_count": None,
        "campaign_config_source": str(config_source.resolve()),
        "campaign_config_sha256": hashlib.sha256(raw_config).hexdigest(),
        "campaign_config": None,
        "stages": {},
        "missing_csv_files": [],
        "status": "RUNNING",
        "failure_reason": None,
    }


def run_campaign(
    config_path: Path,
    *,
    repository_root: Path,
    results_root: Path | None = None,
    run_id: str | None = None,
    matrix_entry: str | None = None,
    ghdl_executable: str = "ghdl",
    process_runner: ProcessRunner | None = None,
) -> RunResult:
    """Run one fixed harness suite and retain all run artifacts."""

    config_path = Path(config_path)
    repository_root = Path(repository_root).resolve()
    if results_root is None:
        results_root = repository_root / "verification" / "results" / "phase42"
    results_root = Path(results_root).resolve()
    try:
        raw_config = config_path.read_bytes()
    except OSError as exc:
        raise CampaignRunError(f"cannot read campaign config {config_path}: {exc}") from exc

    config: CampaignConfig | None = None
    config_error: CampaignConfigError | None = None
    if matrix_entry is None:
        try:
            config = parse_campaign_config(raw_config)
        except CampaignConfigError as exc:
            config_error = exc
    else:
        try:
            matrix = parse_sensitivity_matrix(raw_config)
            if matrix_entry not in matrix:
                raise CampaignConfigError(
                    f"unknown sensitivity matrix entry: {matrix_entry}"
                )
            selected_entry = matrix[matrix_entry]
            if run_id is not None and run_id != selected_entry.run_id:
                raise CampaignRunError(
                    "run_id must match the selected sensitivity matrix entry "
                    f"({selected_entry.run_id})"
                )
            run_id = selected_entry.run_id
            config = selected_entry.config
        except CampaignConfigError as exc:
            config_error = exc

    actual_run_id, run_directory = _create_run_directory(results_root, run_id)
    (run_directory / "campaign.yaml").write_bytes(raw_config)
    log_path = run_directory / "ghdl.log"
    log_path.touch()
    metadata_path = run_directory / "run_metadata.json"
    metadata = _initial_metadata(actual_run_id, raw_config, config_path)
    _write_metadata(metadata_path, metadata)

    def finish(status: str, reason: str | None = None) -> RunResult:
        metadata["status"] = status
        metadata["failure_reason"] = reason
        metadata["end_timestamp"] = _timestamp()
        _write_metadata(metadata_path, metadata)
        return RunResult(
            run_id=actual_run_id,
            run_directory=run_directory,
            status=status,
            exit_code=0 if status == "SUCCEEDED" else 1,
        )

    try:
        (run_directory / "ghdl_work").mkdir()
    except OSError as exc:
        reason = f"cannot create isolated GHDL work directory: {exc}"
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    if config_error is not None:
        metadata["stages"]["configuration"] = {
            "status": "FAILED",
            "error": str(config_error),
        }
        return finish("CONFIGURATION_FAILED", str(config_error))
    assert config is not None

    metadata["profile_id"] = config.profile_id
    metadata["scenario_id"] = config.scenario_id
    metadata["top_entity"] = config.top_entity
    metadata.update(config.metadata_parameters())
    metadata["CAL_OFFSET"] = config.cal_offset
    metadata["sensitivity_only"] = config.sensitivity_only
    metadata["campaign_matrix_entry"] = matrix_entry
    metadata["campaign_config"] = config.as_dict()
    metadata["simulator_executable"] = ghdl_executable

    missing_sources = [
        source
        for source in SOURCE_CLOSURES[config.profile_id]
        if not (repository_root / source).is_file()
    ]
    if missing_sources:
        reason = "missing GHDL source files: " + ", ".join(missing_sources)
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    try:
        commands = _command_vectors(
            config,
            repository_root,
            run_directory,
            ghdl_executable,
        )
    except OSError as exc:
        reason = f"cannot create isolated GHDL work directory: {exc}"
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    metadata["compile_command"] = commands["compile"]
    metadata["elaboration_command"] = commands["elaboration"]
    metadata["run_command"] = commands["run"]
    metadata["vhdl_generics"] = {
        name: value
        for name, value in (
            (argument[2:].split("=", 1)[0], argument[2:].split("=", 1)[1])
            for argument in commands["run"]
            if argument.startswith("-g")
        )
    }
    process = process_runner or subprocess.run
    _write_metadata(metadata_path, metadata)

    try:
        commit_result = _invoke(
            ["git", "rev-parse", "HEAD"],
            cwd=repository_root,
            process_runner=process,
        )
        status_result = _invoke(
            ["git", "status", "--porcelain", "--untracked-files=all"],
            cwd=repository_root,
            process_runner=process,
        )
    except OSError as exc:
        reason = f"cannot collect Git provenance: {exc}"
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    if commit_result.returncode != 0 or status_result.returncode != 0:
        reason = (
            "Git provenance command failed "
            f"(rev-parse={commit_result.returncode}, status={status_result.returncode})"
        )
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    metadata["git_commit"] = commit_result.stdout.strip()
    metadata["git_worktree_clean"] = not bool(status_result.stdout.strip())
    if not metadata["git_commit"]:
        reason = "Git returned an empty commit hash"
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    version_command = [ghdl_executable, "--version"]
    try:
        version_result = _invoke(
            version_command,
            cwd=repository_root,
            process_runner=process,
        )
    except OSError as exc:
        _append_log(log_path, "ghdl-version", version_command, launch_error=str(exc))
        reason = f"GHDL executable is unavailable: {exc}"
        metadata["stages"]["configuration"] = {"status": "FAILED", "error": reason}
        return finish("CONFIGURATION_FAILED", reason)

    version_output = (version_result.stdout or "").strip() or (version_result.stderr or "").strip()
    _append_log(
        log_path,
        "ghdl-version",
        version_command,
        stdout=version_result.stdout or "",
        stderr=version_result.stderr or "",
    )
    metadata["stages"]["ghdl_version"] = {
        "status": "SUCCEEDED" if version_result.returncode == 0 else "FAILED",
        "returncode": version_result.returncode,
    }
    if version_result.returncode != 0 or not version_output:
        reason = "GHDL version command failed or returned no version"
        return finish("CONFIGURATION_FAILED", reason)
    metadata["simulator_version"] = version_output
    _write_metadata(metadata_path, metadata)

    for stage_name, status_name in (
        ("compile", "ANALYSIS_FAILED"),
        ("elaboration", "ELABORATION_FAILED"),
        ("run", "SIMULATION_FAILED"),
    ):
        command = commands[stage_name]
        try:
            result = _invoke(command, cwd=repository_root, process_runner=process)
        except OSError as exc:
            _append_log(log_path, stage_name, command, launch_error=str(exc))
            reason = f"{stage_name} process could not be launched: {exc}"
            metadata["stages"][stage_name] = {"status": "FAILED", "error": reason}
            return finish(status_name, reason)

        _append_log(
            log_path,
            stage_name,
            command,
            stdout=result.stdout or "",
            stderr=result.stderr or "",
        )
        metadata["assertion_failure_count"] += _assertion_failure_count(
            result.stdout or ""
        )
        metadata["assertion_failure_count"] += _assertion_failure_count(
            result.stderr or ""
        )
        stage_status = "SUCCEEDED" if result.returncode == 0 else "FAILED"
        metadata["stages"][stage_name] = {
            "status": stage_status,
            "returncode": result.returncode,
        }
        if stage_name == "run":
            metadata["run_exit_status"] = result.returncode
        _write_metadata(metadata_path, metadata)

        if result.returncode != 0:
            reason = f"{stage_name} exited with status {result.returncode}"
            return finish(status_name, reason)

    missing_csv_files = [
        filename
        for filename in EXPECTED_CSV_FILES
        if not (run_directory / filename).is_file()
    ]
    metadata["missing_csv_files"] = missing_csv_files
    if missing_csv_files:
        reason = (
            "simulation succeeded but expected CSV output is missing: "
            + ", ".join(missing_csv_files)
        )
        metadata["stages"]["csv_presence"] = {"status": "FAILED"}
        return finish("EVIDENCE_FAILED", reason)

    metadata["stages"]["csv_presence"] = {"status": "SUCCEEDED"}
    try:
        row_counts: dict[str, int] = {}
        for filename in EXPECTED_CSV_FILES:
            with (run_directory / filename).open(
                encoding="utf-8", newline=""
            ) as csv_file:
                rows = csv.reader(csv_file)
                next(rows, None)
                row_counts[filename] = sum(1 for _ in rows)
    except (OSError, UnicodeDecodeError, csv.Error) as exc:
        reason = f"cannot count rows in simulator CSV output: {exc}"
        metadata["stages"]["csv_row_counts"] = {
            "status": "FAILED",
            "error": reason,
        }
        return finish("EVIDENCE_FAILED", reason)

    metadata["output_row_counts"] = row_counts
    metadata["stages"]["csv_row_counts"] = {
        "status": "SUCCEEDED",
        "returncode": 0,
    }
    return finish("SUCCEEDED")
