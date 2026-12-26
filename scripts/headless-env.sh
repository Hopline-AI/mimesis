#!/usr/bin/env bash
# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The environment for headless rendering on lavapipe, Mesa's software Vulkan driver (specs/0008-platform.md,
# "Headless mode"): VK_DRIVER_FILES and VK_ICD_FILENAMES name lavapipe's ICD, SDL_VIDEO_DRIVER=offscreen gives SDL_GPU
# a Vulkan surface with no display, and SDL_AUDIO_DRIVER=dummy discards sound.
#   source scripts/headless-env.sh       sets them in this shell
#   scripts/headless-env.sh <command>    runs the command with them
# scripts/install-mesa.sh installs lavapipe. Its ICD file is lvp_icd.json in Mesa 25 and lvp_icd.<arch>.json before.

sourced=0
if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then sourced=1; fi
icd=""
for f in /usr/share/vulkan/icd.d/lvp_icd.json "/usr/share/vulkan/icd.d/lvp_icd.$(uname -m).json"; do
  if [[ -f "$f" ]]; then
    icd="$f"
    break
  fi
done
if [[ -z "$icd" ]]; then
  echo "headless-env.sh: no lavapipe ICD in /usr/share/vulkan/icd.d: run scripts/install-mesa.sh" >&2
  if ((sourced)); then return 1; fi
  exit 1
fi
export VK_DRIVER_FILES="$icd" VK_ICD_FILENAMES="$icd" SDL_VIDEO_DRIVER=offscreen SDL_AUDIO_DRIVER=dummy
unset icd f
if ((!sourced && $# > 0)); then
  unset sourced
  exec "$@"
fi
unset sourced
