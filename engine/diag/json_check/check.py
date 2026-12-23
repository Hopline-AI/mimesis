# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Checks that standard input is src/main.rt's diagnostic as one line of JSON, with its keys in order."""
import json
import sys

expected = {
    "code": "TRK011",
    "severity": "error",
    "file": "a.track",
    "line": 14,
    "col": 4294967295,
    "message": "quote \" backslash \\ newline \n tab \t escape \x1b non-ASCII é 弯 🏍",
    "fix": "",
    "edits": [
        {"file": "a.track", "line": 14, "replace": 'name "é"'},
        {"file": "a.track", "line": 15, "insert": "lanes 1 1"},
    ],
}
text = sys.stdin.buffer.read()
found = json.loads(text)
if text.count(b"\n") != 1 or not text.endswith(b"\n"):
    sys.exit(f"not one line: {text!r}")
if json.dumps(found) != json.dumps(expected):  # As text, so that the order of the keys counts.
    sys.exit(f"expected {expected}\nfound    {found}")
