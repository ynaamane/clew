"""The end of a pipeline run refreshes an existing INDEX.md, and can never fail or alter the run."""

from __future__ import annotations

from pathlib import Path
from unittest import mock

import pytest

import clew.library
from clew import library
from clew.config import Config
from clew.pipeline import _do_transcribe_and_summarize
from clew.transcription.models import Segment, TranscriptResult

_NEW_MEETING = "2026-11-25_1500"


def _transcript() -> TranscriptResult:
    return TranscriptResult(segments=[Segment(text="Hello world.", start=0.0, end=1.5)], language="en", duration=1.5)


def _older_meeting(root: Path) -> None:
    older = root / "2026-11-20_0900"
    older.mkdir(parents=True)
    (older / "transcript.md").write_text("[00:00] Ancienne reunion.\n")


@pytest.fixture
def root(tmp_path: Path) -> Path:
    r = tmp_path / "clew"
    r.mkdir()
    _older_meeting(r)
    return r


@pytest.fixture
def config(root: Path) -> Config:
    cfg = Config()
    cfg.output.dir = str(root)
    cfg.output.format = "markdown"
    return cfg


@pytest.fixture
def new_meeting(root: Path):
    def create(parent: Path | None = None) -> Path:
        d = (parent or root) / _NEW_MEETING
        d.mkdir(parents=True)
        (d / "recording.wav").write_bytes(b"fake audio data")
        return d

    return create


def _run(config: Config, out_dir: Path, *, summarize: bool = False) -> None:
    transcriber = mock.MagicMock()
    transcriber.transcribe.return_value = _transcript()
    summarizer = mock.MagicMock()
    summarizer.is_available.return_value = True
    summarizer.summarize.return_value = "## Summary\nGood meeting."
    with (
        mock.patch("clew.pipeline._create_transcriber", return_value=transcriber),
        mock.patch("clew.pipeline.create_summarizer", return_value=summarizer),
        mock.patch("clew.summarization.llama_cpp_summarizer._ensure_model"),
    ):
        config.summarization.enabled = summarize
        _do_transcribe_and_summarize(config, out_dir / "recording.wav", out_dir, summarize=summarize)


class TestIndexRefreshAtTheEndOfARun:
    def test_an_existing_index_lists_the_new_meeting_afterwards(self, config, root, new_meeting):
        library.write_index(root)
        out_dir = new_meeting()
        assert _NEW_MEETING not in (root / "INDEX.md").read_text()
        _run(config, out_dir)
        assert _NEW_MEETING in (root / "INDEX.md").read_text()

    def test_a_meeting_renamed_after_summarization_is_listed_under_its_final_name(self, config, root, new_meeting):
        library.write_index(root)
        out_dir = new_meeting()
        with mock.patch("clew.pipeline._generate_title_slug", return_value="budget-review"):
            _run(config, out_dir, summarize=True)
        assert (root / f"{_NEW_MEETING}_budget-review" / "transcript.md").exists()
        assert f"{_NEW_MEETING}_budget-review" in (root / "INDEX.md").read_text()

    def test_without_an_index_none_is_created(self, config, root, new_meeting):
        out_dir = new_meeting()
        _run(config, out_dir)
        assert not (root / "INDEX.md").exists()
        assert (out_dir / "transcript.md").exists()

    def test_a_meeting_outside_the_configured_library_leaves_the_index_untouched(
        self, config, root, new_meeting, tmp_path
    ):
        (root / "INDEX.md").write_text("SENTINEL INDEX THAT MUST SURVIVE")
        stranger = new_meeting(tmp_path / "elsewhere")
        _run(config, stranger)
        assert (root / "INDEX.md").read_text() == "SENTINEL INDEX THAT MUST SURVIVE"
        assert (stranger / "transcript.md").exists()

    def test_a_failing_refresh_never_fails_or_changes_the_run(self, config, root, new_meeting, capsys):
        library.write_index(root)
        out_dir = new_meeting()
        with mock.patch("clew.library.refresh_index_if_present", side_effect=RuntimeError("boom")):
            _run(config, out_dir)
        assert (out_dir / "transcript.md").read_text().startswith("# Transcript")
        assert (out_dir / "recording.wav").exists()
        assert "boom" not in capsys.readouterr().out

    def test_a_missing_refresh_function_is_swallowed_too(self, config, root, new_meeting, monkeypatch):
        library.write_index(root)
        out_dir = new_meeting()
        monkeypatch.delattr(clew.library, "refresh_index_if_present")
        _run(config, out_dir)
        assert (out_dir / "transcript.md").exists()

    def test_the_run_prints_and_logs_nothing_about_the_index(self, config, root, new_meeting, capsys):
        library.write_index(root)
        out_dir = new_meeting()
        _run(config, out_dir)
        captured = capsys.readouterr()
        assert "INDEX" not in captured.out + captured.err

    def test_the_transcript_is_identical_with_and_without_an_index(self, config, root, new_meeting, tmp_path):
        library.write_index(root)
        with_index = new_meeting()
        _run(config, with_index)

        bare_root = tmp_path / "bare"
        bare_root.mkdir()
        config.output.dir = str(bare_root)
        without_index = new_meeting(bare_root)
        _run(config, without_index)

        assert (with_index / "transcript.md").read_text() == (without_index / "transcript.md").read_text()
