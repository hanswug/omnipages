# SPDX-License-Identifier: GPL-2.0-only
"""Runs the tests of the tools side by side. Each part has a process and temporary folders of its own."""

import concurrent.futures
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKERS = 4
# Every test of these waits for processes, and none shares anything with another.
ONE_BY_ONE = {"test_compare"}


def tests_in(suite):
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from tests_in(item)
        else:
            yield item.id()


def parts():
    for folder in (ROOT / "Tests/DevToolingTests",):
        for path in sorted(folder.glob("test_*.py")):
            if path.stem in ONE_BY_ONE:
                sys.path.insert(0, str(folder))
                found = list(tests_in(unittest.defaultTestLoader.loadTestsFromName(path.stem)))
                yield from ((folder, name) for name in found)
            else:
                yield folder, path.stem


def run(part):
    folder, name = part
    return name, subprocess.run(
        [sys.executable, "-m", "unittest", name], cwd=folder, capture_output=True, text=True, check=False
    )


def main():
    failed, count = [], 0
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        for name, result in pool.map(run, sorted(parts(), key=lambda part: "." in part[1])):
            ran = next((line for line in result.stderr.splitlines() if line.startswith("Ran ")), "Ran 0 tests")
            count += int(ran.split()[1])
            if result.returncode or ran.startswith("Ran 0 "):
                failed.append(name)
                print(result.stdout + result.stderr, file=sys.stderr)
    print(f"{count} tests, {len(failed)} parts failed" + "".join(f"\n  {name}" for name in failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
