"""The --tracking branch of setup-linux.sh, with every root command faked."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

BRIDGE = Path(__file__).resolve().parent.parent / "linux_bridge"


class TrackingSetupTests(unittest.TestCase):
    def run_setup(self, with_rule=True, exit_code=0):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            setup, fake = tmp / "setup", tmp / "fake"
            setup.mkdir()
            fake.mkdir()
            shutil.copy(BRIDGE / "setup-linux.sh", setup)
            if with_rule:
                shutil.copy(BRIDGE / "70-rayliminal.rules", setup)
            log = tmp / "log"
            # as_root uses sudo for a normal user and runs sh directly for root.
            for name in ("sudo", "sh", "udevadm", "install"):
                command = fake / name
                command.write_text('#!/bin/sh\nprintf "%s\\n" "${0##*/}" "$@" >>"$FAKE_LOG"\n'
                                   f'[ {exit_code} = 0 ] || echo "refused" >&2\nexit {exit_code}\n')
                command.chmod(0o755)
            environment = dict(os.environ, PATH=f"{fake}:{os.environ['PATH']}", FAKE_LOG=str(log))
            environment.pop("RAYLIMINAL_GUI_SETUP", None)
            result = subprocess.run([shutil.which("bash"), str(setup / "setup-linux.sh"), "--tracking"],
                                    env=environment, capture_output=True, text=True)
            commands = log.read_text().splitlines() if log.exists() else []
            return result, commands, str(setup / "70-rayliminal.rules")

    def test_installs_the_rule_beside_the_script_with_one_prompt(self):
        result, commands, rule = self.run_setup()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(commands[-1], rule)
        self.assertEqual(sum("install -D" in line for line in commands), 1)
        self.assertTrue(any("udevadm control --reload-rules" in line for line in commands))
        self.assertIn("reconnect", result.stdout)

    def test_refused_prompt_fails_with_its_reason(self):
        result, _, _ = self.run_setup(exit_code=126)
        self.assertEqual(result.returncode, 126)
        self.assertEqual(result.stderr.strip(), "refused")

    def test_missing_rule_stops_before_the_prompt(self):
        result, commands, _ = self.run_setup(with_rule=False)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(commands, [])
        self.assertIn("70-rayliminal.rules", result.stderr)


if __name__ == "__main__":
    unittest.main()
