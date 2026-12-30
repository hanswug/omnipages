import os
from pathlib import Path
import shutil
import subprocess
import tempfile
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
        )
        self.write_command(tools / "pgrep", "exit 1\n")
        self.write_command(tools / "sleep", "exit 0\n")
        self.write_command(
            tools / "open", 'touch "$OMNIWM_TEST_ROOT/opened"\n'
        )
        self.config = self.root / "config"
        self.config.mkdir()
        self.dev_config = self.config / "omnipages"
        self.dev_app = self.root / "Applications" / "OmniPages.app"
        self.environment = {
            **os.environ,
            "PATH": f"{tools}:{os.environ['PATH']}",
            "OMNIWM_TEST_ROOT": str(self.root),
            "OMNIWM_DEV_INSTALL_DIR": str(self.dev_app.parent),
            "XDG_CONFIG_HOME": str(self.config),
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
            'case "${!#}" in\n' + cases + "esac\nexit 1\n",
        )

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

    def test_an_install_brings_the_new_build_and_leaves_settings_alone(self):
        self.dev_config.mkdir()
        settings = self.dev_config / "settings.luau"
        settings.write_text("return { gaps = { size = 4 } }\n")
        self.dev_app.mkdir(parents=True)
        previous_build = self.dev_app / "previous-build"
        previous_build.write_text("obsolete")

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assertFalse(previous_build.exists())
        self.assertFalse((self.root / "dist" / self.dev_app.name).exists())
        self.assertEqual(settings.read_text(), "return { gaps = { size = 4 } }\n")
        self.assertTrue((self.root / "opened").exists())


if __name__ == "__main__":
    unittest.main()
