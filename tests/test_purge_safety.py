from __future__ import annotations

import os
import time
from unittest import mock

import pytest
from click.testing import CliRunner

from clew.cli import cli
from clew.config import Config
from clew.pipeline import _find_audio, run_purge, run_resume

TEMP_SYSTEM = "recording.wav.sys.tmp.wav"
TEMP_MIC = "recording.wav.mic.tmp.wav"


def _config(base, audio_dir=None) -> Config:
    config = Config()
    config.output.dir = str(base)
    if audio_dir is not None:
        config.output.audio_dir = str(audio_dir)
    return config


def _age(path, days):
    past = time.time() - days * 86400
    os.utime(path, (past, past))


def _transcribed_meeting(base, name="2026-01-01_1200"):
    meeting = base / name
    meeting.mkdir()
    (meeting / "recording.wav").write_bytes(b"audio")
    (meeting / "system.wav").write_bytes(b"system")
    (meeting / "mic.wav").write_bytes(b"mic")
    (meeting / "transcript.md").write_text("# Transcript\n")
    return meeting


def _untranscribed_meeting(base, name="2026-01-02_1200"):
    meeting = base / name
    meeting.mkdir()
    (meeting / "recording.wav").write_bytes(b"audio")
    (meeting / "system.wav").write_bytes(b"system")
    (meeting / "mic.wav").write_bytes(b"mic")
    return meeting


def _recording_in_progress(base, name="2026-01-03_1200"):
    meeting = base / name
    meeting.mkdir()
    (meeting / TEMP_SYSTEM).write_bytes(b"half a system track")
    (meeting / TEMP_MIC).write_bytes(b"half a mic track")
    return meeting


class TestFindAudioIgnoresTemporaryTracks:
    def test_a_folder_holding_only_temporary_tracks_has_no_audio(self, tmp_path):
        (tmp_path / TEMP_SYSTEM).write_bytes(b"x")
        (tmp_path / TEMP_MIC).write_bytes(b"x")

        assert _find_audio(tmp_path) is None

    def test_a_finished_file_wins_over_a_temporary_one(self, tmp_path):
        (tmp_path / TEMP_SYSTEM).write_bytes(b"x")
        (tmp_path / "meeting.mp3").write_bytes(b"x")

        assert _find_audio(tmp_path) == tmp_path / "meeting.mp3"

    def test_an_ordinary_wav_is_still_found(self, tmp_path):
        (tmp_path / "interview.wav").write_bytes(b"x")

        assert _find_audio(tmp_path) == tmp_path / "interview.wav"


class TestResumeNeverTranscribesATemporaryTrack:
    def test_resume_on_a_recording_in_progress_reports_no_audio(self, tmp_path):
        meeting = _recording_in_progress(tmp_path)

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize") as transcribe,
            pytest.raises(SystemExit),
        ):
            run_resume(_config(tmp_path), str(meeting))

        transcribe.assert_not_called()


class TestPurgeNeverTouchesARecordingInProgress:
    def test_all_keeps_both_temporary_tracks(self, tmp_path):
        meeting = _recording_in_progress(tmp_path)

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        assert sorted(p.name for p in meeting.iterdir()) == sorted([TEMP_SYSTEM, TEMP_MIC])

    def test_older_than_keeps_aged_temporary_tracks(self, tmp_path):
        meeting = _recording_in_progress(tmp_path)
        for track in meeting.iterdir():
            _age(track, 90)

        run_purge(_config(tmp_path), older_than_days=30, purge_all=False, dry_run=False)

        assert sorted(p.name for p in meeting.iterdir()) == sorted([TEMP_SYSTEM, TEMP_MIC])

    def test_a_transcribed_folder_that_also_holds_a_temporary_track_is_left_whole(self, tmp_path):
        meeting = _transcribed_meeting(tmp_path)
        (meeting / TEMP_SYSTEM).write_bytes(b"half")

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        assert (meeting / "recording.wav").exists()
        assert (meeting / "system.wav").exists()
        assert (meeting / TEMP_SYSTEM).exists()

    def test_a_temporary_track_in_the_separate_audio_dir_protects_the_meeting(self, tmp_path):
        notes = tmp_path / "notes"
        audio = tmp_path / "audio"
        notes.mkdir()
        audio.mkdir()
        meeting = notes / "2026-01-01_1200"
        meeting.mkdir()
        (meeting / "transcript.md").write_text("# Transcript\n")
        audio_meeting = audio / "2026-01-01_1200"
        audio_meeting.mkdir()
        (audio_meeting / "recording.wav").write_bytes(b"audio")
        (audio_meeting / TEMP_MIC).write_bytes(b"half")

        run_purge(_config(notes, audio), older_than_days=None, purge_all=True, dry_run=False)

        assert (audio_meeting / "recording.wav").exists()
        assert (audio_meeting / TEMP_MIC).exists()


class TestPurgeReachesAudioKeptInASeparateDirectory:
    def test_a_transcribed_meeting_loses_its_audio_from_the_separate_dir(self, tmp_path):
        notes = tmp_path / "notes"
        audio = tmp_path / "audio"
        notes.mkdir()
        audio.mkdir()
        meeting = notes / "2026-01-01_1200"
        meeting.mkdir()
        (meeting / "transcript.md").write_text("# Transcript\n")
        audio_meeting = audio / "2026-01-01_1200"
        audio_meeting.mkdir()
        (audio_meeting / "recording.wav").write_bytes(b"audio")
        (audio_meeting / "system.wav").write_bytes(b"system")

        run_purge(_config(notes, audio), older_than_days=None, purge_all=True, dry_run=False)

        assert not (audio_meeting / "recording.wav").exists()
        assert not (audio_meeting / "system.wav").exists()
        assert (meeting / "transcript.md").exists()


class TestPurgeKeepsTheOnlyCopyOfAnUntranscribedMeeting:
    def test_all_keeps_the_audio_of_a_meeting_without_a_transcript(self, tmp_path):
        meeting = _untranscribed_meeting(tmp_path)

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        assert (meeting / "recording.wav").exists()
        assert (meeting / "system.wav").exists()
        assert (meeting / "mic.wav").exists()

    def test_older_than_keeps_the_audio_of_an_aged_meeting_without_a_transcript(self, tmp_path):
        meeting = _untranscribed_meeting(tmp_path)
        for track in meeting.iterdir():
            _age(track, 90)

        run_purge(_config(tmp_path), older_than_days=30, purge_all=False, dry_run=False)

        assert (meeting / "recording.wav").exists()

    def test_older_than_does_not_mention_an_untranscribed_meeting_that_age_would_not_have_purged(
        self, tmp_path, capsys
    ):
        _untranscribed_meeting(tmp_path)

        run_purge(_config(tmp_path), older_than_days=30, purge_all=False, dry_run=False)

        assert "2026-01-02_1200" not in capsys.readouterr().out

    def test_a_transcribed_meeting_is_still_purged_next_to_an_untranscribed_one(self, tmp_path):
        done = _transcribed_meeting(tmp_path)
        pending = _untranscribed_meeting(tmp_path)

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        assert not (done / "recording.wav").exists()
        assert not (done / "system.wav").exists()
        assert not (done / "mic.wav").exists()
        assert (done / "transcript.md").exists()
        assert (pending / "recording.wav").exists()

    def test_a_json_transcript_counts_as_transcribed(self, tmp_path):
        meeting = _untranscribed_meeting(tmp_path)
        (meeting / "transcript.json").write_text('{"segments": []}')

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        assert not (meeting / "recording.wav").exists()

    def test_the_output_names_what_was_kept_and_how_to_override(self, tmp_path, capsys):
        _untranscribed_meeting(tmp_path)

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=False)

        output = capsys.readouterr().out
        assert "2026-01-02_1200" in output
        assert "--include-untranscribed" in output

    def test_include_untranscribed_purges_it_on_request(self, tmp_path):
        meeting = _untranscribed_meeting(tmp_path)
        for track in meeting.iterdir():
            _age(track, 1)

        run_purge(
            _config(tmp_path),
            older_than_days=None,
            purge_all=True,
            dry_run=False,
            include_untranscribed=True,
        )

        assert not (meeting / "recording.wav").exists()
        assert not (meeting / "system.wav").exists()
        assert not (meeting / "mic.wav").exists()

    def test_include_untranscribed_keeps_audio_written_a_moment_ago(self, tmp_path):
        meeting = _untranscribed_meeting(tmp_path)

        run_purge(
            _config(tmp_path),
            older_than_days=None,
            purge_all=True,
            dry_run=False,
            include_untranscribed=True,
        )

        assert (meeting / "recording.wav").exists()

    def test_include_untranscribed_still_never_touches_a_recording_in_progress(self, tmp_path):
        meeting = _recording_in_progress(tmp_path)

        run_purge(
            _config(tmp_path),
            older_than_days=None,
            purge_all=True,
            dry_run=False,
            include_untranscribed=True,
        )

        assert (meeting / TEMP_SYSTEM).exists()
        assert (meeting / TEMP_MIC).exists()

    def test_dry_run_does_not_list_a_kept_meeting_as_removable(self, tmp_path, capsys):
        _untranscribed_meeting(tmp_path)
        _recording_in_progress(tmp_path)

        run_purge(_config(tmp_path), older_than_days=None, purge_all=True, dry_run=True)

        output = capsys.readouterr().out
        assert "Would remove" not in output
        assert "No retained audio is eligible" in output


class TestPurgeCommandForwardsTheOverride:
    def test_include_untranscribed_reaches_run_purge(self):
        with (
            mock.patch("clew.cli.Config.load", return_value=Config()),
            mock.patch("clew.pipeline.run_purge") as purge,
        ):
            result = CliRunner().invoke(cli, ["purge", "--all", "--include-untranscribed"])

        assert result.exit_code == 0, result.output
        assert purge.call_args.kwargs["include_untranscribed"] is True

    def test_it_is_off_by_default(self):
        with (
            mock.patch("clew.cli.Config.load", return_value=Config()),
            mock.patch("clew.pipeline.run_purge") as purge,
        ):
            result = CliRunner().invoke(cli, ["purge", "--all"])

        assert result.exit_code == 0, result.output
        assert purge.call_args.kwargs["include_untranscribed"] is False
