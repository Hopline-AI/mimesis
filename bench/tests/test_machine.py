# Copyright 2026 Hopline Private Limited
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Runs bench/lib/machine.sh on fake /proc and /sys trees and stub commands: what it records, and what it refuses."""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from stubs import CPUINFO, GPU, environment, fake_root, stub_tools

MACHINE = Path(__file__).resolve().parent.parent / "lib" / "machine.sh"


class Machine(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.bin = stub_tools(self.tmp / "bin")
        self.root = fake_root(self.tmp / "root")

    def machine(self, *flags, root=None, **stub):
        """machine.sh's exit code, stdout, stderr and machine.json (None if it wrote none)."""
        root = root or self.root
        out = self.tmp / "machine.json"
        out.unlink(missing_ok=True)
        done = subprocess.run(["bash", MACHINE, *flags, out], env=environment(self.bin, root, **stub),
                              capture_output=True, text=True)
        return done.returncode, done.stdout, done.stderr, json.loads(out.read_text()) if out.exists() else None

    def assertRefused(self, why, *flags, root=None, **stub):
        code, stdout, stderr, _ = self.machine(*flags, root=root, **stub)
        self.assertEqual((code, stdout), (1, ""), stderr)
        self.assertIn(why, stderr)
        self.assertIn("refusing to run", stderr)

    def assertUnpublishable(self, *flags, root=None, **stub):
        code, stdout, stderr, _ = self.machine(*flags, root=root, **stub)
        self.assertEqual((code, stdout), (0, "false\n"), stderr)

    def test_bare_metal_x86_is_publishable_and_described(self):
        code, stdout, stderr, machine = self.machine()
        self.assertEqual((code, stdout, stderr), (0, "true\n", ""))
        self.assertEqual(machine, {
            "cpu": "Intel(R) Core(TM) i7-1165G7 @ 2.80GHz", "arch": "x86_64", "cores": 2, "smt": True,
            "governor": "performance", "turbo": True, "kernel": "6.8.0-stub", "ram_gb": 16, "gpu": GPU,
            "gpu_driver": "Mesa 24.0.5", "virt": "none",
        })

    def test_a_cpu_that_is_not_x86_64_is_refused(self):
        self.assertRefused("the CPU is aarch64, not x86_64", arch="aarch64")
        self.assertRefused("the CPU is arm64, not x86_64", "--allow-noisy", arch="arm64")
        self.assertUnpublishable("--allow-vm", arch="arm64")

    def test_rosetta_is_refused_by_its_binfmt_entry(self):
        root = fake_root(self.tmp / "rosetta")
        (root / "proc/sys/fs/binfmt_misc/rosetta").write_text("enabled\n")
        self.assertRefused("Rosetta is registered", root=root)
        self.assertUnpublishable("--allow-vm", root=root)

    def test_rosetta_is_refused_by_its_cpu_vendor(self):
        root = fake_root(self.tmp / "apple", cpuinfo=CPUINFO.replace("GenuineIntel", "VirtualApple"))
        self.assertRefused("the CPU vendor is VirtualApple", root=root)
        self.assertUnpublishable("--allow-vm", root=root)

    def test_a_hypervisor_or_container_is_refused(self):
        for virt in ("kvm", "microsoft", "docker", "wsl"):
            self.assertRefused(f"systemd-detect-virt says {virt}, not none", virt=virt)
        self.assertRefused("systemd-detect-virt says kvm", "--allow-noisy", virt="kvm")
        self.assertUnpublishable("--allow-vm", virt="kvm")

    def test_a_machine_that_cannot_tell_is_refused(self):
        self.assertRefused("systemd-detect-virt says unknown, not none", virt="")
        self.assertUnpublishable("--allow-vm", virt="")

    def test_a_noisy_governor_is_refused(self):
        root = fake_root(self.tmp / "noisy", governors=("performance", "powersave", "performance", "performance"))
        self.assertRefused("the CPU governor is performance,powersave, not performance", root=root)
        self.assertUnpublishable("--allow-noisy", root=root)
        self.assertUnpublishable("--allow-vm", root=root)
        root = fake_root(self.tmp / "nogovernor", governors=())
        self.assertRefused("the CPU governor is unknown, not performance", root=root)

    def test_turbo(self):
        for no_turbo, turbo in (("0", True), ("1", False), (None, None)):
            root = fake_root(self.tmp / f"root-{no_turbo}", no_turbo=no_turbo)
            self.assertEqual(self.machine(root=root)[3]["turbo"], turbo)
        root = fake_root(self.tmp / "amd", no_turbo=None)
        (root / "sys/devices/system/cpu/cpufreq").mkdir()
        (root / "sys/devices/system/cpu/cpufreq/boost").write_text("1\n")
        self.assertEqual(self.machine(root=root)[3]["turbo"], True)

    def test_without_cpuinfo_or_a_gpu(self):
        root = fake_root(self.tmp / "bare", cpuinfo=None)
        code, stdout, _, machine = self.machine(root=root, gpu="")
        self.assertEqual((code, stdout), (0, "true\n"))
        self.assertEqual((machine["cpu"], machine["cores"], machine["smt"]), ("unknown", 6, False))
        self.assertEqual((machine["gpu"], machine["gpu_driver"]), ("unknown", "unknown"))

    def test_usage(self):
        self.assertEqual(self.machine("--allow-everything")[0], 2)
        done = subprocess.run(["bash", MACHINE], capture_output=True, text=True)
        self.assertEqual(done.returncode, 2)


if __name__ == "__main__":
    unittest.main()
