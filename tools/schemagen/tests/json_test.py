#!/usr/bin/env python3
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""engine/schema/gen/components.schema.json, and the one schemagen writes for tests/hash/base.txt (every field type),
must be valid JSON Schema 2020-12 and must match the schema files: a definition per component and resource, a property
per field, and each `range=lo..hi` as that property's minimum and maximum.

Validity is checked against the 2020-12 meta-schema when the `jsonschema` package is installed, and always by a
structural check of the keywords that schemagen writes."""

import copy
import json
import os
import re
import subprocess
import sys
import tempfile
from decimal import Decimal

JSON = "engine/schema/gen/components.schema.json"
META = "https://json-schema.org/draft/2020-12/schema"
TYPES = {"null", "boolean", "object", "array", "number", "string", "integer"}
LEAF = {"type", "minimum", "maximum", "items", "minItems", "maxItems", "pattern", "enum", "maxLength"}
VECTORS = {"vec2", "vec3", "quat"}


def strict(pairs):
    keys = [k for k, _ in pairs]
    if len(keys) != len(set(keys)):
        raise ValueError(f"duplicate keys in {keys}")
    return dict(pairs)


def no_constant(name):
    raise ValueError(f"{name} is not JSON")


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f, object_pairs_hook=strict, parse_float=Decimal, parse_int=Decimal,
                         parse_constant=no_constant)


def number(v):
    return isinstance(v, Decimal)


def count(v):
    return number(v) and v == v.to_integral_value() and v >= 0


def leaf(s, at, errors):
    if not isinstance(s, dict):
        return errors.append(f"{at}: not an object")
    for k in s.keys() - LEAF:
        errors.append(f"{at}: unexpected keyword {k}")
    if s.get("type") not in TYPES:
        errors.append(f"{at}: type {s.get('type')!r}")
    for k in ("minimum", "maximum"):
        if k in s and not number(s[k]):
            errors.append(f"{at}: {k} {s[k]!r} is not a number")
    if number(s.get("minimum")) and number(s.get("maximum")) and s["minimum"] > s["maximum"]:
        errors.append(f"{at}: minimum above maximum")
    for k in ("minItems", "maxItems", "maxLength"):
        if k in s and not count(s[k]):
            errors.append(f"{at}: {k} {s[k]!r} is not a non-negative integer")
    if "pattern" in s:
        try:
            re.compile(s["pattern"])
        except (re.error, TypeError):
            errors.append(f"{at}: pattern {s['pattern']!r}")
    if "enum" in s and not (isinstance(s["enum"], list) and s["enum"] and len(set(s["enum"])) == len(s["enum"])):
        errors.append(f"{at}: enum is not a list of distinct values")
    if "items" in s:
        leaf(s["items"], f"{at}.items", errors)


def structure(doc, errors):
    """The keywords schemagen writes, each with the value type the 2020-12 meta-schema requires."""
    if doc.get("$schema") != META:
        errors.append(f"$schema is {doc.get('$schema')!r}")
    for k in doc.keys() - {"$schema", "$comment", "title", "description", "$defs"}:
        errors.append(f"unexpected top-level keyword {k}")
    for k in ("$comment", "title", "description"):
        if not isinstance(doc.get(k), str):
            errors.append(f"{k} is not a string")
    defs = doc.get("$defs")
    if not isinstance(defs, dict):
        return errors.append("$defs is not an object")
    for name, d in defs.items():
        if not isinstance(d, dict):
            errors.append(f"{name}: not an object")
            continue
        for k in d.keys() - {"description", "readOnly", "type", "properties", "additionalProperties"}:
            errors.append(f"{name}: unexpected keyword {k}")
        if d.get("type") != "object" or d.get("additionalProperties") is not False:
            errors.append(f"{name}: not a closed object")
        if not isinstance(d.get("description"), str) or not isinstance(d.get("readOnly", False), bool):
            errors.append(f"{name}: description or readOnly")
        if not isinstance(d.get("properties"), dict):
            errors.append(f"{name}: properties is not an object")
            continue
        for field, s in d["properties"].items():
            leaf(s, f"{name}.{field}", errors)


def schema_fields(root, list_name):
    """Each component's and resource's fields, as {def: {field: (type, range or None)}}, and each enum's variant
    names, as {enum: [name]}."""
    defs, enums, current, enum = {}, {}, None, None
    with open(os.path.join(root, list_name), encoding="utf-8") as f:
        files = [l.strip() for l in f if l.strip() and not l.startswith(("#", "mimesis-schema"))]
    for name in files:
        with open(os.path.join(root, name), encoding="utf-8") as f:
            for line in f:
                words = line.split()
                if not words or words[0].startswith("#") or words[0] == "mimesis-schema":
                    continue
                if not line[0].isspace():
                    current = words[1] if words[0] in ("component", "resource") else None
                    enum = words[1] if words[0] == "enum" else None
                    if current:
                        defs[current] = {}
                    if enum:
                        enums[enum] = []
                elif enum:
                    enums[enum].append(words[0])
                elif current:
                    ranges = [w[len("range="):] for w in words[2:] if w.startswith("range=")]
                    defs[current][words[0]] = (words[1], ranges[0] if ranges else None)
    return defs, enums


def json_type(ty):
    """The JSON type a schema type maps to, and for an array its length and item type."""
    array = re.fullmatch(r"(fx|u8|u16)\[(\d+)\]", ty)
    if array:
        return "array", int(array[2]), "number" if array[1] == "fx" else "integer"
    if ty in VECTORS:
        return "array", {"vec2": 2, "vec3": 3, "quat": 4}[ty], "number"
    if ty in ("fx", "fxw", "angle"):
        return "number", None, None
    if ty == "bool":
        return "boolean", None, None
    if ty in ("entity", "asset", "str32") or ty.startswith("enum:"):
        return "string", None, None
    return "integer", None, None


def coverage(doc, root, list_name, errors):
    defs, enums = schema_fields(root, list_name)
    got = doc.get("$defs", {})
    if set(got) != set(defs):
        errors.append(f"definitions {sorted(got)}, schema files have {sorted(defs)}")
    for name, fields in defs.items():
        props = got.get(name, {}).get("properties", {})
        if set(props) != set(fields):
            errors.append(f"{name}: properties {sorted(props)}, fields {sorted(fields)}")
        for field, (ty, written) in fields.items():
            if field not in props:
                continue
            prop = props[field]
            kind, n, item = json_type(ty)
            if prop.get("type") != kind:
                errors.append(f"{name}.{field}: {ty} has type {prop.get('type')!r}, want {kind}")
            if n is not None and (prop.get("minItems"), prop.get("maxItems"), prop.get("items", {}).get("type")) != (
                    n, n, item):
                errors.append(f"{name}.{field}: {ty} is not exactly {n} {item}s")
            if ty.startswith("enum:") and prop.get("enum") != enums.get(ty[len("enum:"):]):
                errors.append(f"{name}.{field}: enum {prop.get('enum')}, variants {enums.get(ty[len('enum:'):])}")
            if written is None:
                continue
            lo, hi = {"world": ("-16384", "16384"), "unit": ("-1", "1")}.get(written) or written.split("..")
            node = prop.get("items", {}) if ty in VECTORS else prop
            if (node.get("minimum"), node.get("maximum")) != (Decimal(lo), Decimal(hi)):
                errors.append(f"{name}.{field}: range={written}, but minimum {node.get('minimum')} and maximum"
                              f" {node.get('maximum')}")


def meta_schema(path, errors):
    try:
        import jsonschema
    except ImportError:
        return False
    with open(path, encoding="utf-8") as f:
        try:
            jsonschema.Draft202012Validator.check_schema(json.load(f))
        except jsonschema.SchemaError as e:
            errors.append(f"meta-schema: {e.message}")
    return True


def check(root, list_name):
    errors = []
    path = os.path.join(root, JSON)
    doc = load(path)
    structure(doc, errors)
    coverage(doc, root, list_name, errors)
    used = meta_schema(path, errors)
    return doc, errors, used


def main():
    here = "tools/schemagen"
    failures = []
    doc, errors, used = check(".", "engine/schema/schema.list")
    failures += [f"{JSON}: {e}" for e in errors]

    with tempfile.TemporaryDirectory() as work:
        for d in ("engine/components/src/generated", "engine/components/specs", "engine/components/proofs",
                  "engine/schema/gen", "engine/world/src/generated"):
            os.makedirs(os.path.join(work, d))
        with open(os.path.join(here, "tests/hash/base.txt"), encoding="utf-8") as src:
            with open(os.path.join(work, "s.txt"), "w", encoding="utf-8") as dst:
                dst.write(src.read())
        # The list's name goes into $comment: a quote and a backslash in it must come out escaped.
        listed = 'a "quoted" \\list'
        with open(os.path.join(work, listed), "w", encoding="utf-8") as f:
            f.write("s.txt\n")
        subprocess.run([os.path.join(here, "schemagen"), "--root", work, "--list", listed], check=True,
                       stderr=subprocess.DEVNULL)
        every, errors, _ = check(work, listed)
        if listed not in every["$comment"]:
            errors.append(f"$comment doesn't name the list {listed!r}: {every['$comment']!r}")
        failures += [f"base.txt: {e}" for e in errors]
        kitchen = every["$defs"]["Kitchen"]["properties"]
        if len(kitchen) != 24:
            failures.append(f"base.txt: Kitchen has {len(kitchen)} properties, want 24")

        # The checker itself must catch a broken schema.
        for what, breaks in [
            ("a minimum that is a string", lambda d: d["$defs"]["Kitchen"]["properties"]["a"].update(minimum="0")),
            ("an open object", lambda d: d["$defs"]["Kitchen"].pop("additionalProperties")),
            ("a range that moved", lambda d: d["$defs"]["Kitchen"]["properties"]["k"].update(maximum=Decimal(91))),
            ("an array one too long", lambda d: d["$defs"]["Kitchen"]["properties"]["w"].update(maxItems=Decimal(2))),
        ]:
            broken = copy.deepcopy(every)
            breaks(broken)
            errors = []
            structure(broken, errors)
            coverage(broken, work, listed, errors)
            if not errors:
                failures.append(f"the check passed {what}")

    for f in failures:
        print("FAIL:", f)
    validator = "the 2020-12 meta-schema and the structural check" if used else "the structural check (no jsonschema)"
    print(f"checked by {validator}: {len(doc['$defs'])} committed and {len(every['$defs'])} base.txt definitions,"
          f" {len(failures)} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
