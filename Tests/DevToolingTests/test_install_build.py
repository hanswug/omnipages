# SPDX-License-Identifier: GPL-2.0-only
"""Scripts/install_build.py: preflight refusals, migration, rollback, and never two apps at once."""

import json
import os
from pathlib import Path
import plistlib
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[2]
INSTALL = ROOT / "Scripts" / "install_build.py"
FAKE = Path(__file__).resolve().parent / "Fixtures" / "compare_fake.py"

SETTINGS = """--!strict
local settings: OmniWMSettings = {
    general = {
        systemHyperTrigger = "None",
    },
    workspaceBar = {
        enabled = true,
        hoverPreviewsEnabled = true,
    },
}
return settings
"""

SETTINGS_ON_QUIT = """--!strict
-- saved while quitting
local settings: OmniWMSettings = {
    general = {
        systemHyperTrigger = "None",
    },
    workspaceBar = {
        enabled = true,
        hoverPreviewsEnabled = true,
        height = 28,
    },
}
return settings
"""

BAD_SETTINGS = """local settings = {
    general = {
        systemHyperTrigger = compute(),
    },
}
return settings
"""

WORKSPACES = [
    {"rawName": "1", "displayName": "Code", "layout": "niri"},
    {"rawName": "2", "displayName": "Web", "layout": "dwindle"},
]
DISPLAYS = [
    {
        "name": "Built-in", "innerGap": 8,
        "outerGapLeft": 10, "outerGapRight": 10, "outerGapTop": 10, "outerGapBottom": 10,
    },
]
RULES = [{"id": "rule-1", "appName": "Editor"}]
WINDOWS = [
    {
        "app": {"name": "Editor"}, "workspace": {"rawName": "1"}, "mode": "tiling",
        "scratchpadIndex": None, "frame": {"width": 900, "height": 700},
    },
]


@unittest.skipUnless(sys.platform == "darwin", "Needs macOS")
class InstallBuildTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="omnipages-install-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.home = self.root / "home"
        self.world = self.root / "world"
        self.world.mkdir()
        self.backups = self.root / "backups"
        self.pages = self.bundle(self.home / "Applications/OmniPages.app", "com.hanswug.omnipages", "omnipagesctl", "1")
        self.hw = self.bundle(self.home / "Applications/OmniHW.app", "com.hanswug.OmniHW", "omnihwctl", "1")
        self.built = self.bundle(self.root / "dist/OmniPages.app", "com.hanswug.omnipages", "omnipagesctl", "2")
        self.config = self.home / ".config/omnipages"
        self.config.mkdir(parents=True)
        (self.config / "settings.luau").write_text(SETTINGS)
        (self.config / "extra.txt").write_bytes(b"\x00keep-exact-bytes\xff\n")
        self.write_world(
            apps=[], opened=[], violations=[], commands=[], windows=[], heights=[], helper=0, active=False,
            calls=0, touch_after=10**9, way_back_after=10**9, hang_after=10**9, jitter=False, dead=[], mute=[],
            deaf=[], broken=[], refusing=[], filled_by_hand=False, stubborn=[], unknown=[], late=[], asked=False,
            displays=[], editor=[0, 0, 100, 100],
            dead_versions=[], mute_versions=[], unsigned=[], write_on_quit={},
            live_workspaces={"1": WORKSPACES, "2": WORKSPACES},
            live_displays={"1": DISPLAYS, "2": DISPLAYS},
            live_rules={"1": RULES, "2": RULES},
            live_windows={"1": WINDOWS, "2": WINDOWS},
        )
        self.addCleanup(self.kill_everything)

    def bundle(self, path, identifier, ctl, version="1"):
        (path / "Contents/MacOS").mkdir(parents=True)
        with (path / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump(
                {"CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "OMNIWMGitHash": f"rev{version}"},
                handle,
            )
        stub = path / "Contents/MacOS" / ctl
        stub.write_text(f'#!/bin/sh\nexec "{sys.executable}" -S "{FAKE}" ctl "$0" "$@"\n')
        stub.chmod(0o755)
        return path

    def write_world(self, **state):
        (self.world / "world.json").write_text(json.dumps(state))

    def read_world(self):
        return json.loads((self.world / "world.json").read_text())

    def set(self, **changes):
        self.write_world(**(self.read_world() | changes))

    def environment(self, **overrides):
        def fake(verb):
            return [sys.executable, "-S", str(FAKE), verb]

        compare_tools = {name: fake(name) for name in ("open", "pgrep", "ps", "quit")} | {"alert": ["/usr/bin/true"]}
        install_tools = {name: fake(name) for name in ("codesign", "ditto")}
        return {
            "HOME": str(self.home),
            "PATH": "/usr/bin:/bin",
            "TMPDIR": str(self.root),
            "FAKE_WORLD": str(self.world),
            "COMPARE_TOOLS": json.dumps(compare_tools),
            "INSTALL_TOOLS": json.dumps(install_tools),
            "COMPARE_PATIENCE": "0.5",
            "COMPARE_QUIT_PATIENCE": "1",
            "COMPARE_START_PATIENCE": "1",
            "INSTALL_SETTLE_PATIENCE": "0.6",
            "INSTALL_WINDOWS_PATIENCE": "0.3",
            **overrides,
        }

    def run_install(self, *arguments, **overrides):
        result = subprocess.run(
            [sys.executable, str(INSTALL), "--app", str(self.built), "--backups", str(self.backups), *arguments],
            env=self.environment(**overrides), capture_output=True, text=True, timeout=60, check=False,
        )
        errors = self.world / "errors"
        extra = errors.read_text() if errors.exists() else ""
        return result.returncode, result.stdout + result.stderr + extra

    def launch(self, app):
        subprocess.run(
            [sys.executable, str(FAKE), "open", str(app)], env=self.environment(), check=True, capture_output=True,
        )
        pid = self.read_world()["apps"][-1]["pid"]
        self.set(opened=[])
        return pid

    def alive(self, pid):
        return subprocess.run(["/bin/ps", "-p", str(pid)], capture_output=True).returncode == 0

    def running(self):
        return [(app["name"], app["version"], app["pid"]) for app in self.read_world()["apps"] if self.alive(app["pid"])]

    def kill_everything(self):
        for app in self.read_world()["apps"]:
            if self.alive(app["pid"]):
                os.kill(app["pid"], signal.SIGKILL)

    def snapshot_files(self, folder):
        return {
            str(path.relative_to(folder)): path.read_bytes()
            for path in sorted(folder.rglob("*"))
            if path.is_file()
        }

    def installed_version(self):
        with (self.pages / "Contents/Info.plist").open("rb") as handle:
            return plistlib.load(handle)["CFBundleShortVersionString"]

    def assert_refused_cleanly(self, code, output, pid, before_files):
        self.assertEqual(code, 1, output)
        self.assertIn("Refused", output)
        self.assertTrue(self.alive(pid))
        self.assertEqual(self.running(), [("OmniPages", "1", pid)])
        self.assertEqual(self.installed_version(), "1")
        self.assertEqual(self.snapshot_files(self.config), before_files)
        self.assertFalse(self.backups.exists())
        self.assertEqual(self.read_world()["opened"], [])
        self.assertEqual(self.read_world()["violations"], [])

    def test_install_succeeds_migrates_settings_and_keeps_built_copy(self):
        old_pid = self.launch(self.pages)

        code, output = self.run_install()

        self.assertEqual(code, 0, output)
        self.assertIn("Installed OmniPages 2 (rev2)", output)
        self.assertIn("windows: same", output)
        self.assertIn("removed general.systemHyperTrigger", output)
        self.assertFalse(self.alive(old_pid))
        self.assertEqual(self.installed_version(), "2")
        self.assertTrue(self.built.is_dir())
        running = self.running()
        self.assertEqual([(name, version) for name, version, _ in running], [("OmniPages", "2")])
        self.assertEqual(self.read_world()["violations"], [])
        migrated = (self.config / "settings.luau").read_text()
        self.assertNotIn("systemHyperTrigger", migrated)
        self.assertNotIn("hoverPreviewsEnabled", migrated)
        backups = list(self.backups.iterdir())
        self.assertEqual(len(backups), 1)
        with zipfile.ZipFile(backups[0] / "OmniPages.app.zip") as archive:
            info = plistlib.loads(archive.read("OmniPages.app/Contents/Info.plist"))
            self.assertEqual(info["CFBundleShortVersionString"], "1")
        self.assertEqual((backups[0] / "config/settings.luau").read_text(), SETTINGS)
        self.assertEqual(self.read_world()["ditto_calls"][0][:3], ["-c", "-k", "--keepParent"])

    def test_it_finishes_when_the_terminal_it_was_started_from_goes(self):
        self.launch(self.pages)
        process = subprocess.Popen(
            [sys.executable, str(INSTALL), "--app", str(self.built), "--backups", str(self.backups)],
            env=self.environment(), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
        )
        deadline = time.monotonic() + 20
        while not list(self.root.rglob("OmniPages.app.zip")) and time.monotonic() < deadline:
            time.sleep(0.02)
        os.killpg(process.pid, signal.SIGKILL)
        process.stdout.close()
        process.wait()

        while time.monotonic() < deadline:
            logs = list(self.backups.glob("*/install.log"))
            if logs and "Backup kept in" in logs[0].read_text():
                break
            time.sleep(0.05)
        self.assertEqual([version for _, version, _ in self.running()], ["2"])
        self.assertEqual(self.read_world()["violations"], [])

    def test_refuses_missing_build(self):
        pid = self.launch(self.pages)
        before = self.snapshot_files(self.config)

        code, output = self.run_install("--app", str(self.root / "missing/OmniPages.app"))

        self.assert_refused_cleanly(code, output, pid, before)

    def test_refuses_unsigned_build(self):
        pid = self.launch(self.pages)
        before = self.snapshot_files(self.config)
        self.set(unsigned=[str(self.built)])

        code, output = self.run_install()

        self.assert_refused_cleanly(code, output, pid, before)
        self.assertIn("codesign", output)

    def test_refuses_wrong_bundle_id(self):
        pid = self.launch(self.pages)
        before = self.snapshot_files(self.config)
        wrong = self.bundle(self.root / "dist/Other.app", "com.hanswug.OmniHW", "omnihwctl", "2")

        code, output = self.run_install("--app", str(wrong))

        self.assert_refused_cleanly(code, output, pid, before)
        self.assertIn("com.hanswug.OmniHW", output)

    def test_refuses_when_omnihw_is_running(self):
        hw_pid = self.launch(self.hw)
        before = self.snapshot_files(self.config)

        code, output = self.run_install()

        self.assertEqual(code, 1, output)
        self.assertIn("OmniHW is running", output)
        self.assertEqual(self.running(), [("OmniHW", "1", hw_pid)])
        self.assertEqual(self.snapshot_files(self.config), before)
        self.assertFalse(self.backups.exists())
        self.assertEqual(self.read_world()["opened"], [])

    def test_refuses_when_live_app_is_not_running(self):
        before = self.snapshot_files(self.config)

        code, output = self.run_install()

        self.assertEqual(code, 1, output)
        self.assertIn("not running", output)
        self.assertEqual(self.running(), [])
        self.assertEqual(self.snapshot_files(self.config), before)
        self.assertFalse(self.backups.exists())

    def test_refuses_when_live_app_does_not_answer(self):
        pid = self.launch(self.pages)
        before = self.snapshot_files(self.config)
        self.set(mute=[str(self.pages)])

        code, output = self.run_install()

        self.assert_refused_cleanly(code, output, pid, before)
        self.assertIn("not answering", output)

    def test_refuses_when_migration_would_refuse(self):
        (self.config / "settings.luau").write_text(BAD_SETTINGS)
        pid = self.launch(self.pages)
        before = self.snapshot_files(self.config)

        code, output = self.run_install()

        self.assert_refused_cleanly(code, output, pid, before)
        self.assertIn("migration refused", output)

    def test_goes_back_when_new_app_does_not_start_and_restores_settings_byte_for_byte(self):
        self.launch(self.pages)
        before = self.snapshot_files(self.config)
        self.set(dead_versions=["2"])

        code, output = self.run_install()

        self.assertEqual(code, 1, output)
        self.assertIn("Going back", output)
        self.assertIn("Restored previous OmniPages", output)
        self.assertEqual(self.installed_version(), "1")
        self.assertEqual([(name, version) for name, version, _ in self.running()], [("OmniPages", "1")])
        self.assertEqual(self.snapshot_files(self.config), before)
        self.assertEqual(self.read_world()["violations"], [])

    def test_goes_back_when_workspaces_differ_and_restores_settings_byte_for_byte(self):
        self.launch(self.pages)
        before = self.snapshot_files(self.config)
        self.set(live_workspaces={"1": WORKSPACES, "2": [{"rawName": "1", "displayName": "Code", "layout": "niri"}]})

        code, output = self.run_install()

        self.assertEqual(code, 1, output)
        self.assertIn("Going back", output)
        self.assertEqual(self.installed_version(), "1")
        self.assertEqual([(name, version) for name, version, _ in self.running()], [("OmniPages", "1")])
        self.assertEqual(self.snapshot_files(self.config), before)
        self.assertEqual(self.read_world()["violations"], [])

    def test_settings_written_while_quitting_survive_install(self):
        self.launch(self.pages)
        self.set(write_on_quit={"1": {"path": str(self.config / "settings.luau"), "text": SETTINGS_ON_QUIT}})

        code, output = self.run_install()

        self.assertEqual(code, 0, output)
        migrated = (self.config / "settings.luau").read_text()
        self.assertIn("saved while quitting", migrated)
        self.assertIn("height = 28", migrated)
        self.assertNotIn("systemHyperTrigger", migrated)
        backups = list(self.backups.iterdir())
        self.assertEqual((backups[0] / "config/settings.luau").read_text(), SETTINGS_ON_QUIT)
        self.assertEqual(self.read_world()["violations"], [])

    def test_settings_written_while_quitting_survive_rollback(self):
        self.launch(self.pages)
        self.set(
            dead_versions=["2"],
            write_on_quit={"1": {"path": str(self.config / "settings.luau"), "text": SETTINGS_ON_QUIT}},
        )

        code, output = self.run_install()

        self.assertEqual(code, 1, output)
        self.assertEqual((self.config / "settings.luau").read_text(), SETTINGS_ON_QUIT)
        self.assertEqual(self.read_world()["violations"], [])

    def test_window_difference_is_only_reported(self):
        self.launch(self.pages)
        self.set(live_windows={"1": WINDOWS, "2": []})

        code, output = self.run_install()

        self.assertEqual(code, 0, output)
        self.assertIn("windows: different", output)
        self.assertEqual([(name, version) for name, version, _ in self.running()], [("OmniPages", "2")])
        self.assertEqual(self.read_world()["violations"], [])

    def test_exits_2_with_manual_instructions_when_rollback_fails(self):
        self.launch(self.pages)
        self.set(dead_versions=["2", "1"])

        code, output = self.run_install()

        self.assertEqual(code, 2, output)
        self.assertIn("Could not restore automatically", output)
        self.assertIn("OmniPages.app.zip", output)
        self.assertEqual(self.read_world()["violations"], [])

    def test_respects_xdg_config_home(self):
        xdg = self.root / "xdg"
        (xdg / "omnipages").mkdir(parents=True)
        (xdg / "omnipages/settings.luau").write_text(SETTINGS)
        self.launch(self.pages)

        code, output = self.run_install(XDG_CONFIG_HOME=str(xdg))

        self.assertEqual(code, 0, output)
        self.assertNotIn("systemHyperTrigger", (xdg / "omnipages/settings.luau").read_text())
        self.assertIn("systemHyperTrigger", (self.config / "settings.luau").read_text())


if __name__ == "__main__":
    unittest.main()
