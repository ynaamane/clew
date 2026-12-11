"""The publication gate refuses a tree carrying a login, a personal path, a secret, an employer term or a real name."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
GATE = ROOT / "scripts" / "publication-gate.sh"
CHECK = ROOT / "scripts" / "check.sh"

PLANTED_LOGIN = "qzxlogin"
PLANTED_TERM = "Zorblax Holdings"
PLANTED_NAME = "Zeldaphine"
PLANTED_SECRET = "hf_" + "A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6"
HOME_ROOT = "/Us" + "ers/"
PRIVATE_KEY_MARKER = "BEGIN RSA " + "PRIVATE KEY"


def _git(repo: Path, *args: str) -> None:
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True)


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    root = tmp_path / "repo"
    root.mkdir()
    _git(root, "init", "-q")
    (root / "README.md").write_text("A clean project.\n")
    _git(root, "add", "README.md")
    return root


@pytest.fixture
def library(tmp_path: Path) -> Path:
    lib = tmp_path / "library"
    meeting = lib / "2026-01-01_0900"
    meeting.mkdir(parents=True)
    (meeting / "transcript.md").write_text(
        "# Meeting\n\n**Duration:** 05:00\n**Language:** fr\n\n"
        f"**Owner** [00:01]\nBonjour.\n\n**{PLANTED_NAME}** [00:05]\nSalut.\n\n**Voix 1** [00:09]\nOui.\n"
    )
    return lib


def _run(repo: Path, tmp_path: Path, *, patterns: str | None = None, library: Path | None = None, login: str = ""):
    patterns_file = tmp_path / "patterns.txt"
    if patterns is not None:
        patterns_file.write_text(patterns)
    empty_library = tmp_path / "no-library"
    env = {
        **os.environ,
        "CLEW_GATE_PATTERNS": str(patterns_file),
        "CLEW_GATE_LIBRARY": str(library if library is not None else empty_library),
        "CLEW_GATE_LOGIN": login,
    }
    return subprocess.run(["bash", str(GATE), str(repo)], capture_output=True, text=True, env=env, timeout=60)


def _plant(repo: Path, name: str, text: str, *, track: bool = True) -> None:
    path = repo / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    if track:
        _git(repo, "add", name)


class TestACleanTree:
    def test_a_clean_tree_passes(self, repo, tmp_path):
        result = _run(repo, tmp_path)
        assert result.returncode == 0, result.stdout + result.stderr

    def test_a_missing_patterns_file_and_library_are_announced_not_fatal(self, repo, tmp_path):
        result = _run(repo, tmp_path)
        assert result.returncode == 0
        assert "employer terms" in result.stdout.lower()
        assert "speaker names" in result.stdout.lower()

    def test_generic_placeholder_paths_are_allowed(self, repo, tmp_path):
        _plant(repo, "doc.md", "see /Users/someone/clew and /Users/testuser/notes and /Users/you/x\n")
        result = _run(repo, tmp_path)
        assert result.returncode == 0, result.stdout


class TestLoginName:
    def test_the_login_name_is_refused_with_file_and_line(self, repo, tmp_path):
        _plant(repo, "notes.md", f"first line\nclone to /srv/{PLANTED_LOGIN}/work\n")
        result = _run(repo, tmp_path, login=PLANTED_LOGIN)
        assert result.returncode == 1
        assert "notes.md:2" in result.stdout

    def test_the_login_match_is_case_insensitive(self, repo, tmp_path):
        _plant(repo, "notes.md", f"user {PLANTED_LOGIN.upper()} here\n")
        result = _run(repo, tmp_path, login=PLANTED_LOGIN)
        assert result.returncode == 1

    def test_the_login_match_is_on_whole_words(self, repo, tmp_path):
        _plant(repo, "notes.md", f"x{PLANTED_LOGIN}y and {PLANTED_LOGIN}z\n")
        assert _run(repo, tmp_path, login=PLANTED_LOGIN).returncode == 0

    def test_the_matched_text_is_never_echoed(self, repo, tmp_path):
        _plant(repo, "notes.md", f"owner {PLANTED_LOGIN}\n")
        result = _run(repo, tmp_path, login=PLANTED_LOGIN)
        assert PLANTED_LOGIN not in result.stdout + result.stderr

    def test_the_real_login_of_the_machine_is_checked_by_default(self, repo, tmp_path):
        login = Path.home().name
        _plant(repo, "notes.md", f"path {login}\n")
        env = {**os.environ, "CLEW_GATE_PATTERNS": str(tmp_path / "none"), "CLEW_GATE_LIBRARY": str(tmp_path / "none")}
        env.pop("CLEW_GATE_LOGIN", None)
        result = subprocess.run(["bash", str(GATE), str(repo)], capture_output=True, text=True, env=env, timeout=60)
        assert result.returncode == 1, result.stdout


class TestPersonalPaths:
    def test_a_real_home_directory_is_refused(self, repo, tmp_path):
        _plant(repo, "a.py", f"x = 1\nPATH = '{HOME_ROOT}jdoe/projects'\n")
        result = _run(repo, tmp_path)
        assert result.returncode == 1
        assert "a.py:2" in result.stdout

    def test_a_clean_home_directory_example_is_not_refused(self, repo, tmp_path):
        _plant(repo, "a.py", "PATH = '/Users/user/clew'\n")
        assert _run(repo, tmp_path).returncode == 0


class TestSecrets:
    def test_a_hugging_face_token_is_refused(self, repo, tmp_path):
        _plant(repo, "conf.toml", f'token = "{PLANTED_SECRET}"\n')
        result = _run(repo, tmp_path)
        assert result.returncode == 1
        assert "conf.toml:1" in result.stdout
        assert PLANTED_SECRET not in result.stdout + result.stderr

    def test_a_private_key_block_is_refused(self, repo, tmp_path):
        _plant(repo, "key.pem", f"-----{PRIVATE_KEY_MARKER}-----\nabc\n")
        assert _run(repo, tmp_path).returncode == 1


class TestPrivatePatterns:
    def test_a_private_term_is_refused_case_insensitively(self, repo, tmp_path):
        _plant(repo, "doc.md", f"about {PLANTED_TERM.upper()} today\n")
        result = _run(repo, tmp_path, patterns=f"# employer\n{PLANTED_TERM}\n")
        assert result.returncode == 1
        assert "doc.md:1" in result.stdout
        assert PLANTED_TERM.upper() not in result.stdout

    def test_comments_and_blank_lines_in_the_patterns_file_match_nothing(self, repo, tmp_path):
        _plant(repo, "doc.md", "ordinary text\n")
        result = _run(repo, tmp_path, patterns="# a comment\n\n   \n")
        assert result.returncode == 0, result.stdout

    def test_a_comment_line_is_not_itself_a_pattern(self, repo, tmp_path):
        _plant(repo, "doc.md", "# a heading that looks like the comment\n")
        result = _run(repo, tmp_path, patterns="# a heading that looks like the comment\n")
        assert result.returncode == 0, result.stdout

    def test_a_present_patterns_file_removes_the_not_checked_notice(self, repo, tmp_path):
        result = _run(repo, tmp_path, patterns=f"{PLANTED_TERM}\n")
        assert "employer terms" not in result.stdout.lower()


class TestSpeakerNamesFromTheLibrary:
    def test_a_real_speaker_name_in_the_tree_is_refused(self, repo, tmp_path, library):
        _plant(repo, "tests/test_x.py", f'speakers = ["Owner", "{PLANTED_NAME}"]\n')
        result = _run(repo, tmp_path, library=library)
        assert result.returncode == 1
        assert "tests/test_x.py:1" in result.stdout
        assert PLANTED_NAME not in result.stdout + result.stderr

    def test_the_match_is_on_whole_words(self, repo, tmp_path, library):
        _plant(repo, "a.md", f"{PLANTED_NAME}xyz and x{PLANTED_NAME}\n")
        assert _run(repo, tmp_path, library=library).returncode == 0

    @pytest.mark.parametrize("generic", ["Owner", "Voix 1", "Duration:", "Language:"])
    def test_generic_labels_and_header_fields_are_not_names(self, repo, tmp_path, library, generic):
        _plant(repo, "a.md", f"the label {generic} is fine\n")
        assert _run(repo, tmp_path, library=library).returncode == 0

    def test_the_attribution_files_may_carry_the_authors_name(self, repo, tmp_path, library):
        _plant(repo, "LICENSE.md", f"Copyright {PLANTED_NAME}\n")
        assert _run(repo, tmp_path, library=library).returncode == 0

    def test_the_library_is_announced_when_absent(self, repo, tmp_path):
        assert "speaker names" in _run(repo, tmp_path).stdout.lower()


class TestSpeakerNamesFromLabelSidecars:
    @staticmethod
    def _sidecar(tmp_path: Path, body: str) -> Path:
        lib = tmp_path / "library"
        meeting = lib / "2026-02-02_1000"
        meeting.mkdir(parents=True)
        (meeting / "speaker_labels.json").write_text(body)
        return lib

    def test_every_name_of_a_minified_object_sidecar_is_a_name(self, repo, tmp_path):
        body = (
            '{"version":1,"source":"llm","participants":'
            '[{"name":"Zeldaphine","confidence":90},{"name":"Quillon","confidence":40}]}'
        )
        lib = self._sidecar(tmp_path, body)
        _plant(repo, "a.md", "met Zeldaphine yesterday\n")
        _plant(repo, "b.md", "met Quillon yesterday\n")
        result = _run(repo, tmp_path, library=lib)
        assert result.returncode == 1
        assert "a.md:1" in result.stdout
        assert "b.md:1" in result.stdout

    def test_a_string_list_sidecar_names_are_names(self, repo, tmp_path):
        lib = self._sidecar(tmp_path, '{"version": 1, "participants": ["Quillon", "Zeldaphine"]}')
        _plant(repo, "a.md", "met Zeldaphine yesterday\n")
        assert _run(repo, tmp_path, library=lib).returncode == 1

    def test_the_json_keys_of_a_sidecar_are_not_names(self, repo, tmp_path):
        body = '{"participants": [{"name": "Zeldaphine", "confidence": 90}]}'
        lib = self._sidecar(tmp_path, body)
        _plant(repo, "a.md", "the name and the confidence fields, participants and version\n")
        assert _run(repo, tmp_path, library=lib).returncode == 0

    def test_a_pretty_printed_sidecar_is_read_too(self, repo, tmp_path):
        body = '{\n  "participants": [\n    {\n      "name": "Quillon",\n      "confidence": 90\n    }\n  ]\n}\n'
        lib = self._sidecar(tmp_path, body)
        _plant(repo, "a.md", "Quillon\n")
        assert _run(repo, tmp_path, library=lib).returncode == 1


class TestWhichFilesAreScanned:
    def test_an_untracked_file_that_is_not_ignored_is_scanned(self, repo, tmp_path):
        _plant(repo, "new.md", f"x {PLANTED_SECRET}\n", track=False)
        assert _run(repo, tmp_path).returncode == 1

    def test_an_excluded_file_is_not_scanned(self, repo, tmp_path):
        (repo / ".git" / "info" / "exclude").write_text("private/\n")
        _plant(repo, "private/notes.md", f"x {PLANTED_SECRET}\n", track=False)
        assert _run(repo, tmp_path).returncode == 0

    def test_a_tracked_file_deleted_from_disk_does_not_crash_the_gate(self, repo, tmp_path):
        _plant(repo, "gone.md", "text\n")
        (repo / "gone.md").unlink()
        assert _run(repo, tmp_path).returncode == 0

    def test_a_file_name_with_spaces_is_scanned(self, repo, tmp_path):
        _plant(repo, "my notes.md", f"x {PLANTED_SECRET}\n")
        result = _run(repo, tmp_path)
        assert result.returncode == 1
        assert "my notes.md:1" in result.stdout

    def test_a_binary_file_is_skipped(self, repo, tmp_path):
        (repo / "blob.bin").write_bytes(b"\x00\x01" + PLANTED_SECRET.encode())
        _git(repo, "add", "blob.bin")
        assert _run(repo, tmp_path).returncode == 0

    def test_a_directory_that_is_not_a_repository_is_an_error(self, tmp_path):
        loose = tmp_path / "loose"
        loose.mkdir()
        result = subprocess.run(["bash", str(GATE), str(loose)], capture_output=True, text=True, timeout=30)
        assert result.returncode == 2


class TestCheckShRunsTheGate:
    def test_check_sh_invokes_the_gate_as_a_step(self):
        steps = [line for line in CHECK.read_text().splitlines() if line.startswith("run_step ")]
        assert any(line.endswith(" bash scripts/publication-gate.sh") for line in steps)
