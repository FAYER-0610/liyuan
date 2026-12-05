"""Validate the JSON Schema keywords used by the team's audit contract."""
from __future__ import annotations

TYPES = {
    "object": (dict,), "array": (list,), "string": (str,), "integer": (int,),
    "number": (int, float), "boolean": (bool,), "null": (type(None),),
}
KEYWORDS = {
    "$schema", "title", "description", "type", "required", "properties",
    "additionalProperties", "items", "minimum", "maximum", "enum", "minItems",
}


def validate(value, schema: dict, path: str = "$") -> None:
    if unsupported := schema.keys() - KEYWORDS:
        raise ValueError(f"{path}: unsupported schema keywords: {sorted(unsupported)}")
    if (kind := schema.get("type")) and type(value) not in TYPES[kind]:
        raise ValueError(f"{path}: expected {kind}, got {type(value).__name__}")
    if "enum" in schema and not any(type(value) is type(item) and value == item for item in schema["enum"]):
        raise ValueError(f"{path}: expected one of {schema['enum']}, got {value!r}")
    if type(value) in (int, float):
        for bound, violates in (("minimum", lambda n: value < n), ("maximum", lambda n: value > n)):
            if bound in schema and violates(schema[bound]):
                raise ValueError(f"{path}: {value} violates {bound} {schema[bound]}")
    if isinstance(value, list) and len(value) < schema.get("minItems", 0):
        raise ValueError(f"{path}: expected at least {schema['minItems']} items, got {len(value)}")
    if isinstance(value, list) and "items" in schema:
        for index, item in enumerate(value):
            validate(item, schema["items"], f"{path}[{index}]")
    if isinstance(value, dict):
        if missing := set(schema.get("required", [])) - value.keys():
            raise ValueError(f"{path}: missing required fields: {sorted(missing)}")
        properties = schema.get("properties", {})
        if schema.get("additionalProperties") is False and (extra := value.keys() - properties.keys()):
            raise ValueError(f"{path}: unexpected fields: {sorted(extra)}")
        for key in value.keys() & properties.keys():
            validate(value[key], properties[key], f"{path}.{key}")
