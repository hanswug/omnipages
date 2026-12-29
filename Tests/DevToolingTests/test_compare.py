import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]
COMPARE = ROOT / "Scripts" / "compare" / "compare.py"
FAKE = Path(__file__).resolve().parent / "Fixtures" / "compare_fake.py"
SOME = "closing"
PATIENCE = 30


@unittest.skipUnless(sys.platform == "darwin", "Needs macOS")
class CompareTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="omnipages-compare-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.home = self.root / "home"
        self.world = self.root / "world"
        self.world.mkdir()
        self.out = self.root / "out"
        self.recording = self.root / "recording.json"
        self.hw = self.bundle(self.home / "Applications/OmniHW.app", "com.hanswug.OmniHW", "omnihwctl")
        self.pages = self.bundle(self.home / "Applications/OmniPages.app", "com.hanswug.omnipages", "omnipagesctl")
        self.built = self.bundle(self.root / "dist/OmniPages.app", "com.hanswug.omnipages", "omnipagesctl")
        for folder in (".config/omnipages", ".config/omnihw", ".local/state/omnipages", ".local/state/omnihw"):
            (self.home / folder).mkdir(parents=True)
            (self.home / folder / "his").write_text(folder)
        self.kept = self.home / ".local/state/omnipages-way-back/kept"
        self.kept.parent.mkdir(parents=True)
        self.kept.write_text("")
        display = {
            "uuid": "AAAAAAAA-0000-4000-8000-000000000000", "name": "Fake", "main": True,
            "frame": [0, 0, 1920, 1080], "scale": 1, "visible": [0, 30, 1920, 1050],
        }
        self.write_world(
            apps=[], opened=[], violations=[], commands=[], windows=[], heights=[], helper=0, active=False,
            calls=0, touch_after=10**9, way_back_after=10**9, hang_after=10**9, jitter=False, dead=[], mute=[],
            deaf=[], broken=[], refusing=[], filled_by_hand=False, stubborn=[], unknown=[], late=[], asked=False, displays=[display], editor=[5, 40, 800, 600],
        )
        self.addCleanup(self.kill_everything)

    def bundle(self, path, identifier, ctl):
        (path / "Contents/MacOS").mkdir(parents=True)
        with (path / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump({"CFBundleIdentifier": identifier, "CFBundleShortVersionString": "1"}, handle)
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

        tools = {name: fake(name) for name in ("open", "pgrep", "ps", "quit")} | {"alert": ["/usr/bin/true"]}
        return {
            "HOME": str(self.home),
            "PATH": "/usr/bin:/bin",
            "TMPDIR": str(self.root),
            "FAKE_WORLD": str(self.world),
            "COMPARE_TOOLS": json.dumps(tools),
            "COMPARE_HELPER": str(self.root / "Windows.app"),
            "COMPARE_OUT": str(self.out),
            "COMPARE_COUNTDOWN": "0",
            "COMPARE_POLL": "0.01",
            "COMPARE_SETTLE_SECONDS": "3",
            "COMPARE_PATIENCE": "1",
            "COMPARE_QUIT_PATIENCE": "1",
            "COMPARE_START_PATIENCE": "3",
            "COMPARE_RESCUE_PAUSES": "0",
            **overrides,
        }

    def command(self, mode, *arguments, only=SOME):
        command = [sys.executable, str(COMPARE), mode, "--recording", str(self.recording), *arguments]
        if only:
            command += ["--only", only]
        return command

    def run_compare(self, mode, *arguments, only=SOME, **overrides):
        result = subprocess.run(
            self.command(mode, *arguments, only=only), env=self.environment(**overrides),
            capture_output=True, text=True, timeout=120, check=False,
        )
        return result.returncode, result.stdout + result.stderr + self.errors()

    def errors(self):
        errors = self.world / "errors"
        return errors.read_text() if errors.exists() else ""

    def launch(self, app):
        subprocess.run(
            [sys.executable, str(FAKE), "open", str(app)], env=self.environment(), check=True, capture_output=True
        )
        pid = self.read_world()["apps"][-1]["pid"]
        self.set(opened=[])
        return pid

    def alive(self, pid):
        return subprocess.run(["/bin/ps", "-p", str(pid)], capture_output=True).returncode == 0

    def running(self):
        return [(app["path"], app["env"]) for app in self.read_world()["apps"] if self.alive(app["pid"])]

    def kill_everything(self):
        for app in self.read_world()["apps"]:
            if self.alive(app["pid"]):
                os.kill(app["pid"], signal.SIGKILL)

    def wait_until(self, condition, message):
        deadline = time.monotonic() + PATIENCE
        while not condition():
            if time.monotonic() > deadline:
                self.fail(f"{message}\n{self.journal()}\n{self.errors()}")
            time.sleep(0.05)

    def journal(self):
        journal = self.out / "guardian.log"
        return journal.read_text() if journal.exists() else ""

    def assert_back_on(self, app):
        """Exactly the user's app runs again, started without the comparison's settings."""
        self.assertEqual(self.running(), [(str(app), {})], self.journal())
        self.assertEqual(self.read_world()["violations"], [])

    def record(self, only=SOME):
        code, output = self.run_compare("record", only=only)
        self.assertEqual(code, 0, output)
        return output

    def hashes(self):
        return {
            str(path.relative_to(self.home)): hashlib.sha256(path.read_bytes()).hexdigest()
            for folder in (".config", ".local/state")
            for path in sorted((self.home / folder).rglob("*"))
            if path.is_file()
        }

    def test_a_recording_of_omnihw_and_an_equal_omnipages_are_quiet_and_leave_everything_as_it_was(self):
        self.launch(self.pages)
        before = self.hashes()

        self.record()
        code, output = self.run_compare("compare", "--app", str(self.built))

        self.assertEqual(code, 0, output)
        self.assertIn("EQUAL: 1 scenarios, 5 steps", output)
        self.assertIn("Your windows, workspaces and layouts are as before.", output)
        self.assert_back_on(self.pages)
        self.assertEqual(self.hashes(), before)
        state = self.read_world()
        self.assertIn(str(self.built), state["opened"])
        # The only things said to the user's own app are about getting the view back.
        for name, settings, command in state["commands"]:
            if settings == "live":
                self.assertRegex(command, "^(switch-workspace|focus ow_)")

    def test_a_change_in_behaviour_is_named_with_the_step_the_window_and_both_frames(self):
        self.launch(self.pages)
        self.record()
        self.set(broken=[str(self.built)])

        code, output = self.run_compare("compare", "--app", str(self.built))

        self.assertEqual(code, 1, output)
        self.assertIn("closing, step 1 (open 5):", output)
        self.assertRegex(output, r"window 2: expected at 416,46 size 400x(\d+), is at 419,46 size 400x\1\n")
        self.assertNotIn("closing, step 2", output)
        self.assert_back_on(self.pages)

    def test_a_command_only_one_app_refuses_is_a_difference(self):
        self.launch(self.pages)
        self.record()
        self.set(refusing=[str(self.pages)])

        code, output = self.run_compare("compare")

        self.assertEqual(code, 1, output)
        self.assertIn("command: expected done, is refused", output)

    def test_a_scratchpad_filled_by_hand_is_filled_again(self):
        self.set(filled_by_hand=True)
        self.launch(self.pages)

        code, output = self.run_compare("twice")

        self.assertEqual(code, 0, output)
        self.assertIn(["OmniPages", "live", "assign-to-scratchpad ow_11 3"], self.read_world()["commands"])
        self.assertIn("Your windows, workspaces and layouts are as before.", output)

    def test_sabotaging_the_gap_is_heard(self):
        self.launch(self.pages)
        self.record()

        code, output = self.run_compare("compare", "--sabotage")

        self.assertEqual(code, 1, output)
        self.assertIn("SABOTAGE", output)
        self.assertRegex(output, r"window 1: expected at 8,46 [^\n]*, is at 9,46 ")

    def test_each_app_gets_the_names_it_knows_for_the_same_sizes(self):
        sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Scripts/compare"))
        import compare

        old, new = compare.settings_for("OmniHW"), compare.settings_for("OmniPages")

        self.assertIn("containerPrimarySpanPresets", old)
        self.assertNotIn("sizing = ", old)
        self.assertIn("sizing = ", new)
        self.assertNotIn("containerPrimarySpanPresets", new)
        sizes = "0.25, 0.3333333333333333, 0.5, 0.6666666666666666, 0.75"
        self.assertIn(sizes, old)
        self.assertIn(sizes, new)

    def test_one_app_twice_is_quiet(self):
        self.launch(self.pages)

        code, output = self.run_compare("twice")

        self.assertEqual(code, 0, output)
        self.assertIn("EQUAL", output)
        self.assert_back_on(self.pages)

    def test_other_displays_are_refused_before_anything_is_quit(self):
        self.record_without_a_window_manager()
        pid = self.launch(self.pages)
        displays = self.read_world()["displays"]
        displays[0]["frame"] = [0, 0, 1512, 982]
        self.set(displays=displays)

        code, output = self.run_compare("compare")

        self.assertEqual(code, 3, output)
        self.assertIn("made on other displays", output)
        self.assertTrue(self.alive(pid))
        self.assertEqual(self.read_world()["opened"], [])

    def record_without_a_window_manager(self):
        self.record()
        self.assertEqual(self.running(), [])

    def test_a_recording_that_lacks_a_scenario_is_refused(self):
        self.record(only="padding")

        code, output = self.run_compare("compare", only=None)

        self.assertEqual(code, 3, output)
        self.assertIn("the recording lacks", output)

    def test_every_scenario_can_be_played(self):
        self.launch(self.pages)

        code, output = self.run_compare("twice", only=None)

        self.assertEqual(code, 0, output)
        last = json.loads((self.out / "last-run.json").read_text())
        steps = [step for scenario in last["runs"][0] for step in scenario["steps"]]
        self.assertGreater(len(steps), 90)
        self.assertFalse([step for step in steps if "timeout" in step])

    def test_a_recording_from_other_scenarios_is_refused(self):
        self.record_without_a_window_manager()
        recording = json.loads(self.recording.read_text())
        self.recording.write_text(json.dumps(recording | {"made_of": "older"}))

        code, output = self.run_compare("compare")

        self.assertEqual(code, 3, output)
        self.assertIn("changed since the recording", output)

    def test_a_way_back_trial_or_an_unkept_omnipages_is_refused(self):
        pid = self.launch(self.pages)
        (self.kept.parent / "armed").write_text("1")
        code, output = self.run_compare("twice")
        self.assertEqual(code, 3, output)
        self.assertIn("trial", output)

        (self.kept.parent / "armed").unlink()
        self.kept.unlink()
        code, output = self.run_compare("twice")
        self.assertEqual(code, 3, output)
        self.assertIn("keep", output)
        self.assertTrue(self.alive(pid))
        self.assertEqual(self.read_world()["opened"], [])

    def test_touching_the_machine_stops_the_run_and_restores(self):
        self.launch(self.pages)
        self.set(touch_after=12)

        code, output = self.run_compare("twice")

        self.assertEqual(code, 4, output)
        self.assertIn("you touched", output)
        self.assert_back_on(self.pages)

    def test_windows_that_never_stop_moving_time_out(self):
        self.launch(self.pages)
        self.set(jitter=True)

        code, output = self.run_compare("twice", COMPARE_SETTLE_SECONDS="1")

        self.assertEqual(code, 5, output)
        self.assertIn("kept moving", output)
        last = json.loads((self.out / "last-run.json").read_text())
        self.assertIn("timeout", last["runs"][0][0]["steps"][-1])
        self.assert_back_on(self.pages)

    def test_a_command_the_app_no_longer_knows_is_not_equal(self):
        self.launch(self.pages)
        self.record()
        self.set(unknown=["focus left"])

        code, output = self.run_compare("compare")

        self.assertEqual(code, 6, output)
        self.assertIn("would not take 'command focus left'", output)
        self.assert_back_on(self.pages)

    def test_an_app_that_drops_the_test_settings_is_stopped(self):
        self.launch(self.hw)
        self.set(deaf=[str(self.built)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 6, output)
        self.assertIn("did not take the test settings", output)
        self.assert_back_on(self.hw)

    def test_an_app_that_does_not_start_is_not_equal_and_the_users_returns(self):
        self.launch(self.pages)
        self.set(dead=[str(self.built)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 6, output)
        self.assertIn("did not start", output)
        self.assert_back_on(self.pages)

    def test_when_the_users_app_does_not_come_back_omnihw_is_started(self):
        self.launch(self.pages)
        self.set(dead=[str(self.pages)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 0, output)
        self.assertIn("Started OmniHW instead.", output)
        self.assert_back_on(self.hw)

    def test_when_nothing_comes_back_it_says_so(self):
        self.launch(self.pages)
        self.set(dead=[str(self.pages), str(self.hw)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 7, output)
        self.assertIn("NOT RESTORED", output)

    def test_when_the_guardian_itself_fails_omnihw_replaces_the_app_under_test(self):
        self.launch(self.pages)
        self.set(hang_after=12)
        process = subprocess.Popen(
            self.command("twice", "--app", str(self.built)), env=self.environment(),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        self.addCleanup(process.wait)
        self.wait_until(lambda: self.read_world()["calls"] > 12, "the run never reached the windows")
        shutil.rmtree(self.pages)

        os.kill(int((self.out / "worker.pid").read_text()), signal.SIGKILL)

        self.wait_until(self.restored, "not restored")
        self.assertIn("the guardian failed", self.journal())
        self.assert_back_on(self.hw)

    def test_an_app_that_will_not_quit_is_killed_and_floating_windows_rescued(self):
        self.launch(self.pages)
        self.set(stubborn=[str(self.built)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 0, output)
        self.assert_back_on(self.pages)
        self.assertIn(["OmniPages", "live", "rescue-offscreen-windows"], self.read_world()["commands"])

    def test_a_users_app_that_had_to_be_killed_gets_its_floating_windows_rescued(self):
        self.launch(self.pages)
        self.set(stubborn=[str(self.pages)])

        code, output = self.run_compare("twice", "--app", str(self.built))

        self.assertEqual(code, 0, output)
        self.assertIn("did not quit by itself and was killed", output)
        self.assertIn(["OmniPages", "live", "rescue-offscreen-windows"], self.read_world()["commands"])
        self.assert_back_on(self.pages)

    def test_using_the_way_back_during_a_run_ends_on_omnihw(self):
        self.launch(self.pages)
        self.set(way_back_after=12)

        code, output = self.run_compare("twice")

        self.assertEqual(code, 4, output)
        self.assertIn("The way back was used", output)
        self.assert_back_on(self.hw)

    def start_hanging_run(self, **overrides):
        pid = self.launch(self.pages)
        self.set(hang_after=12)
        process = subprocess.Popen(
            self.command("twice", "--app", str(self.built)), env=self.environment(**overrides),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        self.wait_until(lambda: self.read_world()["calls"] > 12, "the run never reached the windows")
        self.assertFalse(self.alive(pid))
        self.assertEqual([path for path, _ in self.running()], [str(self.built)])
        return process

    def restored(self):
        return self.journal().rstrip().endswith(" done")

    def test_the_guardian_restores_after_the_comparison_is_killed_with_sigkill(self):
        process = self.start_hanging_run()

        os.kill(int((self.out / "worker.pid").read_text()), signal.SIGKILL)

        self.wait_until(self.restored, "not restored")
        self.assertIn("the comparison died", self.journal())
        self.assert_back_on(self.pages)
        process.wait(timeout=PATIENCE)

    def test_the_guardian_kills_a_comparison_that_hangs_and_restores(self):
        process = self.start_hanging_run(COMPARE_SESSION_SECONDS="2")

        self.wait_until(self.restored, "not restored")

        self.assertIn("did not finish in time", self.journal())
        self.assert_back_on(self.pages)
        self.assertNotEqual(process.wait(timeout=PATIENCE), 0)

    def test_killed_while_the_app_is_still_opening_it_is_waited_for_and_stopped(self):
        self.launch(self.pages)
        self.set(late=[str(self.built)])
        process = subprocess.Popen(
            self.command("twice", "--app", str(self.built)), env=self.environment(),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        self.addCleanup(process.wait)
        self.wait_until(lambda: self.read_world()["asked"], "the app under test was never opened")

        os.kill(int((self.out / "worker.pid").read_text()), signal.SIGKILL)

        self.wait_until(self.restored, "not restored")
        self.assert_back_on(self.pages)

    def test_a_second_run_waits_its_turn(self):
        self.start_hanging_run()

        code, output = self.run_compare("twice")

        self.assertEqual(code, 3, output)
        self.assertIn("still at work", output)
        os.kill(int((self.out / "worker.pid").read_text()), signal.SIGKILL)
        self.wait_until(self.restored, "not restored")


@unittest.skipUnless(sys.platform == "darwin", "Needs macOS")
class CompareWindowsTests(unittest.TestCase):
    """The real helper, as far as it goes without a window on screen."""

    @classmethod
    def setUpClass(cls):
        swiftc = Path(os.environ.get("SWIFTLY_HOME_DIR", Path.home() / ".swiftly")) / "bin/swiftc"
        if not swiftc.exists():
            raise unittest.SkipTest("no Swift toolchain")
        cls.build = tempfile.TemporaryDirectory(prefix="omnipages-compare-helper-")
        cls.binary = Path(cls.build.name) / "CompareWindows"
        source = ROOT / "Scripts/compare/CompareWindows.swift"
        subprocess.run([str(swiftc), "-swift-version", "6", "-o", str(cls.binary), str(source)], cwd=ROOT, check=True)

    @classmethod
    def tearDownClass(cls):
        cls.build.cleanup()

    def test_it_answers_the_harness_and_leaves_when_the_harness_does(self):
        # Stands in for `open`: -n APP --args becomes a quiet run of the binary.
        opener = Path(self.build.name) / "open"
        opener.write_text(f'#!/bin/sh\nshift 3\n"{self.binary}" "$@" --quiet >/dev/null 2>&1 &\n')
        opener.chmod(0o755)
        script = (
            "import sys, json, tempfile; from pathlib import Path\n"
            "import compare\n"
            "helper = compare.Helper(Path('unused.app'), Path(tempfile.mkdtemp(dir='/tmp', prefix='opc-test-')))\n"
            "helper.ask('clear'); helper.ask('banner', text='')\n"
            "print(json.dumps([helper.ask('state'), helper.ask('displays'), helper.ask('all')]))\n"
        )
        result = subprocess.run(
            [sys.executable, "-c", script], capture_output=True, text=True, check=True, timeout=30,
            env={
                "PATH": "/usr/bin:/bin", "HOME": self.build.name, "PYTHONPATH": str(COMPARE.parent),
                "PYTHONDONTWRITEBYTECODE": "1", "COMPARE_TOOLS": json.dumps({"open": [str(opener)]}),
            },
        )

        state, displays, everything = json.loads(result.stdout)
        self.assertEqual((state["windows"], state["order"], state["key"], state["active"]), ({}, [], "", False))
        self.assertGreater(state["pid"], 0)
        self.assertGreaterEqual(state["idle"], 0)
        self.assertEqual(sorted(displays["displays"][0]), ["frame", "main", "name", "scale", "uuid", "visible"])
        for window in everything["windows"]:
            self.assertEqual(sorted(window), ["app", "frame", "number"])
        deadline = time.monotonic() + PATIENCE
        while subprocess.run(["/bin/ps", "-p", str(state["pid"])], capture_output=True).returncode == 0:
            self.assertLess(time.monotonic(), deadline, "the helper outlived the harness")
            time.sleep(0.05)

    def test_its_stubborn_window_refuses_every_way_of_shrinking(self):
        result = subprocess.run(
            [str(self.binary), "--self-test"], capture_output=True, text=True, check=True, timeout=30
        )

        report = json.loads(result.stdout)
        self.assertEqual(len(report["refused"]), 4)
        for how, (width, height, _) in report["refused"].items():
            self.assertEqual((width, height), (500, 700), how)
        self.assertEqual(sum(display["main"] for display in report["displays"]), 1)
        self.assertGreaterEqual(report["idle"], 0)


if __name__ == "__main__":
    unittest.main()
