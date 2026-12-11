"""Tests for the meeting-library commands (list, show, search, delete, index, mcp), driven through the real CLI."""

from __future__ import annotations

import json
import os
import time
from pathlib import Path
from unittest import mock

import pytest
from click.testing import CliRunner

from clew import library
from clew.cli import cli
from clew.config import Config

_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 35:34

**Owner** [00:00]
[00:00] On regarde la roadmap du pipeline.

**Alice** [00:12]
[00:12] Le déploiement est prévu pour décembre.
[00:20] Il faut aussi vérifier le budget.
la suite de la phrase sur une deuxième ligne

**Owner** [01:05]
[01:05] D'accord, je note PHRASEUNIQUE pour la démo.
"""


def _meeting(root: Path, name: str, transcript: str | None = _TRANSCRIPT, audio: bool = True) -> Path:
    d = root / name
    d.mkdir(parents=True)
    if transcript is not None:
        (d / "transcript.md").write_text(transcript)
    if audio:
        (d / "recording.wav").write_bytes(b"RIFF0000WAVE")
    return d


def _recording_in_progress(root: Path, name: str = "2026-11-25_1404") -> Path:
    d = _meeting(root, name, transcript=None, audio=False)
    (d / "recording.wav.mic.tmp.wav").write_bytes(b"x")
    return d


def _age(directory: Path, seconds: float = 3 * 3600) -> None:
    old = time.time() - seconds
    for p in [directory, *directory.iterdir()]:
        os.utime(p, (old, old))


@pytest.fixture(autouse=True)
def isolated_home(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    home = tmp_path / "home"
    (home / ".Trash").mkdir(parents=True)
    monkeypatch.setenv("HOME", str(home))
    return home


@pytest.fixture
def trash(isolated_home: Path) -> Path:
    return isolated_home / ".Trash"


@pytest.fixture
def root(tmp_path: Path) -> Path:
    r = tmp_path / "clew"
    r.mkdir()
    return r


@pytest.fixture
def config(root: Path) -> Config:
    cfg = Config()
    cfg.output.dir = str(root)
    return cfg


def _invoke(config: Config, args: list[str], **kwargs):
    with mock.patch("clew.cli.Config.load", return_value=config):
        return CliRunner().invoke(cli, args, **kwargs)


class TestHelp:
    def test_the_group_help_lists_every_library_command(self, config):
        result = _invoke(config, ["--help"])
        assert result.exit_code == 0
        for command in ["list", "show", "search", "delete", "index", "mcp"]:
            assert f"\n  {command} " in result.output, command


class TestList:
    def test_plain_output_is_one_line_per_meeting_newest_first(self, config, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["list"])
        assert result.exit_code == 0
        lines = result.stdout.splitlines()
        assert [line.split("  ")[0] for line in lines] == ["2026-11-24_1502", "2026-11-20_0900"]
        _id, duration, language, words, speakers, status = lines[0].split("  ")
        assert (duration, language, speakers) == ("35:34", "fr", "Owner,Alice")
        assert words.endswith("w") and int(words[:-1]) > 0
        assert status == "audio"

    def test_a_half_unlabelled_meeting_does_not_read_as_owner_alone(self, config, root):
        half = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 01:00\n\n**Owner** [00:00]\n[00:00] Bonjour.\n"
            "\n**Unknown** [00:10]\n[00:10] Une voix.\n[00:20] Encore elle.\n"
        )
        _meeting(root, "2026-11-24_1502", transcript=half)
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ")[4] == "Owner,unattributed:2/3"
        (shown,) = [m for m in json.loads(_invoke(config, ["list", "--json"]).stdout)]
        assert shown["unattributed_segments"] == 2

    def test_an_unknown_duration_and_language_never_render_as_zero(self, config, root):
        _age(_meeting(root, "2026-11-05_1424", transcript=None))
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ") == ["2026-11-05_1424", "?", "?", "-", "-", "no-transcript,audio"]
        assert "00:00" not in line

    def test_a_recording_in_progress_is_flagged(self, config, root):
        _recording_in_progress(root)
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ")[-1] == "recording"

    def test_a_summary_is_flagged(self, config, root):
        d = _meeting(root, "2026-11-24_1502", audio=False)
        (d / "summary.md").write_text("# Summary")
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ")[-1] == "summary"

    def test_json_is_an_array_with_null_for_unknown_durations(self, config, root):
        _meeting(root, "2026-11-24_1502")
        _meeting(root, "2026-11-05_1424", transcript=None)
        payload = json.loads(_invoke(config, ["list", "--json"]).stdout)
        assert [m["id"] for m in payload] == ["2026-11-24_1502", "2026-11-05_1424"]
        assert payload[0]["duration_seconds"] == 35 * 60 + 34
        assert payload[1]["duration_seconds"] is None

    def test_limit_and_since(self, config, root):
        for name in ["2026-11-01_0900", "2026-11-10_0900", "2026-11-20_0900"]:
            _meeting(root, name)
        limited = _invoke(config, ["list", "--limit", "1"]).stdout.splitlines()
        assert [line.split("  ")[0] for line in limited] == ["2026-11-20_0900"]
        since = _invoke(config, ["list", "--since", "2026-11-10"]).stdout.splitlines()
        assert [line.split("  ")[0] for line in since] == ["2026-11-20_0900", "2026-11-10_0900"]

    def test_without_a_limit_every_meeting_is_listed(self, config, root):
        for day in range(1, 29):
            _meeting(root, f"2026-10-{day:02d}_0900")
        assert len(_invoke(config, ["list"]).stdout.splitlines()) == 28

    @pytest.mark.parametrize("args", [["--since", "last week"], ["--since", "2026-13-45"], ["--limit", "0"]])
    def test_bad_options_are_a_usage_error(self, config, root, args):
        _meeting(root, "2026-11-24_1502")
        assert _invoke(config, ["list", *args]).exit_code == 2

    def test_a_missing_library_directory_is_an_error(self, config, tmp_path):
        config.output.dir = str(tmp_path / "nope")
        result = _invoke(config, ["list"])
        assert result.exit_code == 1
        assert "does not exist" in result.stderr

    def test_an_empty_library_is_a_note_on_stderr_and_exit_zero(self, config):
        result = _invoke(config, ["list"])
        assert result.exit_code == 0
        assert result.stdout == ""
        assert "No meetings" in result.stderr


class TestShow:
    def test_stdout_is_exactly_the_transcript_file(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "2026-11-24_1502"])
        assert result.exit_code == 0
        assert result.stdout == _TRANSCRIPT

    def test_latest_and_a_prefix_resolve(self, config, root):
        _meeting(root, "2026-11-20_0900", transcript="[00:00] Ancien.\n")
        _meeting(root, "2026-11-24_1502")
        _recording_in_progress(root)
        assert _invoke(config, ["show", "latest"]).stdout == _TRANSCRIPT
        assert _invoke(config, ["show", "2026-11-24"]).stdout == _TRANSCRIPT
        assert _invoke(config, ["show", "2026-11-20"]).stdout == "[00:00] Ancien.\n"

    def test_a_window_prints_only_its_segments(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "latest", "--start", "00:15", "--end", "01:00"])
        assert result.exit_code == 0
        assert "[00:20] Il faut aussi vérifier le budget." in result.stdout
        assert "roadmap" not in result.stdout and "PHRASEUNIQUE" not in result.stdout

    def test_an_empty_window_is_a_note_on_stderr_and_exit_zero(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "latest", "--start", "30:00", "--end", "31:00"])
        assert result.exit_code == 0
        assert result.stdout == ""
        assert "No segments" in result.stderr

    def test_json_carries_the_meeting_and_the_transcript(self, config, root):
        _meeting(root, "2026-11-24_1502")
        payload = json.loads(_invoke(config, ["show", "latest", "--json"]).stdout)
        assert set(payload) == {"meeting", "transcript"}
        assert payload["meeting"]["id"] == "2026-11-24_1502"
        assert payload["transcript"] == _TRANSCRIPT

    def test_latest_is_resolved_once_so_the_details_and_the_text_belong_together(self, config, root):
        _meeting(root, "2026-11-20_0900", transcript="[00:00] ANCIENTEXTE.\n")
        real = library.get_meeting

        def get_then_a_newer_meeting_appears(root_arg, meeting_id):
            info = real(root_arg, meeting_id)
            if not (root_arg / "2026-11-24_1502").exists():
                _meeting(root_arg, "2026-11-24_1502", transcript="[00:00] NOUVEAUTEXTE.\n")
            return info

        with mock.patch("clew.library.get_meeting", side_effect=get_then_a_newer_meeting_appears):
            result = _invoke(config, ["show", "latest", "--json"])
        payload = json.loads(result.stdout)
        assert payload["meeting"]["id"] == "2026-11-20_0900"
        assert "ANCIENTEXTE" in payload["transcript"] and "NOUVEAUTEXTE" not in payload["transcript"]

    def test_a_meeting_without_a_transcript_is_an_error(self, config, root):
        _meeting(root, "2026-11-05_1424", transcript=None)
        result = _invoke(config, ["show", "2026-11-05_1424"])
        assert result.exit_code == 1
        assert "no transcript" in result.stderr

    def test_an_ambiguous_prefix_names_the_candidates(self, config, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-20_1401")
        result = _invoke(config, ["show", "2026-11-20"])
        assert result.exit_code == 1
        assert "2026-11-20_0900" in result.stderr and "2026-11-20_1401" in result.stderr

    def test_a_bad_window_bound_is_a_usage_error(self, config, root):
        _meeting(root, "2026-11-24_1502")
        assert _invoke(config, ["show", "latest", "--start", "abc"]).exit_code == 2

    def test_an_unknown_meeting_is_an_error(self, config, root):
        _meeting(root, "2026-11-24_1502")
        assert _invoke(config, ["show", "2026-01-01_0000"]).exit_code == 1


class TestSearch:
    def test_a_hit_is_one_line_with_id_timestamp_speaker_and_text(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["search", "DEPLOIEMENT"])
        assert result.exit_code == 0
        assert result.stdout == "2026-11-24_1502 [00:12] Alice: Le déploiement est prévu pour décembre.\n"

    def test_several_words_all_have_to_match_whether_quoted_or_not(self, config, root):
        _meeting(root, "2026-11-24_1502")
        assert len(_invoke(config, ["search", "deploiement", "decembre"]).stdout.splitlines()) == 1
        assert len(_invoke(config, ["search", "deploiement decembre"]).stdout.splitlines()) == 1
        assert _invoke(config, ["search", "roadmap", "budget"]).stdout == ""

    def test_a_multi_line_segment_is_collapsed_onto_one_line(self, config, root):
        _meeting(root, "2026-11-24_1502")
        (line,) = _invoke(config, ["search", "deuxième"]).stdout.splitlines()
        assert line == (
            "2026-11-24_1502 [00:20] Alice: "
            "Il faut aussi vérifier le budget. la suite de la phrase sur une deuxième ligne"
        )

    def test_a_segment_with_no_speaker_shows_a_dash(self, config, root):
        _meeting(root, "2026-11-24_1502", transcript="[00:05] Sans orateur ici.\n")
        assert _invoke(config, ["search", "orateur"]).stdout == "2026-11-24_1502 [00:05] -: Sans orateur ici.\n"

    def test_json_is_an_array_of_hits(self, config, root):
        _meeting(root, "2026-11-24_1502")
        (hit,) = json.loads(_invoke(config, ["search", "budget", "--json"]).stdout)
        assert hit["meeting_id"] == "2026-11-24_1502"
        assert (hit["timestamp"], hit["speaker"]) == ("00:20", "Alice")
        assert "budget" in hit["text"]

    def test_no_match_is_a_note_on_stderr_and_exit_zero(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["search", "kubernetes"])
        assert result.exit_code == 0
        assert result.stdout == ""
        assert "No match" in result.stderr

    def test_a_full_page_tells_the_reader_to_raise_the_limit(self, config, root):
        for name in ["2026-11-20_0900", "2026-11-21_0900", "2026-11-24_1502"]:
            _meeting(root, name)
        result = _invoke(config, ["search", "budget", "--limit", "2"])
        assert len(result.stdout.splitlines()) == 2
        assert "--limit" in result.stderr

    def test_a_page_with_room_to_spare_says_nothing_about_the_limit(self, config, root):
        _meeting(root, "2026-11-24_1502")
        assert "--limit" not in _invoke(config, ["search", "budget", "--limit", "5"]).stderr

    @pytest.mark.parametrize("args", [["   "], [""], ["budget", "--since", "nope"], ["budget", "--limit", "0"]])
    def test_a_blank_query_or_bad_option_is_a_usage_error(self, config, root, args):
        _meeting(root, "2026-11-24_1502")
        assert _invoke(config, ["search", *args]).exit_code == 2

    def test_a_search_without_a_query_is_a_usage_error(self, config, root):
        assert _invoke(config, ["search"]).exit_code == 2


class TestDelete:
    def test_dry_run_moves_nothing_and_prints_the_plan_without_any_transcript_text(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"])
        assert result.exit_code == 0
        assert "2026-11-20_0900" in result.stdout
        assert "PHRASEUNIQUE" not in result.output and "roadmap" not in result.output
        assert (root / "2026-11-20_0900" / "transcript.md").exists()
        assert list(trash.iterdir()) == []

    def test_declining_the_prompt_moves_nothing(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900"], input="n\n")
        assert result.exit_code == 1
        assert (root / "2026-11-20_0900").exists()
        assert list(trash.iterdir()) == []

    def test_a_closed_stdin_aborts_instead_of_deleting(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900"], input="")
        assert result.exit_code == 1
        assert (root / "2026-11-20_0900").exists()
        assert list(trash.iterdir()) == []

    def test_confirming_moves_the_meeting_to_the_trash(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900"], input="y\n")
        assert result.exit_code == 0
        assert not (root / "2026-11-20_0900").exists()
        assert (trash / "2026-11-20_0900" / "transcript.md").read_text() == _TRANSCRIPT
        assert "Moved to Trash: 2026-11-20_0900" in result.stdout

    def test_yes_skips_the_prompt(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 0
        assert not (root / "2026-11-20_0900").exists()
        assert (trash / "2026-11-20_0900").is_dir()

    def test_one_unknown_id_among_several_trashes_nothing(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-21_0900")
        result = _invoke(config, ["delete", "2026-11-20_0900", "2026-01-01_0000", "2026-11-21_0900", "--yes"])
        assert result.exit_code == 1
        assert (root / "2026-11-20_0900").exists() and (root / "2026-11-21_0900").exists()
        assert list(trash.iterdir()) == []

    def test_one_blocked_meeting_among_several_trashes_nothing(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-20_0900", "2026-11-25_1404", "--yes"])
        assert result.exit_code == 1
        assert "still being recorded" in result.stderr
        assert (root / "2026-11-20_0900").exists()
        assert list(trash.iterdir()) == []

    def test_latest_is_refused(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "latest", "--yes"])
        assert result.exit_code == 2
        assert (root / "2026-11-20_0900").exists()
        assert list(trash.iterdir()) == []

    def test_a_recording_in_progress_is_refused_even_with_yes_and_force(self, config, root, trash):
        recording = _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-25_1404", "--yes", "--force"])
        assert result.exit_code == 1
        assert "still being recorded" in result.stderr
        assert (recording / "recording.wav.mic.tmp.wav").exists()
        assert list(trash.iterdir()) == []

    def test_a_fresh_untranscribed_meeting_needs_force(self, config, root, trash):
        _age(_meeting(root, "2026-11-25_1500", transcript=None), 10 * 60)
        refused = _invoke(config, ["delete", "2026-11-25_1500", "--yes"])
        assert refused.exit_code == 1
        assert (root / "2026-11-25_1500").exists()
        allowed = _invoke(config, ["delete", "2026-11-25_1500", "--yes", "--force"])
        assert allowed.exit_code == 0
        assert not (root / "2026-11-25_1500").exists()
        assert (trash / "2026-11-25_1500").is_dir()

    def test_a_dry_run_on_a_blocked_meeting_exits_one(self, config, root):
        _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-25_1404", "--dry-run"])
        assert result.exit_code == 1
        assert "still being recorded" in result.output

    def test_an_old_untranscribed_meeting_deletes_without_force(self, config, root, trash):
        d = _meeting(root, "2026-11-05_1424", transcript=None)
        _age(d)
        assert _invoke(config, ["delete", "2026-11-05_1424", "--yes"]).exit_code == 0
        assert (trash / "2026-11-05_1424").is_dir()

    def test_the_separate_audio_folder_goes_to_the_trash_too(self, config, root, trash, tmp_path):
        audio_root = tmp_path / "audio"
        config.output.audio_dir = str(audio_root)
        _meeting(root, "2026-11-20_0900", audio=False)
        _meeting(audio_root, "2026-11-20_0900", transcript=None)
        dry = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"])
        assert str(audio_root / "2026-11-20_0900") in dry.stdout
        result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 0
        assert not (root / "2026-11-20_0900").exists()
        assert not (audio_root / "2026-11-20_0900").exists()
        assert len(list(trash.iterdir())) == 2

    def test_a_prefix_and_an_exact_id_for_the_same_meeting_are_moved_once(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["delete", "2026-11-20", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 0
        assert result.stdout.count("Moved to Trash") == 1
        assert [p.name for p in trash.iterdir()] == ["2026-11-20_0900"]

    def test_an_existing_index_is_refreshed_and_a_missing_one_is_not_created(self, config, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-21_0900")
        _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert not (root / "INDEX.md").exists()
        library.write_index(root)
        assert "2026-11-21_0900" in (root / "INDEX.md").read_text()
        _invoke(config, ["delete", "2026-11-21_0900", "--yes"])
        assert "2026-11-21_0900" not in (root / "INDEX.md").read_text()

    def test_a_failing_index_refresh_never_fails_the_delete(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        with mock.patch("clew.library.refresh_index_if_present", side_effect=RuntimeError("boom")):
            result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 0
        assert (trash / "2026-11-20_0900").is_dir()

    def test_a_failure_midway_says_what_moved_and_what_did_not(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-21_0900")
        real = library.trash_meeting

        def flaky(root_arg, meeting_id, **kwargs):
            if meeting_id == "2026-11-21_0900":
                raise PermissionError(1, "Operation not permitted", str(trash))
            return real(root_arg, meeting_id, **kwargs)

        with mock.patch("clew.library.trash_meeting", side_effect=flaky):
            result = _invoke(config, ["delete", "2026-11-20_0900", "2026-11-21_0900", "--yes"])
        assert result.exit_code == 1
        assert "Moved to Trash: 2026-11-20_0900" in result.stdout
        assert (trash / "2026-11-20_0900").is_dir()
        assert (root / "2026-11-21_0900").is_dir()
        assert "Moved: 2026-11-20_0900. Not moved: 2026-11-21_0900." in result.stderr
        assert "Full Disk Access" in result.stderr

    def test_a_fresh_untranscribed_meeting_blocks_the_whole_batch_without_force(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-25_1500", transcript=None)
        result = _invoke(config, ["delete", "2026-11-20_0900", "2026-11-25_1500", "--yes"])
        assert result.exit_code == 1
        assert "BLOCKED" in result.stdout
        assert (root / "2026-11-20_0900").is_dir() and (root / "2026-11-25_1500").is_dir()
        assert list(trash.iterdir()) == []

    def test_a_meeting_that_became_busy_midway_is_reported_without_the_permission_hint(self, config, root, trash):
        _meeting(root, "2026-11-20_0900")
        busy = library.MeetingBusy("2026-11-20_0900 is still being recorded")
        with mock.patch("clew.library.trash_meeting", side_effect=busy):
            result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 1
        assert "still being recorded" in result.stderr
        assert "Full Disk Access" not in result.stderr
        assert (root / "2026-11-20_0900").is_dir()

    def test_a_delete_without_an_id_is_a_usage_error(self, config):
        assert _invoke(config, ["delete", "--yes"]).exit_code == 2


class TestIndex:
    def test_without_write_the_index_is_printed_and_nothing_is_written(self, config, root):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["index"])
        assert result.exit_code == 0
        assert "2026-11-20_0900" in result.stdout
        assert not (root / "INDEX.md").exists()

    def test_write_creates_index_md_and_prints_its_path(self, config, root):
        _meeting(root, "2026-11-20_0900")
        result = _invoke(config, ["index", "--write"])
        assert result.exit_code == 0
        assert f"Wrote {root / 'INDEX.md'}" in result.stdout
        assert "2026-11-20_0900" in (root / "INDEX.md").read_text()

    def test_write_into_a_missing_directory_is_an_error(self, config, tmp_path):
        config.output.dir = str(tmp_path / "nope")
        result = _invoke(config, ["index", "--write"])
        assert result.exit_code == 1
        assert not (tmp_path / "nope").exists()


class TestMcp:
    def _lines(self, *messages: dict) -> str:
        return "\n".join(json.dumps(m) for m in messages) + "\n"

    def test_the_command_speaks_json_rpc_and_nothing_else_on_stdout(self, config, root):
        _meeting(root, "2026-11-24_1502")
        payload = self._lines(
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "list_meetings", "arguments": {}}},
        )
        result = _invoke(config, ["mcp"], input=payload)
        assert result.exit_code == 0
        responses = [json.loads(line) for line in result.stdout.splitlines()]
        assert [r["id"] for r in responses] == [1, 2]
        listing = json.loads(responses[1]["result"]["content"][0]["text"])
        assert [m["id"] for m in listing["meetings"]] == ["2026-11-24_1502"]

    def test_dir_overrides_the_configured_library(self, config, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        other = tmp_path / "other"
        _meeting(other, "2026-11-01_0800")
        payload = self._lines(
            {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "list_meetings", "arguments": {}}}
        )
        result = _invoke(config, ["mcp", "--dir", str(other)], input=payload)
        (response,) = [json.loads(line) for line in result.stdout.splitlines()]
        listing = json.loads(response["result"]["content"][0]["text"])
        assert [m["id"] for m in listing["meetings"]] == ["2026-11-01_0800"]


class TestLiveSystemOnlyRecording:
    def _live(self, root: Path) -> Path:
        d = root / "2026-11-26_0900"
        d.mkdir(parents=True)
        (d / "recording.wav").write_bytes(b"RIFF0000WAVE")
        return d

    def test_list_flags_it_as_recording(self, config, root):
        self._live(root)
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ")[-1].startswith("recording")

    def test_force_never_deletes_it(self, config, root, trash):
        d = self._live(root)
        result = _invoke(config, ["delete", "2026-11-26_0900", "--yes", "--force"])
        assert result.exit_code == 1
        assert "still being recorded" in result.stderr
        assert (d / "recording.wav").exists()
        assert list(trash.iterdir()) == []

    def test_a_stale_temporary_file_is_named_with_the_way_out(self, config, root, trash):
        d = _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-25_1404", "--yes", "--force"])
        assert result.exit_code == 1
        assert "recording.wav.mic.tmp.wav" in result.stderr and "by hand" in result.stderr
        assert d.exists()


class TestPartialDelete:
    def _failing_second_move(self, calls: dict):
        real = library.shutil.move

        def flaky(src, dst, *args, **kwargs):
            calls["n"] = calls.get("n", 0) + 1
            if calls["n"] == 2:
                raise PermissionError(1, "Operation not permitted", str(src))
            return real(src, dst, *args, **kwargs)

        return mock.patch("clew.library.shutil.move", side_effect=flaky)

    def test_what_already_reached_the_trash_is_reported_and_a_second_run_finishes(self, config, root, trash, tmp_path):
        audio_root = tmp_path / "audio"
        config.output.audio_dir = str(audio_root)
        _meeting(root, "2026-11-20_0900", audio=False)
        _meeting(audio_root, "2026-11-20_0900", transcript=None)
        with self._failing_second_move({}):
            result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 1
        assert "Moved: none. Not moved: 2026-11-20_0900." in result.stderr
        assert "already in the Trash" in result.stderr
        assert str(trash / "2026-11-20_0900") in result.stderr
        assert "Run the same command again" in result.stderr
        assert (root / "2026-11-20_0900" / "transcript.md").exists()
        assert not (audio_root / "2026-11-20_0900").exists()
        retried = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert retried.exit_code == 0, retried.output
        assert not (root / "2026-11-20_0900").exists()
        assert len(list(trash.iterdir())) == 2


class TestHugeNumbers:
    def test_a_huge_window_bound_is_a_usage_error_without_a_traceback(self, config, root):
        _meeting(root, "2026-11-24_1502")
        for flag in ("--start", "--end"):
            result = _invoke(config, ["show", "latest", flag, "9" * 400])
            assert result.exit_code == 2, result.output
            assert isinstance(result.exception, SystemExit)
            assert "invalid timestamp" in result.stderr


class TestCorruptJsonTranscript:
    def _corrupt(self, root: Path) -> Path:
        d = _meeting(root, "2026-11-20_0900", transcript=None, audio=False)
        (d / "transcript.json").write_text("{not json")
        return d

    def test_show_is_a_clean_error(self, config, root):
        self._corrupt(root)
        result = _invoke(config, ["show", "2026-11-20_0900"])
        assert result.exit_code == 1
        assert isinstance(result.exception, SystemExit)
        assert "cannot be parsed" in result.stderr

    def test_list_marks_it_unreadable(self, config, root):
        self._corrupt(root)
        (line,) = _invoke(config, ["list"]).stdout.splitlines()
        assert line.split("  ")[-1].startswith("unreadable")

    def test_a_meeting_whose_transcript_cannot_be_parsed_can_still_be_deleted(self, config, root, trash):
        self._corrupt(root)
        preview = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"])
        assert preview.exit_code == 0, preview.output
        assert "unreadable" in preview.stdout
        result = _invoke(config, ["delete", "2026-11-20_0900", "--yes"])
        assert result.exit_code == 0, result.output
        assert (trash / "2026-11-20_0900" / "transcript.json").exists()


class TestJsonKeepsAccents:
    def test_list_show_and_search_print_non_ascii_literally(self, config, root):
        _meeting(root, "2026-11-24_1502")
        shown = _invoke(config, ["show", "latest", "--json"]).stdout
        searched = _invoke(config, ["search", "deploiement", "--json"]).stdout
        assert "déploiement" in shown and "\\u00e9" not in shown
        assert "déploiement" in searched and "\\u00e9" not in searched


class TestWording:
    def test_an_empty_date_filter_does_not_claim_the_library_is_empty(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["list", "--since", "2099-01-01"])
        assert result.exit_code == 0
        assert "No meetings match --since 2099-01-01" in result.stderr
        assert "No meetings in" not in result.stderr

    def test_an_empty_library_keeps_saying_so(self, config):
        result = _invoke(config, ["list"])
        assert "No meetings in" in result.stderr and "match" not in result.stderr

    def test_a_full_page_of_one_says_hit_in_the_singular(self, config, root):
        for name in ["2026-11-20_0900", "2026-11-21_0900"]:
            _meeting(root, name)
        assert "Showing the first hit;" in _invoke(config, ["search", "budget", "--limit", "1"]).stderr
        assert "Showing the first 2 hits;" in _invoke(config, ["search", "budget", "--limit", "2"]).stderr

    def test_a_blocked_delete_does_not_say_it_would_move_anything(self, config, root):
        _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-25_1404", "--dry-run"])
        assert result.exit_code == 1
        assert "would be moved" not in result.stdout
        assert "BLOCKED" in result.stdout

    def test_the_preview_counts_audio_kept_in_the_separate_audio_folder(self, config, root, tmp_path):
        audio_root = tmp_path / "audio"
        config.output.audio_dir = str(audio_root)
        _meeting(root, "2026-11-20_0900", audio=False)
        _meeting(audio_root, "2026-11-20_0900", transcript=None)
        preview = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"]).stdout
        assert "  audio\n" in preview and "no audio" not in preview

    def test_a_symlinked_audio_folder_is_neither_previewed_nor_moved(self, config, root, trash, tmp_path):
        audio_root = tmp_path / "audio"
        audio_root.mkdir()
        config.output.audio_dir = str(audio_root)
        elsewhere = tmp_path / "elsewhere"
        elsewhere.mkdir()
        (elsewhere / "recording.wav").write_bytes(b"RIFF0000WAVE")
        (audio_root / "2026-11-20_0900").symlink_to(elsewhere)
        _meeting(root, "2026-11-20_0900", audio=False)
        preview = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"]).stdout
        assert "separate audio folder" not in preview
        assert _invoke(config, ["delete", "2026-11-20_0900", "--yes"]).exit_code == 0
        assert [p.name for p in trash.iterdir()] == ["2026-11-20_0900"]
        assert (elsewhere / "recording.wav").exists()
        assert (audio_root / "2026-11-20_0900").is_symlink()


class TestBlockedDeleteSaysItsReasonOnce:
    def test_the_reason_appears_exactly_once_across_stdout_and_stderr(self, config, root):
        _recording_in_progress(root)
        result = _invoke(config, ["delete", "2026-11-25_1404", "--yes"])
        assert result.exit_code == 1
        assert (result.stdout + result.stderr).count("is still being recorded") == 1
        assert "BLOCKED" in result.stdout
        assert "nothing was moved" in result.stderr

    def test_each_blocked_meeting_keeps_its_own_reason_once(self, config, root):
        _recording_in_progress(root, "2026-11-25_1404")
        _recording_in_progress(root, "2026-11-25_1405")
        result = _invoke(config, ["delete", "2026-11-25_1404", "2026-11-25_1405", "--dry-run"])
        combined = result.stdout + result.stderr
        assert combined.count("2026-11-25_1404 is still being recorded") == 1
        assert combined.count("2026-11-25_1405 is still being recorded") == 1


class TestSingularWord:
    def test_one_word_is_not_pluralised_in_the_deletion_preview(self, config, root):
        _meeting(root, "2026-11-20_0900", transcript="[00:00] Bonjour\n")
        preview = _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"]).stdout
        assert "  1 word  " in preview and "1 words" not in preview

    def test_several_words_keep_the_plural(self, config, root):
        _meeting(root, "2026-11-20_0900", transcript="[00:00] Bonjour tout le monde\n")
        assert "  4 words  " in _invoke(config, ["delete", "2026-11-20_0900", "--dry-run"]).stdout


class TestInvertedWindow:
    def test_show_with_start_after_end_is_a_usage_error_that_names_both_bounds(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "latest", "--start", "01:00", "--end", "00:20"])
        assert result.exit_code == 2
        assert "start 01:00 is after end 00:20" in result.stderr
        assert result.stdout == ""

    def test_json_mode_refuses_it_too(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "latest", "--json", "--start", "90", "--end", "10"])
        assert result.exit_code == 2 and result.stdout == ""


class TestAMeetingIdMayBeAPath:
    def test_show_accepts_the_trailing_slash_tab_completion_adds(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", "2026-11-24_1502/"])
        assert result.exit_code == 0 and result.stdout == _TRANSCRIPT

    def test_show_accepts_the_full_path_of_the_folder(self, config, root):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["show", str(root / "2026-11-24_1502")])
        assert result.exit_code == 0 and result.stdout == _TRANSCRIPT

    def test_a_folder_outside_the_library_is_still_refused(self, config, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        outside = tmp_path / "elsewhere" / "2026-11-24_1502"
        outside.mkdir(parents=True)
        (outside / "transcript.md").write_text("[00:00] SENTINELLEINTERDITE\n")
        result = _invoke(config, ["show", str(outside)])
        assert result.exit_code == 1
        assert "SENTINELLEINTERDITE" not in result.stdout

    def test_delete_refuses_latest_with_a_slash_and_moves_nothing(self, config, root, trash):
        _meeting(root, "2026-11-24_1502")
        result = _invoke(config, ["delete", "latest/", "--yes"])
        assert result.exit_code == 2
        assert (root / "2026-11-24_1502").is_dir() and list(trash.iterdir()) == []

    def test_delete_by_path_lists_the_meeting_once_even_if_named_twice(self, config, root):
        _meeting(root, "2026-11-20_0900")
        preview = _invoke(
            config, ["delete", "2026-11-20_0900/", str(root / "2026-11-20_0900"), "2026-11-20", "--dry-run"]
        ).stdout
        assert "1 meeting(s) would be moved" in preview
