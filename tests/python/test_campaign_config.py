from __future__ import annotations

from pathlib import Path
import unittest

from verification.scripts.campaign_config import (
    CampaignConfigError,
    parse_campaign_config,
    parse_sensitivity_matrix,
)


def yaml_config(
    profile_id: str,
    parameters: str,
    *,
    scenario_id: str = "DIRECTED_TEST",
    cal_offset: int = 16,
    extra_fields: str = "",
) -> str:
    return (
        "schema_version: 1\n"
        f"profile_id: {profile_id}\n"
        f"scenario_id: {scenario_id}\n"
        f"cal_offset: {cal_offset}\n"
        f"parameters: {parameters}\n"
        f"{extra_fields}"
    )


class CampaignConfigTests(unittest.TestCase):
    def test_valid_configuration_for_each_profile(self) -> None:
        cases = {
            "B0": "{}",
            "B1": "{w: 3}",
            "B2": "{w: 2, m: 3}",
            "B3": (
                "{lane_response_timeout_cycles: 3, "
                "mismatch_persistence: 2, standby_qualify_samples: 3}"
            ),
        }

        for profile_id, parameters in cases.items():
            with self.subTest(profile_id=profile_id):
                config = parse_campaign_config(yaml_config(profile_id, parameters))
                self.assertEqual(config.profile_id, profile_id)
                self.assertTrue(config.top_entity.startswith("tb_"))

    def test_sensitivity_mode_is_opt_in_and_accepts_approved_threshold_one_values(self) -> None:
        baseline = parse_campaign_config(yaml_config("B2", "{w: 2, m: 2}"))
        self.assertFalse(baseline.sensitivity_only)
        self.assertFalse(baseline.sensitivity_only_configured)
        self.assertNotIn("sensitivity_only", baseline.as_dict())

        b2 = parse_campaign_config(
            yaml_config(
                "B2",
                "{w: 2, m: 1}",
                scenario_id="B2_M_SENSITIVITY",
                extra_fields="sensitivity_only: true\n",
            )
        )
        self.assertTrue(b2.sensitivity_only)
        self.assertEqual(b2.parameters["m"], 1)

        b3 = parse_campaign_config(
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 2, mismatch_persistence: 2, "
                "standby_qualify_samples: 1}",
                scenario_id="B3_SENSITIVITY",
                extra_fields="sensitivity_only: true\n",
            )
        )
        self.assertEqual(b3.parameters["standby_qualify_samples"], 1)

    def test_sensitivity_mode_rejects_unsupported_or_malformed_configurations(self) -> None:
        invalid = (
            yaml_config(
                "B2",
                "{w: 1, m: 1}",
                scenario_id="B2_M_SENSITIVITY",
                extra_fields="sensitivity_only: true\n",
            ),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 3, mismatch_persistence: 2, "
                "standby_qualify_samples: 3}",
                scenario_id="B3_SENSITIVITY",
                extra_fields="sensitivity_only: false\n",
            ).replace('sensitivity_only: false', 'sensitivity_only: "true"'),
            yaml_config(
                "B0",
                "{}",
                extra_fields="sensitivity_only: true\n",
            ),
            yaml_config(
                "B2",
                "{w: 2, m: 2}",
                scenario_id="B2_M_SENSITIVITY",
                cal_offset=15,
                extra_fields="sensitivity_only: true\n",
            ),
        )
        for document in invalid:
            with self.subTest(document=document):
                with self.assertRaises(CampaignConfigError):
                    parse_campaign_config(document)

    def test_approved_sensitivity_matrix_has_all_unique_configurations(self) -> None:
        repository_root = Path(__file__).resolve().parents[2]
        entries = parse_sensitivity_matrix(
            (repository_root / "configs/phase43-sensitivity-matrix.yaml").read_bytes()
        )
        self.assertEqual(len(entries), 17)
        self.assertEqual(len({entry.run_id for entry in entries.values()}), 17)
        self.assertTrue(all(entry.config.sensitivity_only for entry in entries.values()))
        self.assertTrue(all(entry.config.cal_offset == 16 for entry in entries.values()))

    def test_included_profile_examples_are_valid(self) -> None:
        repository_root = Path(__file__).resolve().parents[2]
        examples = (
            "configs/phase42-example-b0.yaml",
            "configs/phase42-example-b1.yaml",
            "configs/phase42-example.yaml",
            "configs/phase42-example-b3.yaml",
        )
        for example in examples:
            with self.subTest(example=example):
                config = parse_campaign_config(
                    (repository_root / example).read_bytes()
                )
                self.assertIn(config.profile_id, {"B0", "B1", "B2", "B3"})

    def test_rejects_unknown_profile_and_fields(self) -> None:
        with self.assertRaisesRegex(CampaignConfigError, "profile_id"):
            parse_campaign_config(yaml_config("B4", "{}"))

        with self.assertRaisesRegex(CampaignConfigError, "unknown campaign fields"):
            parse_campaign_config(
                yaml_config("B0", "{}", extra_fields="fault_schedule: []\n")
            )

        with self.assertRaisesRegex(CampaignConfigError, "unknown B1 parameters"):
            parse_campaign_config(yaml_config("B1", "{w: 2, m: 2}"))

    def test_rejects_duplicate_yaml_keys_and_unsafe_identifier(self) -> None:
        with self.assertRaisesRegex(CampaignConfigError, "duplicate key"):
            parse_campaign_config(
                "schema_version: 1\nschema_version: 1\nprofile_id: B0\n"
                "scenario_id: TEST\ncal_offset: 16\nparameters: {}\n"
            )
        with self.assertRaisesRegex(CampaignConfigError, "scenario_id"):
            parse_campaign_config(yaml_config("B0", "{}", scenario_id="../bad"))

    def test_rejects_out_of_range_or_non_integer_generics(self) -> None:
        invalid_documents = (
            yaml_config("B0", "{}", cal_offset=-1),
            yaml_config("B0", "{}", cal_offset=65536),
            yaml_config("B1", "{w: 0}"),
            yaml_config("B1", "{w: 256}"),
            yaml_config("B2", "{w: 2, m: 1}"),
            yaml_config("B2", "{w: 2, m: 256}"),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 256, "
                "mismatch_persistence: 2, standby_qualify_samples: 2}",
            ),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 2, "
                "mismatch_persistence: 501, standby_qualify_samples: 2}",
            ),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 2, "
                "mismatch_persistence: 1, standby_qualify_samples: 2}",
            ),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 2, "
                "mismatch_persistence: 2, standby_qualify_samples: 1}",
            ),
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 2, "
                "mismatch_persistence: 255, standby_qualify_samples: 248}",
            ),
            yaml_config("B1", "{w: true}"),
        )
        for document in invalid_documents:
            with self.subTest(document=document):
                with self.assertRaises(CampaignConfigError):
                    parse_campaign_config(document)

    def test_accepts_b3_capacity_boundary_and_rejects_next_transaction(self) -> None:
        maximum = parse_campaign_config(
            yaml_config(
                "B3",
                "{lane_response_timeout_cycles: 255, "
                "mismatch_persistence: 500, standby_qualify_samples: 2}",
            )
        )
        self.assertEqual(maximum.parameters["mismatch_persistence"], 500)
        self.assertEqual(
            4 * maximum.parameters["mismatch_persistence"]
            + 4 * maximum.parameters["standby_qualify_samples"]
            + 39,
            2047,
        )

        with self.assertRaisesRegex(CampaignConfigError, "2,048-transaction"):
            parse_campaign_config(
                yaml_config(
                    "B3",
                    "{lane_response_timeout_cycles: 255, "
                    "mismatch_persistence: 500, standby_qualify_samples: 3}",
                )
            )


if __name__ == "__main__":
    unittest.main()
