from __future__ import annotations

import json
from pathlib import Path
from unittest import mock

import pytest
from click.testing import CliRunner

from clew.cli import cli
from clew.config import Config
from clew.pipeline import run_name_voice
from clew.speakers.base import VoiceprintDB
from clew.speakers.persisted import SPEAKER_EMBEDDINGS_FILENAME

MARKDOWN = """# Transcript

**Language:** fr
**Duration:** 01:00


**Owner** [00:00]
[00:00] bonjour tout le monde

**Voix 1** [00:05]
[00:05] bonjour a toi

**Voix 2** [00:10]
[00:10] on commence

**Voix 1** [00:20]
[00:20] oui je partage mon ecran
[00:25] voila
"""


def _identity(label: str, status: str = "unknown") -> dict:
    return {"label": label, "status": status, "name": None, "score": None, "candidate": None}


def _meeting(tmp_path: Path, *, fmt: str = "markdown") -> Path:
    meeting = tmp_path / "meeting"
    meeting.mkdir()
    if fmt == "markdown":
        (meeting / "transcript.md").write_text(MARKDOWN)
    else:
        segments = [
            {
                "text": "a",
                "start": 0.0,
                "end": 1.0,
                "speaker": "Owner",
                "words": [{"text": "a", "start": 0.0, "end": 1.0, "speaker": "Owner", "score": 0.9}],
            },
            {
                "text": "b",
                "start": 5.0,
                "end": 6.0,
                "speaker": "Voix 1",
                "words": [{"text": "b", "start": 5.0, "end": 6.0, "speaker": "Voix 1", "score": 0.9}],
            },
            {
                "text": "c",
                "start": 10.0,
                "end": 11.0,
                "speaker": "Voix 2",
                "words": [{"text": "c", "start": 10.0, "end": 11.0, "speaker": "Voix 2", "score": 0.9}],
            },
        ]
        (meeting / "transcript.json").write_text(json.dumps({"segments": segments, "language": "fr", "duration": 60}))
    (meeting / SPEAKER_EMBEDDINGS_FILENAME).write_text(
        json.dumps(
            {
                "version": 2,
                "clusters": {"SPEAKER_00": [0.1, 0.2, 0.3], "SPEAKER_01": [0.9, 0.8, 0.7]},
                "assignments": {},
                "identities": {"SPEAKER_00": _identity("Voix 1"), "SPEAKER_01": _identity("Voix 2")},
            }
        )
    )
    return meeting


def _name(tmp_path: Path, meeting: Path, label: str, name: str) -> VoiceprintDB:
    db_path = tmp_path / "voiceprints.json"
    config = Config()
    config.diarization.hf_token = ""
    with mock.patch("clew.speakers.base.VOICEPRINT_DB_PATH", db_path):
        run_name_voice(config, str(meeting), label, name)
    return VoiceprintDB.load(db_path)


class TestNamingAMarkdownTranscript:
    def test_only_the_named_labels_headers_change(self, tmp_path):
        meeting = _meeting(tmp_path)

        _name(tmp_path, meeting, "Voix 1", "Alice")

        after = (meeting / "transcript.md").read_text()
        assert after == MARKDOWN.replace("**Voix 1**", "**Alice**")
        assert "**Voix 2** [00:10]" in after
        assert "**Owner** [00:00]" in after

    def test_the_voice_is_enrolled_from_the_persisted_vector_of_that_label(self, tmp_path):
        meeting = _meeting(tmp_path)

        db = _name(tmp_path, meeting, "Voix 2", "Bob")

        assert [(vp.name, vp.embeddings) for vp in db.voiceprints] == [("Bob", [[0.9, 0.8, 0.7]])]

    def test_the_identity_file_records_the_new_name_and_leaves_other_voices_alone(self, tmp_path):
        meeting = _meeting(tmp_path)

        _name(tmp_path, meeting, "Voix 1", "Alice")

        data = json.loads((meeting / SPEAKER_EMBEDDINGS_FILENAME).read_text())
        assert data["identities"]["SPEAKER_00"]["label"] == "Alice"
        assert data["identities"]["SPEAKER_00"]["status"] == "enrolled"
        assert data["identities"]["SPEAKER_00"]["name"] == "Alice"
        assert data["identities"]["SPEAKER_01"] == _identity("Voix 2")
        assert data["clusters"] == {"SPEAKER_00": [0.1, 0.2, 0.3], "SPEAKER_01": [0.9, 0.8, 0.7]}
        assert data["assignments"] == {"SPEAKER_00": "Alice"}

    def test_no_temporary_file_is_left_behind(self, tmp_path):
        meeting = _meeting(tmp_path)

        _name(tmp_path, meeting, "Voix 1", "Alice")

        assert sorted(p.name for p in meeting.iterdir()) == [SPEAKER_EMBEDDINGS_FILENAME, "transcript.md"]

    def test_the_name_is_cleaned_of_stray_whitespace(self, tmp_path):
        meeting = _meeting(tmp_path)

        db = _name(tmp_path, meeting, "Voix 1", "  Alice   Durand ")

        assert db.voiceprints[0].name == "Alice Durand"
        assert "**Alice Durand** [00:05]" in (meeting / "transcript.md").read_text()


class TestNamingAJsonTranscript:
    def test_segments_and_words_of_that_label_are_renamed(self, tmp_path):
        meeting = _meeting(tmp_path, fmt="json")

        _name(tmp_path, meeting, "Voix 1", "Alice")

        data = json.loads((meeting / "transcript.json").read_text())
        assert [s["speaker"] for s in data["segments"]] == ["Owner", "Alice", "Voix 2"]
        assert data["segments"][1]["words"][0]["speaker"] == "Alice"
        assert data["language"] == "fr"

    def test_the_words_of_other_voices_are_left_alone(self, tmp_path):
        meeting = _meeting(tmp_path, fmt="json")

        _name(tmp_path, meeting, "Voix 1", "Alice")

        data = json.loads((meeting / "transcript.json").read_text())
        assert [s["words"][0]["speaker"] for s in data["segments"]] == ["Owner", "Alice", "Voix 2"]


class TestNamingIsRefusedWhenItWouldBeWrong:
    @pytest.mark.parametrize("name", ["Owner", "Moi", "Inconnu", "Voix 2", "   ", ""])
    def test_a_reserved_or_empty_name_changes_nothing(self, tmp_path, name):
        meeting = _meeting(tmp_path)
        before = {p.name: p.read_text() for p in meeting.iterdir()}

        with pytest.raises(SystemExit):
            _name(tmp_path, meeting, "Voix 1", name)

        assert {p.name: p.read_text() for p in meeting.iterdir()} == before
        assert not (tmp_path / "voiceprints.json").exists()

    @pytest.mark.parametrize("label", ["Owner", "Unknown", "Alice", "Voix 9"])
    def test_a_label_that_is_not_an_unnamed_voice_of_this_meeting_changes_nothing(self, tmp_path, capsys, label):
        meeting = _meeting(tmp_path)
        before = {p.name: p.read_text() for p in meeting.iterdir()}

        with pytest.raises(SystemExit):
            _name(tmp_path, meeting, label, "Carol")

        assert {p.name: p.read_text() for p in meeting.iterdir()} == before
        assert not (tmp_path / "voiceprints.json").exists()
        assert "not an unnamed voice" in capsys.readouterr().err, "refused for the right reason, not by a later failure"

    def test_a_voice_without_a_stored_vector_and_no_way_to_embed_it_changes_nothing(self, tmp_path, capsys):
        meeting = _meeting(tmp_path)
        (meeting / SPEAKER_EMBEDDINGS_FILENAME).unlink()
        before = {p.name: p.read_text() for p in meeting.iterdir()}

        with pytest.raises(SystemExit):
            _name(tmp_path, meeting, "Voix 1", "Alice")

        assert {p.name: p.read_text() for p in meeting.iterdir()} == before
        assert "token" in capsys.readouterr().err.lower()

    def test_a_missing_directory_is_a_clean_error(self, tmp_path):
        with pytest.raises(SystemExit):
            _name(tmp_path, tmp_path / "nope", "Voix 1", "Alice")


class TestNameVoiceCommand:
    def test_the_command_reaches_run_name_voice_with_its_three_arguments(self, tmp_path):
        meeting = _meeting(tmp_path)
        db_path = tmp_path / "voiceprints.json"

        with (
            mock.patch("clew.speakers.base.VOICEPRINT_DB_PATH", db_path),
            mock.patch("clew.cli.Config.load", return_value=Config()),
        ):
            result = CliRunner().invoke(cli, ["name-voice", str(meeting), "--label", "Voix 1", "--name", "Alice"])

        assert result.exit_code == 0, result.output
        assert "**Alice** [00:05]" in (meeting / "transcript.md").read_text()
        assert VoiceprintDB.load(db_path).voiceprints[0].name == "Alice"


class TestTheRewriteIsAtomicAndMinimal:
    def test_a_failure_while_replacing_leaves_the_transcript_as_it_was_and_no_temporary_file(self, tmp_path):
        from clew.speakers.voice_naming import rename_label_in_transcript

        meeting = _meeting(tmp_path)
        transcript = meeting / "transcript.md"
        before = transcript.read_text()

        with (
            mock.patch("clew.speakers.voice_naming.os.replace", side_effect=OSError("disk full")),
            pytest.raises(OSError),
        ):
            rename_label_in_transcript(transcript, "Voix 1", "Alice")

        assert transcript.read_text() == before
        assert sorted(p.name for p in meeting.iterdir()) == [SPEAKER_EMBEDDINGS_FILENAME, "transcript.md"]

    def test_a_label_with_no_header_does_not_touch_the_file_at_all(self, tmp_path):
        import os

        from clew.speakers.voice_naming import rename_label_in_transcript

        transcript = _meeting(tmp_path) / "transcript.md"
        os.utime(transcript, (1_000_000_000, 1_000_000_000))

        renamed = rename_label_in_transcript(transcript, "Voix 9", "Alice")

        assert renamed == 0
        assert transcript.stat().st_mtime == 1_000_000_000

    def test_a_label_is_matched_literally_not_as_a_pattern(self):
        from clew.speakers.voice_naming import rename_label_in_markdown

        text = "**A.B** [00:01]\n[00:01] one\n\n**AxB** [00:02]\n[00:02] two\n"

        rewritten, count = rename_label_in_markdown(text, "A.B", "Alice")

        assert count == 1
        assert "**Alice** [00:01]" in rewritten
        assert "**AxB** [00:02]" in rewritten
