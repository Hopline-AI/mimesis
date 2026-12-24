# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Stand-ins for the tools and files the bench harness reads, so its tests run alike on any machine.

stub_tools(folder) writes fake uname, systemd-detect-virt, vulkaninfo, getconf, taskset, perf, GNU time, hyperfine,
strip and scc, which the environment steers: STUB_ARCH, STUB_VIRT and STUB_GPU set what the machine reports (empty
means the tool isn't there), STUB_PERF=broken, STUB_TIME=bsd and STUB_TASKSET=broken make those tools fail, and
STUB_LOG names a file where taskset, time and hyperfine log what they ran. fake_root(folder) writes the proc/ and sys/
of a bare-metal x86-64 machine for MACHINE_ROOT.
"""

import os
import sys

RSS_KB = 4321
COUNTS = {"cycles": 123456789, "instructions": 234567890, "cache_misses": 3456, "branch_misses": 4567}
STRIPPED_BYTES = 1000
SCC_CODE = 42
GPU = "AMD Radeon RX 7600 (RADV NAVI33)"

TOOLS = {
    "uname": r"""#!/bin/sh
case "$1" in -m) echo "${STUB_ARCH-x86_64}" ;; -r) echo 6.8.0-stub ;; -n) echo stubhost.local ;; *) echo Linux ;; esac
""",
    "systemd-detect-virt": r"""#!/bin/sh
virt="${STUB_VIRT-none}"
[ -n "$virt" ] || exit 127
echo "$virt"
[ "$virt" != none ]
""",
    "vulkaninfo": r"""#!/bin/sh
gpu="${STUB_GPU-%s}"
[ -n "$gpu" ] || exit 1
printf 'Devices:\n========\nGPU0:\n\tapiVersion         = 1.3.274\n\tdeviceName         = %%s\n' "$gpu"
printf '\tdriverID           = DRIVER_ID_MESA_RADV\n\tdriverInfo         = Mesa 24.0.5\nGPU1:\n\tdeviceName         = second\n'
""" % GPU,
    "getconf": """#!/bin/sh
echo 6
""",
    "taskset": r"""#!/bin/sh
[ "${STUB_TASKSET-}" != broken ] && [ "$1" = -c ] || exit 1
cpu="$2"
shift 2
[ "$1" = true ] || { [ -z "${STUB_LOG-}" ] || echo "taskset $cpu" >> "$STUB_LOG"; }
exec "$@"
""",
    "perf": r"""#!/bin/sh
[ "${STUB_PERF-}" != broken ] && [ "$1" = stat ] || exit 1
shift
out=""
while [ $# -gt 0 ] && [ "$1" != -- ] && [ "$1" != true ]; do
  if [ "$1" = -o ]; then out="$2"; shift; fi
  shift
done
[ "$1" != -- ] || shift
[ "$out" = /dev/null ] || printf '%s\n' '# started on stub' '' \
""" + " ".join(f"'{COUNTS[name]},,{event}:u,1,100.00,,'" for event, name in (
    ("cycles", "cycles"), ("instructions", "instructions"), ("cache-misses", "cache_misses"),
    ("branch-misses", "branch_misses"))) + r""" > "$out"
exec "$@"
""",
    "time": r"""#!/bin/sh
[ "${STUB_TIME-}" != bsd ] && [ "$1" = -v ] && [ "$2" = -o ] || { echo "time: illegal option -- v" >&2; exit 1; }
out="$3"
shift 3
[ "$1" != -- ] || shift
[ "$1" = true ] || [ -z "${STUB_LOG-}" ] || echo "time $*" >> "$STUB_LOG"
"$@"
status=$?
printf '\tCommand being timed: "%%s"\n\tMaximum resident set size (kbytes): %d\n\tExit status: %%d\n' "$*" "$status" > "$out"
exit "$status"
""" % RSS_KB,
    "hyperfine": """#!%s
import json, os, subprocess, sys, time
args = sys.argv[1:]
if args == ["--version"]:
    sys.exit(print("hyperfine 1.18.0"))
if os.environ.get("STUB_LOG"):
    with open(os.environ["STUB_LOG"], "a") as log:
        log.write("hyperfine " + " ".join(args) + "\\n")
options, commands = {"--runs": "10", "--warmup": "0"}, []
while args:
    if args[0] in ("--export-json", "--runs", "--warmup", "--prepare"):
        options[args[0]] = args[1]
        args = args[2:]
    else:
        commands.append(args.pop(0))
times = []
for k in range(int(options["--warmup"]) + int(options["--runs"])):
    if "--prepare" in options:
        subprocess.run(options["--prepare"], shell=True, check=True)
    start = time.monotonic()
    subprocess.run(commands[0], shell=True, check=True)
    if k >= int(options["--warmup"]):
        times.append(time.monotonic() - start)
with open(options["--export-json"], "w") as f:
    json.dump({"results": [{"command": commands[0], "times": times}]}, f)
""" % sys.executable,
    "strip": """#!/bin/sh
[ "$1" = -o ] && head -c %d "$3" > "$2"
""" % STRIPPED_BYTES,
    "scc": """#!/bin/sh
[ "$1" != --version ] || exec echo scc 3.3.0
echo '[{"Name": "Python", "Code": %d}, {"Name": "Shell", "Code": %d}]'
""" % (SCC_CODE - 2, 2),
}

CPUINFO = "".join(
    f"processor\t: {cpu}\nvendor_id\t: GenuineIntel\nmodel name\t: Intel(R) Core(TM) i7-1165G7 @ 2.80GHz\n"
    f"physical id\t: 0\nsiblings\t: 4\ncore id\t\t: {cpu % 2}\ncpu cores\t: 2\n\n"
    for cpu in range(4)
)


def stub_tools(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for name, text in TOOLS.items():
        (folder / name).write_text(text)
        (folder / name).chmod(0o755)
    return folder


def fake_root(folder, cpuinfo=CPUINFO, governors=("performance",) * 4, no_turbo="0"):
    """A bare-metal machine: 4 CPUs on 2 cores, 16 GB, performance governor and turbo on, unless told otherwise."""
    cpu = folder / "sys/devices/system/cpu"
    for i, governor in enumerate(governors):
        (cpu / f"cpu{i}/cpufreq").mkdir(parents=True)
        (cpu / f"cpu{i}/cpufreq/scaling_governor").write_text(governor + "\n")
    if no_turbo is not None:
        (cpu / "intel_pstate").mkdir(parents=True)
        (cpu / "intel_pstate/no_turbo").write_text(no_turbo + "\n")
    (folder / "proc/sys/fs/binfmt_misc").mkdir(parents=True)
    if cpuinfo is not None:
        (folder / "proc/cpuinfo").write_text(cpuinfo)
    (folder / "proc/meminfo").write_text("MemTotal:       16316412 kB\nMemFree:         1234567 kB\n")
    return folder


def environment(bin_folder, root, **stub):
    """os.environ with the stubs first on PATH, MACHINE_ROOT and the given STUB_ variables."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("STUB_")}
    env["PATH"] = f"{bin_folder}{os.pathsep}{env['PATH']}"
    env["MACHINE_ROOT"] = str(root)
    env.update({f"STUB_{k.upper()}": v for k, v in stub.items()})
    return env

