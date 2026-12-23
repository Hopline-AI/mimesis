#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Says what this machine is missing to build mimesis, and how to fix it.
#   scripts/doctor.sh [--json]
#     --json  print {"ok":bool,"checks":[{"id","status","detail","hint"}]} for agents
# Runs every check of specs/0003-toolchain-ci.md. Each one is ok, warn or fail. Changes nothing, needs no root and
# no network. Exit codes: 0 nothing failed; 1 a check failed; 2 usage.
set -uo pipefail # no -e: a check that goes wrong must not stop the others
export LC_ALL=C
unset CDPATH # with it, cd can print where it goes
root="$(cd "$(dirname "$0")/.." && pwd)"
src="${RATTLE_SRC:-$root/../rattle}"
if full="$(cd "$src" 2>/dev/null && pwd)"; then src="$full"; fi
rev="$(cat "$root/RATTLE_REV")"
pins="${MIMESIS_TOOLCHAIN_PINS:-$root/toolchain/pins.tsv}"
# A git hook exports GIT_DIR and friends, and git would then look at that repo instead of the Rattle checkout.
while read -r var; do unset "$var"; done < <(git rev-parse --local-env-vars 2>/dev/null)

json=0
if [[ "$*" == --json ]]; then json=1; elif [[ $# -gt 0 ]]; then echo "usage: scripts/doctor.sh [--json]" >&2; exit 2; fi

failed=0 checks=""
quote() {
  local s="${1//\\/\\\\}"
  printf '"%s"' "${s//\"/\\\"}"
}
# report ID STATUS DETAIL [HINT]
report() {
  local detail="${3//[[:cntrl:]]/ }" hint="${4:-}"
  hint="${hint//[[:cntrl:]]/ }"
  [[ "$2" != fail ]] || failed=1
  if [[ "$json" == 1 ]]; then
    checks+="${checks:+,}{\"id\":\"$1\",\"status\":\"$2\",\"detail\":$(quote "$detail"),\"hint\":$(quote "$hint")}"
  else
    printf '%-4s  %-10s  %s\n' "$2" "$1" "$detail"
    [[ -z "$hint" ]] || printf '      hint: %s\n' "$hint"
  fi
}
gibs=1048576 # KiB in a GiB; /proc/meminfo and df -k count in KiB
gib() { echo "$(($1 / gibs)).$(($1 % gibs * 10 / gibs)) GiB"; }
linux="use x86-64 Linux; on a Mac, a Linux VM (docs/BUILDING-RATTLE.md, On a Mac)"

check_arch() {
  local arch
  arch="$(uname -m)"
  if [[ "$arch" != x86_64 ]]; then
    report arch fail "$arch, Rattle needs x86_64" "$linux"
  elif [[ -e /proc/sys/fs/binfmt_misc/rosetta ]] || grep -qs '^vendor_id.*VirtualApple' /proc/cpuinfo; then
    report arch warn "x86_64, emulated by Rosetta" "fine for development, but never publish benchmark numbers from here"
  else
    report arch ok "$arch"
  fi
}

check_avx2() {
  if [[ ! -r /proc/cpuinfo ]]; then
    report avx2 fail "no /proc/cpuinfo, this is not Linux" "$linux"
  elif grep -qE '^flags.*[[:space:]]avx2([[:space:]]|$)' /proc/cpuinfo; then
    report avx2 ok "the CPU has it"
  else
    report avx2 fail "no avx2 flag in /proc/cpuinfo" "use a CPU with AVX2; a VM must expose the host's"
  fi
}

check_memory() {
  local ram swap has
  if [[ ! -r /proc/meminfo ]]; then report memory fail "no /proc/meminfo, this is not Linux" "$linux"; return; fi
  read -r ram swap < <(awk '{ kib[$1] = $2 } END { print kib["MemTotal:"] + 0, kib["SwapTotal:"] + 0 }' /proc/meminfo)
  has="$(gib "$ram") of RAM, $(gib "$swap") of swap"
  if ((ram < 12 * gibs)); then
    report memory fail "$has" "give this machine 16 GiB of RAM"
  elif ((ram < 16 * gibs || (swap == 0 && ram < 24 * gibs))); then
    report memory warn "$has" "proofs can need more than 16 GiB: add RAM, or swap if there is none"
  else
    report memory ok "$has"
  fi
}

check_disk() {
  local free has
  # Names can contain spaces, so the free space is found by the percentage after it.
  if [[ ! "$(df -Pk "$root" | tail -n 1)" =~ [[:space:]]([0-9]+)[[:space:]]+[0-9]+%[[:space:]] ]]; then
    report disk fail "df does not say how much is free under $root" "keep the repo on a local disk"
    return
  fi
  free="${BASH_REMATCH[1]}"
  has="$(gib "$free") free under $root"
  if ((free < 10 * gibs)); then
    report disk fail "$has" "free some space: at least 10 GiB, better 20 GiB"
  elif ((free < 20 * gibs)); then
    report disk warn "$has" "free some space, better 20 GiB"
  else
    report disk ok "$has"
  fi
}

check_bazel() {
  local want said have rc dead=http://127.0.0.1:1
  local hint="install Bazelisk as bazel: https://github.com/bazelbuild/bazelisk"
  want="$(cat "$root/.bazelversion")"
  if ! command -v bazel >/dev/null; then report bazel fail "not on PATH" "$hint"; return; fi
  # Even --version can make Bazelisk download a whole Bazel. Without a place to put one it stops with an error first,
  # also when bazel is a script that starts Bazelisk. The dead proxy is for when Bazelisk gets its place another way:
  # from a script that sets BAZELISK_HOME, or from BAZELISK_HOME_LINUX.
  said="$(cd "$root" && BAZELISK_HOME=/dev/null HTTP_PROXY=$dead HTTPS_PROXY=$dead NO_PROXY="" no_proxy="" \
    bazel --version 2>&1)"
  if [[ "$said" == *"/dev/null"* || "$said" == *"could not download Bazel"* ]]; then
    have="${USE_BAZEL_VERSION:-}" hint="unset USE_BAZEL_VERSION"
    for rc in "$root/.bazeliskrc" ~/.bazeliskrc; do
      [[ -z "$have" ]] || break
      have="$(awk -F= '{ gsub(/[[:space:]]/, "") } $1 == "USE_BAZEL_VERSION" { v = $2 } END { print v }' "$rc" \
        2>/dev/null)"
      hint="remove USE_BAZEL_VERSION from $rc"
    done
    have="bazel ${have:-$want}"
  else
    have="$(grep '^bazel [0-9]' <<< "$said")"
  fi
  if [[ "$have" == "bazel $want" ]]; then
    report bazel ok "$have"
  else
    report bazel warn "${have:-bazel --version prints no version}, .bazelversion pins $want" "$hint"
  fi
}

check_cc() {
  local bin
  if ! bin="$(command -v gcc || command -v cc)"; then
    report cc fail "no gcc or cc on PATH" "apt install g++"
  # Bazel passes -lstdc++ to every link. gcc comes without that library, and then prints no directory here.
  elif [[ "$("$bin" -print-file-name=libstdc++.so 2>/dev/null)" != */* ]]; then
    report cc fail "$bin finds no libstdc++ to link with" "apt install g++"
  else
    report cc ok "$bin"
  fi
}

check_rattle_src() {
  local have changes
  # Only look: git status likes to rewrite the index and to start the fsmonitor daemon, and in a clone made by
  # fetch-toolchain.sh it downloads old file contents to find renames.
  look() { git --no-optional-locks -c core.fsmonitor=false -C "$src" "$@"; }
  if [[ ! -e "$src/.git" ]]; then
    report rattle_src fail "no Rattle checkout at $src" "scripts/fetch-toolchain.sh --with-source, or set RATTLE_SRC"
  elif ! have="$(look rev-parse HEAD 2>/dev/null)" ||
    ! changes="$(look status --porcelain --no-renames 2>/dev/null)"; then
    report rattle_src fail "$(look status --porcelain --branch -uno 2>&1)" "make this work: git -C \"$src\" status"
  elif [[ "$have" != "$rev" ]]; then
    report rattle_src fail "$src is at $have, RATTLE_REV pins $rev" \
      "git -C \"$src\" fetch origin && git -C \"$src\" checkout $rev"
  elif [[ -n "$changes" ]]; then
    report rattle_src warn "$src is at RATTLE_REV with local changes" "git -C \"$src\" status"
  else
    report rattle_src ok "$src is at RATTLE_REV"
  fi
}

check_rattle_bin() {
  local bin="$src/rattle/build/rattle" want have
  want="$(awk '$1 == rev { print $2; exit }' rev="$rev" "$pins" 2>/dev/null)"
  if [[ ! -f "$bin" || ! -x "$bin" ]]; then
    report rattle_bin fail "no compiler at $bin" "scripts/fetch-toolchain.sh"
    return
  fi
  have="$(sha256sum < "$bin" | cut -d' ' -f1)"
  if [[ -n "$have" && "$have" == "$want" ]]; then
    report rattle_bin ok "$bin has the pinned sha256"
  else
    report rattle_bin fail "sha256 of $bin is ${have:-unknown}, $pins has ${want:-nothing} for $rev" \
      "scripts/fetch-toolchain.sh"
  fi
}

check_override() {
  local command path now
  if [[ -z "${RATTLE_SRC:-}" ]]; then report override ok "RATTLE_SRC is not set"; return; fi
  # Splits the lines into words like Bazel does, and takes the override that "bazel build" uses: a build line wins over
  # a common one, that one over always, and then the last one wins. A line like "common:foo" does not count: Bazel uses
  # it only with --config=foo. Bazel knows ~/ too.
  { read -r command; IFS= read -r path; } < <(awk '
    { text = text $0 "\n" }
    END {
      gsub(/\\\r?\n/, "", text)
      count = split(text, lines, "\n")
      for (n = 1; n <= count; n++) {
        words = quote = ""
        for (i = 1; i <= length(lines[n]); i++) {
          c = substr(lines[n], i, 1)
          if (c == "\\") words = words substr(lines[n], ++i, 1)
          else if (c == quote) quote = ""
          else if (quote != "") words = words c
          else if (c == "#") break
          else if (c ~ /["\047]/) quote = c
          else words = words (c ~ /[[:space:]]/ ? "\n" : c)
        }
        sub(/^\n+/, "", words)
        name = substr(words, 1, index(words, "\n") - 1)
        rank = index("always common build", name)
        if (match(words, /^(always|common|build)\n(.*\n)?--override_module(=|\n+)rattle=/) && rank >= best) {
          best = rank
          command = name
          path = substr(words, RLENGTH + 1)
          sub(/\n.*/, "", path)
        }
      }
      print command "\n" path
    }' "$root/user.bazelrc" 2>/dev/null)
  [[ "$path" != \~/* ]] || path=~/"${path#*/}"
  if [[ "$path" == "$src/rattle" || "$path" -ef "$src/rattle" ]]; then
    report override ok "user.bazelrc points Bazel at $path"
  else
    if [[ -n "$path" ]]; then now="points Bazel at $path"; else now="has no --override_module=rattle=..."; fi
    report override warn "RATTLE_SRC is $src, but user.bazelrc $now" \
      "$(printf 'printf "\\n%%s\\n" %q >> %q' \
        "${command:-common} --override_module=rattle=$(quote "$src/rattle")" "$root/user.bazelrc")"
  fi
}

# The last three are only needed for platform/ (specs/0008-platform.md).
check_sdl3() {
  if [[ -d "$root/third_party/sdl3/prefix/include/SDL3" ]]; then
    report sdl3 ok "third_party/sdl3/prefix"
  else
    report sdl3 warn "no SDL3 in third_party/sdl3/prefix, only platform/ needs it" "scripts/fetch-sdl3.sh"
  fi
}

check_vulkan() {
  if compgen -G "/usr/share/vulkan/icd.d/*.json" >/dev/null || compgen -G "/etc/vulkan/icd.d/*.json" >/dev/null; then
    report vulkan ok "found a driver"
  else
    report vulkan warn "no Vulkan driver, only platform/ needs it" "apt install mesa-vulkan-drivers"
  fi
}

check_glslang() {
  local bin
  if bin="$(command -v glslangValidator)"; then
    report glslang ok "$bin"
  else
    report glslang warn "no glslangValidator on PATH, only platform/ needs it" "apt install glslang-tools"
  fi
}

check_arch
check_avx2
check_memory
check_disk
check_bazel
check_cc
check_rattle_src
check_rattle_bin
check_override
check_sdl3
check_vulkan
check_glslang
if [[ "$json" == 1 ]]; then
  if [[ "$failed" == 0 ]]; then ok=true; else ok=false; fi
  # A path can hold bytes that are not UTF-8, JSON can't.
  printf '{"ok":%s,"checks":[%s]}\n' "$ok" "$checks" | iconv -c -f UTF-8 -t UTF-8
fi
exit "$failed"
