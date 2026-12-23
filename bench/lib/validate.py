#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks bench result files against bench/schema/result.schema.json, with the Python standard library alone.

It implements the JSON Schema (draft 2020-12) keywords that schema uses, with the spec's meaning: $ref within the
file, type, enum, const, minimum, required, properties, additionalProperties, allOf, if/then and not. Any other
keyword is an error, so the schema can't rely on one that this file would silently skip.

    python3 bench/lib/validate.py RESULT.json...    prints each problem, and exits 1 if there is any
"""

import json
import sys
from pathlib import Path

SCHEMA = Path(__file__).resolve().parent.parent / "schema" / "result.schema.json"
TYPES = {"object": dict, "array": list, "string": str, "boolean": bool, "null": type(None)}
NOTES = {"$schema", "$id", "$defs", "title", "description", "then"}  # "then" is read with its "if"


def is_type(value, name):
    if name in ("integer", "number"):  # JSON's true is no number, though Python's True is an int
        kinds = int if name == "integer" else (int, float)
        return isinstance(value, kinds) and not isinstance(value, bool)
    return isinstance(value, TYPES[name])


def same(a, b):
    return type(a) is type(b) and a == b


def errors(value, schema, root=None, path="$"):
    """Yields one message for each way `value` breaks `schema`."""
    root = schema if root is None else root
    if schema is True:
        return
    if schema is False:
        yield f"{path}: is not allowed here"
        return
    for key, rule in schema.items():
        if key == "$ref":
            target = root
            for part in rule.removeprefix("#/").split("/"):
                target = target[part]
            yield from errors(value, target, root, path)
        elif key == "type":
            names = rule if isinstance(rule, list) else [rule]
            if not any(is_type(value, name) for name in names):
                yield f"{path}: is {json.dumps(value)}, not {' or '.join(names)}"
        elif key == "enum":
            if not any(same(value, it) for it in rule):
                yield f"{path}: is {json.dumps(value)}, not one of {json.dumps(rule)}"
        elif key == "const":
            if not same(value, rule):
                yield f"{path}: is {json.dumps(value)}, not {json.dumps(rule)}"
        elif key == "minimum":
            if is_type(value, "number") and value < rule:
                yield f"{path}: is {value}, below {rule}"
        elif key == "required":
            if isinstance(value, dict):
                yield from (f"{path}: lacks {name!r}" for name in rule if name not in value)
        elif key == "properties":
            if isinstance(value, dict):
                for name, sub in rule.items():
                    if name in value:
                        yield from errors(value[name], sub, root, f"{path}.{name}")
        elif key == "additionalProperties":
            if isinstance(value, dict):
                for name in value:
                    if name not in schema.get("properties", {}):
                        yield from errors(value[name], rule, root, f"{path}.{name}")
        elif key == "allOf":
            for sub in rule:
                yield from errors(value, sub, root, path)
        elif key == "if":
            if next(errors(value, rule, root, path), None) is None:
                yield from errors(value, schema.get("then", True), root, path)
        elif key == "not":
            if next(errors(value, rule, root, path), None) is None:
                yield f"{path}: is {json.dumps(value)}, which {json.dumps(rule)} forbids"
        elif key not in NOTES:
            raise ValueError(f"{path}: the schema uses {key!r}, which validate.py doesn't implement")


def main(paths):
    schema = json.loads(SCHEMA.read_text())
    bad = False
    for path in paths:
        try:
            problems = list(errors(json.loads(Path(path).read_text()), schema))
        except (OSError, ValueError) as e:
            problems = [str(e)]
        for problem in problems:
            print(f"{path}: {problem}", file=sys.stderr)
        bad |= bool(problems)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
