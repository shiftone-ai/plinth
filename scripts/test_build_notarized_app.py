"""Tests for release version resolution and build-notarized-app.sh validation."""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
BUILD_SCRIPT = SCRIPTS_DIR / "build-notarized-app.sh"
RESOLVE_SCRIPT = SCRIPTS_DIR / "resolve-release-version.py"


class BuildNotarizedAppTests(unittest.TestCase):
    def setUp(self) -> None:
        self.repo = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.repo)
        self._git("init")
        self._git("config", "user.name", "Test User")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "commit.gpgsign", "false")
        self._git("config", "tag.gpgSign", "false")
        self._git("config", "core.hooksPath", "/dev/null")
        (self.repo / ".gitignore").write_text(".build/\n__pycache__/\n", encoding="utf-8")
        (self.repo / "Package.swift").write_text("// swift-tools-version: 6.4\n", encoding="utf-8")
        (self.repo / "Resources").mkdir()
        (self.repo / "Resources/Info.plist").write_text("<plist/>\n", encoding="utf-8")
        (self.repo / "Sources").mkdir()
        (self.repo / "Sources/Main.swift").write_text("let version = 1\n", encoding="utf-8")
        (self.repo / "Tests").mkdir()
        (self.repo / "Tests/MainTests.swift").write_text("let test = 1\n", encoding="utf-8")
        scripts_copy = self.repo / "scripts"
        scripts_copy.mkdir()
        shutil.copy2(BUILD_SCRIPT, scripts_copy / BUILD_SCRIPT.name)
        if RESOLVE_SCRIPT.exists():
            shutil.copy2(RESOLVE_SCRIPT, scripts_copy / RESOLVE_SCRIPT.name)
        (scripts_copy / "create-xcode-project.py").write_text(
            "import sys\nsys.exit(99)\n", encoding="utf-8"
        )
        self._git("add", ".")
        self._git("commit", "-m", "initial commit")
        self.tools = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tools)
        self._install_betterleaks("1.10.1")
        (self.tools / "python3").symlink_to(sys.executable)

    def _install_betterleaks(self, version: str) -> None:
        tool = self.tools / "betterleaks"
        tool.write_text(f"#!/bin/sh\necho {version}\n", encoding="utf-8")
        tool.chmod(0o755)

    def _clean_env(self, **extra: str) -> dict[str, str]:
        env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        env.update(extra)
        return env

    def _git(self, *args: str) -> str:
        result = subprocess.run(
            ["git", *args],
            cwd=self.repo,
            env=self._clean_env(),
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout.strip()

    def _commit_change(self, content: str, message: str) -> str:
        (self.repo / "Sources/Main.swift").write_text(content, encoding="utf-8")
        self._git("add", "Sources/Main.swift")
        self._git("commit", "-m", message)
        return self._git("rev-parse", "HEAD")

    def _run_build(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["zsh", str(self.repo / "scripts" / BUILD_SCRIPT.name), *args],
            cwd=self.repo,
            env=self._clean_env(
                PLINTH_TEAM_ID="TESTTEAMID", PATH=f"{self.tools}:/usr/bin:/bin:/usr/sbin:/sbin"
            ),
            capture_output=True,
            text=True,
            check=False,
        )

    def _run_resolve(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(RESOLVE_SCRIPT), "--repo", str(self.repo), *args],
            env=self._clean_env(),
            capture_output=True,
            text=True,
            check=False,
        )

    def test_missing_secret_scanner_stops_before_archiving(self) -> None:
        (self.tools / "betterleaks").unlink()
        result = self._run_build("0.2.0", "1")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("betterleaks", result.stderr)
        self.assertFalse((self.repo / ".build").exists())

    def test_unsupported_secret_scanner_stops_before_archiving(self) -> None:
        self._install_betterleaks("2.0.3")
        result = self._run_build("0.2.0", "1")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("betterleaks 2.0.3", result.stderr)
        self.assertFalse((self.repo / ".build").exists())

    def test_omitted_version_fails_without_semver_tag(self) -> None:
        self._git("tag", "v0.1.0-rc.1")
        self._git("tag", "notes")
        result = self._run_build("1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("initial version", result.stderr.lower())

    def test_omitted_version_uses_next_patch_after_highest_semver_tag(self) -> None:
        self._git("tag", "v0.1.0")
        self._commit_change("let version = 2\n", "second")
        self._git("tag", "-a", "v0.1.9", "-m", "Plinth 0.1.9")
        self._commit_change("let version = 3\n", "third")
        self._git("tag", "v0.1.10")
        self._git("tag", "v9.9.9-rc.1")
        head = self._commit_change("let version = 4\n", "fourth")

        resolved = self._run_resolve("--build", "42")
        self.assertEqual(resolved.returncode, 0, resolved.stderr)
        self.assertEqual(resolved.stdout.strip(), f"0.1.11\t{head}\tnew")

        sentinel = self.repo / ".build/developer-id/0.1.11-42"
        sentinel.mkdir(parents=True)
        result = self._run_build("42")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("0.1.11-42 already exists", result.stderr)

    def test_explicit_version_with_existing_tag_on_different_commit_fails(self) -> None:
        self._git("tag", "v0.1.0")
        self._git("tag", "-a", "v0.1.1", "-m", "Plinth 0.1.1")
        self._commit_change("let version = 2\n", "advance head")

        for version in ("0.1.0", "0.1.1"):
            with self.subTest(version=version):
                result = self._run_build(version, "2")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"v{version}", result.stderr)

    def test_explicit_version_with_existing_tag_on_same_commit_but_dirty_tree_fails(
        self,
    ) -> None:
        self._git("tag", "v0.1.0")

        with self.subTest("unstaged change"):
            (self.repo / "Sources/Main.swift").write_text("let version = 99\n", encoding="utf-8")
            result = self._run_build("0.1.0", "2")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("uncommitted", result.stderr.lower())
            self._git("checkout", "--", "Sources/Main.swift")

        with self.subTest("staged change"):
            (self.repo / "Sources/Main.swift").write_text("let version = 98\n", encoding="utf-8")
            self._git("add", "Sources/Main.swift")
            result = self._run_build("0.1.0", "2")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("uncommitted", result.stderr.lower())
            self._git("reset", "--hard", "HEAD")

        with self.subTest("untracked file"):
            extra = self.repo / "Sources/Untracked.swift"
            extra.write_text("let extra = 1\n", encoding="utf-8")
            result = self._run_build("0.1.0", "2")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("uncommitted", result.stderr.lower())
            extra.unlink()

    def test_explicit_version_with_existing_tag_on_same_commit_allows_rebuild(self) -> None:
        head = self._git("rev-parse", "HEAD")
        self._git("tag", "v0.1.0")
        self._git("tag", "-a", "v0.1.1", "-m", "Plinth 0.1.1")

        for version in ("0.1.0", "0.1.1"):
            with self.subTest(version=version):
                resolved = self._run_resolve("--version", version, "--build", "2")
                self.assertEqual(resolved.returncode, 0, resolved.stderr)
                self.assertEqual(resolved.stdout.strip(), f"{version}\t{head}\texisting")

                sentinel = self.repo / f".build/developer-id/{version}-2"
                sentinel.mkdir(parents=True)
                result = self._run_build(version, "2")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"{version}-2 already exists", result.stderr)

    def test_new_version_with_dirty_tree_fails(self) -> None:
        self._git("tag", "v0.1.0")
        (self.repo / "Sources/Main.swift").write_text("let version = 2\n", encoding="utf-8")

        for args in (("1",), ("0.1.1", "1")):
            with self.subTest(args=args):
                result = self._run_build(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("uncommitted", result.stderr.lower())

    def test_explicit_initial_version_without_tags_succeeds(self) -> None:
        head = self._git("rev-parse", "HEAD")
        resolved = self._run_resolve("--version", "0.1.0", "--build", "1")
        self.assertEqual(resolved.returncode, 0, resolved.stderr)
        self.assertEqual(resolved.stdout.strip(), f"0.1.0\t{head}\tnew")

        sentinel = self.repo / ".build/developer-id/0.1.0-1"
        sentinel.mkdir(parents=True)
        result = self._run_build("0.1.0", "1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("0.1.0-1 already exists", result.stderr)

    def test_invalid_arguments_fail(self) -> None:
        self._git("tag", "v0.1.0")
        cases = [
            ((), "usage:"),
            (("0.1.1", "1", "extra"), "usage:"),
            (("0.1.1",), "invalid build number"),
            (("v0.1.1", "1"), "invalid version"),
            (("0.1", "1"), "invalid version"),
            (("", "1"), "invalid version"),
            (("0.1.1", "0"), "invalid build number"),
            (("0.1.1", "abc"), "invalid build number"),
            (("0.1.1\n", "1"), "invalid version"),
            (("0.1.1", "1\n"), "invalid build number"),
        ]
        for args, expected in cases:
            with self.subTest(args=args):
                result = self._run_build(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stderr.lower())

    def test_column_tag_config_does_not_break_omitted_version(self) -> None:
        self._git("config", "column.tag", "always")
        self._git("tag", "v0.1.0")
        self._commit_change("let version = 2\n", "second")
        self._git("tag", "v0.1.1")
        head = self._commit_change("let version = 3\n", "third")

        resolved = self._run_resolve("--build", "1")
        self.assertEqual(resolved.returncode, 0, resolved.stderr)
        self.assertEqual(resolved.stdout.strip(), f"0.1.2\t{head}\tnew")

    def test_excluded_working_tree_file_is_not_exported_into_build_source(self) -> None:
        head = self._git("rev-parse", "HEAD")
        self._git("tag", "v0.1.0")
        exclude_file = self.repo / ".git/info/exclude"
        exclude_file.write_text("Sources/ExcludedLocal.swift\n", encoding="utf-8")
        (self.repo / "Sources/ExcludedLocal.swift").write_text(
            "let localOnly = true\n", encoding="utf-8"
        )

        result = self._run_build("0.1.0", "2")
        self.assertEqual(result.returncode, 99, result.stderr)

        work = self.repo / ".build/developer-id/0.1.0-2"
        self.assertEqual((work / "source.commit").read_text(encoding="utf-8").strip(), head)
        self.assertTrue((work / "source/Sources/Main.swift").is_file())
        self.assertFalse((work / "source/Sources/ExcludedLocal.swift").exists())
        sha_text = (work / "source.sha256").read_text(encoding="utf-8")
        self.assertNotIn("ExcludedLocal.swift", sha_text)

    @unittest.skipUnless(Path("/usr/bin/python3").is_file(), "Requires macOS /usr/bin/python3")
    def test_resolver_runs_on_system_python3(self) -> None:
        self._git("tag", "v0.1.0")
        head = self._commit_change("let version = 2\n", "second")
        result = subprocess.run(
            ["/usr/bin/python3", str(RESOLVE_SCRIPT), "--repo", str(self.repo), "--build", "1"],
            env=self._clean_env(),
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), f"0.1.1\t{head}\tnew")


if __name__ == "__main__":
    unittest.main()
