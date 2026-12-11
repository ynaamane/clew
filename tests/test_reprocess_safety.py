from __future__ import annotations

import os
import subprocess
import sys
import textwrap
from pathlib import Path
from unittest import mock

import pytest

import clew
from clew.config import Config
from clew.pipeline import run_reprocess, run_resume

OLD_FILES = {
    "transcript.md": "# Transcript\n\nOld transcript.\n",
    "summary.md": "# Meeting Summary\n\nOld summary.\n",
    "speaker_embeddings.json": '{"version": 2, "clusters": {"SPEAKER_00": [0.1]}, "assignments": {}}',
    "anchors.json": '{"anchors": []}',
    "mic_bleed.json": '{"version": 1, "count": 0, "lines": []}',
    "transcription_engine.json": '{"engine": "old engine", "fallback_used": false}',
}
STASH = ".before-reprocess"


def _meeting(tmp_path: Path, name: str = "2026-01-01_1200") -> Path:
    meeting = tmp_path / name
    meeting.mkdir()
    (meeting / "recording.wav").write_bytes(b"audio")
    for filename, content in OLD_FILES.items():
        (meeting / filename).write_text(content)
    return meeting


def _config(tmp_path: Path) -> Config:
    config = Config()
    config.output.dir = str(tmp_path)
    return config


def _snapshot(meeting: Path) -> dict[str, bytes]:
    return {p.name: p.read_bytes() for p in meeting.iterdir() if p.is_file()}


def _engine_that_fails_after_writing_new_files(error):
    def engine(config, audio, out_dir):
        (out_dir / "transcript.md").write_text("# Transcript\n\nHalf-written new transcript.\n")
        (out_dir / "speaker_embeddings.json").write_text("new embeddings")
        (out_dir / "mic_bleed.json").write_text("new bleed")
        raise error

    return engine


class TestAFailingEngineLeavesTheMeetingAsItWas:
    @pytest.mark.parametrize(
        "error",
        [
            RuntimeError("Qwen MLX worker failed"),
            SystemExit(1),
            KeyboardInterrupt(),
        ],
        ids=["exception", "system-exit", "interrupt"],
    )
    def test_every_previous_output_comes_back_byte_identical(self, tmp_path, error):
        meeting = _meeting(tmp_path)
        before = _snapshot(meeting)

        with (
            mock.patch(
                "clew.pipeline._do_transcribe_and_summarize",
                side_effect=_engine_that_fails_after_writing_new_files(error),
            ),
            pytest.raises(type(error)),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert _snapshot(meeting) == before
        assert not (meeting / STASH).exists()

    def test_an_engine_that_fails_before_writing_anything_loses_nothing(self, tmp_path):
        meeting = _meeting(tmp_path)
        before = _snapshot(meeting)

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=RuntimeError("no venv")),
            pytest.raises(RuntimeError),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert _snapshot(meeting) == before

    def test_the_audio_is_never_moved_or_deleted(self, tmp_path):
        meeting = _meeting(tmp_path)

        def engine(config, audio, out_dir):
            assert audio.read_bytes() == b"audio"
            raise RuntimeError("boom")

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine), pytest.raises(RuntimeError):
            run_reprocess(_config(tmp_path), str(meeting))

        assert (meeting / "recording.wav").read_bytes() == b"audio"

    def test_the_old_outputs_are_out_of_the_way_while_the_engine_runs(self, tmp_path):
        meeting = _meeting(tmp_path)
        seen = {}

        def engine(config, audio, out_dir):
            seen["transcript"] = (out_dir / "transcript.md").exists()
            seen["summary"] = (out_dir / "summary.md").exists()
            seen["embeddings"] = (out_dir / "speaker_embeddings.json").exists()
            return out_dir

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
            run_reprocess(_config(tmp_path), str(meeting))

        assert seen == {"transcript": False, "summary": False, "embeddings": False}

    def test_a_failure_in_a_separate_audio_dir_layout_restores_the_text_folder(self, tmp_path):
        notes = tmp_path / "notes"
        audio = tmp_path / "audio"
        meeting = notes / "2026-01-01_1200"
        meeting.mkdir(parents=True)
        (meeting / "transcript.md").write_text(OLD_FILES["transcript.md"])
        (audio / "2026-01-01_1200").mkdir(parents=True)
        (audio / "2026-01-01_1200" / "recording.wav").write_bytes(b"audio")
        config = Config()
        config.output.dir = str(notes)
        config.output.audio_dir = str(audio)

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=RuntimeError("boom")),
            pytest.raises(RuntimeError),
        ):
            run_reprocess(config, str(meeting))

        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]


class TestWhatTheFailedRunWroteItself:
    def test_a_sidecar_the_old_state_never_had_is_removed_again(self, tmp_path):
        meeting = _meeting(tmp_path)
        (meeting / "mic_bleed.json").unlink()

        def engine(config, audio, out_dir):
            (out_dir / "mic_bleed.json").write_text("new bleed")
            raise RuntimeError("boom")

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine), pytest.raises(RuntimeError):
            run_reprocess(_config(tmp_path), str(meeting))

        assert not (meeting / "mic_bleed.json").exists()
        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]

    def test_with_nothing_to_protect_a_transcript_written_before_a_late_failure_is_kept(self, tmp_path):
        meeting = tmp_path / "2026-01-01_1200"
        meeting.mkdir()
        (meeting / "recording.wav").write_bytes(b"audio")

        def engine(config, audio, out_dir):
            (out_dir / "transcript.md").write_text("# Transcript\n\nFresh.\n")
            raise KeyboardInterrupt()

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine),
            pytest.raises(KeyboardInterrupt),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == "# Transcript\n\nFresh.\n"
        assert not (meeting / STASH).exists()


class TestASuccessfulReprocessReplacesEverything:
    def test_old_files_the_new_run_did_not_rewrite_do_not_survive(self, tmp_path):
        meeting = _meeting(tmp_path)

        def engine(config, audio, out_dir):
            (out_dir / "transcript.md").write_text("# Transcript\n\nNew.\n")
            return out_dir

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
            run_reprocess(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == "# Transcript\n\nNew.\n"
        for stale in ("summary.md", "speaker_embeddings.json", "anchors.json", "mic_bleed.json"):
            assert not (meeting / stale).exists(), stale
        assert not (meeting / STASH).exists()

    def test_an_old_transcript_in_another_format_does_not_survive(self, tmp_path):
        meeting = tmp_path / "2026-01-01_1200"
        meeting.mkdir()
        (meeting / "recording.wav").write_bytes(b"audio")
        (meeting / "transcript.json").write_text('{"segments": []}')

        def engine(config, audio, out_dir):
            (out_dir / "transcript.md").write_text("# Transcript\n\nNew.\n")
            return out_dir

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
            run_reprocess(_config(tmp_path), str(meeting))

        assert not (meeting / "transcript.json").exists()
        assert (meeting / "transcript.md").exists()

    def test_the_stash_is_cleaned_inside_a_folder_the_engine_renamed(self, tmp_path):
        meeting = _meeting(tmp_path)

        def engine(config, audio, out_dir):
            renamed = out_dir.with_name(out_dir.name + "_budget-review")
            out_dir.rename(renamed)
            (renamed / "transcript.md").write_text("# Transcript\n\nNew.\n")
            return renamed

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
            run_reprocess(_config(tmp_path), str(meeting))

        renamed = tmp_path / "2026-01-01_1200_budget-review"
        assert renamed.is_dir()
        assert not (renamed / STASH).exists()
        assert not (renamed / "summary.md").exists()

    def test_the_real_engine_returns_the_folder_it_finished_in(self, tmp_path):
        from clew.pipeline import _do_transcribe_and_summarize

        meeting = tmp_path / "2026-01-01_1200"
        meeting.mkdir()
        audio = meeting / "recording.wav"
        audio.write_bytes(b"audio")
        config = _config(tmp_path)
        config.summarization.enabled = False
        config.diarization.enabled = False
        (meeting / "transcription_input.json").write_text('{"mode": "mixed"}')
        fake_result = mock.MagicMock()
        fake_result.segments = []
        fake_result.language = "fr"
        fake_result.duration = 1.0
        fake_result.full_text = ""

        with (
            mock.patch("clew.pipeline._create_transcriber"),
            mock.patch("clew.pipeline._transcribe_and_identify", return_value=fake_result),
            mock.patch("clew.pipeline._format_output", return_value=("# Transcript\n", None)),
            mock.patch("clew.pipeline._generate_and_save_envelope"),
        ):
            finished_in = _do_transcribe_and_summarize(config, audio, meeting, summarize=False)

        assert finished_in == meeting


class TestAnInterruptedReprocessHealsItself:
    def _leftover_stash(self, meeting: Path) -> None:
        stash = meeting / STASH
        stash.mkdir()
        for name in ("transcript.md", "summary.md"):
            (meeting / name).rename(stash / name)

    def test_resume_puts_the_previous_outputs_back_first(self, tmp_path):
        meeting = _meeting(tmp_path)
        self._leftover_stash(meeting)

        run_resume(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]
        assert (meeting / "summary.md").read_text() == OLD_FILES["summary.md"]
        assert not (meeting / STASH).exists()

    def test_a_new_reprocess_that_fails_ends_on_the_original_transcript(self, tmp_path):
        meeting = _meeting(tmp_path)
        self._leftover_stash(meeting)

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=RuntimeError("boom")),
            pytest.raises(RuntimeError),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]
        assert (meeting / "summary.md").read_text() == OLD_FILES["summary.md"]
        assert not (meeting / STASH).exists()

    def test_a_new_reprocess_does_not_overwrite_the_stashed_original_with_a_half_written_one(self, tmp_path):
        meeting = _meeting(tmp_path)
        self._leftover_stash(meeting)
        (meeting / "transcript.md").write_text("half-written new transcript")

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=RuntimeError("boom")),
            pytest.raises(RuntimeError),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]

    def test_an_empty_leftover_stash_is_dropped_without_touching_the_current_outputs(self, tmp_path):
        meeting = _meeting(tmp_path)
        (meeting / STASH).mkdir()
        before = {k: v for k, v in _snapshot(meeting).items()}

        run_resume(_config(tmp_path), str(meeting))

        assert _snapshot(meeting) == before
        assert not (meeting / STASH).exists()

    def test_a_half_written_new_transcript_is_replaced_by_the_stashed_one(self, tmp_path):
        meeting = _meeting(tmp_path)
        self._leftover_stash(meeting)
        (meeting / "transcript.md").write_text("half-written new transcript")

        run_resume(_config(tmp_path), str(meeting))

        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]


class TestACancelledReprocessRestoresToo:
    def _run_in_a_child(self, tmp_path: Path, body: str) -> subprocess.CompletedProcess:
        meeting = _meeting(tmp_path)
        script = textwrap.dedent(
            f"""
            import os, signal, sys
            from unittest import mock
            import clew
            from clew.config import Config
            from clew.pipeline import run_reprocess

            def engine(config, audio, out_dir):
                {body}

            config = Config()
            config.output.dir = {str(tmp_path)!r}
            with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
                run_reprocess(config, {str(meeting)!r})
            """
        )
        env = dict(os.environ, PYTHONPATH=str(Path(clew.__file__).resolve().parent.parent))
        return subprocess.run([sys.executable, "-c", script], env=env, capture_output=True, text=True, cwd=tmp_path)

    def test_sigterm_from_the_app_cancel_button_restores_the_old_outputs(self, tmp_path):
        result = self._run_in_a_child(tmp_path, "os.kill(os.getpid(), signal.SIGTERM); import time; time.sleep(5)")
        meeting = tmp_path / "2026-01-01_1200"

        assert result.returncode != 0
        assert (meeting / "transcript.md").read_text() == OLD_FILES["transcript.md"]
        assert (meeting / "summary.md").read_text() == OLD_FILES["summary.md"]
        assert (meeting / "speaker_embeddings.json").read_text() == OLD_FILES["speaker_embeddings.json"]
        assert not (meeting / STASH).exists()

    def test_the_default_sigterm_disposition_comes_back_afterwards(self, tmp_path):
        import signal

        meeting = _meeting(tmp_path)
        before = signal.getsignal(signal.SIGTERM)

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", return_value=meeting):
            run_reprocess(_config(tmp_path), str(meeting))

        assert signal.getsignal(signal.SIGTERM) == before

    def test_the_disposition_comes_back_after_a_failure_too(self, tmp_path):
        import signal

        meeting = _meeting(tmp_path)
        before = signal.getsignal(signal.SIGTERM)

        with (
            mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=RuntimeError("boom")),
            pytest.raises(RuntimeError),
        ):
            run_reprocess(_config(tmp_path), str(meeting))

        assert signal.getsignal(signal.SIGTERM) == before
