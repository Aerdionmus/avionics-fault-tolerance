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

    @property
    def top_entity(self) -> str:
        return PROFILE_SPECS[self.profile_id].top_entity

    def as_dict(self) -> dict[str, Any]:
        return {
            "schema_version": 1,
            "profile_id": self.profile_id,
            "scenario_id": self.scenario_id,
            "cal_offset": self.cal_offset,
            "parameters": dict(self.parameters),
        }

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
    unknown_keys = set(loaded) - required_keys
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
        parameters["m"] = _require_int(raw_parameters["m"], "parameters.m", 2, 255)
        if 20 + 3 * parameters["m"] > 785:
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
            2,
            _B3_MAX_M_OR_Q,
        )
        parameters["standby_qualify_samples"] = _require_int(
            raw_parameters["standby_qualify_samples"],
            "parameters.standby_qualify_samples",
            2,
            _B3_MAX_M_OR_Q,
        )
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

    return CampaignConfig(
        profile_id=profile_id,
        scenario_id=scenario_id,
        cal_offset=cal_offset,
        parameters=parameters,
    )
