import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "Scripts" / "way-back.sh"
PROCESS = "wb-standin"
HOME_PROCESS = "wb-home"
PATIENCE = 30
# "terminal CMD..." runs CMD in a terminal this process owns, as an app with a
# drop-down terminal does: killing the process hangs that terminal up.
STAND_IN = r"""
#include <signal.h>
#include <string.h>
#include <unistd.h>
#include <util.h>

int main(int argc, char **argv) {
    signal(SIGTERM, SIG_IGN);
    if (argc > 1 && strcmp(argv[1], "frozen") == 0) {
        raise(SIGSTOP);
    }
    if (argc > 2 && strcmp(argv[1], "terminal") == 0) {
        int master;
        pid_t child = forkpty(&master, NULL, NULL, NULL);
        if (child == 0) {
            execv(argv[2], argv + 2);
            _exit(127);
        }
        char buffer[512];
        while (read(master, buffer, sizeof buffer) > 0) {
        }
    }
    for (;;) {
        pause();
    }
}
"""
DUMMY_APP = r"""
#import <Cocoa/Cocoa.h>

static NSString *folder;

static void mark(NSString *name) {
    [@"" writeToFile:[folder stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@interface Delegate : NSObject <NSApplicationDelegate>
@end

@implementation Delegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification { mark(@"ready"); }
- (void)applicationWillTerminate:(NSNotification *)notification { mark(@"quit"); }
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        folder = [NSString stringWithUTF8String:argv[1]];
        Delegate *delegate = [Delegate new];
        NSApplication.sharedApplication.delegate = delegate;
        [NSApplication.sharedApplication run];
    }
    return 0;
}
"""


def wait_until(condition, message):
    deadline = time.monotonic() + PATIENCE
    while not condition():
        if time.monotonic() > deadline:
            raise AssertionError(message() if callable(message) else message)
        time.sleep(0.1)


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("cc"), "Needs macOS and a C compiler")
class WayBackTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.build = tempfile.TemporaryDirectory(prefix="omnipages-standin-")
        source = Path(cls.build.name) / "standin.c"
        source.write_text(STAND_IN)
        cls.stand_in = Path(cls.build.name) / PROCESS
        subprocess.run(["cc", "-o", str(cls.stand_in), str(source)], check=True)
        cls.home = Path(cls.build.name) / HOME_PROCESS
        shutil.copy2(cls.stand_in, cls.home)

    @classmethod
    def tearDownClass(cls):
        cls.build.cleanup()

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="omnipages-way-back-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.state = self.root / "state"
        self.state.mkdir()
        self.calls = self.root / "calls"
        self.log = self.root / "way-back.log"
        self.armed = self.root / "armed"
        self.preference = self.root / "preference"
        self.answer = self.root / "answer"
        self.asking = self.root / "asking"
        self.started = self.root / "started"
        self.quits_when_asked = False
        self.pid = None
        self.addCleanup(self.kill_stand_ins)

    def command(self, name, body):
        path = self.root / name
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o755)
        return str(path)

    def environment(self, **overrides):
        record = f'calls="{self.calls}"\n'
        quit_request = f"kill -9 {self.pid}" if self.quits_when_asked and self.pid else ":"
        osascript = self.command(
            "osascript",
            record
            + 'case "$*" in\n'
            + f'  *NSRunningApplication*) echo "quit ${{!#}}" >>"$calls"; {quit_request} ;;\n'
            + '  *SLSSetMenuBarAutohideEnabled*) echo "apply ${!#}" >>"$calls" ;;\n'
            + f'  *"Keep OmniPages?"*) echo ask >>"$calls"\n'
            + f'    if [ -f "{self.answer}" ]; then cat "{self.answer}"; else echo $$ >"{self.asking}"; exec /bin/sleep 30; fi ;;\n'
            + '  *"display dialog"*) echo alert >>"$calls" ;;\n'
            + '  *) echo notify >>"$calls" ;;\n'
            + "esac\n",
        )
        defaults = self.command(
            "defaults",
            record
            + f'value="{self.preference}"\n'
            + 'echo "defaults $*" >>"$calls"\n'
            + 'case "$1" in\n'
            + '  read) [ -f "$value" ] && cat "$value" ;;\n'
            + '  write) if [ "$5" = true ]; then echo 1 >"$value"; else echo 0 >"$value"; fi ;;\n'
            + '  delete) rm "$value" ;;\n'
            + "esac\n",
        )
        opened = self.command(
            "open",
            record
            + 'echo "open $*" >>"$calls"\n'
            + f'"{self.home}" >/dev/null 2>&1 &\necho $! >>"{self.started}"\n',
        )
        cli = self.command("cli", record + 'echo "cli $*" >>"$calls"\n')
        return {
            "HOME": str(self.root),
            "PATH": "/usr/bin:/bin",
            "WAYBACK_PAGES_PROCESS": PROCESS,
            "WAYBACK_PAGES_BUNDLE_ID": "test.standin",
            "WAYBACK_PAGES_STATE": str(self.state),
            "WAYBACK_HOME_PROCESS": HOME_PROCESS,
            "WAYBACK_HOME_APP": str(self.root / "Home.app"),
            "WAYBACK_HOME_CLI": cli,
            "WAYBACK_LOG": str(self.log),
            "WAYBACK_ARMED": str(self.armed),
            "WAYBACK_OSASCRIPT": osascript,
            "WAYBACK_DEFAULTS": defaults,
            "WAYBACK_OPEN": opened,
            "WAYBACK_QUIT_STEPS": "3",
            "WAYBACK_START_STEPS": "10",
            "WAYBACK_IPC_STEPS": "2",
            "WAYBACK_RESCUE_PAUSES": "0",
            "WAYBACK_APPEAR_SECONDS": "2",
            "WAYBACK_GONE_SECONDS": "2",
            "WAYBACK_ASK_SECONDS": "3",
            "WAYBACK_ANSWER_SECONDS": "1",
            **overrides,
        }

    def start_process(self, executable, *arguments, environment=None):
        # Started through a shell so launchd reaps it, as it does an app.
        result = subprocess.run(
            ["/bin/bash", "-c", '"$0" "$@" >/dev/null 2>&1 & echo $!', str(executable), *arguments],
            env=environment,
            text=True,
            capture_output=True,
            check=True,
        )
        pid = int(result.stdout)
        with self.started.open("a") as handle:
            handle.write(f"{pid}\n")
        time.sleep(0.3)
        return pid

    def start_stand_in(self, *arguments):
        self.pid = self.start_process(self.stand_in, *arguments)

    def is_alive(self, pid):
        return subprocess.run(["/bin/ps", "-p", str(pid)], capture_output=True).returncode == 0

    def kill_stand_ins(self):
        self.armed.unlink(missing_ok=True)
        if self.started.exists():
            for pid in map(int, self.started.read_text().split()):
                if self.is_alive(pid):
                    os.kill(pid, signal.SIGKILL)

    def run_script(self, *arguments, **overrides):
        result = subprocess.run(
            ["/bin/bash", str(SCRIPT), *arguments],
            env=self.environment(**overrides),
            text=True,
            capture_output=True,
            check=False,
            timeout=60,
        )
        return result, self.recorded()

    def recorded(self):
        return self.calls.read_text().splitlines() if self.calls.exists() else []

    def logged(self):
        return self.log.read_text() if self.log.exists() else ""

    def wait_for_log(self, text):
        wait_until(lambda: text in self.logged(), lambda: f"{text!r} not logged:\n{self.logged()}")

    def opened(self):
        return [call for call in self.recorded() if call.startswith("open ")]

    def hold(self, **values):
        (self.state / "runtime-state.json").write_text(
            json.dumps({"menuBarHideHold": values, "commandPaletteLastMode": "kept"})
        )

    def saved_state(self):
        return json.loads((self.state / "runtime-state.json").read_text())

    def test_a_frozen_app_is_killed_and_omnihw_started_and_asked_to_rescue(self):
        self.start_stand_in("frozen")

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.is_alive(self.pid))
        self.assertIn("did not quit, killing it", result.stdout)
        self.assertIn("quit test.standin", calls)
        self.assertIn(f"open {self.root / 'Home.app'}", calls)
        self.assertIn("cli command rescue-offscreen-windows", calls)

    def test_a_healthy_app_is_left_to_quit_by_itself(self):
        self.start_stand_in()
        self.quits_when_asked = True

        result, _ = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.is_alive(self.pid))
        self.assertNotIn("killing", result.stdout)

    def test_run_from_the_apps_own_terminal_it_still_stops_it_and_finishes(self):
        environment = self.environment()

        self.pid = self.start_process(
            self.stand_in, "terminal", "/bin/bash", str(SCRIPT), environment=environment
        )
        self.wait_for_log("done")

        self.assertFalse(self.is_alive(self.pid))
        self.assertIn("did not quit, killing it", self.logged())
        self.assertEqual(len(self.opened()), 1)
        self.assertIn("cli command rescue-offscreen-windows", self.recorded())

    def test_a_rehearsal_beside_a_running_omnihw_only_asks_for_a_rescue(self):
        self.start_process(self.home)

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(f"{PROCESS} is not running", result.stdout)
        self.assertFalse(self.opened())
        self.assertIn("cli command rescue-offscreen-windows", calls)

    def test_a_hidden_menu_bar_is_shown_again(self):
        self.hold()
        self.preference.write_text("1\n")

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.preference.exists())
        self.assertIn("apply false", calls)
        self.assertEqual(self.saved_state(), {"commandPaletteLastMode": "kept"})

    def test_a_temporarily_revealed_menu_bar_is_hidden_again(self):
        self.hold(previous=True, temporarilyVisible=True)
        self.preference.write_text("0\n")

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.preference.read_text(), "1\n")
        self.assertIn("apply true", calls)

    def test_a_menu_bar_setting_changed_since_is_left_alone(self):
        self.hold(previous=False)
        self.preference.write_text("0\n")

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.preference.read_text(), "0\n")
        self.assertFalse([call for call in calls if call.startswith(("apply", "defaults write", "defaults delete"))])
        self.assertNotIn("menuBarHideHold", self.saved_state())

    def test_icons_still_hidden_by_the_hidden_bar_are_reported(self):
        (self.state / "hidden-bar-visibility.json").write_text('{"com.example.app":true}')

        result, calls = self.run_script()

        self.assertEqual(result.returncode, 1)
        self.assertIn("still hides some menu bar icons", result.stdout)
        self.assertIn("cli command rescue-offscreen-windows", calls)

    def test_a_silent_omnihw_is_reported(self):
        cli = self.command("silent-cli", "exit 1\n")

        result, _ = self.run_script(WAYBACK_HOME_CLI=cli)

        self.assertEqual(result.returncode, 1)
        self.assertIn("OmniHW is running but did not answer", result.stdout)

    def test_an_omnihw_that_does_not_come_up_is_said_plainly(self):
        refusing = self.command("refusing-open", f'echo "open $*" >>"{self.calls}"\nexit 1\n')

        result, _ = self.run_script(WAYBACK_OPEN=refusing)

        self.assertEqual(result.returncode, 1)
        self.assertIn("OmniHW is NOT running", result.stdout)
        self.assertEqual(len(self.opened()), 2)
        wait_until(lambda: "alert" in self.recorded(), "no dialog")
        self.assertFalse([call for call in self.recorded() if call.startswith("cli ")])

    def test_an_unknown_argument_does_nothing(self):
        self.start_stand_in()

        result, calls = self.run_script("kepe")

        self.assertEqual(result.returncode, 64)
        self.assertTrue(self.is_alive(self.pid))
        self.assertFalse(calls)

    def test_a_trial_nobody_answers_goes_back(self):
        self.answer.write_text("button returned:, gave up:true\n")
        self.start_stand_in()

        result, _ = self.run_script("trial")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue(self.is_alive(self.pid), "arming alone must not stop anything")
        self.wait_for_log("done")
        self.assertIn("trial: not kept", self.logged())
        self.assertFalse(self.is_alive(self.pid))
        self.assertEqual(len(self.opened()), 1)

    def test_a_trial_answered_keep_stays(self):
        self.answer.write_text("button returned:Keep OmniPages, gave up:false\n")
        self.start_stand_in()

        self.run_script("trial")
        self.wait_for_log("trial: kept")

        self.assertTrue(self.is_alive(self.pid))
        self.assertEqual(list(self.root.glob("armed*")), [])
        self.assertFalse(self.opened())

    def test_the_keep_command_ends_the_trial_without_a_question(self):
        self.start_stand_in()
        self.run_script("trial")

        result, _ = self.run_script("keep")
        time.sleep(4)

        self.assertIn("keeping OmniPages", result.stdout)
        self.assertTrue(self.is_alive(self.pid))
        self.assertNotIn("ask", self.recorded())
        self.assertFalse(self.opened())

    def test_keeping_while_the_question_is_open_takes_it_down(self):
        self.start_stand_in()
        self.run_script("trial")
        wait_until(lambda: self.asking.exists() and self.asking.read_text().strip(), "never asked")
        question = int(self.asking.read_text())

        self.run_script("keep")

        wait_until(lambda: not self.is_alive(question), "the question stayed up")
        self.assertTrue(self.is_alive(self.pid))
        self.assertFalse(self.opened())
        self.assertEqual(list(self.root.glob("armed*")), [])

    def guard(self, **overrides):
        (self.root / "Home.app").mkdir(exist_ok=True)
        self.answer.write_text("button returned:, gave up:true\n")
        return self.run_script("guard", **overrides)

    def test_a_start_from_finder_is_on_trial(self):
        self.start_stand_in()

        result, _ = self.guard()
        self.wait_for_log("done")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("trial: not kept", self.logged())
        self.assertFalse(self.is_alive(self.pid))

    def test_a_kept_app_is_not_put_on_trial_again_until_one_goes_back(self):
        self.start_stand_in()
        self.run_script("keep")

        self.guard()
        time.sleep(1)

        self.assertFalse(self.armed.exists())
        self.assertNotIn("trial armed", self.logged())

        self.run_script()
        self.guard()

        self.assertIn("trial armed", self.logged())

    def test_answering_keep_is_remembered(self):
        self.start_stand_in()
        (self.root / "Home.app").mkdir()
        self.answer.write_text("button returned:Keep OmniPages, gave up:false\n")

        self.run_script("guard")
        self.wait_for_log("trial: kept")

        self.assertTrue((self.root / "kept").exists())

    def test_without_omnihw_there_is_no_trial(self):
        self.start_stand_in()

        result, _ = self.run_script("guard")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(self.armed.exists())

    def test_a_trial_goes_back_when_the_app_never_starts(self):
        self.run_script("trial")

        self.wait_for_log("done")

        self.assertIn(f"{PROCESS} never started", self.logged())
        self.assertEqual(len(self.opened()), 1)

    def test_a_trial_goes_back_when_the_app_stops(self):
        self.start_stand_in()
        self.run_script("trial", WAYBACK_ASK_SECONDS="20")
        time.sleep(0.5)

        os.kill(self.pid, signal.SIGKILL)
        self.wait_for_log("done")

        self.assertIn(f"{PROCESS} stopped", self.logged())
        self.assertNotIn("ask", self.recorded())

    def test_going_back_by_hand_ends_the_trial(self):
        self.start_stand_in()
        self.run_script("trial")

        self.run_script()
        time.sleep(4)

        self.assertEqual(self.logged().count("--- way back"), 1)
        self.assertNotIn("ask", self.recorded())

    def test_both_scripts_it_hands_to_osascript_compile(self):
        blocks = re.findall(r"-l JavaScript -e '\n(.*?)' \"\$", SCRIPT.read_text(), re.DOTALL)

        self.assertEqual(len(blocks), 2)
        for index, block in enumerate(blocks):
            result = subprocess.run(
                ["/usr/bin/osacompile", "-l", "JavaScript", "-o", str(self.root / f"{index}.scpt"), "-e", block],
                text=True,
                capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_the_real_quit_request_quits_an_app(self):
        name = "wb-dummy"
        identifier = f"test.omnipages.way-back.{os.getpid()}"
        app = self.root / "Dummy.app"
        (app / "Contents/MacOS").mkdir(parents=True)
        source = self.root / "dummy.m"
        source.write_text(DUMMY_APP)
        subprocess.run(
            ["cc", "-fobjc-arc", "-framework", "Cocoa", "-o", str(app / "Contents/MacOS" / name), str(source)],
            check=True,
        )
        with (app / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump(
                {
                    "CFBundleIdentifier": identifier,
                    "CFBundleExecutable": name,
                    "CFBundlePackageType": "APPL",
                    "LSUIElement": True,
                },
                handle,
            )

        def running():
            found = subprocess.run(["/usr/bin/pgrep", "-x", name], text=True, capture_output=True)
            return [int(pid) for pid in found.stdout.split()]

        subprocess.run(["/usr/bin/open", "-n", str(app), "--args", str(self.root)], check=True)
        self.addCleanup(lambda: [os.kill(pid, signal.SIGKILL) for pid in running()])
        wait_until((self.root / "ready").exists, "the dummy app did not start")

        result, _ = self.run_script(
            WAYBACK_OSASCRIPT="/usr/bin/osascript",
            WAYBACK_NOTIFIER="/usr/bin/true",
            WAYBACK_PAGES_PROCESS=name,
            WAYBACK_PAGES_BUNDLE_ID=identifier,
            WAYBACK_QUIT_STEPS="50",
        )

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(f"{name} quit", result.stdout)
        self.assertNotIn("killing", result.stdout)
        self.assertTrue((self.root / "quit").exists(), "the app was not asked, it was killed")
        self.assertFalse(running())


if __name__ == "__main__":
    unittest.main()
