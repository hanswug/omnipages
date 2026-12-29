"""A make-believe Mac for test_compare: processes, `open`, both apps' CLIs and the test windows' app."""

import contextlib
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import socket
import subprocess
import sys
import time
import zipfile

WORLD = Path(os.environ["FAKE_WORLD"])
NAMES = {"com.hanswug.omnipages": "OmniPages", "com.hanswug.OmniHW": "OmniHW"}
CTL = {"omnipagesctl": ("OmniPages", "OMNIPAGES_SOCKET"), "omnihwctl": ("OmniHW", "OMNIWM_SOCKET")}


@contextlib.contextmanager
def world():
    with (WORLD / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = json.loads((WORLD / "world.json").read_text())
        yield state
        (WORLD / "world.json").write_text(json.dumps(state))


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def instances(state, name=None):
    return [app for app in state["apps"] if (name is None or app["name"] == name) and alive(app["pid"])]


def spawn(*arguments, environment=None):
    # Through a shell, so that launchd reaps it, as it does an app.
    result = subprocess.run(
        ["/bin/sh", "-c", '"$0" "$@" >/dev/null 2>>"$FAKE_WORLD/errors" & echo $!', sys.executable, "-S", __file__, *arguments],
        env=environment,
        capture_output=True,
        text=True,
        check=True,
    )
    return int(result.stdout)


def settings_of(app):
    """What the fake app reads from its settings, or None when it runs on the user's own."""
    base = app["env"].get("XDG_CONFIG_HOME")
    if not base:
        return None
    text = (Path(base) / app["name"].lower() / "settings.luau").read_text()
    return {"gap": int(re.search(r"size = (\d+),", text)[1]), "upright": 'orientation = "vertical"' in text}


def open_app(arguments):
    environment = {}
    while arguments[:1] in (["-n"], ["--env"]):
        if arguments.pop(0) == "--env":
            key, _, value = arguments.pop(0).partition("=")
            environment[key] = value
    path = Path(arguments.pop(0))
    with world() as state:
        late = str(path) in state["late"]
        if late:
            state["asked"] = True
    if late:
        time.sleep(1.5)
    if path.name == "Windows.app":
        if arguments:
            spawn("windows", arguments[-1], environment=dict(os.environ))
        else:
            with world() as state:
                state["active"] = True
        return
    with world() as state:
        state["opened"].append(str(path))
        if str(path) in state["dead"]:
            return
        with (path / "Contents/Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        version = info.get("CFBundleShortVersionString", "")
        if version in state.get("dead_versions", []):
            return
        name = NAMES[info["CFBundleIdentifier"]]
        if instances(state):
            state["violations"].append(f"{path} opened beside {instances(state)}")
        state["apps"].append(
            {"name": name, "pid": spawn("wm"), "path": str(path), "version": version, "env": environment, "commands": []}
        )


def ctl(path, arguments):
    name, variable = CTL[Path(path).name]
    with world() as state:
        found = instances(state, name)
        if (
            not found
            or os.environ.get(variable) != found[0]["env"].get(variable)
            or found[0]["path"] in state["mute"]
            or found[0].get("version") in state.get("mute_versions", [])
        ):
            sys.exit(2)
        app = found[0]
        settings = settings_of(app)
        if arguments[0] == "ping":
            return
        if arguments[0] == "command":
            command = " ".join(arguments[1:])
            app["commands"].append(command)
            state["commands"].append([name, "test" if settings else "live", command])
            if command in state["unknown"]:
                sys.exit(3)
            if command == "focus left" and app["path"] in state["refusing"]:
                sys.exit(1)
        elif arguments[0] == "window":
            state["commands"].append([name, "live", " ".join(arguments[1:])])
        elif arguments[0] == "query":
            print(json.dumps({"result": {"payload": {arguments[1]: answer(state, arguments[1], app, settings)}}}))


def answer(state, what, app, settings):
    if settings is None:
        version = app.get("version", "")
        custom = state.get(f"live_{what}", {})
        if version in custom:
            return custom[version]
        if what == "windows":
            # Filled by hand: the app that was running knows, one started later has to be told.
            filled = state["filled_by_hand"] and (
                app is state["apps"][0] or [app["name"], "live", "assign-to-scratchpad ow_11 3"] in state["commands"]
            )
            return [{
                "windowId": 11, "id": "ow_11", "pid": 1, "title": "private", "app": {"name": "Editor"},
                "workspace": {"rawName": "2"}, "mode": "tiling", "isFocused": True,
                "isScratchpad": filled, "scratchpadIndex": 3 if filled else None,
            }]
        if what == "workspaces":
            return [{
                "rawName": "2", "number": 2, "layout": "niri", "isCurrent": True, "isVisible": True,
                "display": {"id": "display:1"},
            }]
        return []
    if what == "windows":
        return [{"title": title, "pid": state["helper"]} for title in state["windows"]]
    if what == "workspaces":
        return [{"rawName": name} for name in ("1", "2")] if app["path"] not in state["deaf"] else []
    return [{"isMain": True, "innerGap": settings["gap"], "orientation": "vertical" if settings["upright"] else "horizontal"}]


def frames(state):
    test = [app for app in instances(state) if settings_of(app)]
    if not test:
        return {}
    app, settings = test[0], settings_of(test[0])
    result = {}
    for index, title in enumerate(state["windows"]):
        frame = [settings["gap"] + index * (400 + settings["gap"]), 46, 400, 900 - len(app["commands"])]
        if index == 1 and app["path"] in state["broken"]:
            frame[0] += 3
        if state["jitter"]:
            frame[0] += state["calls"]
        result[title] = [frame[1], frame[0], frame[3], frame[2]] if settings["upright"] else frame
    return result


def serve(request):
    what = request["do"]
    if what == "state" and state_calls() > read("hang_after"):
        time.sleep(20)
    with world() as state:
        if what == "open":
            state["windows"].append(request["title"])
            state["heights"].append(request["height"])
            state["active"] = True
        elif what == "close":
            if request["title"] in state["windows"]:
                state["windows"].remove(request["title"])
        elif what == "clear":
            state["windows"] = []
        elif what == "state":
            touched = state["calls"] > state["touch_after"]
            if state["way_back_after"] < state["calls"]:
                (Path(os.environ["HOME"]) / ".local/state/omnipages-way-back/kept").unlink(missing_ok=True)
            shown = frames(state)
            return {
                "windows": shown, "order": list(reversed(shown)), "key": state["windows"][-1] if shown else "",
                "active": state["active"], "pid": state["helper"], "idle": -1 if touched else 100000,
            }
        elif what == "displays":
            return {"displays": state["displays"]}
        elif what == "all":
            return {"windows": [{"number": 11, "app": "Editor", "frame": state["editor"]}]}
    return {}


def read(key):
    with world() as state:
        return state[key]


def state_calls():
    with world() as state:
        state["calls"] += 1
        return state["calls"]


def windows_app(path):
    channel = socket.socket(socket.AF_UNIX)
    channel.connect(path)
    with world() as state:
        state["helper"] = os.getpid()
        state["windows"] = []
    for line in channel.makefile("rb"):
        channel.sendall(json.dumps(serve(json.loads(line))).encode() + b"\n")


def main():
    verb, *arguments = sys.argv[1:]
    if verb == "pgrep":
        with world() as state:
            found = [app["pid"] for app in instances(state, arguments[-1])]
        print("\n".join(map(str, found)))
        sys.exit(0 if found else 1)
    elif verb == "ps":
        with world() as state:
            for app in instances(state):
                if str(app["pid"]) == arguments[-1]:
                    print(f"{app['path']}/Contents/MacOS/{app['name']}")
    elif verb == "quit":
        with world() as state:
            for app in instances(state, NAMES[arguments[-1]]):
                if app["path"] not in state["stubborn"]:
                    write = state.get("write_on_quit", {}).get(app.get("version", ""))
                    if write:
                        Path(write["path"]).write_text(write["text"])
                    os.kill(app["pid"], signal.SIGKILL)
    elif verb == "codesign":
        with world() as state:
            if arguments[-1] in state.get("unsigned", []):
                print("code object is not signed at all", file=sys.stderr)
                sys.exit(1)
    elif verb == "ditto":
        source, destination = Path(arguments[-2]), Path(arguments[-1])
        with world() as state:
            state.setdefault("ditto_calls", []).append(arguments)
        with zipfile.ZipFile(destination, "w") as archive:
            for item in sorted(source.rglob("*")):
                if item.is_file():
                    archive.write(item, item.relative_to(source.parent))
    elif verb == "open":
        open_app(arguments)
    elif verb == "ctl":
        ctl(arguments[0], arguments[1:])
    elif verb == "windows":
        windows_app(arguments[0])
    elif verb == "wm":
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        time.sleep(300)


if __name__ == "__main__":
    main()
