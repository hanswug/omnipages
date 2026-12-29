from pathlib import Path
import argparse
import importlib.util
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Scripts"))
SPEC = importlib.util.spec_from_file_location("test_shards", ROOT / "Scripts/test_shards.py")
shards = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(shards)

ALPHA_ONE = "OmniWMTests.AlphaTests/testOne"
ALPHA_TWO = "OmniWMTests.AlphaTests/testTwo"
BETA_SKIPPED = "OmniWMTests.BetaTests/testSkipped"
GAMMA_NEVER = "OmniWMTests.GammaTests/testNever"
ALPHA_SUITE = ALPHA_ONE.partition("/")[0]
BETA_SUITE = BETA_SKIPPED.partition("/")[0]
GAMMA_SUITE = GAMMA_NEVER.partition("/")[0]
PROCESS_TIMEOUT_SECONDS = 10

LOG = """Test Suite 'AlphaTests' started at 2026-11-29 15:00:00.000.
Test Case '-[OmniWMTests.AlphaTests testOne]' started.
Test Case '-[OmniWMTests.AlphaTests testOne]' passed (0.001 seconds).
Test Case '-[OmniWMTests.AlphaTests testTwo]' started.
/tmp/AlphaTests.swift:9: error: -[OmniWMTests.AlphaTests testTwo] : XCTAssertTrue failed
Test Case '-[OmniWMTests.AlphaTests testTwo]' failed (0.002 seconds).
Test Case '-[OmniWMTests.BetaTests testSkipped]' started.
Test Case '-[OmniWMTests.BetaTests testSkipped]' skipped (0.000 seconds).
"""

FAKE_XCTEST = """import json
from pathlib import Path
import sys
exit_codes, test_option, cases, bundle = sys.argv[1:]
specifiers = cases.split(",")
assert test_option == "-XCTest", sys.argv
for specifier in specifiers:
    assert Path(bundle).stem == specifier.partition(".")[0], sys.argv
    print(f"Test Case '-[{specifier} testOne]' passed (0.001 seconds).")
sys.exit(max(json.loads(exit_codes)[suite] for suite in specifiers))
"""

BLOCKING_XCTEST = r"""import json
import os
from pathlib import Path
import socket
import subprocess
import sys

fixture_root = Path(os.environ.get("OMNIWM_TEST_SHELL_FIXTURE_ROOT", sys.argv[2]))
fixture_root.mkdir(exist_ok=True)
(fixture_root / "copied-shell").mkdir()
with socket.create_connection(("127.0.0.1", int(sys.argv[1]))) as connection:
    fd = connection.fileno()
    descendant = subprocess.Popen(
        [sys.executable, "-c", "import os, sys; os.read(int(sys.argv[1]), 1)", str(fd)], pass_fds=(fd,),
    )
    connection.sendall(json.dumps([os.getpid(), os.getpgrp(), str(fixture_root)]).encode() + b"\n")
    connection.recv(1)
    descendant.wait()
"""

RUNNER_WITH_FAKE_XCTEST = """import contextlib
import os
from pathlib import Path
import sys

scripts, scratch, case, port, fake = sys.argv[1:]
sys.path.insert(0, scripts)
import test_shards as shards

shards.hold_build = lambda *_: contextlib.nullcontext()
shards.discover = lambda *_: [case]
shards.xctest_launch = lambda *_: (
    [sys.executable, "-c", fake, port, str(Path(scratch) / "unmanaged-fixture")],
    {"OmniWMTests": Path(scratch) / "OmniWMTests.xctest"},
    dict(os.environ),
)
sys.argv = [sys.argv[0], "--prebuilt", "--shards", "1", "--scratch-path", scratch]
sys.exit(shards.main())
"""


class TestShardsTests(unittest.TestCase):
    def test_outcomes_read_every_finished_case_once(self):
        self.assertEqual(shards.outcomes(LOG), [(ALPHA_ONE, "passed"), (ALPHA_TWO, "failed"), (BETA_SKIPPED, "skipped")])

    def test_problems_name_failed_missing_repeated_unknown_and_empty_processes(self):
        logs = ["1-1.log", "2-1.log", "2-2.log"]
        found = shards.problems(
            [ALPHA_ONE, ALPHA_TWO, GAMMA_NEVER],
            [[(ALPHA_ONE, "passed"), (ALPHA_TWO, "failed")], [(ALPHA_ONE, "passed"), (BETA_SKIPPED, "skipped")], []],
            logs,
        )
        self.assertEqual(found["failed"], [ALPHA_TWO])
        self.assertEqual(found["missing"], [GAMMA_NEVER])
        self.assertEqual(found["repeated"], [ALPHA_ONE])
        self.assertEqual(found["unknown"], [BETA_SKIPPED])
        self.assertEqual(found["empty processes"], [logs[-1]])
        self.assertEqual(found["discovery"], [])

    def test_a_complete_run_has_no_problems(self):
        found = shards.problems([ALPHA_ONE, BETA_SKIPPED], [[(ALPHA_ONE, "passed")], [(BETA_SKIPPED, "skipped")]], ["a", "b"])
        self.assertFalse(any(found.values()))

    def test_an_empty_run_never_passes(self):
        log = "1-1.log"
        found = shards.problems([], [[]], [log])
        self.assertTrue(found["discovery"])
        self.assertEqual(found["empty processes"], [log])

    def test_shard_counts_must_be_positive(self):
        valid_count = 2
        self.assertEqual(shards.positive(str(valid_count)), valid_count)
        with self.assertRaises(argparse.ArgumentTypeError):
            shards.positive("0")

    def test_discovery_keeps_xctest_ids_and_refuses_any_it_cannot_run(self):
        self.assertEqual(shards.xctest_ids(f"{ALPHA_ONE}\n\n{BETA_SKIPPED}\n"), [ALPHA_ONE, BETA_SKIPPED])
        with self.assertRaises(SystemExit):
            shards.xctest_ids(f"{ALPHA_ONE}\nOmniWMTests.SwiftTestingSuite/example()\n")

    def test_a_cancelled_queue_hands_out_nothing_more(self):
        heavy, light = ["Heavy"], ["Light"]
        queue = shards.SuiteQueue([(heavy, 60.0), (light, 6.0)], 1)
        self.assertEqual(queue.take(), heavy)
        queue.cancel()
        self.assertIsNone(queue.take())

    def test_cancellation_refuses_to_launch_a_batch_already_taken(self):
        queue = shards.SuiteQueue([([ALPHA_SUITE], shards.MIN_BATCH_SECONDS)], 1)
        specifiers = queue.take()
        queue.cancel()
        command = shards.xctest_command(["xctest"], specifiers, Path("Test.xctest"))
        with patch.object(shards.subprocess, "Popen") as launch:
            self.assertIsNone(queue.run_child(command, {}, None))
        launch.assert_not_called()

    def test_a_shard_runs_batches_until_the_queue_is_empty_and_keeps_each_exit_code(self):
        with tempfile.TemporaryDirectory() as raw:
            work = Path(raw)
            fake = work / "xctest.py"
            fake.write_text(FAKE_XCTEST)
            suite_exit_codes = {ALPHA_SUITE: 0, BETA_SUITE: 3, GAMMA_SUITE: 0}
            queue = shards.SuiteQueue([([suite], shards.MIN_BATCH_SECONDS) for suite in suite_exit_codes], len(suite_exit_codes))
            shard_index = 1
            command = [sys.executable, str(fake), json.dumps(suite_exit_codes)]
            bundles = {"OmniWMTests": work / "OmniWMTests.xctest"}
            runs = shards.run_shard(shard_index, queue, command, bundles, dict(os.environ), work)
            self.assertEqual([run.specifiers for run in runs], [[suite] for suite in suite_exit_codes])
            self.assertEqual([run.exit_code for run in runs], list(suite_exit_codes.values()))
            self.assertEqual([run.log.name for run in runs],
                             [f"{shard_index}-{batch}.log" for batch in range(1, len(suite_exit_codes) + 1)])
            for run, suite in zip(runs, suite_exit_codes):
                self.assertEqual(shards.outcomes(run.log.read_text()), [(f"{suite}/testOne", "passed")])

    def test_signalling_only_the_runner_ends_the_xctest_group_and_removes_its_fixture_root(self):
        for signum in (signal.SIGINT, signal.SIGTERM):
            with self.subTest(signum=signum), tempfile.TemporaryDirectory() as raw:
                with socket.create_server(("127.0.0.1", 0)) as server:
                    server.settimeout(PROCESS_TIMEOUT_SECONDS)
                    port = str(server.getsockname()[1])
                    runner = subprocess.Popen(
                        [sys.executable, "-c", RUNNER_WITH_FAKE_XCTEST, str(ROOT / "Scripts"), raw, ALPHA_ONE, port, BLOCKING_XCTEST],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True,
                    )
                    try:
                        connection, _ = server.accept()
                        with connection, connection.makefile() as observer:
                            connection.settimeout(PROCESS_TIMEOUT_SECONDS)
                            child_pid, child_group, fixture_root = json.loads(observer.readline())
                            marker = Path(fixture_root) / "copied-shell"
                            self.assertTrue(marker.is_dir())
                            self.assertEqual(child_group, child_pid)
                            self.assertNotEqual(child_group, runner.pid)
                            runner.send_signal(signum)
                            self.assertEqual(observer.read(1), "")
                        _, stderr = runner.communicate(timeout=PROCESS_TIMEOUT_SECONDS)
                        self.assertEqual(runner.returncode, 128 + signum, stderr)
                        with self.assertRaises(ProcessLookupError):
                            os.kill(child_pid, 0)
                        self.assertFalse(Path(fixture_root).exists())
                    finally:
                        if runner.poll() is None:
                            runner.kill()
                        runner.communicate(timeout=PROCESS_TIMEOUT_SECONDS)

    def test_recorded_seconds_add_up_each_suites_parts_and_replace_the_last_run(self):
        with tempfile.TemporaryDirectory() as raw:
            path = Path(raw) / "suite-seconds.json"
            self.assertEqual(shards.recorded_seconds(path), {})
            path.write_text("{")
            self.assertEqual(shards.recorded_seconds(path), {})
            suite = ALPHA_SUITE.removeprefix("OmniWMTests.")
            other = BETA_SUITE.removeprefix("OmniWMTests.")
            previous = {suite: 9.0, other: 2.0}
            seconds_per_part = 1.3
            log = (f"Test Suite '{suite}' passed at 2026-11-29 15:00:01.000.\n"
                   f"\t Executed 2 tests, with 0 failures (0 unexpected) in {seconds_per_part} (1.35) seconds\n")
            logs = [log, log]
            shards.record_seconds(path, previous, logs)
            self.assertEqual(json.loads(path.read_text()), {**previous, suite: seconds_per_part * len(logs)})

    def test_the_build_lock_is_the_file_swiftpm_names_after_the_scratch_path(self):
        scratch = Path("/tmp/project/.build")
        lock = shards.swiftpm_lock(scratch)
        self.assertEqual(lock.parent, Path(tempfile.gettempdir()))
        self.assertEqual(lock.name, str(scratch).replace("/", "_") + ".lock")

    def test_holding_a_build_uses_the_lock_swiftpm_created_and_never_creates_it(self):
        with tempfile.TemporaryDirectory() as raw:
            scratch = Path(raw) / ".build"
            lock = shards.swiftpm_lock(scratch)
            with self.assertRaises(SystemExit):
                shards.hold_build("/usr/bin/true", scratch)
            self.assertFalse(lock.exists())
            lock.touch()
            self.addCleanup(lock.unlink)
            with shards.hold_build("/usr/bin/false", scratch) as held:
                self.assertEqual(os.fstat(held.fileno()).st_ino, lock.stat().st_ino)


if __name__ == "__main__":
    unittest.main()
