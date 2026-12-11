"""Tests for the meeting library: listing, reading, searching, indexing and trashing meetings."""

from __future__ import annotations

import errno
import json
import os
import re
import time
from pathlib import Path

import pytest

from clew import library

_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 35:34


**Owner** [00:00]
[00:00] On regarde la roadmap du pipeline.

**Alice** [00:12]
[00:12] Le déploiement est prévu pour décembre.
[00:20] Il faut aussi vérifier le budget.

**Owner** [01:05]
[01:05] D'accord, je note pour la démo.
"""


def _meeting(root: Path, name: str, transcript: str | None = _TRANSCRIPT, audio: bool = True) -> Path:
    d = root / name
    d.mkdir(parents=True)
    if transcript is not None:
        (d / "transcript.md").write_text(transcript)
    if audio:
        (d / "recording.wav").write_bytes(b"RIFF0000WAVE")
        (d / "mic.wav").write_bytes(b"RIFF0000WAVE")
    return d


@pytest.fixture
def root(tmp_path: Path) -> Path:
    r = tmp_path / "clew"
    r.mkdir()
    return r


class TestListMeetings:
    def test_lists_every_meeting_newest_first_without_a_default_cap(self, root):
        names = [f"2026-10-{day:02d}_0930" for day in range(1, 26)]
        for n in names:
            _meeting(root, n)
        listed = library.list_meetings(root)
        assert [m.id for m in listed] == sorted(names, reverse=True)

    def test_reads_duration_language_speakers_and_counts(self, root):
        _meeting(root, "2026-11-24_1502")
        (m,) = library.list_meetings(root)
        assert m.started_at == "2026-11-24 15:02"
        assert m.duration_seconds == 35 * 60 + 34
        assert m.language == "fr"
        assert m.speakers == ["Owner", "Alice"]
        assert m.segment_count == 4
        assert m.has_transcript and m.has_audio
        assert not m.in_progress
        assert "roadmap" in m.excerpt

    def test_absent_duration_stays_unknown_not_zero(self, root):
        _meeting(root, "2026-11-05_1424", transcript=None)
        (m,) = library.list_meetings(root)
        assert m.has_transcript is False
        assert m.duration_seconds is None
        assert m.speakers == []

    def test_flags_a_meeting_still_being_recorded(self, root):
        d = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (d / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        (m,) = library.list_meetings(root)
        assert m.in_progress is True

    def test_since_and_limit(self, root):
        for n in ["2026-11-01_0900", "2026-11-10_0900", "2026-11-20_0900"]:
            _meeting(root, n)
        assert [m.id for m in library.list_meetings(root, since="2026-11-10")] == [
            "2026-11-20_0900",
            "2026-11-10_0900",
        ]
        assert [m.id for m in library.list_meetings(root, limit=1)] == ["2026-11-20_0900"]

    def test_ignores_non_meeting_entries(self, root):
        _meeting(root, "2026-11-20_0900")
        (root / "INDEX.md").write_text("x")
        (root / "random-folder").mkdir()
        assert [m.id for m in library.list_meetings(root)] == ["2026-11-20_0900"]

    def test_missing_root_is_empty(self, tmp_path):
        assert library.list_meetings(tmp_path / "nope") == []


class TestResolveMeeting:
    def test_exact_id_and_latest(self, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        assert library.resolve_meeting(root, "2026-11-20_0900") == root / "2026-11-20_0900"
        assert library.resolve_meeting(root, "latest") == root / "2026-11-24_1502"

    def test_unique_prefix_resolves_and_ambiguous_prefix_refuses(self, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-20_1401")
        _meeting(root, "2026-11-24_1502")
        assert library.resolve_meeting(root, "2026-11-24") == root / "2026-11-24_1502"
        with pytest.raises(library.MeetingNotFound, match="ambiguous"):
            library.resolve_meeting(root, "2026-11-20")

    @pytest.mark.parametrize("bad", ["../etc", "2026-11-20_0900/../..", "/tmp", "", ".."])
    def test_refuses_path_escapes(self, root, bad):
        _meeting(root, "2026-11-20_0900")
        with pytest.raises(library.MeetingNotFound):
            library.resolve_meeting(root, bad)

    def test_refuses_a_symlink_pointing_outside_the_library(self, root, tmp_path):
        outside = tmp_path / "elsewhere"
        outside.mkdir()
        (root / "2026-11-20_0900").symlink_to(outside)
        with pytest.raises(library.MeetingNotFound):
            library.resolve_meeting(root, "2026-11-20_0900")


class TestReadTranscript:
    def test_returns_the_transcript_text(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.read_transcript(root, "2026-11-24_1502") == _TRANSCRIPT

    def test_time_window_keeps_only_segments_inside_it_with_their_speaker(self, root):
        _meeting(root, "2026-11-24_1502")
        text = library.read_transcript(root, "2026-11-24_1502", start="00:15", end="01:00")
        assert "[00:20] Il faut aussi vérifier le budget." in text
        assert "**Alice**" in text
        assert "roadmap" not in text
        assert "démo" not in text

    def test_meeting_without_transcript_says_so(self, root):
        _meeting(root, "2026-11-05_1424", transcript=None)
        with pytest.raises(library.MeetingNotFound, match="no transcript"):
            library.read_transcript(root, "2026-11-05_1424")


class TestSearch:
    def test_matches_case_and_accent_insensitively_with_speaker_and_timestamp(self, root):
        _meeting(root, "2026-11-24_1502")
        hits = library.search_meetings(root, "DEPLOIEMENT decembre")
        assert len(hits) == 1
        (h,) = hits
        assert (h.meeting_id, h.timestamp, h.speaker) == ("2026-11-24_1502", "00:12", "Alice")
        assert "déploiement" in h.text

    def test_every_term_must_match_on_the_line(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.search_meetings(root, "roadmap budget") == []

    def test_a_non_matching_query_returns_nothing_and_a_match_spans_meetings(self, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        assert library.search_meetings(root, "kubernetes") == []
        assert [h.meeting_id for h in library.search_meetings(root, "budget")] == [
            "2026-11-24_1502",
            "2026-11-20_0900",
        ]

    def test_header_lines_are_not_hits(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.search_meetings(root, "Alice") == []
        assert library.search_meetings(root, "Duration") == []

    def test_limit_caps_hits(self, root):
        for n in ["2026-11-20_0900", "2026-11-21_0900", "2026-11-24_1502"]:
            _meeting(root, n)
        assert len(library.search_meetings(root, "budget", limit=2)) == 2


class TestIndex:
    def test_index_lists_every_meeting_with_its_facts(self, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-05_1424", transcript=None)
        text = library.render_index(root)
        assert "2026-11-20_0900" in text and "2026-11-05_1424" in text
        assert "35:34" in text
        assert "Owner, Alice" in text
        assert text.index("2026-11-20_0900") < text.index("2026-11-05_1424")

    def test_write_index_writes_index_md_at_the_root(self, root):
        _meeting(root, "2026-11-20_0900")
        path = library.write_index(root)
        assert path == root / "INDEX.md"
        assert "2026-11-20_0900" in path.read_text()


class TestTrashMeeting:
    def test_moves_the_meeting_folder_to_the_trash(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        _meeting(root, "2026-11-20_0900")
        moved = library.trash_meeting(root, "2026-11-20_0900", trash_dir=trash)
        assert not (root / "2026-11-20_0900").exists()
        assert moved == [trash / "2026-11-20_0900"]
        assert (trash / "2026-11-20_0900" / "transcript.md").read_text() == _TRANSCRIPT
        assert (trash / "2026-11-20_0900" / "recording.wav").exists()

    def test_also_trashes_the_separate_audio_folder(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        audio_root = tmp_path / "audio"
        _meeting(root, "2026-11-20_0900", audio=False)
        _meeting(audio_root, "2026-11-20_0900", transcript=None)
        moved = library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        assert not (root / "2026-11-20_0900").exists()
        assert not (audio_root / "2026-11-20_0900").exists()
        assert len(moved) == 2
        assert all(p.parent == trash for p in moved)
        assert sum((p / "recording.wav").exists() for p in moved) == 1

    def test_name_collision_in_trash_never_overwrites(self, root, tmp_path):
        trash = tmp_path / "Trash"
        (trash / "2026-11-20_0900").mkdir(parents=True)
        (trash / "2026-11-20_0900" / "keep.txt").write_text("older")
        _meeting(root, "2026-11-20_0900")
        (moved,) = library.trash_meeting(root, "2026-11-20_0900", trash_dir=trash)
        assert moved != trash / "2026-11-20_0900"
        assert (trash / "2026-11-20_0900" / "keep.txt").read_text() == "older"
        assert (moved / "transcript.md").exists()

    def test_refuses_a_meeting_still_being_recorded(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (d / "recording.wav.sys.tmp.wav").write_bytes(b"x")
        with pytest.raises(library.MeetingBusy):
            library.trash_meeting(root, "2026-11-25_1404", trash_dir=trash)
        assert d.exists()
        assert list(trash.iterdir()) == []

    def test_refuses_a_fresh_untranscribed_recording_unless_forced(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = _meeting(root, "2026-11-25_1404", transcript=None)
        _age_tree(d)
        with pytest.raises(library.MeetingBusy):
            library.trash_meeting(root, "2026-11-25_1404", trash_dir=trash)
        assert d.exists()
        library.trash_meeting(root, "2026-11-25_1404", trash_dir=trash, force=True)
        assert not d.exists()

    def test_an_old_untranscribed_recording_is_not_busy(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = _meeting(root, "2026-11-05_1424", transcript=None)
        old = time.time() - 3 * 3600
        for p in [d, *d.iterdir()]:
            os.utime(p, (old, old))
        library.trash_meeting(root, "2026-11-05_1424", trash_dir=trash)
        assert not d.exists()

    def test_refuses_a_path_escape(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        _meeting(root, "2026-11-20_0900")
        with pytest.raises(library.MeetingNotFound):
            library.trash_meeting(root, "..", trash_dir=trash)
        assert (root / "2026-11-20_0900").exists()
        assert root.exists()


_MULTILINE_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 02:00

**Owner** [00:00]
[00:00] Premier segment.
la suite contient le mot zanzibar
[00:30] Deuxieme segment.
"""

_NO_HEADER_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 01:00

[00:00] Premier segment sans orateur.
[00:30] Deuxieme segment sans orateur.
"""

_TYPOGRAPHY_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 01:00

**Owner** [00:00]
[00:00] Mon cœur balance et D\u2019accord pour la suite.
"""


class TestMultiLineSegments:
    def test_search_finds_a_term_on_a_continuation_line(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_MULTILINE_TRANSCRIPT)
        (hit,) = library.search_meetings(root, "zanzibar")
        assert hit.timestamp == "00:00"
        assert "zanzibar" in hit.text

    def test_a_window_keeps_the_continuation_lines_of_a_segment(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_MULTILINE_TRANSCRIPT)
        text = library.read_transcript(root, "2026-11-24_1502", start="00:00", end="00:10")
        assert "zanzibar" in text
        assert "Deuxieme" not in text

    def test_word_count_and_excerpt_include_continuation_lines(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_MULTILINE_TRANSCRIPT)
        info = library.get_meeting(root, "2026-11-24_1502")
        assert info.word_count == 10
        assert "zanzibar" in info.excerpt
        assert "\n" not in info.excerpt

    def test_a_text_line_before_any_segment_is_not_attached_to_anything(self, root):
        _meeting(root, "2026-11-24_1502", transcript="# Transcript\n\nstray preface\n[00:00] Seul segment.\n")
        info = library.get_meeting(root, "2026-11-24_1502")
        assert info.segment_count == 1
        assert info.word_count == 2


class TestFolding:
    def test_ligatures_and_typographic_apostrophes_match_their_plain_forms(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_TYPOGRAPHY_TRANSCRIPT)
        assert len(library.search_meetings(root, "coeur")) == 1
        assert len(library.search_meetings(root, "d'accord")) == 1

    def test_a_typographic_query_matches_plain_text(self, root):
        _meeting(root, "2026-11-24_1502", transcript="[00:00] Mon coeur et d'accord.\n")
        assert len(library.search_meetings(root, "cœur")) == 1
        assert len(library.search_meetings(root, "d\u2019accord")) == 1


class TestParseTimestamp:
    @pytest.mark.parametrize(
        ("raw", "expected"),
        [("90", 90.0), ("05:30", 330.0), ("1:05:30", 3930.0), ("0", 0.0), (" 00:12 ", 12.0), ("125:00", 7500.0)],
    )
    def test_accepts_seconds_mm_ss_and_h_mm_ss(self, raw, expected):
        assert library.parse_timestamp(raw) == expected

    @pytest.mark.parametrize("raw", ["abc", "1:2:3:4", "-5:00", "", "1:2", "00:75", "1:75:00", "1.5", "5:"])
    def test_rejects_anything_else_with_invalid_argument(self, raw):
        with pytest.raises(library.InvalidArgument):
            library.parse_timestamp(raw)

    def test_a_bad_window_bound_is_an_invalid_argument_not_a_crash(self, root):
        _meeting(root, "2026-11-24_1502")
        with pytest.raises(library.InvalidArgument):
            library.read_transcript(root, "2026-11-24_1502", start="abc")
        with pytest.raises(library.InvalidArgument):
            library.read_transcript(root, "2026-11-24_1502", end="1:2:3:4")

    def test_invalid_argument_is_a_value_error(self):
        assert issubclass(library.InvalidArgument, ValueError)


class TestSinceAndLimitValidation:
    @pytest.mark.parametrize("bad", ["last week", "2026-13-45", "2026-11", "yesterday", ""])
    def test_a_garbage_since_is_refused_in_list_and_search(self, root, bad):
        _meeting(root, "2026-11-24_1502")
        with pytest.raises(library.InvalidArgument):
            library.list_meetings(root, since=bad)
        with pytest.raises(library.InvalidArgument):
            library.search_meetings(root, "budget", since=bad)

    @pytest.mark.parametrize("bad", [0, -1])
    def test_a_non_positive_limit_is_refused_in_list_and_search(self, root, bad):
        _meeting(root, "2026-11-24_1502")
        with pytest.raises(library.InvalidArgument):
            library.list_meetings(root, limit=bad)
        with pytest.raises(library.InvalidArgument):
            library.search_meetings(root, "budget", limit=bad)

    def test_parse_since_returns_the_normalised_date(self):
        assert library.parse_since("2026-11-05") == "2026-11-05"


class TestSymlinkedMeetingFolders:
    def test_a_symlinked_folder_is_absent_from_list_search_and_index(self, root, tmp_path):
        outside = tmp_path / "elsewhere"
        outside.mkdir()
        (outside / "transcript.md").write_text("[00:00] sentinelleinterdite budget.\n")
        _meeting(root, "2026-11-20_0900")
        (root / "2026-11-24_1502").symlink_to(outside)
        assert [m.id for m in library.list_meetings(root)] == ["2026-11-20_0900"]
        assert all(h.meeting_id == "2026-11-20_0900" for h in library.search_meetings(root, "budget"))
        assert library.search_meetings(root, "sentinelleinterdite") == []
        index = library.render_index(root)
        assert "2026-11-24_1502" not in index
        assert "sentinelleinterdite" not in index


class TestLatest:
    def test_latest_skips_a_newer_folder_without_a_transcript(self, root):
        _meeting(root, "2026-11-24_1502")
        d = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (d / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        assert library.resolve_meeting(root, "latest") == root / "2026-11-24_1502"

    def test_latest_with_no_transcribed_meeting_is_not_found(self, root):
        _meeting(root, "2026-11-25_1404", transcript=None)
        with pytest.raises(library.MeetingNotFound, match="transcri"):
            library.resolve_meeting(root, "latest")


class TestWindowWithoutSpeakerHeaders:
    def test_no_unknown_speaker_is_invented(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_NO_HEADER_TRANSCRIPT)
        text = library.read_transcript(root, "2026-11-24_1502", start="00:00", end="00:10")
        assert "Unknown" not in text
        assert "**" not in text
        assert "[00:00] Premier segment sans orateur." in text

    def test_an_empty_window_is_an_empty_string(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.read_transcript(root, "2026-11-24_1502", start="30:00", end="31:00") == ""

    def test_a_source_with_headers_keeps_them_in_the_window(self, root):
        _meeting(root, "2026-11-24_1502")
        text = library.read_transcript(root, "2026-11-24_1502", start="00:00", end="00:30")
        assert "**Owner** [00:00]" in text
        assert "**Alice** [00:12]" in text


class TestJsonTranscripts:
    @pytest.fixture(params=["markdown", "json"])
    def output_format(self, request):
        return request.param

    def _write(self, directory: Path, output_format: str) -> None:
        from clew.output.json_output import format_transcript_json
        from clew.output.markdown import format_transcript
        from clew.transcription.models import Segment, TranscriptResult

        result = TranscriptResult(
            segments=[
                Segment("On regarde la roadmap.", 0.0, 5.0, speaker="Owner"),
                Segment("Le budget est valide.", 12.0, 18.0, speaker="Alice"),
            ],
            language="fr",
            duration=120.0,
        )
        if output_format == "json":
            (directory / "transcript.json").write_text(format_transcript_json(result))
        else:
            (directory / "transcript.md").write_text(format_transcript(result))

    def test_a_meeting_is_listed_searched_and_read_whatever_the_output_format(self, root, output_format):
        d = _meeting(root, "2026-11-25_1404_budget-review", transcript=None, audio=False)
        self._write(d, output_format)
        (info,) = library.list_meetings(root)
        assert info.has_transcript and info.duration_seconds == 120.0 and info.language == "fr"
        assert info.speakers == ["Owner", "Alice"]
        (hit,) = library.search_meetings(root, "budget")
        assert (hit.timestamp, hit.speaker) == ("00:12", "Alice")
        assert "roadmap" in library.read_transcript(root, "2026-11-25_1404_budget-review")
        window = library.read_transcript(root, "2026-11-25_1404_budget-review", start="00:10", end="00:20")
        assert "budget" in window and "roadmap" not in window

    def test_a_slug_id_resolves_by_exact_id_and_by_prefix(self, root, output_format):
        d = _meeting(root, "2026-11-25_1404_budget-review", transcript=None, audio=False)
        self._write(d, output_format)
        assert library.resolve_meeting(root, "2026-11-25_1404_budget-review") == d
        assert library.resolve_meeting(root, "2026-11-25_1404") == d


class TestTrashBlockers:
    def test_reports_in_progress_and_fresh_untranscribed_and_nothing_for_a_clean_meeting(self, root):
        recording = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (recording / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        _age_tree(_meeting(root, "2026-11-25_1500", transcript=None))
        _meeting(root, "2026-11-20_0900")
        assert "still being recorded" in library.trash_blockers(root, "2026-11-25_1404")
        assert "no transcript yet" in library.trash_blockers(root, "2026-11-25_1500")
        assert library.trash_blockers(root, "2026-11-20_0900") is None

    def test_force_lifts_the_fresh_guard_but_never_the_in_progress_one(self, root):
        recording = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (recording / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        _age_tree(_meeting(root, "2026-11-25_1500", transcript=None))
        assert library.trash_blockers(root, "2026-11-25_1500", force=True) is None
        assert "still being recorded" in library.trash_blockers(root, "2026-11-25_1404", force=True)

    def test_an_in_progress_recording_in_the_separate_audio_folder_blocks(self, root, tmp_path):
        audio_root = tmp_path / "audio"
        _meeting(root, "2026-11-20_0900", audio=False)
        audio_meeting = _meeting(audio_root, "2026-11-20_0900", transcript=None, audio=False)
        (audio_meeting / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        assert "still being recorded" in library.trash_blockers(root, "2026-11-20_0900", audio_dir=audio_root)

    def test_an_unknown_meeting_raises_not_found(self, root):
        with pytest.raises(library.MeetingNotFound):
            library.trash_blockers(root, "2026-01-01_0000")

    def test_force_does_not_let_a_recording_in_progress_be_trashed(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (d / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        with pytest.raises(library.MeetingBusy):
            library.trash_meeting(root, "2026-11-25_1404", trash_dir=trash, force=True)
        assert d.exists()
        assert list(trash.iterdir()) == []

    def test_latest_is_never_trashed_implicitly(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = _meeting(root, "2026-11-20_0900")
        with pytest.raises(library.InvalidArgument):
            library.trash_meeting(root, "latest", trash_dir=trash)
        with pytest.raises(library.InvalidArgument):
            library.trash_blockers(root, "latest")
        assert d.exists()


class TestRefreshIndexIfPresent:
    def test_without_an_existing_index_nothing_is_created(self, root):
        d = _meeting(root, "2026-11-20_0900")
        assert library.refresh_index_if_present(root, d) is False
        assert not (root / "INDEX.md").exists()

    def test_an_existing_index_is_rewritten_with_the_new_meeting_and_leaves_no_temp_file(self, root):
        _meeting(root, "2026-11-20_0900")
        library.write_index(root)
        newer = _meeting(root, "2026-11-24_1502")
        assert "2026-11-24_1502" not in (root / "INDEX.md").read_text()
        assert library.refresh_index_if_present(root, newer) is True
        assert "2026-11-24_1502" in (root / "INDEX.md").read_text()
        assert [p.name for p in root.iterdir() if p.name.endswith(".tmp")] == []

    def test_a_meeting_outside_the_root_leaves_the_index_untouched(self, root, tmp_path):
        _meeting(root, "2026-11-20_0900")
        library.write_index(root)
        before = (root / "INDEX.md").read_text()
        stranger = _meeting(tmp_path / "other", "2026-11-24_1502")
        assert library.refresh_index_if_present(root, stranger) is False
        assert (root / "INDEX.md").read_text() == before

    def test_without_a_meeting_dir_an_existing_index_is_refreshed(self, root):
        _meeting(root, "2026-11-20_0900")
        library.write_index(root)
        _meeting(root, "2026-11-24_1502")
        assert library.refresh_index_if_present(root) is True
        assert "2026-11-24_1502" in (root / "INDEX.md").read_text()


class TestIndexIsASnapshot:
    def test_the_index_says_it_is_a_snapshot_and_how_to_refresh_it(self, root):
        _meeting(root, "2026-11-20_0900")
        text = library.render_index(root)
        assert "snapshot" in text
        assert "clew index --write" in text


class TestUnreadableMeetingFolders:
    def test_one_unreadable_transcript_does_not_kill_list_or_search(self, root):
        _meeting(root, "2026-11-20_0900")
        broken = _meeting(root, "2026-11-24_1502")
        (broken / "transcript.md").chmod(0o000)
        try:
            listed = library.list_meetings(root)
            assert [m.id for m in listed] == ["2026-11-24_1502", "2026-11-20_0900"]
            assert listed[0].unreadable is True and listed[1].unreadable is False
            assert [h.meeting_id for h in library.search_meetings(root, "budget")] == ["2026-11-20_0900"]
            assert "2026-11-24_1502" in library.render_index(root)
        finally:
            (broken / "transcript.md").chmod(0o644)


def _age_tree(directory: Path, seconds: float = 10 * 60) -> None:
    old = time.time() - seconds
    for p in [*directory.iterdir(), directory]:
        os.utime(p, (old, old))


class TestLiveSystemOnlyRecording:
    def _live(self, root: Path, name: str = "2026-11-26_0900") -> Path:
        d = root / name
        d.mkdir(parents=True)
        (d / "recording.wav").write_bytes(b"RIFF0000WAVE")
        return d

    def test_audio_written_seconds_ago_without_a_transcript_is_flagged_in_progress(self, root):
        self._live(root)
        (info,) = library.list_meetings(root)
        assert info.in_progress is True

    def test_force_never_lets_a_live_system_only_recording_be_trashed(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = self._live(root)
        with pytest.raises(library.MeetingBusy, match="still being recorded"):
            library.trash_meeting(root, "2026-11-26_0900", trash_dir=trash, force=True)
        assert d.exists() and list(trash.iterdir()) == []
        assert "2 minutes" in library.trash_blockers(root, "2026-11-26_0900", force=True)

    def test_audio_that_stopped_growing_minutes_ago_is_not_in_progress(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        d = self._live(root)
        _age_tree(d, 10 * 60)
        assert library.list_meetings(root)[0].in_progress is False
        assert "no transcript yet" in library.trash_blockers(root, "2026-11-26_0900")
        assert library.trash_blockers(root, "2026-11-26_0900", force=True) is None
        library.trash_meeting(root, "2026-11-26_0900", trash_dir=trash, force=True)
        assert not d.exists()

    def test_a_transcribed_meeting_with_just_finished_audio_is_not_in_progress(self, root, tmp_path):
        trash = tmp_path / "Trash"
        trash.mkdir()
        _meeting(root, "2026-11-26_0900")
        assert library.list_meetings(root)[0].in_progress is False
        assert library.trash_blockers(root, "2026-11-26_0900") is None
        library.trash_meeting(root, "2026-11-26_0900", trash_dir=trash)
        assert not (root / "2026-11-26_0900").exists()

    def test_a_live_recording_in_the_separate_audio_folder_blocks_even_with_force(self, root, tmp_path):
        audio_root = tmp_path / "audio"
        _meeting(root, "2026-11-26_0900", transcript=None, audio=False)
        self._live(audio_root)
        assert "still being recorded" in library.trash_blockers(
            root, "2026-11-26_0900", audio_dir=audio_root, force=True
        )

    def test_old_audio_in_the_separate_audio_folder_does_not_block(self, root, tmp_path):
        audio_root = tmp_path / "audio"
        _meeting(root, "2026-11-26_0900", transcript=None, audio=False)
        _age_tree(root / "2026-11-26_0900")
        _age_tree(self._live(audio_root))
        assert library.trash_blockers(root, "2026-11-26_0900", audio_dir=audio_root, force=True) is None
        assert "no transcript yet" in library.trash_blockers(root, "2026-11-26_0900", audio_dir=audio_root)


class TestStaleTemporaryRecordingFile:
    def test_the_refusal_names_the_file_and_how_to_clear_it_by_hand(self, root):
        d = _meeting(root, "2026-11-24_1000", transcript=None, audio=False)
        (d / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        reason = library.trash_blockers(root, "2026-11-24_1000", force=True)
        assert "recording.wav.mic.tmp.wav" in reason
        assert "remove" in reason and "by hand" in reason


class TestFolderSwappedAfterListing:
    def test_a_folder_replaced_by_a_symlink_after_it_was_listed_is_refused(self, root, tmp_path, monkeypatch):
        outside = tmp_path / "elsewhere"
        outside.mkdir()
        (outside / "transcript.md").write_text("[00:00] SECRET\n")
        swapped = root / "2026-11-20_0900"
        swapped.symlink_to(outside)
        monkeypatch.setattr(library, "_meeting_dirs", lambda _root: [swapped])
        with pytest.raises(library.MeetingNotFound, match="not inside"):
            library.resolve_meeting(root, "2026-11-20_0900")


class TestExactIdBeatsPrefix:
    def test_an_id_that_is_also_the_prefix_of_a_slugged_meeting_resolves_to_itself(self, root):
        plain = _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-20_0900_budget-review")
        assert library.resolve_meeting(root, "2026-11-20_0900") == plain
        with pytest.raises(library.MeetingNotFound, match="ambiguous"):
            library.resolve_meeting(root, "2026-11-20_09")


class TestBusyLooksInsideTheFolder:
    def test_a_fresh_file_inside_an_old_folder_still_counts_as_recent(self, root):
        d = _meeting(root, "2026-11-20_0900", transcript=None, audio=False)
        (d / "mic.wav").write_bytes(b"RIFF0000WAVE")
        (d / "notes.txt").write_text("x")
        long_ago = time.time() - 5 * 3600
        recent = time.time() - 30 * 60
        os.utime(d / "mic.wav", (long_ago, long_ago))
        os.utime(d / "notes.txt", (recent, recent))
        os.utime(d, (long_ago, long_ago))
        assert "no transcript yet" in library.trash_blockers(root, "2026-11-20_0900")


class TestWriteIndexLeavesNoTemporaryFile:
    def test_a_failed_replace_removes_the_temporary_file_and_raises(self, root):
        _meeting(root, "2026-11-20_0900")
        blocker = root / "INDEX.md"
        blocker.mkdir()
        (blocker / "keep").write_text("x")
        with pytest.raises(OSError):
            library.write_index(root)
        assert not (root / "INDEX.md.tmp").exists()


class TestPartialTrash:
    def _two_sources(self, root: Path, tmp_path: Path) -> tuple[Path, Path, Path, Path]:
        trash = tmp_path / "Trash"
        trash.mkdir()
        audio_root = tmp_path / "audio"
        meeting = _meeting(root, "2026-11-20_0900", audio=False)
        audio_meeting = _meeting(audio_root, "2026-11-20_0900", transcript=None)
        return trash, audio_root, meeting, audio_meeting

    @staticmethod
    def _fail_the_nth_move(monkeypatch: pytest.MonkeyPatch, nth: int) -> None:
        real = library.shutil.move
        calls = {"n": 0}

        def flaky(src, dst, *args, **kwargs):
            calls["n"] += 1
            if calls["n"] == nth:
                raise PermissionError(1, "Operation not permitted", str(src))
            return real(src, dst, *args, **kwargs)

        monkeypatch.setattr(library.shutil, "move", flaky)

    def test_the_audio_folder_moves_first_and_the_meeting_folder_last(self, root, tmp_path):
        trash, audio_root, *_ = self._two_sources(root, tmp_path)
        moved = library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        assert (moved[0] / "recording.wav").exists()
        assert (moved[-1] / "transcript.md").exists()

    def test_a_failure_on_the_last_move_reports_what_already_reached_the_trash_and_a_retry_finishes(
        self, root, tmp_path, monkeypatch
    ):
        trash, audio_root, meeting, audio_meeting = self._two_sources(root, tmp_path)
        with monkeypatch.context() as patch:
            self._fail_the_nth_move(patch, 2)
            with pytest.raises(library.TrashIncomplete) as raised:
                library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        assert raised.value.errno == errno.EPERM
        assert [p.name for p in raised.value.trashed] == ["2026-11-20_0900"]
        assert (raised.value.trashed[0] / "recording.wav").exists()
        assert meeting.is_dir() and (meeting / "transcript.md").exists()
        assert not audio_meeting.exists()
        retried = library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        assert len(retried) == 1 and (retried[0] / "transcript.md").exists()
        assert not meeting.exists()

    def test_a_failure_on_the_first_move_is_the_plain_error_and_nothing_moved(self, root, tmp_path, monkeypatch):
        trash, audio_root, meeting, audio_meeting = self._two_sources(root, tmp_path)
        self._fail_the_nth_move(monkeypatch, 1)
        with pytest.raises(PermissionError) as raised:
            library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        assert not isinstance(raised.value, library.TrashIncomplete)
        assert meeting.is_dir() and audio_meeting.is_dir()
        assert list(trash.iterdir()) == []

    @pytest.mark.skipif(os.geteuid() == 0, reason="root ignores directory permissions")
    def test_a_real_unwritable_audio_parent_reports_the_copy_that_reached_the_trash(self, root, tmp_path):
        trash, audio_root, meeting, _ = self._two_sources(root, tmp_path)
        audio_root.chmod(0o555)
        try:
            with pytest.raises(library.TrashIncomplete) as raised:
                library.trash_meeting(root, "2026-11-20_0900", audio_dir=audio_root, trash_dir=trash)
        finally:
            audio_root.chmod(0o755)
        assert audio_root.stat().st_mode & 0o777 == 0o755
        assert all(p.exists() for p in raised.value.trashed) and raised.value.trashed
        assert (raised.value.trashed[0] / "recording.wav").exists()
        assert meeting.is_dir()


class TestHugeNumbersAreInvalidArgumentsNotCrashes:
    @pytest.mark.parametrize("digits", [400, 5000])
    def test_a_huge_timestamp_is_an_invalid_argument(self, root, digits):
        _meeting(root, "2026-11-20_0900")
        huge = "9" * digits
        with pytest.raises(library.InvalidArgument):
            library.parse_timestamp(huge)
        with pytest.raises(library.InvalidArgument):
            library.read_transcript(root, "2026-11-20_0900", start=huge)
        with pytest.raises(library.InvalidArgument):
            library.read_transcript(root, "2026-11-20_0900", end=f"{huge}:30")

    def test_a_large_but_sane_timestamp_still_parses(self):
        assert library.parse_timestamp("360000") == 360000.0
        assert library.parse_timestamp("100:00:00") == 360000.0


class TestCorruptJsonTranscript:
    @pytest.mark.parametrize("content", ["{not json", '{"segments": [{"text": "x"}]}'])
    def test_a_corrupt_transcript_json_is_a_typed_error_from_get_and_read(self, root, content):
        d = _meeting(root, "2026-11-20_0900", transcript=None, audio=False)
        (d / "transcript.json").write_text(content)
        with pytest.raises(library.MeetingUnreadable, match="2026-11-20_0900"):
            library.get_meeting(root, "2026-11-20_0900")
        with pytest.raises(library.MeetingUnreadable):
            library.read_transcript(root, "2026-11-20_0900")

    def test_list_still_marks_it_unreadable_without_raising(self, root):
        d = _meeting(root, "2026-11-20_0900", transcript=None, audio=False)
        (d / "transcript.json").write_text("{not json")
        (info,) = library.list_meetings(root)
        assert info.unreadable is True


class TestIndexTableStaysATable:
    def test_a_pipe_or_newline_in_a_name_cannot_break_a_row(self, root):
        _meeting(
            root,
            "2026-11-20_0900",
            transcript="# T\n\n**Language:** fr\n**Duration:** 01:00\n\n**A|B** [00:00]\n[00:00] bonjour.\n",
        )
        rows = [line for line in library.render_index(root).splitlines() if line.startswith("| ")]
        unescaped = [len(re.findall(r"(?<!\\)\|", row)) for row in rows]
        assert len(rows) == 2 and len(set(unescaped)) == 1
        assert "A\\|B" in rows[1]


class TestBusyLooksInTheSeparateAudioFolder:
    def test_a_recently_changed_audio_folder_keeps_an_old_untranscribed_meeting_busy(self, root, tmp_path):
        audio_root = tmp_path / "audio"
        _age_tree(_meeting(root, "2026-11-20_0900", transcript=None, audio=False), 5 * 3600)
        _age_tree(_meeting(audio_root, "2026-11-20_0900", transcript=None), 30 * 60)
        assert "no transcript yet" in library.trash_blockers(root, "2026-11-20_0900", audio_dir=audio_root)
        assert library.trash_blockers(root, "2026-11-20_0900", audio_dir=audio_root, force=True) is None


class TestErrorMessagesStayShort:
    def test_a_huge_bad_value_is_not_echoed_back_in_full(self):
        huge = "9" * 5000
        with pytest.raises(library.InvalidArgument) as timestamp_error:
            library.parse_timestamp(huge)
        with pytest.raises(library.InvalidArgument) as date_error:
            library.parse_since(huge)
        assert len(str(timestamp_error.value)) < 200
        assert len(str(date_error.value)) < 200
        assert "9999" in str(timestamp_error.value)


class TestWindowBoundsAreInclusive:
    def test_a_segment_exactly_at_the_end_is_included_and_the_next_one_is_not(self, root):
        _meeting(root, "2026-11-24_1502")
        text = library.read_transcript(root, "2026-11-24_1502", start="00:00", end="00:20")
        assert "[00:20] Il faut aussi vérifier le budget." in text
        assert "[01:05]" not in text

    def test_a_segment_exactly_at_the_start_is_included_and_the_previous_one_is_not(self, root):
        _meeting(root, "2026-11-24_1502")
        text = library.read_transcript(root, "2026-11-24_1502", start="00:12", end="01:05")
        assert "[00:12] Le déploiement est prévu pour décembre." in text
        assert "[00:00]" not in text

    def test_a_single_second_window_returns_that_second(self, root):
        _meeting(root, "2026-11-24_1502")
        text = library.read_transcript(root, "2026-11-24_1502", start="20", end="20")
        assert text.count("[00:20] Il faut aussi vérifier le budget.") == 1
        assert "[00:12]" not in text and "[01:05]" not in text


class TestSecondsAndMinutesStayBelowSixty:
    @pytest.mark.parametrize("raw", ["1:60", "00:60", "99:99", "1:60:00", "0:00:60", "1:05:60"])
    def test_a_field_of_sixty_or_more_after_the_first_is_refused(self, raw):
        with pytest.raises(library.InvalidArgument, match="below 60"):
            library.parse_timestamp(raw)

    @pytest.mark.parametrize(("raw", "expected"), [("1:59", 119.0), ("00:59", 59.0), ("1:59:59", 7199.0)])
    def test_sixty_minus_one_is_still_accepted(self, raw, expected):
        assert library.parse_timestamp(raw) == expected


_UNKNOWN_SPEAKER_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 01:00

**Owner** [00:00]
[00:00] Bonjour a tous.

**Unknown** [00:10]
[00:10] Une voix sans nom parle du budget.

**Alice** [00:30]
[00:30] Et moi je reponds sur le budget.
"""


class TestUnknownSpeakerHeader:
    def test_an_unknown_header_means_no_speaker_in_search_hits(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        speakers = {hit.timestamp: hit.speaker for hit in library.search_meetings(root, "budget")}
        assert speakers == {"00:10": None, "00:30": "Alice"}

    def test_unknown_is_not_listed_among_the_speakers(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        (info,) = library.list_meetings(root)
        assert info.speakers == ["Owner", "Alice"]

    def test_a_window_over_the_unnamed_voice_prints_the_header_back_as_unknown(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        text = library.read_transcript(root, "2026-11-24_1502", start="00:10", end="00:20")
        assert "**Unknown** [00:10]" in text


class TestUnattributedShare:
    def test_lines_under_an_unknown_header_are_counted_while_speakers_stays_names_only(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        (info,) = library.list_meetings(root)
        assert info.speakers == ["Owner", "Alice"]
        assert info.unattributed_segments == 1
        assert info.segment_count == 3
        assert info.to_dict()["unattributed_segments"] == 1

    def test_a_fully_attributed_meeting_has_none(self, root):
        _meeting(root, "2026-11-24_1502")
        (info,) = library.list_meetings(root)
        assert info.unattributed_segments == 0

    def test_a_transcript_without_any_speaker_header_is_entirely_unattributed(self, root):
        headerless = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 00:30\n\n[00:00] Premiere ligne.\n[00:10] Seconde ligne.\n"
        )
        _meeting(root, "2026-11-24_1502", transcript=headerless)
        (info,) = library.list_meetings(root)
        assert info.speakers == []
        assert info.unattributed_segments == info.segment_count == 2

    def test_a_meeting_with_no_transcript_has_none(self, root):
        _meeting(root, "2026-11-05_1424", transcript=None)
        (info,) = library.list_meetings(root)
        assert info.unattributed_segments == 0

    def test_get_meeting_reports_it_too(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        assert library.get_meeting(root, "2026-11-24_1502").unattributed_segments == 1

    def test_the_note_is_empty_when_everything_is_attributed_and_a_fraction_otherwise(self, root):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        attributed, partial = (library.get_meeting(root, i) for i in ("2026-11-20_0900", "2026-11-24_1502"))
        assert library.unattributed_note(attributed) == ""
        assert library.unattributed_note(partial) == "unattributed:1/3"

    def test_the_index_row_of_a_half_unlabelled_meeting_differs_from_an_owner_only_one(self, root):
        owner_only = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 01:00\n\n**Owner** [00:00]\n"
            "[00:00] Bonjour.\n[00:20] Re bonjour.\n"
        )
        half = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 01:00\n\n**Owner** [00:00]\n[00:00] Bonjour.\n"
            "\n**Unknown** [00:10]\n[00:10] Une voix.\n"
        )
        _meeting(root, "2026-11-20_0900", transcript=owner_only)
        _meeting(root, "2026-11-24_1502", transcript=half)
        rows = {
            line.split("|")[1].strip(): line
            for line in library.render_index(root).splitlines()
            if line.startswith("| 2026")
        }
        assert "unattributed" not in rows["2026-11-20_0900"]
        assert "Owner, unattributed:1/2" in rows["2026-11-24_1502"]

    def test_the_index_explains_the_marker(self, root):
        _meeting(root, "2026-11-24_1502", transcript=_UNKNOWN_SPEAKER_TRANSCRIPT)
        assert "unattributed:N/M" in library.render_index(root)


class TestAMeetingIdMayBeAPathInsideTheLibrary:
    @pytest.mark.parametrize("suffix", ["/", "//"])
    def test_a_trailing_slash_from_tab_completion_is_ignored(self, root, suffix):
        _meeting(root, "2026-11-24_1502")
        assert library.resolve_meeting(root, f"2026-11-24_1502{suffix}") == root / "2026-11-24_1502"

    def test_a_prefix_with_a_trailing_slash_resolves_like_the_prefix(self, root):
        _meeting(root, "2026-11-24_1502_budget")
        assert library.resolve_meeting(root, "2026-11-24/") == root / "2026-11-24_1502_budget"

    def test_latest_with_a_trailing_slash_is_still_latest(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.resolve_meeting(root, "latest/") == root / "2026-11-24_1502"

    def test_an_absolute_path_to_a_meeting_folder_resolves(self, root):
        _meeting(root, "2026-11-24_1502")
        assert library.resolve_meeting(root, str(root / "2026-11-24_1502")) == root / "2026-11-24_1502"
        assert library.resolve_meeting(root, f"{root / '2026-11-24_1502'}/") == root / "2026-11-24_1502"

    def test_a_tilde_path_resolves_against_the_home_directory(self, root, tmp_path, monkeypatch):
        home = tmp_path / "somebody"
        library_inside_home = home / "clew"
        library_inside_home.mkdir(parents=True)
        _meeting(library_inside_home, "2026-11-24_1502")
        monkeypatch.setenv("HOME", str(home))
        assert (
            library.resolve_meeting(library_inside_home, "~/clew/2026-11-24_1502")
            == library_inside_home / "2026-11-24_1502"
        )

    def test_a_path_through_a_symlinked_library_root_still_resolves(self, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        alias = tmp_path / "alias"
        alias.symlink_to(root)
        assert library.resolve_meeting(root, str(alias / "2026-11-24_1502")) == root / "2026-11-24_1502"

    def test_a_relative_path_from_the_directory_above_or_inside_the_library_resolves(self, root, monkeypatch):
        _meeting(root, "2026-11-24_1502")
        monkeypatch.chdir(root.parent)
        assert library.resolve_meeting(root, f"{root.name}/2026-11-24_1502/") == root / "2026-11-24_1502"
        monkeypatch.chdir(root)
        assert library.resolve_meeting(root, "./2026-11-24_1502") == root / "2026-11-24_1502"

    def test_a_relative_path_that_lands_outside_the_library_is_refused(self, root, tmp_path, monkeypatch):
        _meeting(root, "2026-11-24_1502")
        elsewhere = tmp_path / "elsewhere"
        (elsewhere / "2026-11-24_1502").mkdir(parents=True)
        monkeypatch.chdir(elsewhere)
        for attempt in ("./2026-11-24_1502", "./2026-11-24_1502/", f"../{root.name}/../elsewhere/2026-11-24_1502"):
            with pytest.raises(library.MeetingNotFound):
                library.resolve_meeting(root, attempt)

    def test_a_path_to_a_folder_outside_the_library_is_refused(self, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        outside = tmp_path / "elsewhere" / "2026-11-24_1502"
        outside.mkdir(parents=True)
        (outside / "transcript.md").write_text("[00:00] secret.\n")
        for attempt in (str(outside), f"{outside}/"):
            with pytest.raises(library.MeetingNotFound):
                library.resolve_meeting(root, attempt)

    @pytest.mark.parametrize(
        "template",
        [
            "{root}/2026-11-24_1502/..",
            "{root}/2026-11-24_1502/../..",
            "{root}/../2026-11-24_1502",
            "{root}/2026-11-24_1502/sub",
            "~/2026-11-24_1502",
            "~nobody-at-all/2026-11-24_1502",
            "/",
            "//",
            "~",
        ],
    )
    def test_dot_dot_and_nested_paths_never_leave_the_library(self, root, tmp_path, monkeypatch, template):
        monkeypatch.setenv("HOME", str(tmp_path / "nowhere"))
        _meeting(root, "2026-11-24_1502")
        (tmp_path / "2026-11-24_1502").mkdir()
        with pytest.raises(library.MeetingNotFound):
            library.resolve_meeting(root, template.format(root=root))

    def test_a_symlinked_meeting_folder_is_still_refused_when_named_by_path(self, root, tmp_path):
        outside = tmp_path / "elsewhere"
        outside.mkdir()
        (root / "2026-11-20_0900").symlink_to(outside)
        with pytest.raises(library.MeetingNotFound):
            library.resolve_meeting(root, str(root / "2026-11-20_0900"))

    def test_latest_with_a_trailing_slash_is_refused_for_trashing_just_like_latest(self, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        for spelling in ("latest", "latest/", " latest/ "):
            with pytest.raises(library.InvalidArgument, match="latest"):
                library.trash_meeting(root, spelling, trash_dir=tmp_path / "trash")
        assert (root / "2026-11-24_1502").is_dir()

    def test_a_path_names_the_meeting_for_trashing_too(self, root, tmp_path):
        _meeting(root, "2026-11-24_1502")
        trash = tmp_path / "trash"
        trash.mkdir()
        _age_tree(root / "2026-11-24_1502", 3 * 3600)
        library.trash_meeting(root, f"{root / '2026-11-24_1502'}/", trash_dir=trash)
        assert (trash / "2026-11-24_1502").is_dir() and not (root / "2026-11-24_1502").exists()


class TestASymlinkedTranscriptCannotReadOutsideItsMeeting:
    def _outside_secret(self, tmp_path: Path) -> Path:
        secret = tmp_path / "elsewhere" / "private.md"
        secret.parent.mkdir()
        secret.write_text("**Owner** [00:00]\n[00:00] SENTINELLEINTERDITE budget.\n")
        return secret

    def test_a_transcript_symlinked_outside_is_treated_as_absent_everywhere(self, root, tmp_path):
        secret = self._outside_secret(tmp_path)
        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (directory / "transcript.md").symlink_to(secret)
        (info,) = library.list_meetings(root)
        assert info.has_transcript is False and info.excerpt == "" and info.word_count == 0
        assert library.search_meetings(root, "sentinelleinterdite") == []
        assert "SENTINELLEINTERDITE" not in library.render_index(root)
        with pytest.raises(library.MeetingNotFound, match="no transcript"):
            library.read_transcript(root, "2026-11-24_1502")
        with pytest.raises(library.MeetingNotFound):
            library.resolve_meeting(root, "latest")

    def test_a_json_transcript_symlinked_outside_is_treated_as_absent_too(self, root, tmp_path):
        secret = tmp_path / "elsewhere.json"
        secret.write_text('{"segments": [{"text": "SENTINELLEINTERDITE", "start": 0, "end": 1}]}')
        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (directory / "transcript.json").symlink_to(secret)
        with pytest.raises(library.MeetingNotFound, match="no transcript"):
            library.read_transcript(root, "2026-11-24_1502")
        assert library.search_meetings(root, "sentinelleinterdite") == []

    def test_a_real_transcript_beside_an_escaping_symlink_is_still_served(self, root, tmp_path):
        secret = self._outside_secret(tmp_path)
        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (directory / "transcript.md").symlink_to(secret)
        (directory / "transcript.json").write_text(
            '{"language": "fr", "duration": 5, "segments": [{"text": "Bonjour.", "start": 0, "end": 1}]}'
        )
        text = library.read_transcript(root, "2026-11-24_1502")
        assert "Bonjour." in text and "SENTINELLEINTERDITE" not in text

    def test_a_symlink_to_another_file_in_the_same_meeting_folder_still_works(self, root):
        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (directory / "transcript.v2.md").write_text("[00:00] Bonjour.\n")
        (directory / "transcript.md").symlink_to("transcript.v2.md")
        assert library.read_transcript(root, "2026-11-24_1502") == "[00:00] Bonjour.\n"


class TestAnInvertedWindowIsAClearError:
    def test_start_after_end_is_an_invalid_argument_naming_both_bounds(self, root):
        _meeting(root, "2026-11-24_1502")
        with pytest.raises(library.InvalidArgument, match=r"start 01:00 is after end 00:20"):
            library.read_transcript(root, "2026-11-24_1502", start="01:00", end="00:20")

    def test_a_one_sided_window_is_never_inverted(self, root):
        _meeting(root, "2026-11-24_1502")
        assert "[01:05]" in library.read_transcript(root, "2026-11-24_1502", start="01:00")
        assert "[00:00]" in library.read_transcript(root, "2026-11-24_1502", end="00:05")

    def test_the_bounds_are_compared_as_times_not_as_text(self, root):
        _meeting(root, "2026-11-24_1502")
        assert "[01:05]" in library.read_transcript(root, "2026-11-24_1502", start="9", end="1:05")
        with pytest.raises(library.InvalidArgument):
            library.read_transcript(root, "2026-11-24_1502", start="1:05", end="9")


def _llm_sidecar(directory: Path, **overrides) -> None:
    payload = {"version": 1, "source": "llm", "participants": [{"name": "Alice", "confidence": 90}]}
    (directory / "speaker_labels.json").write_text(json.dumps({**payload, **overrides}))


class TestNamesAttributedByLlm:
    def test_a_legacy_llm_sidecar_flags_the_meeting(self, root):
        _llm_sidecar(_meeting(root, "2026-11-24_1502"))

        (m,) = library.list_meetings(root)

        assert m.names_attributed_by_llm is True

    def test_a_meeting_without_a_sidecar_is_not_flagged(self, root):
        _meeting(root, "2026-11-24_1502")

        (m,) = library.list_meetings(root)

        assert m.names_attributed_by_llm is False

    @pytest.mark.parametrize("content", ["not json", "[]", '{"source": "human"}', '{"participants": []}', ""])
    def test_a_sidecar_that_does_not_say_llm_is_not_flagged(self, root, content):
        (_meeting(root, "2026-11-24_1502") / "speaker_labels.json").write_text(content)

        (m,) = library.list_meetings(root)

        assert m.names_attributed_by_llm is False

    def test_the_record_carries_the_flag_and_no_guessed_participant_list(self, root):
        _llm_sidecar(_meeting(root, "2026-11-24_1502"))

        (m,) = library.list_meetings(root)

        record = m.to_dict()
        assert record["names_attributed_by_llm"] is True
        assert "guessed_participants" not in record

    def test_the_index_marks_the_flagged_meeting_and_only_that_one(self, root):
        _llm_sidecar(_meeting(root, "2026-11-24_1502"))
        _meeting(root, "2026-11-20_0900")

        rows = {
            line.split("|")[1].strip(): line
            for line in library.render_index(root).splitlines()
            if line.startswith("| 2026")
        }

        assert "names by LLM" in rows["2026-11-24_1502"]
        assert "names by LLM" not in rows["2026-11-20_0900"]

    def test_the_index_has_no_guessed_participants_column(self, root):
        _llm_sidecar(_meeting(root, "2026-11-24_1502"))

        index = library.render_index(root)

        assert "Guessed" not in index
