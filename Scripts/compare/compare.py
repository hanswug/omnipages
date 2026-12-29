# SPDX-License-Identifier: GPL-2.0-only
"""Does OmniPages still put windows where OmniHW does?

  compare.py record  [--app OmniHW.app]                  save what OmniHW does
  compare.py compare [--app OmniPages.app] [--sabotage]  hold an app against that
  compare.py twice   [--app OmniPages.app]               run one app twice and hold it against itself

It quits the window manager you are using, runs the app under test with settings and state of its
own, and guardian.py brings yours back. Positions are the window server's, for windows of our own.

Exit: 0 equal, 1 different, 2 usage, 3 refused, 4 touched, 5 timed out, 6 could not run,
7 your window manager is not back.
"""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import traceback

import machine
from scenarios import SCENARIOS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = Path(os.environ.get("COMPARE_OUT", ROOT / ".build/compare"))
RECORDING = ROOT / ".cache/compare/recording.json"
HOME_APP = Path.home() / "Applications/OmniHW.app"
PAGES_APP = Path.home() / "Applications/OmniPages.app"
WAY_BACK = Path.home() / ".local/state/omnipages-way-back"
POLL = float(os.environ.get("COMPARE_POLL", "0.08"))
STABLE_READS = 5
SETTLE_SECONDS = float(os.environ.get("COMPARE_SETTLE_SECONDS", "8"))
COUNTDOWN = float(os.environ.get("COMPARE_COUNTDOWN", "5"))
SESSION_SECONDS = float(os.environ.get("COMPARE_SESSION_SECONDS", "240"))
STUBBORN_SHARE = 0.7
RESET = (
    "set-workspace-layout niri",
    "set-visible-containers 2",
    "set-workspace-padding 0",
    "set-new-window-where focused",
    "set-new-window-how new-column",
)
DIFFERENT, NOT_RESTORED = 1, 7


class Stop(Exception):
    code = 6
    label = "COULD NOT RUN"


class Refused(Stop):
    code = 3
    label = "REFUSED"


class Touched(Stop):
    code = 4
    label = "STOPPED, you touched the mouse or keyboard"


class TimedOut(Stop):
    code = 5
    label = "TIMED OUT"


def say(text=""):
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / "report.txt").open("a") as report:
        report.write(text + "\n")
    try:
        print(text, flush=True)
    except OSError:
        pass


def made_of():
    digest = hashlib.sha256()
    for name in ("scenarios.py", "settings.luau", "CompareWindows.swift"):
        digest.update((HERE / name).read_bytes())
    return digest.hexdigest()


def build_helper():
    if prebuilt := os.environ.get("COMPARE_HELPER"):
        return Path(prebuilt)
    app = OUT / "CompareWindows.app"
    binary = app / "Contents/MacOS/CompareWindows"
    source = HERE / "CompareWindows.swift"
    if binary.exists() and binary.stat().st_mtime >= source.stat().st_mtime:
        return app
    binary.parent.mkdir(parents=True, exist_ok=True)
    with (app / "Contents/Info.plist").open("wb") as handle:
        plistlib.dump(
            {
                "CFBundleIdentifier": "com.hanswug.omnipages.compare",
                "CFBundleName": "CompareWindows",
                "CFBundleExecutable": binary.name,
                "CFBundlePackageType": "APPL",
                "NSPrincipalClass": "NSApplication",
            },
            handle,
        )
    swiftc = Path(os.environ.get("SWIFTLY_HOME_DIR", Path.home() / ".swiftly")) / "bin/swiftc"
    say("Building the test windows...")
    subprocess.run([str(swiftc), "-swift-version", "6", "-o", str(binary), str(source)], cwd=ROOT, check=True)
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(app)], check=True, capture_output=True)
    return app


class Helper:
    def __init__(self, app, folder):
        self.app = app
        server = socket.socket(socket.AF_UNIX)
        server.bind(str(folder / "h"))
        server.listen(1)
        server.settimeout(machine.START_PATIENCE)
        machine.tool("open", "-n", str(app), "--args", "--connect", str(folder / "h"))
        try:
            connection, _ = server.accept()
        except TimeoutError:
            raise Stop("the test windows' app did not start")
        finally:
            server.close()
        connection.settimeout(10)
        self.channel = connection.makefile("rwb")

    def ask(self, request, **more):
        try:
            self.channel.write(json.dumps({"do": request, **more}).encode() + b"\n")
            self.channel.flush()
            return json.loads(self.channel.readline())
        except (OSError, ValueError) as error:
            raise Stop(f"the test windows' app stopped answering: {error}")

    def banner(self, text):
        self.ask("banner", text=text)

    def activate(self):
        machine.tool("open", str(self.app))


def settings_for(app_name):
    """The test settings without the lines marked for the other app."""
    others = tuple(f"-- {name}" for name in ("OmniHW", "OmniPages") if name != app_name)
    lines = (HERE / "settings.luau").read_text().splitlines(keepends=True)
    return "".join(line for line in lines if not line.rstrip().endswith(others))


def settings_text(app_name, main, sabotage, upright):
    def swap(text, old, new):
        if old not in text:
            raise Stop(f"settings.luau no longer contains {old}")
        return text.replace(old, new)

    name = json.dumps(main["name"], ensure_ascii=False)
    identity = json.dumps(main["uuid"])
    text = settings_for(app_name)
    text = swap(text, '"MAIN_DISPLAY"', name)
    text = swap(text, '"00000000-0000-0000-0000-000000000000"', identity)
    if sabotage:
        text = swap(text, "size = 8,", "size = 9,")
    if upright:
        override = f'{{ monitorName = {name}, monitorDisplayUUID = {identity}, orientation = "vertical" }}'
        text = swap(text, "monitorOrientationOverrides = {},", f"monitorOrientationOverrides = {{ {override} }},")
    return text


def main_display(displays):
    return next(display for display in displays if display["main"])


def identity(displays):
    return sorted((d["uuid"], d["frame"], d["scale"], d["main"]) for d in displays)


def whole(displays):
    return sorted(displays, key=lambda display: display["uuid"])


def describe(displays):
    return ", ".join(
        f"{d['name']} {d['frame'][2]:g}x{d['frame'][3]:g} at {d['scale']:g}x"
        f" (usable {d['visible'][2]:g}x{d['visible'][3]:g}){' main' if d['main'] else ''}"
        for d in displays
    )


class Session:
    """One start of the app under test, and the scenarios played on it."""

    def __init__(self, app, helper, folder, hands, sabotage):
        self.app, self.helper, self.hands, self.sabotage = app, helper, hands, sabotage
        self.folder = Path(tempfile.mkdtemp(prefix="s", dir=folder))
        self.socket = self.folder / "i"
        self.settings = self.folder / "config" / app.folder / "settings.luau"
        self.pids = folder / "pids"
        self.killed = folder / "killed"
        self.launching = folder / "launching"
        self.titles = {}
        self.pid = None

    def start(self):
        for name in machine.running():
            gone, killed = machine.stop(name)
            if killed:
                self.killed.touch()
                say(f"{name} did not quit by itself and was killed.")
            if not gone:
                raise Stop(f"{name} would not quit")
        self.helper.ask("clear")
        self.displays = self.helper.ask("displays")["displays"]
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text(settings_text(self.app.name, main_display(self.displays), self.sabotage, upright=False))
        state = self.folder / "state" / self.app.folder / "runtime-state.json"
        state.parent.mkdir(parents=True)
        state.write_text(json.dumps({"monitorSetupStatus": "dismissed", "screenRecordingPromptDeclined": True}))
        self.launching.write_text(self.app.name)
        pid = machine.start(
            self.app,
            {
                "XDG_CONFIG_HOME": self.folder / "config",
                "XDG_STATE_HOME": self.folder / "state",
                self.app.socket_variable: self.socket,
            },
        )
        if pid is None:
            raise Stop(f"{self.app.path} did not start")
        with self.pids.open("a") as record:
            record.write(f"{pid}\n")
        self.launching.unlink()
        if not machine.answers(self.app, self.socket):
            raise Stop(f"{self.app.path} started but does not answer; a permission window may be waiting")
        if not machine.wait_for(self.took_the_settings, machine.PATIENCE):
            raise Stop(f"{self.app.name} did not take the test settings, probably a key it no longer knows")
        self.pid = self.helper.ask("state")["pid"]
        self.displays = self.helper.ask("displays")["displays"]

    def query(self, what):
        return machine.query(self.app, what, self.socket) or []

    def took_the_settings(self):
        gap = 9 if self.sabotage else 8
        main = [display for display in self.query("displays") if display["isMain"]]
        names = {workspace["rawName"] for workspace in self.query("workspaces")}
        # The defaults have nine workspaces and another gap.
        return bool(main) and main[0]["innerGap"] == gap and "1" in names and names <= {"1", "2"}

    def listed(self):
        return {window.get("title") for window in self.query("windows") if window["pid"] == self.pid}

    def front(self):
        if self.helper.ask("state")["active"]:
            return
        self.helper.activate()
        if not machine.wait_for(lambda: self.helper.ask("state")["active"], machine.PATIENCE):
            raise Stop("the test windows lost the keyboard and did not get it back")

    def command(self, words):
        self.front()
        result = machine.ctl(self.app, "command", *words.split(), socket=self.socket)
        if result.returncode not in (0, 1):
            reason = (result.stderr or result.stdout).strip()[:200]
            raise Stop(f"{self.app.name} would not take 'command {words}': {reason}")
        return "done" if result.returncode == 0 else "refused"

    def open(self, scenario, height=0):
        number = str(len(self.titles) + 1)
        title = f"compare {scenario} {number}"
        self.front()
        self.helper.ask("open", title=title, height=height)
        self.titles[number] = title
        if not machine.wait_for(lambda: title in self.listed(), SETTLE_SECONDS):
            raise TimedOut(f"{self.app.name} never took up window {number}")

    def close(self, number):
        title = self.titles[number]
        self.helper.ask("close", title=title)
        if not machine.wait_for(lambda: title not in self.listed(), SETTLE_SECONDS):
            raise TimedOut(f"{self.app.name} never let go of window {number}")

    def perform(self, scenario, step):
        verb, _, rest = step.partition(" ")
        if step == "open stubborn":
            self.open(scenario, height=round(main_display(self.displays)["visible"][3] * STUBBORN_SHARE))
        elif verb == "open":
            for count in range(int(rest or 1)):
                if count:
                    self.settle()
                self.open(scenario)
        elif verb == "close":
            self.close(rest)
        elif step == "upright":
            self.settings.write_text(settings_text(self.app.name, main_display(self.displays), self.sabotage, upright=True))
            turned = lambda: any(d["isMain"] and d["orientation"] == "vertical" for d in self.query("displays"))
            if not machine.wait_for(turned, SETTLE_SECONDS):
                raise TimedOut(f"{self.app.name} did not take the upright setting")
        else:
            return self.command(step)
        return None

    def settle(self):
        """Returns what the window server shows once it has stopped changing."""
        deadline = time.monotonic() + SETTLE_SECONDS
        previous, same = None, 0
        while True:
            state = self.helper.ask("state")
            seen = (state["windows"], state["order"], state["key"])
            same = same + 1 if seen == previous else 1
            if same >= STABLE_READS:
                return state
            if time.monotonic() > deadline:
                raise TimedOut("the windows kept moving")
            previous = seen
            time.sleep(POLL)

    def observe(self, state):
        numbers = {title: number for number, title in self.titles.items()}
        frames = {numbers[title]: frame for title, frame in state["windows"].items() if title in numbers}
        # Windows in the same place are tabs; which one is in front is what the eye sees.
        stacks = {}
        for title in state["order"]:
            if title in numbers and numbers[title] in frames:
                stacks.setdefault(tuple(frames[numbers[title]]), []).append(numbers[title])
        return {
            "windows": frames,
            "in front": sorted(stack[0] for stack in stacks.values() if len(stack) > 1),
            "keyboard": numbers.get(state["key"], ""),
        }

    def play(self, scenario, steps, records):
        self.helper.ask("clear")
        self.titles = {}
        if not machine.wait_for(lambda: not self.listed(), SETTLE_SECONDS):
            raise TimedOut(f"{self.app.name} never let go of the last scenario's windows")
        for words in RESET:
            self.command(words)
        for step in steps:
            self.hands()
            record = {"step": step}
            try:
                record["status"] = self.perform(scenario, step)
                state = self.settle()
            except TimedOut as error:
                records.append(record | {"timeout": str(error)})
                raise TimedOut(f"{scenario}, step {len(records)} ({step}): {error}")
            self.hands()
            records.append(record | self.observe(state))


def place(frame):
    if not frame:
        return "not there"
    return f"at {frame[0]:g},{frame[1]:g} size {frame[2]:g}x{frame[3]:g}"


def step_differences(want, got):
    if "timeout" in want or "timeout" in got:
        return [f"    did not settle: {got.get('timeout') or want.get('timeout')}"]
    lines = [
        f"    window {number}: expected {place(want['windows'].get(number))}, is {place(got['windows'].get(number))}"
        for number in sorted(set(want["windows"]) | set(got["windows"]), key=int)
        if want["windows"].get(number) != got["windows"].get(number)
    ]
    for key, what in (("status", "command"), ("in front", "tab in front"), ("keyboard", "window with the keyboard")):
        if want[key] != got[key]:
            lines.append(f"    {what}: expected {want[key] or 'none'}, is {got[key] or 'none'}")
    return lines


def differences(expected, actual):
    """The first step that differs in each scenario, in words."""
    lines = []
    wanted = {scenario["name"]: scenario["steps"] for scenario in expected}
    for scenario in actual:
        for number, (want, got) in enumerate(zip(wanted[scenario["name"]], scenario["steps"]), 1):
            if found := step_differences(want, got):
                lines.append(f"  {scenario['name']}, step {number} ({want['step']}):")
                lines += found
                break
    return lines


def snapshot(helper, live):
    shot = {
        "frames": {window["number"]: window for window in helper.ask("all")["windows"]},
        "windows": {}, "scratchpads": {}, "visible": [], "layouts": {}, "focused": None,
    }
    if live:
        for window in machine.query(live, "windows") or []:
            shot["windows"][window["windowId"]] = (
                window["app"]["name"], window["workspace"]["rawName"], window["mode"], window["isScratchpad"],
            )
            if window["isScratchpad"]:
                shot["scratchpads"][window["windowId"]] = window["scratchpadIndex"]
            if window["isFocused"]:
                shot["focused"] = window["windowId"]
        for workspace in machine.query(live, "workspaces") or []:
            shot["layouts"][workspace["rawName"]] = workspace["layout"]
            if workspace["isVisible"]:
                shot["visible"].append([workspace["display"]["id"], workspace["number"], workspace["isCurrent"]])
    return shot


def changes_to_hans(before, after):
    lines = []
    watched = before["windows"] or before["frames"]
    for window in watched:
        app = before["windows"][window][0] if before["windows"] else before["frames"][window]["app"]
        here = after["windows"] if before["windows"] else after["frames"]
        if window not in here:
            lines.append(f"  {app}: a window is gone, or has a new identity")
            continue
        if before["windows"]:
            then, now = before["windows"][window], after["windows"][window]
            for label, old, new in zip(("workspace", "mode", "in a scratchpad"), then[1:], now[1:]):
                if old != new:
                    lines.append(f"  {app}: {label} was {old}, is {new}")
        old, new = before["frames"].get(window), after["frames"].get(window)
        if old and new and old["frame"] != new["frame"]:
            lines.append(f"  {app}: was {place(old['frame'])}, is {place(new['frame'])}")
    if sorted(before["visible"]) != sorted(after["visible"]):
        lines.append(f"  visible workspace: was {before['visible']}, is {after['visible']}")
    if before["layouts"] != after["layouts"]:
        lines.append(f"  workspace layouts: were {before['layouts']}, are {after['layouts']}")
    return lines


def the_live_one():
    found = [(name, pid) for name, pids in machine.running().items() for pid in pids]
    if len(found) > 1:
        raise Refused(f"more than one window manager is running: {found}")
    if not found:
        return None, None
    name, pid = found[0]
    bundle = machine.bundle_of(pid)
    if not bundle:
        raise Refused(f"cannot tell where the running {name} was started from")
    app = machine.App(bundle)
    if not machine.answers(app, seconds=2):
        raise Refused(f"the running {name} does not answer its CLI, so its return could not be checked")
    return app, {"path": str(app.path), "pid": pid}


def check_way_back(names):
    if (WAY_BACK / "armed").exists():
        raise Refused("the way back has a trial running; it would take the comparison for a broken OmniPages")
    if "OmniPages" in names and HOME_APP.is_dir() and not (WAY_BACK / "kept").exists():
        raise Refused("OmniPages is not kept, so starting it arms a trial; run 'omnipages-way-back keep' first")


def load_recording(path, names):
    if not path.exists():
        raise Refused(f"there is no recording at {path}; run 'make compare-record' first")
    recording = json.loads(path.read_text())
    if recording["made_of"] != made_of():
        raise Refused("the scenarios, test settings or test windows changed since the recording; record again")
    recorded = {scenario["name"] for scenario in recording["scenarios"]}
    if missing := [name for name in names if name not in recorded]:
        raise Refused(f"the recording lacks {', '.join(missing)}; record again without --only")
    return recording


def check_displays(recording, displays, key):
    if recording and key(recording["displays"]) != key(displays):
        raise Refused(
            "the recording was made on other displays\n"
            f"  recorded: {describe(recording['displays'])}\n  now:      {describe(displays)}"
        )


class Guardian:
    def __init__(self, folder, lock, plan):
        self.result = folder / "result.json"
        journal = OUT / "guardian.log"
        plan |= {"harness": os.getpid(), "log": str(journal), "result": str(self.result)}
        plan |= {name: str(folder / name) for name in ("pids", "killed", "launching")}
        (folder / "plan.json").write_text(json.dumps(plan))
        journal.write_text("")
        with journal.open("a") as log:
            self.process = subprocess.Popen(
                [sys.executable, str(HERE / "guardian.py"), str(folder / "plan.json")],
                stdin=subprocess.PIPE, stdout=log, stderr=log, start_new_session=True, pass_fds=(lock,),
            )
        if not machine.wait_for(lambda: "armed" in journal.read_text(), machine.PATIENCE):
            raise Stop(f"the guardian did not arm, see {journal}; nothing was quit")

    def finish(self):
        try:
            self.process.stdin.write(b"done")
            self.process.stdin.close()
            self.process.wait(timeout=180)
            return json.loads(self.result.read_text())
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            return {"ok": False, "notes": [f"NOT RESTORED: the guardian did not report back ({error!r})"]}


def short_folder():
    folder = Path(tempfile.mkdtemp(prefix="opc-"))
    # A Unix socket path holds 103 bytes.
    if len(str(folder)) > 70:
        folder.rmdir()
        folder = Path(tempfile.mkdtemp(prefix="opc-", dir="/tmp"))
    return folder


def run(options):
    OUT.mkdir(parents=True, exist_ok=True)
    lock = os.open(OUT / "lock", os.O_CREAT | os.O_RDWR)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        raise Refused("another comparison, or its guardian, is still at work")
    (OUT / "report.txt").write_text("")
    (OUT / "worker.pid").write_text(str(os.getpid()))

    default = HOME_APP if options.mode == "record" else PAGES_APP
    try:
        app = machine.App(options.app or default)
    except (OSError, ValueError, KeyError) as error:
        raise Refused(f"cannot use {options.app or default}: {error}")
    if not app.ctl.is_file():
        raise Refused(f"{app.ctl} is missing")
    names = options.only.split(",") if options.only else list(SCENARIOS)
    if unknown := [name for name in names if name not in SCENARIOS]:
        raise Refused(f"no such scenario: {', '.join(unknown)}; there are: {', '.join(SCENARIOS)}")

    live, original = the_live_one()
    check_way_back({app.name} | ({live.name} if live else set()))
    recording = load_recording(options.recording, names) if options.mode == "compare" else None

    folder = short_folder()
    helper = Helper(build_helper(), folder)
    check_displays(recording, helper.ask("displays")["displays"], identity)
    before = snapshot(helper, live)

    sessions = 2 if options.mode == "twice" else 1
    say(f"Under test: {app.name} {app.version} at {app.path}")
    if recording:
        say(f"Against: {recording['app']}, recorded {recording['when']}")
    if options.sabotage:
        say("SABOTAGE: the inner gap is 9 instead of 8, so this must come out different.")
    say(f"Hands off the mouse and keyboard. {live.name if live else 'No window manager'} comes back afterwards.")
    helper.banner(f"Comparison starts in {COUNTDOWN:g} s: hands off mouse and keyboard")
    time.sleep(COUNTDOWN)

    started = time.monotonic()
    kept_existed = (WAY_BACK / "kept").exists()

    def hands():
        if helper.ask("state")["idle"] < time.monotonic() - started - 0.2:
            raise Touched("nothing was recorded from here on")
        if kept_existed and not (WAY_BACK / "kept").exists():
            raise Touched("the way back was used")

    hands()
    guardian = Guardian(folder, lock, {
        "seconds": SESSION_SECONDS * sessions,
        "original": original,
        "home": str(HOME_APP),
        "kept": str(WAY_BACK / "kept"),
        "kept_existed": kept_existed,
        "scratchpads": before["scratchpads"],
        "visible": before["visible"],
        "focused": before["focused"],
    })
    runs, stopped, displays = [], None, None
    try:
        for session_number in range(sessions):
            session = Session(app, helper, folder, hands, options.sabotage)
            hands()
            session.start()
            displays = session.displays
            check_displays(recording, displays, whole)
            scenarios = []
            runs.append(scenarios)
            for index, name in enumerate(names, 1):
                round_of = f" (run {session_number + 1} of 2)" if sessions == 2 else ""
                helper.banner(f"Comparison {index} of {len(names)}{round_of}, hands off: {name}")
                scenarios.append({"name": name, "steps": []})
                session.play(name, SCENARIOS[name], scenarios[-1]["steps"])
    except Stop as error:
        stopped = error
    except KeyboardInterrupt:
        stopped = Touched("interrupted")
    except Exception as error:
        say(traceback.format_exc())
        stopped = Stop(repr(error))
    finally:
        try:
            # Before the user's window manager returns, or it would tile them among the user's windows.
            helper.ask("clear")
            helper.banner("Putting your window manager back")
        except Stop as error:
            say(str(error))
        restored = guardian.finish()

    (OUT / "last-run.json").write_text(json.dumps({"displays": displays, "runs": runs}, indent=1))
    say()
    for note in restored["notes"]:
        say(note)
    if live and restored["ok"]:
        if machine.pids(live.name):
            report_hans(helper, live, before)
        else:
            say(f"{live.name} is not what runs now, so your windows were not checked.")

    code = verdict(options, app, recording, displays, runs, names, stopped)
    if restored["ok"]:
        shutil.rmtree(folder, ignore_errors=True)
    return code if restored["ok"] else NOT_RESTORED


def report_hans(helper, live, before):
    try:
        previous, same = None, 0
        deadline = time.monotonic() + SETTLE_SECONDS
        while same < STABLE_READS and time.monotonic() < deadline:
            frames = helper.ask("all")["windows"]
            same = same + 1 if frames == previous else 1
            previous = frames
            time.sleep(POLL * 4)
        helper.banner("")
        changed = changes_to_hans(before, snapshot(helper, live))
    except Exception as error:  # The verdict must not be lost over the report about the windows.
        say(f"Could not check your windows afterwards: {error!r}")
        return
    if changed:
        say("Not as you left it:")
        for line in changed:
            say(line)
    else:
        say("Your windows, workspaces and layouts are as before.")


def verdict(options, app, recording, displays, runs, names, stopped):
    expected = recording["scenarios"] if recording else runs[0] if len(runs) == 2 else None
    actual = runs[-1] if runs else []
    found = differences(expected, actual) if expected else []
    say()
    if stopped:
        if found:
            say("Up to there, different:")
            for line in found:
                say(line)
        say(f"{stopped.label}: {stopped}")
        return stopped.code
    steps = sum(len(scenario["steps"]) for scenario in actual)
    if options.mode == "record":
        options.recording.parent.mkdir(parents=True, exist_ok=True)
        options.recording.write_text(json.dumps({
            "app": f"{app.name} {app.version}",
            "when": time.strftime("%F %R"),
            "displays": displays,
            "made_of": made_of(),
            "scenarios": actual,
        }, indent=1))
        say(f"RECORDED: {len(names)} scenarios, {steps} steps, in {options.recording}")
        return 0
    if found:
        say("DIFFERENT:")
        for line in found:
            say(line)
        return DIFFERENT
    say(f"EQUAL: {len(names)} scenarios, {steps} steps, the same positions.")
    return 0


def detach():
    """A terminal inside the app being quit would take this with it, so the work moves to its own session."""
    child = os.fork()
    if child:
        for number in (signal.SIGINT, signal.SIGTERM):
            signal.signal(number, lambda received, _: os.kill(child, received))
        signal.signal(signal.SIGHUP, signal.SIG_IGN)
        _, status = os.waitpid(child, 0)
        code = os.waitstatus_to_exitcode(status)
        os._exit(code if code >= 0 else Stop.code)
    os.setsid()


def interrupt(number, frame):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=("record", "compare", "twice"))
    parser.add_argument("--app", type=Path, help="the app bundle under test")
    parser.add_argument("--recording", type=Path, default=RECORDING)
    parser.add_argument("--sabotage", action="store_true", help="change one setting, to see the comparison speak up")
    parser.add_argument("--only", help="comma separated scenario names, for looking into one")
    options = parser.parse_args()
    if options.sabotage and options.mode != "compare":
        parser.error("--sabotage goes with compare")
    detach()
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    signal.signal(signal.SIGTERM, interrupt)
    try:
        code = run(options)
    except Stop as error:
        say(f"{error.label}: {error}")
        code = error.code
    except KeyboardInterrupt:
        code = Touched.code
    except BaseException:  # An uncaught error would exit 1, which means "different".
        say(traceback.format_exc())
        code = Stop.code
    sys.exit(code)


if __name__ == "__main__":
    main()
