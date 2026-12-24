#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Describes the bench machine in OUT (machine.json) and refuses one whose numbers can't be published
# (specs/0012-benchmarks.md, "Harness"): a CPU that isn't x86_64, Rosetta (/proc/sys/fs/binfmt_misc/rosetta, or the
# vendor VirtualApple in /proc/cpuinfo) and any hypervisor or container (systemd-detect-virt isn't "none", or can't
# tell) are refused unless --allow-vm; a CPU governor other than performance unless --allow-noisy or --allow-vm.
# Prints "true" when the results may be published, "false" when an --allow flag let the run go ahead anyway.
#
#   bench/lib/machine.sh [--allow-vm] [--allow-noisy] OUT
#
# MACHINE_ROOT, for tests, is a fake filesystem root holding proc/ and sys/.
set -euo pipefail

allow_vm=0 allow_noisy=0
while (( $# > 1 )); do
  case "$1" in
    --allow-vm) allow_vm=1 ;;
    --allow-noisy) allow_noisy=1 ;;
    *) echo "machine.sh: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
if (( $# != 1 )); then echo "usage: machine.sh [--allow-vm] [--allow-noisy] OUT" >&2; exit 2; fi
out="$1"
root="${MACHINE_ROOT:-}"
cpuinfo="$root/proc/cpuinfo"
cpu_sys="$root/sys/devices/system/cpu"

# cpuinfo NAME: the value of the first "NAME : value" line in /proc/cpuinfo, or nothing.
cpuinfo() {
  if [[ -r "$cpuinfo" ]]; then awk -F'[ \t]*: ' -v k="$1" '$1 == k { print $2; exit }' "$cpuinfo"; fi
}

arch="$(uname -m)"
kernel="$(uname -r)"
cpu="$(cpuinfo 'model name')"
vendor="$(cpuinfo vendor_id)"
if [[ -r "$cpuinfo" ]]; then
  # Logical CPUs, and physical cores as distinct (physical id, core id) pairs; without core ids, one per CPU.
  read -r logical cores < <(awk -F'[ \t]*: ' '
    $1 == "processor" { n++ } $1 == "physical id" { p = $2 } $1 == "core id" { if (!((p, $2) in c)) { c[p, $2] = 1; k++ } }
    END { print n + 0, (k ? k : n + 0) }' "$cpuinfo")
else
  logical="$(getconf _NPROCESSORS_ONLN)"
  cores="$logical"
fi
smt=false
if (( logical > cores )); then smt=true; fi
ram_gb=""
if [[ -r "$root/proc/meminfo" ]]; then ram_gb="$(awk '$1 == "MemTotal:" { print int($2 / 1048576 + 0.5) }' "$root/proc/meminfo")"; fi

governors="$(cat "$cpu_sys"/cpu[0-9]*/cpufreq/scaling_governor 2>/dev/null | sort -u | paste -sd, - || true)"
governor="${governors:-unknown}"
turbo=null
if [[ -r "$cpu_sys/intel_pstate/no_turbo" ]]; then
  turbo=true; if [[ "$(cat "$cpu_sys/intel_pstate/no_turbo")" != 0 ]]; then turbo=false; fi
else
  for boost in "$cpu_sys/cpufreq/boost" "$cpu_sys/cpu0/cpufreq/boost"; do
    if [[ -r "$boost" ]]; then turbo=false; if [[ "$(cat "$boost")" == 1 ]]; then turbo=true; fi; break; fi
  done
fi

virt="$(systemd-detect-virt 2>/dev/null || true)"   # prints "none" and exits 1 on bare metal
virt="${virt:-unknown}"
vulkan="$(vulkaninfo --summary 2>/dev/null || true)"
gpu="$(awk -F'[ \t]*= ' '$1 ~ /deviceName$/ { print $2; exit }' <<< "$vulkan")"
gpu_driver="$(awk -F'[ \t]*= ' '$1 ~ /driverInfo$/ { print $2; exit }' <<< "$vulkan")"

python3 - "$out" "${cpu:-unknown}" "$arch" "$cores" "$smt" "$governor" "$turbo" "$kernel" "${ram_gb:-null}" \
  "${gpu:-unknown}" "${gpu_driver:-unknown}" "$virt" <<'PY'
import json
import sys

out, cpu, arch, cores, smt, governor, turbo, kernel, ram_gb, gpu, gpu_driver, virt = sys.argv[1:]
machine = {
    "cpu": cpu, "arch": arch, "cores": int(cores), "smt": smt == "true", "governor": governor,
    "turbo": json.loads(turbo), "kernel": kernel, "ram_gb": json.loads(ram_gb), "gpu": gpu,
    "gpu_driver": gpu_driver, "virt": virt,
}
with open(out, "w") as f:
    f.write(json.dumps(machine, indent=2) + "\n")
PY

vm=() noisy=()
if [[ "$arch" != x86_64 ]]; then vm+=("the CPU is $arch, not x86_64"); fi
if [[ -e "$root/proc/sys/fs/binfmt_misc/rosetta" ]]; then vm+=("Rosetta is registered in /proc/sys/fs/binfmt_misc"); fi
if [[ "$vendor" == VirtualApple ]]; then vm+=("the CPU vendor is VirtualApple: this is Rosetta"); fi
if [[ "$virt" != none ]]; then vm+=("systemd-detect-virt says $virt, not none"); fi
if [[ "$governor" != performance ]]; then noisy+=("the CPU governor is $governor, not performance"); fi
for problem in ${vm[@]+"${vm[@]}"} ${noisy[@]+"${noisy[@]}"}; do echo "machine: $problem" >&2; done

if (( ${#vm[@]} && !allow_vm )); then
  echo "machine: refusing to run: these numbers could never be published. --allow-vm runs anyway, unpublishable" >&2
  exit 1
fi
if (( ${#noisy[@]} && !allow_noisy && !allow_vm )); then
  echo "machine: refusing to run: the timings would be noisy. --allow-noisy runs anyway, unpublishable" >&2
  exit 1
fi
if (( ${#vm[@]} + ${#noisy[@]} )); then echo false; else echo true; fi
