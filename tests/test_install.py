"""Exercise the real installer with temporary homes and fake package managers."""
import os
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASH = "/bin/bash"  # macOS's bundled Bash 3.2, not Homebrew Bash


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mac-for-mom-test-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.calls = self.home / "calls.txt"
        self.env = dict(os.environ, HOME=str(self.home), CALLS=str(self.calls))
        # Ensure bash startup hooks (e.g. BASH_ENV/ENV) cannot overwrite our isolated HOME.
        self.env.pop("BASH_ENV", None)
        self.env.pop("ENV", None)
        self.env["PATH"] = str(self.bin) + os.pathsep + self.env["PATH"]
        self.fake_command("brew", """#!/bin/bash
printf 'brew %s\\n' "$*" >> "$CALLS"
if [[ "$1" == shellenv ]]; then printf 'export PATH="$HOME/bin:$PATH"\\n'; fi
if [[ "$*" == 'install mas' && "${FAIL_MAS_SETUP:-0}" == 1 ]]; then exit 1; fi
if [[ "${FAIL_CASK:-}" != '' && "${*: -1}" == "$FAIL_CASK" ]]; then
  printf 'simulated download failure\\n' >&2
  exit 1
fi
exit 0
""")
        self.fake_command("mas", """#!/bin/bash
printf 'mas %s\\n' "$*" >> "$CALLS"
exit "${MAS_EXIT:-0}"
""")

    def fake_command(self, name, body):
        path = self.bin / name
        path.write_text(body)
        path.chmod(0o755)
        return path

    def run_cli(self, *args):
        return subprocess.run(
            [BASH, str(ROOT / "install.sh"), *args],
            env=self.env, text=True, capture_output=True, timeout=15,
        )

    def run_install(self, *args, existing=""):
        # Keep the real install loop, logging, package-manager pipelines and CLI.
        # Only bypass the host platform and Homebrew provisioning, and simulate
        # app discovery so the developer's /Applications is never touched.
        self.env["EXISTING_BUNDLE"] = existing
        code = """
source "$1"
shift
check_platform() { :; }
ensure_homebrew() { BREW="$(command -v brew)"; }
app_exists() { [[ "$1" == "${EXISTING_BUNDLE:-}" ]]; }
main "$@"
"""
        return subprocess.run(
            [BASH, "-c", code, "test", str(ROOT / "install.sh"), *args],
            env=self.env, text=True, capture_output=True, timeout=15,
        )

    def command_calls(self):
        return self.calls.read_text().splitlines() if self.calls.exists() else []

    def test_default_plan_never_calls_package_manager_or_creates_logs(self):
        result = self.run_cli("--dry-run", "--open")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Выбрано приложений: 9", result.stdout)
        self.assertIn("brew install --cask shottr", result.stdout)
        self.assertNotIn("mas get", result.stdout)
        self.assertEqual(self.command_calls(), [])
        self.assertFalse((self.home / "Library").exists())
        self.assertFalse((self.home / ".zprofile").exists())

    def test_minimal_and_full_profiles(self):
        for profile, count in [("minimal", 5), ("full", 23)]:
            with self.subTest(profile=profile):
                result = self.run_cli("--profile", profile, "--dry-run")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"Выбрано приложений: {count}", result.stdout)

    def test_custom_selection_deduplicates_and_skip_wins(self):
        result = self.run_cli(
            "--only", "shottr,rectangle", "--with", "chatgpt,shottr",
            "--with", "iina", "--skip", "rectangle", "--skip", "iina", "--dry-run",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Выбрано приложений: 2", result.stdout)
        self.assertEqual(result.stdout.count("brew install --cask shottr"), 1)
        self.assertIn("brew install --cask chatgpt", result.stdout)
        self.assertNotIn("brew install --cask rectangle", result.stdout)

    def test_rejects_bad_arguments_before_any_side_effects(self):
        cases = [
            ["--only", "missing-app"], ["--only"], ["--with", ""],
            ["--skip", "shottr,,iina"], ["--only", "shottr,"],
            ["--only", "$(touch nope)"], ["--profile", "unknown"], ["--unknown"],
        ]
        for args in cases:
            with self.subTest(args=args):
                result = self.run_cli(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Ошибка:", result.stderr)
        self.assertEqual(self.command_calls(), [])
        self.assertFalse((self.home / "Library").exists())

    def test_empty_selection_returns_without_provisioning(self):
        result = self.run_cli("--only", "shottr", "--skip", "shottr")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Не выбрано", result.stdout)
        self.assertEqual(self.command_calls(), [])

    def test_installed_bundle_is_skipped_even_if_not_in_homebrew(self):
        result = self.run_install("--only", "shottr,rectangle", existing="Rectangle.app")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.command_calls(), ["brew install --cask shottr"])
        self.assertIn("Установлено: 1. Уже было: 1. Ошибок: 0", result.stdout)

    def test_failure_continues_and_reports_retry_and_log(self):
        self.env["FAIL_CASK"] = "shottr"
        result = self.run_install("--only", "shottr,rectangle,raycast")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(self.command_calls(), [
            "brew install --cask shottr", "brew install --cask rectangle",
            "brew install --cask raycast",
        ])
        self.assertIn("Установлено: 2. Уже было: 0. Ошибок: 1", result.stdout)
        self.assertIn("--only shottr", result.stdout)
        logs = list((self.home / "Library/Logs/mac-for-mom").iterdir())
        self.assertEqual(len(logs), 1)
        self.assertIn("simulated download failure", logs[0].read_text())

    def test_all_existing_apps_with_empty_success_and_failure_arrays(self):
        result = self.run_install("--only", "rectangle", existing="Rectangle.app")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Установлено: 0. Уже было: 1. Ошибок: 0", result.stdout)
        self.assertEqual(self.command_calls(), [])

    def test_mas_get_used_to_acquire_app_for_new_apple_account(self):
        result = self.run_install("--only", "dropover,amphetamine")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.command_calls(), ["mas get 1355679052", "mas get 937984704"])

    def test_app_store_failure_prints_direct_link(self):
        self.env["MAS_EXIT"] = "1"
        result = self.run_install("--only", "dropover")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("https://apps.apple.com/app/id1355679052", result.stdout)
        self.assertIn("--only dropover", result.stdout)

    def test_pipefail_detects_failure_hidden_by_tee(self):
        self.env["FAIL_CASK"] = "rectangle"
        result = self.run_install("--only", "rectangle")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Установлено: 0. Уже было: 0. Ошибок: 1", result.stdout)

    def test_catalog_has_unique_safe_identifiers_and_expected_bundles(self):
        rows = [line.split("|") for line in (ROOT / "apps.tsv").read_text().splitlines()
                if line and not line.startswith("#")]
        self.assertEqual(len(rows), 23)
        self.assertEqual(len({row[0] for row in rows}), 23)
        for row in rows:
            self.assertEqual(len(row), 8, row)
            self.assertRegex(row[0], r"^[a-z0-9-]+$")
            self.assertIn(row[1], {"cask", "mas"})
            self.assertTrue(row[3].endswith(".app"))
            self.assertIn(row[4], {"core", "everyday", "extra"})

    def test_fresh_homebrew_provisioning_sets_shell_path_once(self):
        installer = self.home / "homebrew-fixture.sh"
        installer.write_text("""#!/bin/bash
[[ "${NONINTERACTIVE:-}" == 1 ]] || exit 1
touch "$HOME/provisioned"
""")
        self.env["INSTALL_FIXTURE"] = str(installer)
        code = """
source "$1"
LOG="$HOME/setup.log"
find_brew() {
  [[ -f "$HOME/provisioned" ]] || return 1
  BREW="$HOME/bin/brew"
}
sudo() { printf 'sudo %s\\n' "$*" >> "$CALLS"; }
curl() {
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then cp "$INSTALL_FIXTURE" "$2"; return; fi
    shift
  done
  return 1
}
ensure_homebrew
ensure_homebrew
"""
        result = subprocess.run(
            [BASH, "-c", code, "test", str(ROOT / "install.sh")],
            env=self.env, text=True, capture_output=True, timeout=15,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.home / "provisioned").exists())
        profile = (self.home / ".zprofile").read_text()
        self.assertEqual(profile.count("shellenv"), 1)
        self.assertEqual(self.command_calls(), [
            "sudo -v", "brew shellenv", "brew update", "brew shellenv", "brew update",
        ])
        # Validate the generated nested shell quoting too.
        parsed = subprocess.run([BASH, "-n", str(self.home / ".zprofile")],
                                text=True, capture_output=True)
        self.assertEqual(parsed.returncode, 0, parsed.stderr)

    def run_bootstrap(self, *args):
        archive = self.home / "fixture.zip"
        with zipfile.ZipFile(archive, "w") as fixture:
            fixture.writestr("mac-for-mom-main/install.sh", """#!/bin/bash
printf '%s\\n' "$@" > "$BOOTSTRAP_ARGS"
exit "${INSTALL_EXIT:-0}"
""")
        self.env["FIXTURE"] = str(archive)
        self.env["BOOTSTRAP_ARGS"] = str(self.home / "forwarded.txt")
        self.env["TMPDIR"] = str(self.home)
        self.fake_command("curl", """#!/bin/bash
if [[ "${FAIL_DOWNLOAD:-0}" == 1 ]]; then exit 22; fi
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -o ]]; then cp "$FIXTURE" "$2"; exit 0; fi
  shift
done
exit 1
""")
        return subprocess.run(
            [BASH, str(ROOT / "bootstrap.sh"), *args],
            env=self.env, text=True, capture_output=True, timeout=15,
        )

    @unittest.skipUnless(os.uname().sysname == "Darwin", "bootstrap uses macOS ditto")
    def test_bootstrap_downloads_archive_without_git_and_forwards_arguments(self):
        result = self.run_bootstrap("--only", "shottr,raycast", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.home / "forwarded.txt").read_text().splitlines(),
                         ["--only", "shottr,raycast", "--dry-run"])
        self.assertEqual(list(self.home.glob("mac-for-mom.*")), [])

    @unittest.skipUnless(os.uname().sysname == "Darwin", "bootstrap uses macOS ditto")
    def test_bootstrap_failed_download_never_executes_installer(self):
        self.env["FAIL_DOWNLOAD"] = "1"
        result = self.run_bootstrap()
        self.assertEqual(result.returncode, 22, result.stderr)
        self.assertFalse((self.home / "forwarded.txt").exists())
        self.assertEqual(list(self.home.glob("mac-for-mom.*")), [])

    @unittest.skipUnless(os.uname().sysname == "Darwin", "bootstrap uses macOS ditto")
    def test_bootstrap_preserves_installer_failure_and_cleans_downloads(self):
        self.env["INSTALL_EXIT"] = "1"
        result = self.run_bootstrap()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(list(self.home.glob("mac-for-mom.*")), [])


if __name__ == "__main__":
    unittest.main()
