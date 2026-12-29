import os
from pathlib import Path
import pty
import shutil
import subprocess
import tempfile
import time
import unittest


class DevInstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="omniwm-dev-tests-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        scripts = self.root / "Scripts"
        scripts.mkdir()
        source = Path(__file__).resolve().parents[2] / "Scripts" / "omniwm-dev.sh"
        self.script = scripts / source.name
        shutil.copy2(source, self.script)
        self.write_command(
            scripts / "package-app.sh",
            'mkdir -p "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app"\n'
            'printf built > "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app/new-build"\n',
        )
        tools = self.root / "tools"
        tools.mkdir()
        self.write_command(
            tools / "osascript",
            'shift 3\nprintf "%s\\n" "$@" >>"$OMNIWM_TEST_ROOT/asked-to-quit"\n'
            'echo quit >>"$OMNIWM_TEST_ROOT/steps"\n',
        )
        self.write_command(tools / "pgrep", "exit 1\n")
        self.write_command(tools / "sleep", "exit 0\n")
        self.write_command(
            tools / "open", 'touch "$OMNIWM_TEST_ROOT/opened"\necho open >>"$OMNIWM_TEST_ROOT/steps"\n'
        )
        way_back = 'echo "way-back $*" >>"$OMNIWM_TEST_ROOT/steps"\n'
        self.write_command(scripts / "way-back.sh", way_back)
        self.way_back = self.root / "installed-way-back"
        self.write_command(self.way_back, way_back)
        self.config = self.root / "config"
        self.source_config = self.config / "omnihw"
        self.source_config.mkdir(parents=True)
        self.dev_config = self.config / "omnipages"
        self.dev_app = self.root / "Applications" / "OmniPages.app"
        self.environment = {
            **os.environ,
            "PATH": f"{tools}:{os.environ['PATH']}",
            "OMNIWM_TEST_ROOT": str(self.root),
            "OMNIWM_DEV_INSTALL_DIR": str(self.dev_app.parent),
            "XDG_CONFIG_HOME": str(self.config),
            "OMNIPAGES_WAY_BACK": str(self.way_back),
        }
        self.environment.pop("OMNIWM_DEV_APP_NAME", None)

    @staticmethod
    def write_command(path, body):
        path.write_text("#!/bin/bash\nset -eu\n" + body)
        path.chmod(0o755)

    def run_script(self, command):
        return subprocess.run(
            ["/bin/bash", str(self.script), command],
            env=self.environment,
            text=True,
            capture_output=True,
            check=False,
        )

    def install(self):
        return self.run_script("install")

    def running(self, *names):
        cases = "".join(f"  '{name}') printf '123\\n'; exit 0 ;;\n" for name in names)
        self.write_command(
            self.root / "tools" / "pgrep",
            # Without -a a real pgrep cannot see the app whose terminal runs the script.
            '[ "$1" = -a ] || exit 1\ncase "${!#}" in\n' + cases + "esac\nexit 1\n",
        )

    def steps(self):
        log = self.root / "steps"
        return log.read_text().splitlines() if log.exists() else []

    def asked_to_quit(self):
        log = self.root / "asked-to-quit"
        return log.read_text().split() if log.exists() else []

    def test_shutdown_timeout_preserves_installation_and_settings(self):
        self.dev_app.mkdir(parents=True)
        previous_build = self.dev_app / "previous-build"
        previous_build.write_text("installed")
        self.running("OmniPages")

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("still running", result.stderr)
        self.assertEqual(previous_build.read_text(), "installed")
        self.assertFalse(self.dev_config.exists())
        self.assertFalse((self.root / "opened").exists())

    def test_settings_are_copied_once_from_omnihw_as_independent_files(self):
        original = self.root / "original-settings.luau"
        original.write_text("return { gaps = { size = 8 } }\n")
        (self.source_config / "settings.luau").symlink_to(original)
        (self.source_config / "shell").mkdir()
        (self.source_config / "shell" / "shell.luau").write_text("return {}\n")

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assertFalse((self.root / "dist" / self.dev_app.name).exists())
        dev_settings = self.dev_config / "settings.luau"
        self.assertFalse(dev_settings.is_symlink())
        self.assertEqual(dev_settings.read_text(), original.read_text())
        self.assertEqual((self.dev_config / "shell" / "shell.luau").read_text(), "return {}\n")
        dev_settings.write_text("return { gaps = { size = 4 } }\n")
        previous_build = self.dev_app / "previous-build"
        previous_build.write_text("obsolete")
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(previous_build.exists())
        self.assertEqual(dev_settings.read_text(), "return { gaps = { size = 4 } }\n")
        self.assertEqual(original.read_text(), "return { gaps = { size = 8 } }\n")

    def test_install_quits_only_omnipages(self):
        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.asked_to_quit(), ["com.hanswug.omnipages"])
        self.assertTrue((self.root / "opened").exists())

    def test_install_next_to_omnihw_neither_quits_it_nor_starts(self):
        self.running("OmniHW|OmniWM")

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assertIn("not started", result.stdout)
        self.assertEqual(self.asked_to_quit(), ["com.hanswug.omnipages"])
        self.assertFalse((self.root / "opened").exists())

    def test_move_failure_stops_before_success_message_and_launch(self):
        self.write_command(self.root / "tools" / "mv", "exit 1\n")

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("omniwm-dev: installed", result.stdout)
        self.assertFalse((self.root / "opened").exists())
        self.assertEqual(
            (self.root / "dist" / self.dev_app.name / "new-build").read_text(), "built"
        )

    def test_without_omnihw_settings_the_defaults_are_used(self):
        self.source_config.rmdir()

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.dev_config.is_dir())
        self.assertFalse((self.dev_config / "settings.luau").exists())
        self.assertTrue((self.root / "opened").exists())

    def test_switch_arms_the_way_back_before_quitting_anything(self):
        self.dev_app.mkdir(parents=True)

        result = self.run_script("switch")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.steps(), ["way-back trial", "quit", "open"])
        self.assertEqual(
            self.asked_to_quit(), ["com.hanswug.OmniHW", "com.barut.OmniWM", "com.barut.OmniWM.dev"]
        )

    def test_switch_refuses_without_the_current_way_back(self):
        self.dev_app.mkdir(parents=True)
        for spoil in (lambda: self.way_back.write_text("#!/bin/bash\nexit 0\n"), self.way_back.unlink):
            spoil()

            result = self.run_script("switch")

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("make way-back", result.stderr)
            self.assertEqual(self.steps(), [])

    def test_switch_does_not_open_while_omnihw_stays(self):
        self.dev_app.mkdir(parents=True)
        self.running("OmniHW|OmniWM")

        result = self.run_script("switch")

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("still running", result.stderr)
        self.assertFalse((self.root / "opened").exists())
        self.assertEqual(self.steps()[0], "way-back trial")

    def test_switch_goes_back_when_the_app_cannot_be_opened(self):
        self.dev_app.mkdir(parents=True)
        self.write_command(self.root / "tools" / "open", "exit 1\n")

        result = self.run_script("switch")

        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.steps(), ["way-back trial", "quit", "way-back "])

    def test_switch_finishes_when_the_terminal_it_runs_in_closes_with_omnihw(self):
        self.dev_app.mkdir(parents=True)
        quitting = self.root / "quitting"
        self.write_command(
            self.root / "tools" / "osascript", 'touch "$OMNIWM_TEST_ROOT/quitting"\n/bin/sleep 1\n'
        )
        pid, terminal = pty.fork()
        if pid == 0:
            os.execve("/bin/bash", ["bash", str(self.script), "switch"], self.environment)
        deadline = time.monotonic() + 30
        while not quitting.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        os.close(terminal)
        os.waitpid(pid, 0)
        while not (self.root / "opened").exists() and time.monotonic() < deadline:
            time.sleep(0.05)

        self.assertTrue((self.root / "opened").exists())


if __name__ == "__main__":
    unittest.main()
