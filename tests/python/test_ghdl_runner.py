from __future__ import annotations

from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from typing import Any

from verification.scripts.ghdl_runner import (
    CampaignRunError,
    EXPECTED_CSV_FILES,
    SOURCE_CLOSURES,
    run_campaign,
)
from verification.scripts.run_campaign import main as run_campaign_cli


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
B2_CONFIG = b"""\
schema_version: 1
profile_id: B2
scenario_id: B2_RUNNER_TEST
cal_offset: 16
parameters:
  w: 2
  m: 2
"""


class FakeProcessRunner:
    def __init__(
        self,
        *,
        failure_stage: str | None = None,
        write_csv: bool = True,
        partial_output_on_failure: bool = False,
        missing_executable: bool = False,
    ) -> None:
        self.failure_stage = failure_stage
        self.write_csv = write_csv
        self.partial_output_on_failure = partial_output_on_failure
        self.missing_executable = missing_executable
        self.calls: list[tuple[list[str], dict[str, Any]]] = []

    def __call__(
        self, command: list[str], **kwargs: Any
    ) -> subprocess.CompletedProcess[str]:
        self.calls.append((command, kwargs))
        if kwargs.get("shell") is not False:
            raise AssertionError("subprocess execution must disable the shell")
        if not kwargs.get("capture_output") or not kwargs.get("text"):
            raise AssertionError("runner must capture decoded subprocess output")

        if command[0] == "git":
            if command[1] == "rev-parse":
                return subprocess.CompletedProcess(command, 0, "test-commit\n", "")
            return subprocess.CompletedProcess(command, 0, "", "")

        if self.missing_executable and command[0] == "ghdl":
            raise FileNotFoundError("ghdl executable not found")
        if command[0] != "ghdl":
            raise AssertionError(f"unexpected executable: {command[0]}")

        if command[1] == "--version":
            return subprocess.CompletedProcess(command, 0, "GHDL 4.1.0\n", "")

        stage = {"-a": "analysis", "-e": "elaboration", "-r": "simulation"}[
            command[1]
        ]
        if stage == "simulation" and (
            self.failure_stage != "simulation" or self.partial_output_on_failure
        ):
            output_argument = next(
                arg for arg in command if arg.startswith("-gOUTPUT_DIRECTORY=")
            )
            output_directory = Path(output_argument.split("=", 1)[1])
            if self.write_csv:
                for filename in EXPECTED_CSV_FILES:
                    (output_directory / filename).write_text(
                        "mock evidence\n",
                        encoding="utf-8",
                    )
            elif self.partial_output_on_failure:
                (output_directory / "transactions.csv").write_text(
                    "partial evidence\n",
                    encoding="utf-8",
                )

        if stage == self.failure_stage:
            failure_text = (
                "tb.vhd:1:1:@1ns:(assertion failure): directed failure\n"
                if stage == "simulation"
                else f"{stage} failed\n"
            )
            return subprocess.CompletedProcess(command, 1, "", failure_text)
        return subprocess.CompletedProcess(command, 0, f"{stage} passed\n", "")


class GhdlRunnerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.results_root = Path(self.temporary_directory.name) / "phase42"
        self.config_path = Path(self.temporary_directory.name) / "campaign.yaml"
        self.config_path.write_bytes(B2_CONFIG)

    def run_with_fake(
        self,
        fake: FakeProcessRunner,
        run_id: str,
    ):
        return run_campaign(
            self.config_path,
            repository_root=REPOSITORY_ROOT,
            results_root=self.results_root,
            run_id=run_id,
            process_runner=fake,
        )

    def test_missing_ghdl_executable_is_configuration_failure(self) -> None:
        fake = FakeProcessRunner(missing_executable=True)
        result = self.run_with_fake(fake, "missing-ghdl")

        self.assertEqual(result.status, "CONFIGURATION_FAILED")
        self.assertTrue((result.run_directory / "run_metadata.json").is_file())
        self.assertTrue((result.run_directory / "campaign.yaml").is_file())
        self.assertIn("ghdl executable not found", (result.run_directory / "ghdl.log").read_text())

    def test_analysis_elaboration_and_simulation_failures_are_distinct(self) -> None:
        for stage, expected_status in (
            ("analysis", "ANALYSIS_FAILED"),
            ("elaboration", "ELABORATION_FAILED"),
            ("simulation", "SIMULATION_FAILED"),
        ):
            with self.subTest(stage=stage):
                fake = FakeProcessRunner(
                    failure_stage=stage,
                    partial_output_on_failure=stage == "simulation",
                )
                result = self.run_with_fake(fake, f"fails-{stage}")
                metadata = json.loads(
                    (result.run_directory / "run_metadata.json").read_text()
                )
                self.assertEqual(result.status, expected_status)
                self.assertEqual(metadata["status"], expected_status)
                self.assertTrue((result.run_directory / "ghdl.log").is_file())
                self.assertTrue((result.run_directory / "campaign.yaml").is_file())
                if stage == "simulation":
                    self.assertTrue((result.run_directory / "transactions.csv").is_file())
                    self.assertEqual(metadata["run_exit_status"], 1)
                    self.assertEqual(metadata["assertion_failure_count"], 1)

    def test_successful_simulation_requires_all_three_csv_files(self) -> None:
        fake = FakeProcessRunner(write_csv=True)
        result = self.run_with_fake(fake, "success")

        self.assertEqual(result.status, "SUCCEEDED")
        self.assertTrue(all((result.run_directory / name).is_file()
                            for name in EXPECTED_CSV_FILES))
        metadata = json.loads(
            (result.run_directory / "run_metadata.json").read_text()
        )
        self.assertTrue(metadata["git_worktree_clean"])
        self.assertEqual(metadata["git_commit"], "test-commit")
        self.assertEqual(metadata["simulator_version"], "GHDL 4.1.0")
        self.assertEqual(metadata["run_exit_status"], 0)
        self.assertEqual(metadata["profile_id"], "B2")
        self.assertEqual(metadata["top_entity"], "tb_b2_diagnosis_isolation")
        self.assertEqual(
            metadata["vhdl_generics"]["OUTPUT_DIRECTORY"],
            str(result.run_directory.resolve()),
        )
        self.assertEqual(
            metadata["campaign_config_sha256"],
            hashlib.sha256(B2_CONFIG).hexdigest(),
        )
        self.assertEqual(
            (result.run_directory / "campaign.yaml").read_bytes(),
            B2_CONFIG,
        )
        self.assertTrue((result.run_directory / "ghdl_work").is_dir())
        self.assertEqual(metadata["assertion_failure_count"], 0)
        self.assertFalse(metadata["sensitivity_only"])
        self.assertEqual(metadata["output_row_counts"], {
            "transactions.csv": 0,
            "replica_records.csv": 0,
            "events.csv": 0,
        })
        self.assertEqual(len(metadata["compile_command"]), 13)
        top_index = metadata["run_command"].index("tb_b2_diagnosis_isolation")
        self.assertEqual(
            metadata["run_command"][top_index + 1],
            "--assert-level=error",
        )
        self.assertFalse(
            any(argument.startswith("-gSENSITIVITY_ONLY=") for argument in metadata["run_command"])
        )
        self.assertTrue(all(kwargs["shell"] is False for _, kwargs in fake.calls))

    def test_sensitivity_mode_adds_generic_and_records_parameters(self) -> None:
        self.config_path.write_text(
            "schema_version: 1\n"
            "profile_id: B3\n"
            "scenario_id: B3_SENSITIVITY\n"
            "cal_offset: 16\n"
            "sensitivity_only: true\n"
            "parameters:\n"
            "  lane_response_timeout_cycles: 2\n"
            "  mismatch_persistence: 2\n"
            "  standby_qualify_samples: 1\n",
            encoding="utf-8",
        )
        result = self.run_with_fake(FakeProcessRunner(), "sensitivity-b3-q1")
        metadata = json.loads(
            (result.run_directory / "run_metadata.json").read_text()
        )

        self.assertEqual(result.status, "SUCCEEDED")
        self.assertTrue(metadata["sensitivity_only"])
        self.assertEqual(
            {name: metadata[name] for name in ("W", "M", "Q", "CAL_OFFSET")},
            {"W": 2, "M": 2, "Q": 1, "CAL_OFFSET": 16},
        )
        self.assertIn("-gSENSITIVITY_ONLY=true", metadata["run_command"])
        self.assertEqual(
            metadata["vhdl_generics"]["SENSITIVITY_ONLY"],
            "true",
        )
        self.assertEqual(metadata["campaign_config"]["sensitivity_only"], True)

    def test_matrix_entry_selects_its_fixed_run_id_and_config(self) -> None:
        matrix_path = REPOSITORY_ROOT / "configs/phase43-sensitivity-matrix.yaml"
        cases = (
            ("B1-W1", "phase43-b1-w1", "tb_b1_static_tmr", "-gW=1"),
            (
                "B2-W2-M1",
                "phase43-b2-w2-m1-r2",
                "tb_b2_diagnosis_isolation",
                "-gM=1",
            ),
            ("B3-W2-M2-Q1", "phase43-b3-w2-m2-q1", "tb_avft_core", "-gSTANDBY_QUALIFY_SAMPLES=1"),
        )
        for entry_id, expected_run_id, top_entity, parameter in cases:
            with self.subTest(entry_id=entry_id):
                result = run_campaign(
                    matrix_path,
                    repository_root=REPOSITORY_ROOT,
                    results_root=self.results_root,
                    matrix_entry=entry_id,
                    process_runner=FakeProcessRunner(),
                )
                metadata = json.loads(
                    (result.run_directory / "run_metadata.json").read_text()
                )
                self.assertEqual(result.run_id, expected_run_id)
                self.assertEqual(metadata["campaign_matrix_entry"], entry_id)
                self.assertTrue(metadata["sensitivity_only"])
                self.assertEqual(metadata["top_entity"], top_entity)
                self.assertIn(parameter, metadata["run_command"])
                self.assertIn("-gSENSITIVITY_ONLY=true", metadata["run_command"])

    def test_builds_profile_specific_generics_for_all_harnesses(self) -> None:
        cases = {
            "B0": (
                "schema_version: 1\nprofile_id: B0\nscenario_id: B0_TEST\n"
                "cal_offset: 16\nparameters: {}\n",
                ("-gCAL_OFFSET=16",),
            ),
            "B1": (
                "schema_version: 1\nprofile_id: B1\nscenario_id: B1_TEST\n"
                "cal_offset: 16\nparameters: {w: 3}\n",
                ("-gW=3",),
            ),
            "B2": (
                "schema_version: 1\nprofile_id: B2\nscenario_id: B2_TEST\n"
                "cal_offset: 16\nparameters: {w: 2, m: 3}\n",
                ("-gW=2", "-gM=3"),
            ),
            "B3": (
                "schema_version: 1\nprofile_id: B3\nscenario_id: B3_TEST\n"
                "cal_offset: 16\nparameters: "
                "{lane_response_timeout_cycles: 2, mismatch_persistence: 3, "
                "standby_qualify_samples: 4}\n",
                (
                    "-gLANE_RESPONSE_TIMEOUT_CYCLES=2",
                    "-gMISMATCH_PERSISTENCE=3",
                    "-gSTANDBY_QUALIFY_SAMPLES=4",
                    "-gPROFILE_ID=B3",
                ),
            ),
        }

        for profile_id, (document, expected_arguments) in cases.items():
            with self.subTest(profile_id=profile_id):
                self.config_path.write_text(document, encoding="utf-8")
                fake = FakeProcessRunner(write_csv=True)
                result = self.run_with_fake(fake, f"generics-{profile_id.lower()}")
                self.assertEqual(result.status, "SUCCEEDED")
                metadata = json.loads(
                    (result.run_directory / "run_metadata.json").read_text()
                )
                for expected in expected_arguments:
                    self.assertIn(expected, metadata["run_command"])
                self.assertEqual(metadata["profile_id"], profile_id)

    def test_successful_simulator_exit_with_missing_csv_is_evidence_failure(self) -> None:
        result = self.run_with_fake(FakeProcessRunner(write_csv=False), "missing-csv")
        metadata = json.loads(
            (result.run_directory / "run_metadata.json").read_text()
        )

        self.assertEqual(result.status, "EVIDENCE_FAILED")
        self.assertEqual(metadata["run_exit_status"], 0)
        self.assertEqual(metadata["missing_csv_files"], list(EXPECTED_CSV_FILES))

    def test_configuration_failure_retains_yaml_and_metadata(self) -> None:
        self.config_path.write_text(
            B2_CONFIG.decode("utf-8").replace("profile_id: B2", "profile_id: B9"),
            encoding="utf-8",
        )
        result = self.run_with_fake(FakeProcessRunner(), "invalid-config")

        self.assertEqual(result.status, "CONFIGURATION_FAILED")
        self.assertTrue((result.run_directory / "campaign.yaml").is_file())
        metadata = json.loads(
            (result.run_directory / "run_metadata.json").read_text()
        )
        self.assertEqual(metadata["stages"]["configuration"]["status"], "FAILED")

    def test_existing_run_directory_is_never_overwritten(self) -> None:
        existing = self.results_root / "existing-run"
        existing.mkdir(parents=True)
        sentinel = existing / "keep.txt"
        sentinel.write_text("keep", encoding="utf-8")

        with self.assertRaisesRegex(CampaignRunError, "refusing to overwrite"):
            self.run_with_fake(FakeProcessRunner(), "existing-run")
        self.assertEqual(sentinel.read_text(encoding="utf-8"), "keep")

    def test_invalid_run_id_is_rejected_before_directory_creation(self) -> None:
        with self.assertRaisesRegex(CampaignRunError, "run_id"):
            self.run_with_fake(FakeProcessRunner(), "../unsafe")
        self.assertFalse((self.results_root / ".." / "unsafe").exists())


class RunCampaignCliTests(unittest.TestCase):
    def invoke_cli(self, arguments: list[str]):
        result = SimpleNamespace(
            run_id="cli-test",
            status="SUCCEEDED",
            run_directory=Path("/tmp/cli-test"),
            exit_code=0,
        )
        with patch(
            "verification.scripts.run_campaign.run_campaign",
            return_value=result,
        ) as mocked_run_campaign:
            with redirect_stdout(io.StringIO()):
                exit_code = run_campaign_cli(arguments)
        return exit_code, mocked_run_campaign

    def test_omitted_results_root_preserves_runner_default(self) -> None:
        exit_code, mocked = self.invoke_cli(
            ["--config", "configs/phase42-example.yaml"]
        )

        self.assertEqual(exit_code, 0)
        self.assertIsNone(mocked.call_args.kwargs["results_root"])

    def test_relative_results_root_is_resolved_from_repository_root(self) -> None:
        exit_code, mocked = self.invoke_cli(
            [
                "--config",
                "configs/phase43-sensitivity-matrix.yaml",
                "--matrix-entry",
                "B2-W2-M3",
                "--results-root",
                "verification/results/phase43",
            ]
        )

        self.assertEqual(exit_code, 0)
        self.assertEqual(
            mocked.call_args.kwargs["results_root"],
            REPOSITORY_ROOT / "verification/results/phase43",
        )

    def test_absolute_results_root_is_forwarded_unchanged(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            absolute_path = Path(temporary_directory)
            exit_code, mocked = self.invoke_cli(
                [
                    "--config",
                    "configs/phase42-example.yaml",
                    "--results-root",
                    str(absolute_path),
                ]
            )

        self.assertEqual(exit_code, 0)
        self.assertEqual(mocked.call_args.kwargs["results_root"], absolute_path)

    def test_runner_uses_existing_default_results_root(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            repository_root = Path(temporary_directory) / "repository"
            for source in SOURCE_CLOSURES["B2"]:
                source_path = repository_root / source
                source_path.parent.mkdir(parents=True, exist_ok=True)
                source_path.write_text("", encoding="utf-8")
            config_path = Path(temporary_directory) / "campaign.yaml"
            config_path.write_bytes(B2_CONFIG)

            result = run_campaign(
                config_path,
                repository_root=repository_root,
                run_id="default-output-root",
                process_runner=FakeProcessRunner(),
            )

        self.assertEqual(result.status, "SUCCEEDED")
        self.assertEqual(
            result.run_directory,
            repository_root / "verification/results/phase42/default-output-root",
        )


if __name__ == "__main__":
    unittest.main()
