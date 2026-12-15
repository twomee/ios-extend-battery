"""Run the package maintainer scripts against stub jailbreak tools.

The scripts must never fail package configuration or removal because of the
optional root reader, and must use RootHide's root-relative paths when the
`jbroot` tool is present. The rootless /var/jb branch cannot be simulated
without writing to /var, so it is covered by the static layout test.
"""

import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1] / "producerprobe/layout/DEBIAN"
SERVICE = "com.twomee.unplugged.process-reader"
COLLECTOR = "launchctl kickstart -k system/com.apple.PerfPowerServices"


class InstallScriptTests(unittest.TestCase):
    def setUp(self):
        if Path("/var/jb").exists():
            self.skipTest("host has a real /var/jb layout")
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "calls.log"
        self.log.touch()

    def tearDown(self):
        self.tmp.cleanup()

    def stub(self, name, body):
        path = self.bin / name
        path.write_text(f'#!/bin/sh\necho "{name} $*" >> "{self.log}"\n{body}\n')
        path.chmod(path.stat().st_mode | stat.S_IEXEC)
        return path

    def roothide(self, launchctl="exit 0", reader="exit 0"):
        # jbroot maps a root-relative path into the random jailbreak directory.
        self.stub("jbroot", f'echo "{self.root}/jb$1"')
        self.stub("launchctl", launchctl)
        target = self.root / "jb/usr/libexec"
        target.mkdir(parents=True)
        reader_path = target / "ieb-process-reader"
        reader_path.write_text(f'#!/bin/sh\necho "reader $*" >> "{self.log}"\n{reader}\n')
        reader_path.chmod(0o755)

    def run_script(self, name, *args):
        env = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.root)}
        return subprocess.run(
            ["/bin/sh", str(SCRIPTS / name), *args], env=env, capture_output=True, text=True, check=False
        )

    def calls(self):
        return self.log.read_text().splitlines()

    def test_roothide_configure_uses_root_relative_paths(self):
        self.roothide(launchctl='[ "$1" = print ] && exit 1; exit 0')
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"launchctl bootstrap system /Library/LaunchDaemons/{SERVICE}.plist", self.calls())
        self.assertIn("reader --check-service", self.calls())
        self.assertNotIn("bootout", "\n".join(self.calls()))
        self.assertEqual(result.stderr, "")

    def test_running_service_is_replaced(self):
        self.roothide()
        self.assertEqual(self.run_script("postinst", "configure").returncode, 0)
        calls = self.calls()
        self.assertLess(calls.index(f"launchctl bootout system/{SERVICE}"),
                        calls.index(f"launchctl bootstrap system /Library/LaunchDaemons/{SERVICE}.plist"))

    def test_failed_bootstrap_does_not_fail_install(self):
        self.roothide(launchctl='[ "$1" = bootstrap ] && exit 5; [ "$1" = print ] && exit 1; exit 0')
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0)
        self.assertIn("could not register the root reader", result.stderr)
        self.assertNotIn("reader --check-service", self.calls())

    def test_failed_self_check_does_not_fail_install(self):
        self.roothide(launchctl='[ "$1" = print ] && exit 1; exit 0', reader="exit 69")
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0)
        self.assertIn("root reader self-check failed", result.stderr)

    def test_unknown_layout_does_not_fail_install(self):
        self.stub("launchctl", "exit 0")
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0)
        self.assertIn("unrecognized jailbreak layout", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_postinst_ignores_other_actions(self):
        self.roothide()
        for action in ("abort-upgrade", "abort-remove", ""):
            self.assertEqual(self.run_script("postinst", action).returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_prerm_stops_service_on_remove_and_upgrade(self):
        self.roothide()
        for action in ("remove", "upgrade", "deconfigure"):
            self.assertEqual(self.run_script("prerm", action).returncode, 0)
        self.assertEqual(self.calls().count(f"launchctl bootout system/{SERVICE}"), 3)

    def test_failed_bootout_does_not_block_removal(self):
        self.roothide(launchctl='[ "$1" = bootout ] && exit 3; exit 0')
        result = self.run_script("prerm", "remove")
        self.assertEqual(result.returncode, 0)
        self.assertIn("could not stop the root reader", result.stderr)

    def test_prerm_ignores_other_actions(self):
        self.roothide()
        self.assertEqual(self.run_script("prerm", "failed-upgrade").returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_prerm_without_launchctl_does_not_fail(self):
        result = self.run_script("prerm", "remove")
        self.assertEqual(result.returncode, 0)
        self.assertIn("launchctl unavailable", result.stderr)


    def test_configure_restarts_collector_before_registering_reader(self):
        # The collector loads only when PerfPowerServices starts; without the
        # restart, plug and unplug are not recorded until the next reboot.
        self.roothide(launchctl='[ "$1" = print ] && exit 1; exit 0')
        self.assertEqual(self.run_script("postinst", "configure").returncode, 0)
        calls = self.calls()
        self.assertLess(calls.index(COLLECTOR),
                        calls.index(f"launchctl bootstrap system /Library/LaunchDaemons/{SERVICE}.plist"))

    def test_collector_restart_falls_back_to_killall(self):
        self.roothide(launchctl='[ "$1" = kickstart ] && exit 113; [ "$1" = print ] && exit 1; exit 0')
        self.stub("killall", "exit 0")
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0)
        self.assertIn("killall PerfPowerServices", self.calls())
        self.assertNotIn("could not restart", result.stderr)

    def test_failed_collector_restart_warns_and_still_registers_reader(self):
        self.roothide(launchctl='[ "$1" = kickstart ] && exit 113; [ "$1" = print ] && exit 1; exit 0')
        self.stub("killall", "exit 1")
        result = self.run_script("postinst", "configure")
        self.assertEqual(result.returncode, 0)
        self.assertIn("could not restart PerfPowerServices", result.stderr)
        self.assertIn(f"launchctl bootstrap system /Library/LaunchDaemons/{SERVICE}.plist", self.calls())

    def test_postrm_restarts_collector_on_remove_and_purge(self):
        self.roothide()
        for action in ("remove", "purge"):
            self.assertEqual(self.run_script("postrm", action).returncode, 0)
        self.assertEqual(self.calls().count(COLLECTOR), 2)

    def test_postrm_leaves_collector_alone_on_upgrade(self):
        self.roothide()
        for action in ("upgrade", "failed-upgrade", "abort-install", ""):
            self.assertEqual(self.run_script("postrm", action).returncode, 0)
        self.assertEqual(self.calls(), [])

    def test_postrm_failure_never_blocks_removal(self):
        self.roothide(launchctl="exit 5")
        self.stub("killall", "exit 1")
        result = self.run_script("postrm", "remove")
        self.assertEqual(result.returncode, 0)
        self.assertIn("unloads at the next reboot", result.stderr)

    def test_postrm_without_jailbreak_tools_does_not_fail(self):
        result = self.run_script("postrm", "remove")
        self.assertEqual(result.returncode, 0)
        self.assertIn("next reboot", result.stderr)

if __name__ == "__main__":
    unittest.main()
