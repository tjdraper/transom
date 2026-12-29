#!/usr/bin/env python3
"""Commits to a scratch repository with the hooks turned on, and checks what they refuse.

The secrets here are made up, and put together from pieces so the hooks don't refuse this file.
"""

import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent
TEAM = "AB12" + "CD34EF"

UNTESTED = "hasn't passed its tests"

SECRETS = {
    "a private key": "-----BEGIN " + "PRIVATE KEY-----",
    "an encrypted private key": "-----BEGIN RSA " + "PRIVATE KEY-----",
    "a GitHub token": "gh" + "p_" + "a1B2c3D4e5F6" * 3,
    "an AWS key": "AK" + "IA" + "Q1W2E3R4T5Y6U7I8",
    "an Anthropic key": "sk-" + "ant-" + "a1B2c3D4e5F6g7H8" * 3,
    "a password in quotes": 'pass' + 'word: "k9$Lq2!vX7#mPz4"'.replace("$", "%"),
    "a token in an .env line": "UPDATE_TOK" + "EN=9f8e7d6c5b4a39281706f5e4",
    "a password in a URL": "https://" + "someone:hunter22hunter@example.com",
    "a team ID in a project file": "DEVELOPMENT_TEAM" + f" = {TEAM};",
    "a team ID in a plist": "<key>teamID</key>" + f"<string>{TEAM}</string>",
    "a certificate's name": "Developer ID Application" + f": Someone ({TEAM})",
    "this computer's bundle ID prefix": "com.private.prefix",
    "a long private name inside a word": "the SECRETPROJECTKit folder",
    "a short private name": "copied from Zeb, which has it",
    "a short private name in camel case": "let myZebFolder = ZebKit()",
    "a private name with a curly apostrophe": "St. Nobody’s site",
}

FINE = [
    "zebra crossings, and a ZEBRA",
    "DEVELOPMENT_TEAM =",
    'let token = try await client.signIn(with: "challenge")',
    'password: "correct-horse-battery"',
    "a token expires in about 5 minutes",
    "https://example.com/some/path?token=short",
]


class HookTests(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.folder)
        # A hook's own GIT_ variables would point these commands at the repository being committed to.
        self.environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        self.environment |= {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}
        shutil.copytree(SCRIPTS, self.folder / "Scripts", ignore=shutil.ignore_patterns("tests", "__pycache__"))
        self.write(".gitignore", "/Plans/Local.md\n*.local.xcconfig\n")
        self.write("Plans/Local.md", "# Notes\n\n## Names to keep out\n\nZeb, SecretProject, St. Nobody's\n\n## Next\n\nother\n")
        self.write(
            "Apple/Configuration/Signing.local.xcconfig",
            f"DEVELOPMENT_TEAM = {TEAM}\nBUNDLE_ID_PREFIX = com.private.prefix\n",
        )
        self.git("init", "--quiet")
        for setting, value in {
            "user.name": "Tester",
            "user.email": "tester@example.com",
            "core.hooksPath": "Scripts/hooks",
        }.items():
            self.git("config", setting, value)
        self.git("add", "--all")
        # The scripts themselves have no record of passing in this new repository.
        started = self.git("commit", "--no-verify", "--message", "Start")
        self.assertEqual(started.returncode, 0, started.stderr)

    def git(self, *arguments):
        return subprocess.run(
            ["git", *arguments], cwd=self.folder, env=self.environment, capture_output=True, text=True, check=False
        )

    def write(self, path, text):
        (self.folder / path).parent.mkdir(parents=True, exist_ok=True)
        (self.folder / path).write_text(text, encoding="utf-8")

    def assertCommits(self, message):
        result = self.git("commit", "--message", message)
        self.assertEqual(result.returncode, 0, result.stderr)

    def record_a_pass(self, part):
        script = f'source Scripts/tested-code.sh && add_record {part} "$(code_hash {part} worktree)"'
        subprocess.run(["bash", "-c", script], cwd=self.folder, env=self.environment, check=True)

    def assertRefuses(self, message, reason="can't go in a public repository"):
        commits = self.git("rev-list", "--count", "HEAD").stdout
        result = self.git("commit", "--message", message)
        self.assertNotEqual(result.returncode, 0, "the commit went through")
        self.assertIn(reason, result.stderr)
        self.assertEqual(self.git("rev-list", "--count", "HEAD").stdout, commits)
        return result.stderr

    def test_refuses_each_secret_in_a_file(self):
        for kind, secret in SECRETS.items():
            with self.subTest(kind):
                self.write("notes.txt", f"first line\n{secret}\n")
                self.git("add", "notes.txt")
                self.assertIn("notes.txt:2: ", self.assertRefuses("Add notes"))

    def test_refuses_each_secret_in_a_message(self):
        self.write("notes.txt", "text\n")
        self.git("add", "notes.txt")
        for kind, secret in SECRETS.items():
            with self.subTest(kind):
                self.assertIn("commit message:3: ", self.assertRefuses(f"Add notes\n\n{secret}"))

    def test_never_prints_the_secret(self):
        secret = SECRETS["a GitHub token"]
        self.write("notes.txt", secret)
        self.git("add", "notes.txt")
        self.assertNotIn(secret, self.assertRefuses("Add notes"))

    def test_refuses_files_that_hold_secrets(self):
        for path in ["AuthKey.p8", "certificates/signing.p12", ".env", ".env.production", "Plans/Local.md"]:
            with self.subTest(path):
                self.write(path, "text\n")
                self.git("add", "--force", path)
                self.assertIn(path, self.assertRefuses("Add a file"))
                self.git("rm", "--quiet", "--cached", path)

    def test_refuses_a_private_name_in_a_path(self):
        self.write("Docs/SecretProject.md", "text\n")
        self.git("add", "--all")
        self.assertIn("Docs/SecretProject.md", self.assertRefuses("Add a page"))

    def test_checks_what_is_staged_not_the_working_tree(self):
        self.write("notes.txt", SECRETS["a private key"])
        self.git("add", "notes.txt")
        self.write("notes.txt", "clean\n")
        self.assertRefuses("Add notes")

    def test_refuses_from_a_worktree(self):
        worktree = self.folder / "elsewhere"
        self.git("worktree", "add", "--quiet", str(worktree))
        (worktree / "notes.txt").write_text("copied from Zeb\n", encoding="utf-8")
        subprocess.run(["git", "add", "notes.txt"], cwd=worktree, env=self.environment, check=True)
        result = subprocess.run(
            ["git", "commit", "--message", "Add notes"],
            cwd=worktree, env=self.environment, capture_output=True, text=True, check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("notes.txt:1: ", result.stderr)

    def test_lets_ordinary_text_through(self):
        self.write("notes.txt", "\n".join(FINE))
        self.git("add", "notes.txt")
        self.assertCommits("Add notes\n\n" + "\n".join(FINE))

    def test_lets_a_marked_line_through(self):
        self.write("notes.txt", SECRETS["a password in quotes"] + " # not a secret\n")
        self.git("add", "notes.txt")
        self.assertCommits("Add an example")

    def test_no_mark_excuses_a_known_kind_of_key(self):
        self.write("notes.txt", SECRETS["a GitHub token"] + " # not a secret\n")
        self.git("add", "notes.txt")
        self.assertRefuses("Add an example")

    def test_passes_over_a_parser_only_while_it_is_the_one_listed(self):
        parser = "copied from Zeb\n"
        checksum = hashlib.sha256(parser.encode()).hexdigest()
        self.write("Grammars/checksums.txt", f"{checksum}  Parsers/go/parser.c\n")
        self.write("Grammars/Parsers/go/parser.c", parser + "changed\n")
        self.git("add", "Grammars")
        self.assertIn("Grammars/Parsers/go/parser.c:1: ", self.assertRefuses("Add a parser"))

        self.write("Grammars/Parsers/go/parser.c", parser)
        self.git("add", "Grammars")
        for part in ["core", "apple", "linux"]:
            self.record_a_pass(part)
        self.assertCommits("Add a parser")

    def test_lets_a_secret_be_removed(self):
        self.write("notes.txt", SECRETS["a private key"])
        self.git("add", "notes.txt")
        self.git("commit", "--no-verify", "--message", "Slip")
        self.write("notes.txt", "clean\n")
        self.git("add", "notes.txt")
        self.assertCommits("Take it out")

    def test_refuses_code_that_has_not_passed(self):
        self.write("Runner/main.go", "package main\n")
        self.git("add", "Runner")
        refusal = self.assertRefuses("Add the runner", UNTESTED)
        self.assertIn("the runner", refusal)
        self.assertNotIn("aren't staged", refusal)

        self.record_a_pass("runner")
        self.assertCommits("Add the runner")

    def test_a_pass_counts_only_for_the_code_that_passed(self):
        self.write("Runner/main.go", "package main\n")
        self.record_a_pass("runner")
        self.write("Runner/main.go", "package other\n")
        self.git("add", "Runner")
        self.assertRefuses("Add the runner", UNTESTED)

    def test_a_pass_with_unstaged_changes_does_not_count(self):
        self.write("Runner/main.go", "package other\n")
        self.git("add", "Runner")
        self.write("Runner/main.go", "package main\n")
        self.record_a_pass("runner")
        self.assertIn("aren't staged", self.assertRefuses("Add the runner", UNTESTED))

    def test_refuses_deleting_code_without_a_pass(self):
        self.write("Runner/main.go", "package main\n")
        self.git("add", "Runner")
        self.record_a_pass("runner")
        self.assertCommits("Add the runner")
        self.git("rm", "--quiet", "Runner/main.go")
        self.assertRefuses("Delete it", UNTESTED)

    def test_refuses_a_secret_in_code_that_passed(self):
        self.write("Runner/main.go", SECRETS["a private key"])
        self.git("add", "Runner")
        self.record_a_pass("runner")
        self.assertRefuses("Add the runner")

    def test_lets_markdown_through_untested(self):
        self.write("Runner/README.md", "text\n")
        self.git("add", "Runner")
        self.assertCommits("Describe the runner")

    def test_lets_through_code_only_another_computer_can_test(self):
        elsewhere = "Apple/App.swift" if sys.platform == "linux" else "Linux/main.cpp"
        self.write(elsewhere, "text\n")
        self.git("add", elsewhere)
        result = self.git("commit", "--message", "Add an app")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("this computer can't test", result.stderr)


if __name__ == "__main__":
    unittest.main()
