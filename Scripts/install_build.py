#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Install a built OmniPages.app over the live one, migrating settings and going back on failure.

    python3 Scripts/install_build.py [--app PATH] [--backups FOLDER]
"""

import argparse
import contextlib
from datetime import datetime
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile

SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
sys.path.insert(0, str(SCRIPTS))
sys.path.insert(0, str(SCRIPTS / "compare"))
import machine  # noqa: E402
import migrate_settings  # noqa: E402

BUNDLE_ID = "com.hanswug.omnipages"
# Tests put stand-ins here; nothing else should.
TOOLS = {
    "codesign": ["/usr/bin/codesign"],
    "ditto": ["/usr/bin/ditto"],
} | json.loads(os.environ.get("INSTALL_TOOLS", "{}"))
SETTLE_PATIENCE = float(os.environ.get("INSTALL_SETTLE_PATIENCE", "10"))
WINDOWS_PATIENCE = float(os.environ.get("INSTALL_WINDOWS_PATIENCE", "8"))
LOG = []


def say(text):
    """Also into a log, because the terminal may belong to the app that is being replaced."""
    if LOG:
        with contextlib.suppress(OSError), LOG[-1].open("a") as log:
            log.write(text + "\n")
    with contextlib.suppress(OSError):
        print(text, flush=True)


def detach():
    """A terminal inside the app being quit would take this with it, so the work moves to its own session."""
    child = os.fork()
    if child:
        for number in (signal.SIGINT, signal.SIGTERM):
            signal.signal(number, lambda received, _: os.kill(child, received))
        signal.signal(signal.SIGHUP, signal.SIG_IGN)
        code = os.waitstatus_to_exitcode(os.waitpid(child, 0)[1])
        os._exit(code if code >= 0 else 2)
    os.setsid()
    signal.signal(signal.SIGHUP, signal.SIG_IGN)


def run_tool(name, *arguments):
    return subprocess.run([*TOOLS[name], *arguments], capture_output=True, text=True, check=False)


def config_folder():
    xdg = os.environ.get("XDG_CONFIG_HOME")
    return (Path(xdg) if xdg else Path.home() / ".config") / "omnipages"


def load_app(path):
    try:
        return machine.App(path), None
    except (OSError, ValueError, KeyError, plistlib.InvalidFileException) as error:
        return None, str(error)


def picture(app):
    data = {what: machine.query(app, what) for what in ("workspaces", "displays", "rules", "windows")}
    if any(value is None for value in data.values()):
        return None
    return {
        "workspaces": sorted((w["rawName"], w.get("displayName") or "", w["layout"]) for w in data["workspaces"]),
        "gaps": sorted(
            (d["name"], d["innerGap"], d["outerGapLeft"], d["outerGapRight"], d["outerGapTop"], d["outerGapBottom"])
            for d in data["displays"]
        ),
        "rules": len(data["rules"]),
        "windows": sorted(
            (
                w["app"]["name"], w["workspace"]["rawName"], w["mode"], w.get("scratchpadIndex") or 0,
                (w.get("frame") or {}).get("width") or 0, (w.get("frame") or {}).get("height") or 0,
            )
            for w in data["windows"]
        ),
    }


def trial_migrate(config_dir):
    if not config_dir.is_dir():
        return f"settings folder not found at {config_dir}"
    with tempfile.TemporaryDirectory(prefix="omnipages-install-check-") as temp:
        trial = Path(temp) / "omnipages"
        # Follow symlinks here so migrate_settings.replace cannot touch a linked real file.
        shutil.copytree(config_dir, trial, symlinks=False)
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                migrate_settings.run(trial, backup=False)
        except migrate_settings.Refused as error:
            return f"settings migration refused: {error}"
    return None


def preflight(built_path, live_path, config_dir):
    if not built_path.is_dir():
        return None, f"build not found at {built_path}"
    signed = run_tool("codesign", "--verify", "--deep", str(built_path))
    if signed.returncode != 0:
        detail = (signed.stderr or signed.stdout).strip()
        return None, f"codesign verification failed: {detail}" if detail else "codesign verification failed"
    candidate, error = load_app(built_path)
    if error or candidate.bundle_id != BUNDLE_ID:
        return None, f"build is not {BUNDLE_ID} ({error or candidate.bundle_id})"
    running = machine.running()
    if "OmniHW" in running:
        return None, "OmniHW is running"
    if "OmniPages" not in running:
        return None, "OmniPages is not running"
    if not live_path.is_dir():
        return None, f"live app not found at {live_path}"
    live, error = load_app(live_path)
    if error or live.bundle_id != BUNDLE_ID:
        return None, f"live app is not {BUNDLE_ID} ({error or live.bundle_id})"
    if not machine.answers(live, seconds=machine.PATIENCE):
        return None, "OmniPages is not answering"
    if problem := trial_migrate(config_dir):
        return None, problem
    return live, None


def make_backup_dir(backups_root):
    backups_root.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y-%m-%d-%H%M%S")
    folder, number = backups_root / stamp, 2
    while folder.exists():
        folder, number = backups_root / f"{stamp}-{number}", number + 1
    folder.mkdir()
    LOG.append(folder / "install.log")
    return folder


def snapshot_config(config_dir, backup_dir):
    target, staging = backup_dir / "config", backup_dir / "config.new"
    if staging.exists():
        shutil.rmtree(staging)
    shutil.copytree(config_dir, staging, symlinks=True)
    if target.exists():
        shutil.rmtree(target)
    staging.rename(target)


def manual_recovery(live_path, backup_dir, why):
    say(f"Could not restore automatically: {why}.")
    say(f"Open {live_path} by hand, or unzip {backup_dir / 'OmniPages.app.zip'} into {live_path.parent}.")
    say(f"Your backed-up settings are in {backup_dir / 'config'}.")
    return 2


def go_back(why, live_path, config_dir, backup_dir, old_bundle, staging_app, settings_moved=True):
    say(f"Going back: {why}.")
    try:
        gone, _ = machine.stop("OmniPages")
        if not gone:
            return manual_recovery(live_path, backup_dir, "could not stop the new app")
        if staging_app.exists():
            shutil.rmtree(staging_app)
        if old_bundle.exists():
            if live_path.exists():
                shutil.rmtree(live_path)
            shutil.move(str(old_bundle), str(live_path))
            shutil.rmtree(old_bundle.parent)
        # Before the migration the folder holds what the old app wrote last, which is newer than the copy.
        if settings_moved and (config_backup := backup_dir / "config").exists():
            if config_dir.exists():
                shutil.rmtree(config_dir)
            shutil.copytree(config_backup, config_dir, symlinks=True)
        restored = machine.App(live_path)
        if machine.start(restored) is None or not machine.answers(restored):
            return manual_recovery(live_path, backup_dir, "the old app did not start or answer")
    except BaseException as error:
        return manual_recovery(live_path, backup_dir, str(error) or type(error).__name__)
    say(f"Restored previous OmniPages ({restored.version}) and its settings.")
    return 1


def install(built_path, backups_root):
    live_path, config_dir = Path.home() / "Applications/OmniPages.app", config_folder()
    live, problem = preflight(built_path, live_path, config_dir)
    if problem:
        say(f"Refused: {problem}. Nothing changed.")
        return 1
    before = picture(live)
    if before is None:
        say("Refused: OmniPages did not answer queries. Nothing changed.")
        return 1

    backup_dir = make_backup_dir(backups_root)
    zipped = run_tool("ditto", "-c", "-k", "--keepParent", str(live_path), str(backup_dir / "OmniPages.app.zip"))
    if zipped.returncode != 0:
        shutil.rmtree(backup_dir)
        detail = (zipped.stderr or zipped.stdout).strip()
        reason = f"could not back up the live app: {detail}" if detail else "could not back up the live app"
        say(f"Refused: {reason}. Nothing changed.")
        return 1
    snapshot_config(config_dir, backup_dir)

    old_bundle = backup_dir / "swap/OmniPages.app"
    staging_app = live_path.parent / f".{live_path.name}.installing"
    settings_moved = False
    try:
        gone, killed = machine.stop("OmniPages")
        if not gone:
            say("The old app would not quit; nothing changed.")
            return 1
        snapshot_config(config_dir, backup_dir)
        settings_moved = True
        with contextlib.redirect_stdout(io.StringIO()) as migrated:
            migrate_settings.run(config_dir)
        say(migrated.getvalue().rstrip())
        if staging_app.exists():
            shutil.rmtree(staging_app)
        shutil.copytree(built_path, staging_app, symlinks=True)
        old_bundle.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(live_path), str(old_bundle))
        shutil.move(str(staging_app), str(live_path))
        installed = machine.App(live_path)
        if machine.start(installed) is None or not machine.answers(installed):
            return go_back("the new app did not start or answer", live_path, config_dir, backup_dir, old_bundle, staging_app)
        same = lambda: (now := picture(installed)) is not None and all(now[k] == before[k] for k in ("workspaces", "gaps", "rules"))
        if not machine.wait_for(same, SETTLE_PATIENCE):
            return go_back("workspaces, margins, or app rules did not match", live_path, config_dir, backup_dir, old_bundle, staging_app)
        machine.wait_for(lambda: (now := picture(installed)) is not None and now["windows"] == before["windows"], WINDOWS_PATIENCE)
        after = picture(installed)
        shutil.rmtree(old_bundle.parent)
    except BaseException as error:
        why = "interrupted" if isinstance(error, KeyboardInterrupt) else (str(error) or type(error).__name__)
        return go_back(why, live_path, config_dir, backup_dir, old_bundle, staging_app, settings_moved)

    windows = "same" if after is not None and after["windows"] == before["windows"] else "different"
    note = " (had to be killed)" if killed else ""
    say(f"Installed OmniPages {installed.version} over {live.version}{note}.")
    say(f"Workspaces, margins, and app rules match; windows: {windows}.")
    say(f"Backup kept in {backup_dir}.")
    return 0


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--app", type=Path, default=ROOT / "dist/OmniPages.app", help="built OmniPages.app to install")
    parser.add_argument("--backups", type=Path, default=Path.home() / "Developer/omnipages-backups", help="folder for backups")
    options = parser.parse_args(arguments)
    detach()
    return install(options.app.expanduser().resolve(), options.backups.expanduser().resolve())


if __name__ == "__main__":
    sys.exit(main())
