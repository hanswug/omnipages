# SPDX-License-Identifier: GPL-2.0-only
"""The two window managers as the comparison and its guardian see them: which runs, how to stop, start and ask it."""

import json
import os
from pathlib import Path
import plistlib
import signal
import subprocess
import time

APPS = {
    "com.hanswug.omnipages": ("OmniPages", "omnipagesctl", "OMNIPAGES_SOCKET", "omnipages"),
    "com.hanswug.OmniHW": ("OmniHW", "omnihwctl", "OMNIWM_SOCKET", "omnihw"),
}
BUNDLE_IDS = {traits[0]: bundle_id for bundle_id, traits in APPS.items()}
QUIT = """
ObjC.import("AppKit");
function run(args) {
    const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(args[0]);
    for (let index = 0; index < apps.count; index++) {
        apps.objectAtIndex(index).terminate;
    }
}"""
# Tests put stand-ins here; nothing else should.
TOOLS = {
    "open": ["/usr/bin/open"],
    "pgrep": ["/usr/bin/pgrep", "-a", "-x", "-U", str(os.getuid())],
    "ps": ["/bin/ps", "-o", "comm=", "-p"],
    "quit": ["/usr/bin/osascript", "-l", "JavaScript", "-e", QUIT],
    "alert": ["/usr/bin/osascript", "-e"],
} | json.loads(os.environ.get("COMPARE_TOOLS", "{}"))
PATIENCE = float(os.environ.get("COMPARE_PATIENCE", "5"))
# Quitting is when the app puts its windows back and saves where they belong, so it gets longer.
QUIT_PATIENCE = float(os.environ.get("COMPARE_QUIT_PATIENCE", "12"))
START_PATIENCE = float(os.environ.get("COMPARE_START_PATIENCE", "20"))


class App:
    def __init__(self, path):
        self.path = Path(path).expanduser().resolve()
        with (self.path / "Contents/Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        self.bundle_id = info["CFBundleIdentifier"]
        if self.bundle_id not in APPS:
            raise ValueError(f"{self.path} is neither OmniPages nor OmniHW")
        self.name, ctl, self.socket_variable, self.folder = APPS[self.bundle_id]
        self.ctl = self.path / "Contents/MacOS" / ctl
        self.version = f"{info.get('CFBundleShortVersionString')} ({info.get('OMNIWMGitHash', '?')})"


def tool(name, *arguments, **options):
    return subprocess.run([*TOOLS[name], *arguments], capture_output=True, text=True, check=False, **options)


def pids(name):
    return [int(pid) for pid in tool("pgrep", name).stdout.split()]


def running():
    return {name: found for name in BUNDLE_IDS if (found := pids(name))}


def bundle_of(pid):
    executable = tool("ps", str(pid)).stdout.strip()
    bundle, marker, _ = executable.partition("/Contents/MacOS/")
    return bundle if marker else None


def wait_for(condition, seconds):
    deadline = time.monotonic() + seconds
    while True:
        if condition():
            return True
        if time.monotonic() > deadline:
            return False
        time.sleep(0.1)


def stop(name):
    """Asks it to quit and kills it if it does not. Returns (gone, had to kill)."""
    if not pids(name):
        return True, False
    # Not waited for: a hung app never answers the request.
    asking = subprocess.Popen(
        [*TOOLS["quit"], BUNDLE_IDS[name]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )
    gone = wait_for(lambda: not pids(name), QUIT_PATIENCE)
    if asking.poll() is None:
        asking.kill()
    asking.wait()
    if gone:
        return True, False
    for pid in pids(name):
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    return wait_for(lambda: not pids(name), PATIENCE), True


def start(app, environment=None):
    """Opens the app, unless one of the two window managers still runs. Returns its pid or None."""
    if running():
        return None
    arguments = []
    for key, value in (environment or {}).items():
        arguments += ["--env", f"{key}={value}"]
    # The app inherits what opens it, and shows it: its Settings offer a folder from the PATH.
    plain = {**os.environ, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"}
    tool("open", *arguments, str(app.path), env=plain)
    wait_for(lambda: pids(app.name), START_PATIENCE)
    found = pids(app.name)
    return found[0] if found else None


def ctl(app, *arguments, socket=None):
    environment = {key: value for key, value in os.environ.items() if key not in ("OMNIPAGES_SOCKET", "OMNIWM_SOCKET")}
    if socket:
        environment[app.socket_variable] = str(socket)
    try:
        return subprocess.run(
            [str(app.ctl), *arguments], env=environment, capture_output=True, text=True, timeout=10, check=False
        )
    except (subprocess.TimeoutExpired, OSError) as error:
        return subprocess.CompletedProcess(arguments, 2, "", str(error))


def query(app, what, socket=None):
    result = ctl(app, "query", what, "--format", "json", socket=socket)
    try:
        return json.loads(result.stdout)["result"]["payload"][what]
    except (ValueError, KeyError, TypeError):
        return None


def answers(app, socket=None, seconds=None):
    return wait_for(lambda: ctl(app, "ping", socket=socket).returncode == 0, seconds or START_PATIENCE)
