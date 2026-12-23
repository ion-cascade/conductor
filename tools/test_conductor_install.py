import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import conductor_install as install


class ReleaseSelectionTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def source(self, version):
        path = self.root / f"source-{version}"
        (path / "Scripts").mkdir(parents=True)
        (path / "tools").mkdir()
        (path / "docs").mkdir()
        (path / "docs/SETUP.md").write_text("setup\n")
        (path / "manifest.json").write_text(json.dumps({"name": install.IDENTITY, "version": version}))
        for filename in install.BRIDGE_TOOLS:
            (path / "tools" / filename).touch()
        for filename in install.SHARE_FILES:
            (path / "Scripts" / filename).touch()
        (path / "LogicProMCP").touch()
        return path

    def stage(self, version, binary_version=None):
        source = self.source(version)
        with patch.object(install.subprocess, "run") as build, patch.object(
            install.subprocess, "check_output", side_effect=[str(source), binary_version or version]
        ):
            install.install(self.root, source, None)
        self.assertIn("--disable-automatic-resolution", build.call_args.args[0])

    def test_managed_doctor_selects_bridge_or_requested_client(self):
        self.stage("1.18.0")
        launcher = str(self.root / "conductor")
        release = self.root.resolve() / "releases/1.18.0"
        binary = str(release / "bin/LogicProMCP")
        for flags, expected in [([], "custom"), (["--client", "claude-code"], "claude-code")]:
            with self.subTest(client=expected), patch.object(install, "__file__", launcher), \
                    patch.object(sys, "platform", "darwin"), patch.object(sys, "argv", [launcher, "doctor", *flags]), \
                    patch.object(os, "execve", side_effect=SystemExit) as execute:
                with self.assertRaises(SystemExit):
                    install.main()
                path, args, env = execute.call_args.args
                self.assertEqual(path, binary)
                self.assertEqual(args, [binary, "doctor", "--client", expected])
                self.assertEqual(env["LOGIC_MCP_EXECUTABLE"], binary)
                self.assertEqual(env["LOGIC_PRO_MCP_SHARE_DIR"], str(release / "share"))

    def test_first_install_update_and_previous_release(self):
        self.stage("0.5.0")
        self.stage("1.0.0")
        state = install.read_state(self.root)
        self.assertEqual({"current": "1.0.0", "previous": "0.5.0"}, state)
        install.select_release(self.root, state["previous"], state)
        self.assertEqual({"current": "0.5.0", "previous": "1.0.0"}, install.read_state(self.root))
        self.assertEqual(0o700, os.stat(self.root / "conductor").st_mode & 0o777)
        self.assertTrue((self.root / "releases/1.0.0/share/SETUP.md").is_file())

    def test_real_bounce_helper_starts_from_the_installed_share(self):
        # Use the actual checkout, independent of the synthetic SHARE_FILES fixture.
        # Only the Swift build is mocked. Isolate imports from the source tree
        # and developer site packages so a missing installed module cannot hide.
        source = Path(install.__file__).resolve().parent.parent
        version = install.read_manifest(source)
        (self.root / "LogicProMCP").touch()
        with patch.object(install.subprocess, "run"), patch.object(
            install.subprocess, "check_output", side_effect=[str(self.root), version]
        ):
            install.install(self.root, source, None)
        release = install.release_directory(self.root, version)
        share = Path(install.runtime_environment(self.root, release)["LOGIC_PRO_MCP_SHARE_DIR"])
        result = subprocess.run(
            [sys.executable, "-E", "-S", "-B", "logic_bounce.py", "--help"],
            cwd=share, capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertIn("--target-path", result.stdout)
        self.assertEqual(
            (source / "Scripts/logic_ui_labels.py").read_bytes(),
            (share / "logic_ui_labels.py").read_bytes(),
        )

    def test_missing_bounce_labels_refuses_update_before_build(self):
        self.stage("0.5.0")
        source = self.source("1.0.0")
        (source / "Scripts/logic_ui_labels.py").unlink(missing_ok=True)
        with patch.object(install.subprocess, "run") as build:
            with self.assertRaisesRegex(install.InstallError, r"Scripts/logic_ui_labels\.py"):
                install.install(self.root, source, None)
            build.assert_not_called()
        self.assertEqual("0.5.0", install.read_state(self.root)["current"])

    def test_failed_version_check_keeps_previous_selection(self):
        self.stage("0.5.0")
        with self.assertRaisesRegex(install.InstallError, "expected 1.0.0"):
            self.stage("1.0.0", "0.5.0")
        self.assertEqual("0.5.0", install.read_state(self.root)["current"])
        self.assertFalse((self.root / "releases/1.0.0").exists())

    def test_live_broker_lock_blocks_selecting_new_files(self):
        self.stage("0.5.0")
        with install.lock_file(self.root / "bridge.lock", "busy"):
            with self.assertRaisesRegex(install.InstallError, "Stop"):
                self.stage("1.0.0")
        self.assertEqual("0.5.0", install.read_state(self.root)["current"])
        self.assertFalse((self.root / "releases/1.0.0").exists())
