"""Strict parsing and validation for fixed Phase 4.2 harness campaigns."""

from __future__ import annotations

from dataclasses import dataclass
import re
from typing import Any

import yaml


class CampaignConfigError(ValueError):
    """Raised when a campaign YAML document is invalid or unsupported."""


@dataclass(frozen=True)
class ProfileSpec:
    top_entity: str
    parameter_names: tuple[str, ...]
    parameter_generics: tuple[tuple[str, str], ...]


PROFILE_SPECS = {
    "B0": ProfileSpec(
        top_entity="tb_b0_single_replica",
        parameter_names=(),
        parameter_generics=(),
    ),
    "B1": ProfileSpec(
        top_entity="tb_b1_static_tmr",
        parameter_names=("w",),
        parameter_generics=(("w", "W"),),
    ),
    "B2": ProfileSpec(
        top_entity="tb_b2_diagnosis_isolation",
        parameter_names=("w", "m"),
        parameter_generics=(("w", "W"), ("m", "M")),
    ),
    "B3": ProfileSpec(
        top_entity="tb_avft_core",
        parameter_names=(
            "lane_response_timeout_cycles",
            "mismatch_persistence",
            "standby_qualify_samples",
        ),
        parameter_generics=(
            ("lane_response_timeout_cycles", "LANE_RESPONSE_TIMEOUT_CYCLES"),
            ("mismatch_persistence", "MISMATCH_PERSISTENCE"),
            ("standby_qualify_samples", "STANDBY_QUALIFY_SAMPLES"),
        ),
    ),
}

_IDENTIFIER_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}\Z")
_B3_TRANSACTION_CAPACITY = 2048
# The fixed B3 suite records 55 + 4*(M-2) + 4*(Q-2) accepted transactions.
_B3_MAX_M_OR_Q = (_B3_TRANSACTION_CAPACITY - 47) // 4


class _UniqueKeyLoader(yaml.SafeLoader):
    """Safe YAML loader that rejects duplicate mapping keys."""


def _construct_unique_mapping(
    loader: _UniqueKeyLoader, node: yaml.MappingNode, deep: bool = False
) -> dict[Any, Any]:
    loader.flatten_mapping(node)
    mapping: dict[Any, Any] = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        try:
            duplicate = key in mapping
        except TypeError as exc:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping",
                node.start_mark,
                "found an unhashable mapping key",
                key_node.start_mark,
            ) from exc
        if duplicate:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping",
                node.start_mark,
                f"duplicate key {key!r}",
                key_node.start_mark,
            )
        mapping[key] = loader.construct_object(value_node, deep=deep)
    return mapping


_UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG,
    _construct_unique_mapping,
)


@dataclass(frozen=True)
class CampaignConfig:
    profile_id: str
    scenario_id: str
    cal_offset: int
    parameters: dict[str, int]
    sensitivity_only: bool = False
    sensitivity_only_configured: bool = False

    @property
    def top_entity(self) -> str:
        return PROFILE_SPECS[self.profile_id].top_entity

    def as_dict(self) -> dict[str, Any]:
        result = {
            "schema_version": 1,
            "profile_id": self.profile_id,
            "scenario_id": self.scenario_id,
            "cal_offset": self.cal_offset,
            "parameters": dict(self.parameters),
        }
        if self.sensitivity_only_configured:
            result["sensitivity_only"] = self.sensitivity_only
        return result

    def metadata_parameters(self) -> dict[str, int | None]:
        parameters: dict[str, int | None] = {"W": None, "M": None, "Q": None}
        if self.profile_id == "B1":
            parameters["W"] = self.parameters["w"]
        elif self.profile_id == "B2":
            parameters["W"] = self.parameters["w"]
            parameters["M"] = self.parameters["m"]
        elif self.profile_id == "B3":
            parameters["W"] = self.parameters["lane_response_timeout_cycles"]
            parameters["M"] = self.parameters["mismatch_persistence"]
            parameters["Q"] = self.parameters["standby_qualify_samples"]
        return parameters

    def vhdl_parameters(self) -> dict[str, int]:
        spec = PROFILE_SPECS[self.profile_id]
        return {
            vhdl_name: self.parameters[config_name]
            for config_name, vhdl_name in spec.parameter_generics
        }


def _require_int(value: Any, field: str, minimum: int, maximum: int) -> int:
    if type(value) is not int or not minimum <= value <= maximum:
        raise CampaignConfigError(
            f"{field} must be an integer from {minimum} through {maximum}"
        )
    return value


def validate_run_identifier(value: str, field: str = "identifier") -> str:
    if not isinstance(value, str) or _IDENTIFIER_RE.fullmatch(value) is None:
        raise CampaignConfigError(
            f"{field} must be 1-128 ASCII letters, digits, '.', '_' or '-', "
            "and must start with a letter or digit"
        )
    return value


@dataclass(frozen=True)
class CampaignMatrixEntry:
    entry_id: str
    run_id: str
    config: CampaignConfig


_SENSITIVITY_SCENARIOS = {
    "B1": "B1_W_SENSITIVITY",
    "B2": "B2_M_SENSITIVITY",
    "B3": "B3_SENSITIVITY",
}
_SENSITIVITY_CONFIGURATIONS = {
    "B1": {(w,) for w in (1, 2, 3)},
    "B2": {
        (1, 2),
        (2, 2),
        (3, 2),
        (2, 1),
        (2, 3),
        (2, 4),
    },
    "B3": {
        (w, m, q)
        for w, m, q in (
            (1, 2, 3),
            (2, 2, 3),
            (3, 2, 3),
            (2, 1, 3),
            (2, 3, 3),
            (2, 4, 3),
            (2, 2, 1),
            (2, 2, 5),
        )
    },
}


def parse_campaign_config(document: bytes | str) -> CampaignConfig:
    """Parse UTF-8 YAML and validate the fixed-suite campaign fields."""

    try:
        text = document.decode("utf-8") if isinstance(document, bytes) else document
        loaded = yaml.load(text, Loader=_UniqueKeyLoader)
    except (UnicodeDecodeError, yaml.YAMLError) as exc:
        raise CampaignConfigError(f"invalid campaign YAML: {exc}") from exc

    if not isinstance(loaded, dict):
        raise CampaignConfigError("campaign YAML root must be a mapping")

    required_keys = {
        "schema_version",
        "profile_id",
        "scenario_id",
        "cal_offset",
        "parameters",
    }
    optional_keys = {"sensitivity_only"}
    unknown_keys = set(loaded) - required_keys - optional_keys
    missing_keys = required_keys - set(loaded)
    if unknown_keys:
        raise CampaignConfigError(
            f"unknown campaign fields: {', '.join(sorted(map(str, unknown_keys)))}"
        )
    if missing_keys:
        raise CampaignConfigError(
            f"missing campaign fields: {', '.join(sorted(missing_keys))}"
        )

    if type(loaded["schema_version"]) is not int or loaded["schema_version"] != 1:
        raise CampaignConfigError("schema_version must be integer 1")

    profile_id = loaded["profile_id"]
    if not isinstance(profile_id, str) or profile_id not in PROFILE_SPECS:
        raise CampaignConfigError("profile_id must be one of B0, B1, B2 or B3")

    scenario_id = validate_run_identifier(loaded["scenario_id"], "scenario_id")
    cal_offset = _require_int(loaded["cal_offset"], "cal_offset", 0, 65535)
    sensitivity_only_configured = "sensitivity_only" in loaded
    sensitivity_only = loaded.get("sensitivity_only", False)
    if type(sensitivity_only) is not bool:
        raise CampaignConfigError("sensitivity_only must be a boolean")

    raw_parameters = loaded["parameters"]
    if not isinstance(raw_parameters, dict):
        raise CampaignConfigError("parameters must be a mapping")

    spec = PROFILE_SPECS[profile_id]
    unknown_parameters = set(raw_parameters) - set(spec.parameter_names)
    missing_parameters = set(spec.parameter_names) - set(raw_parameters)
    if unknown_parameters:
        raise CampaignConfigError(
            f"unknown {profile_id} parameters: "
            f"{', '.join(sorted(map(str, unknown_parameters)))}"
        )
    if missing_parameters:
        raise CampaignConfigError(
            f"missing {profile_id} parameters: "
            f"{', '.join(sorted(missing_parameters))}"
        )

    parameters: dict[str, int] = {}
    if profile_id in {"B1", "B2"}:
        parameters["w"] = _require_int(raw_parameters["w"], "parameters.w", 1, 255)
    if profile_id == "B2":
        parameters["m"] = _require_int(
            raw_parameters["m"],
            "parameters.m",
            1 if sensitivity_only else 2,
            255,
        )
        if not sensitivity_only and 20 + 3 * parameters["m"] > 785:
            raise CampaignConfigError("B2 directed suite exceeds its transaction buffer")
    if profile_id == "B3":
        parameters["lane_response_timeout_cycles"] = _require_int(
            raw_parameters["lane_response_timeout_cycles"],
            "parameters.lane_response_timeout_cycles",
            1,
            255,
        )
        parameters["mismatch_persistence"] = _require_int(
            raw_parameters["mismatch_persistence"],
            "parameters.mismatch_persistence",
            1 if sensitivity_only else 2,
            _B3_MAX_M_OR_Q,
        )
        parameters["standby_qualify_samples"] = _require_int(
            raw_parameters["standby_qualify_samples"],
            "parameters.standby_qualify_samples",
            1 if sensitivity_only else 2,
            _B3_MAX_M_OR_Q,
        )
        if not sensitivity_only:
            transaction_bound = (
                4 * parameters["mismatch_persistence"]
                + 4 * parameters["standby_qualify_samples"]
                + 39
            )
            if transaction_bound > _B3_TRANSACTION_CAPACITY:
                raise CampaignConfigError(
                    "B3 M/Q configuration exceeds the 2,048-transaction directed-suite "
                    f"capacity (estimated {transaction_bound} transactions)"
                )

    if sensitivity_only:
        if cal_offset != 16:
            raise CampaignConfigError("sensitivity_only requires cal_offset=16")
        if profile_id not in _SENSITIVITY_SCENARIOS:
            raise CampaignConfigError(
                f"sensitivity_only is not supported for profile {profile_id}"
            )
        expected_scenario = _SENSITIVITY_SCENARIOS[profile_id]
        if scenario_id != expected_scenario:
            raise CampaignConfigError(
                f"{profile_id} sensitivity scenario_id must be {expected_scenario}"
            )
        if profile_id == "B1":
            sensitivity_parameters = (parameters["w"],)
        elif profile_id == "B2":
            sensitivity_parameters = (parameters["w"], parameters["m"])
        else:
            sensitivity_parameters = (
                parameters["lane_response_timeout_cycles"],
                parameters["mismatch_persistence"],
                parameters["standby_qualify_samples"],
            )
        if sensitivity_parameters not in _SENSITIVITY_CONFIGURATIONS[profile_id]:
            raise CampaignConfigError(
                f"unsupported {profile_id} sensitivity configuration: "
                f"{sensitivity_parameters}"
            )

    return CampaignConfig(
        profile_id=profile_id,
        scenario_id=scenario_id,
        cal_offset=cal_offset,
        parameters=parameters,
        sensitivity_only=sensitivity_only,
        sensitivity_only_configured=sensitivity_only_configured,
    )


def parse_sensitivity_matrix(
    document: bytes | str,
) -> dict[str, CampaignMatrixEntry]:
    """Parse the explicit, approved Phase 4.3 sensitivity configuration matrix."""

    try:
        text = document.decode("utf-8") if isinstance(document, bytes) else document
        loaded = yaml.load(text, Loader=_UniqueKeyLoader)
    except (UnicodeDecodeError, yaml.YAMLError) as exc:
        raise CampaignConfigError(f"invalid sensitivity matrix YAML: {exc}") from exc

    if not isinstance(loaded, dict):
        raise CampaignConfigError("sensitivity matrix root must be a mapping")
    if set(loaded) != {
        "schema_version",
        "sensitivity_only",
        "cal_offset",
        "profiles",
    }:
        raise CampaignConfigError(
            "sensitivity matrix requires only schema_version, sensitivity_only, "
            "cal_offset, and profiles"
        )
    if type(loaded["schema_version"]) is not int or loaded["schema_version"] != 1:
        raise CampaignConfigError("sensitivity matrix schema_version must be integer 1")
    if loaded["sensitivity_only"] is not True:
        raise CampaignConfigError("sensitivity matrix must explicitly enable sensitivity_only")
    cal_offset = _require_int(loaded["cal_offset"], "cal_offset", 0, 65535)
    if cal_offset != 16:
        raise CampaignConfigError("Phase 4.3 sensitivity matrix requires CAL_OFFSET=16")

    profiles = loaded["profiles"]
    if not isinstance(profiles, dict) or set(profiles) != {"B1", "B2", "B3"}:
        raise CampaignConfigError("sensitivity matrix must contain profiles B1, B2, and B3")

    entries: dict[str, CampaignMatrixEntry] = {}
    seen_run_ids: set[str] = set()
    for profile_id, profile in profiles.items():
        if not isinstance(profile, dict) or set(profile) != {"scenario_id", "runs"}:
            raise CampaignConfigError(
                f"{profile_id} matrix entry requires scenario_id and runs"
            )
        scenario_id = validate_run_identifier(
            profile["scenario_id"], f"{profile_id}.scenario_id"
        )
        runs = profile["runs"]
        if not isinstance(runs, list):
            raise CampaignConfigError(f"{profile_id}.runs must be a list")
        for run in runs:
            if not isinstance(run, dict) or set(run) != {
                "entry_id",
                "run_id",
                "parameters",
            }:
                raise CampaignConfigError(
                    f"each {profile_id} run requires entry_id, run_id, and parameters"
                )
            entry_id = validate_run_identifier(run["entry_id"], "entry_id")
            run_id = validate_run_identifier(run["run_id"], "run_id")
            if entry_id in entries:
                raise CampaignConfigError(f"duplicate sensitivity entry_id: {entry_id}")
            if run_id in seen_run_ids:
                raise CampaignConfigError(f"duplicate sensitivity run_id: {run_id}")
            campaign_document = yaml.safe_dump(
                {
                    "schema_version": 1,
                    "profile_id": profile_id,
                    "scenario_id": scenario_id,
                    "cal_offset": cal_offset,
                    "sensitivity_only": True,
                    "parameters": run["parameters"],
                },
                sort_keys=False,
            )
            config = parse_campaign_config(campaign_document)
            entries[entry_id] = CampaignMatrixEntry(
                entry_id=entry_id,
                run_id=run_id,
                config=config,
            )
            seen_run_ids.add(run_id)

    expected_entry_count = sum(
        len(configurations) for configurations in _SENSITIVITY_CONFIGURATIONS.values()
    )
    if len(entries) != expected_entry_count:
        raise CampaignConfigError(
            f"sensitivity matrix must contain {expected_entry_count} approved entries"
        )
    represented = {
        profile_id: {
            tuple(config.parameters[name] for name, _ in PROFILE_SPECS[profile_id].parameter_generics)
            for entry in entries.values()
            if (config := entry.config).profile_id == profile_id
        }
        for profile_id in _SENSITIVITY_SCENARIOS
    }
    if represented != _SENSITIVITY_CONFIGURATIONS:
        raise CampaignConfigError(
            "sensitivity matrix does not contain exactly the approved configurations"
        )
    return entries
