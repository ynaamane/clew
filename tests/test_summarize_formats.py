from __future__ import annotations

import json
from unittest import mock

import pytest

from clew.config import Config
from clew.output.json_output import format_transcript_json
from clew.output.markdown import format_transcript
from clew.pipeline import run_summarize
from clew.transcription.models import Segment, TranscriptResult

SUMMARY = (
    "## Summary\nthe auth path was reviewed.\n\n"
    "## Key Points\n- The JWT token is validated before the Lambda runs\n"
    "- Gary confirmed the Confluence page\n"
)


def _transcript() -> TranscriptResult:
    return TranscriptResult(
        segments=[
            Segment(
                start=5.0, end=15.0, text="The JWT token is validated before the Lambda runs.", speaker="SPEAKER_00"
            ),
            Segment(start=20.0, end=30.0, text="Gary confirmed the Confluence page is updated.", speaker="SPEAKER_00"),
        ],
        language="en",
        duration=42.0,
    )


def _summarize(tmp_path, output_format: str):
    meeting = tmp_path / "2026-01-01_1200"
    meeting.mkdir()
    result = _transcript()
    if output_format == "json":
        transcript_path = meeting / "transcript.json"
        transcript_path.write_text(format_transcript_json(result))
    else:
        transcript_path = meeting / "transcript.md"
        transcript_path.write_text(format_transcript(result))

    config = Config()
    config.output.dir = str(tmp_path)
    config.output.format = output_format
    config.summarization.enabled = True

    summarizer = mock.MagicMock()
    summarizer.is_available.return_value = True
    summarizer.summarize.return_value = SUMMARY
    summarizer.generate_title.return_value = ""

    with (
        mock.patch("clew.pipeline.create_summarizer", return_value=summarizer),
        mock.patch("clew.summarization.llama_cpp_summarizer._ensure_model"),
    ):
        run_summarize(config, str(transcript_path))

    return meeting, summarizer, result


def _anchors(meeting) -> dict:
    return json.loads((meeting / "anchors.json").read_text())["anchors"]


@pytest.mark.parametrize("output_format", ["markdown", "json"])
class TestSummarizeAnchorsWhateverTheTranscriptFormat:
    def test_the_claims_are_anchored_to_real_evidence(self, tmp_path, output_format):
        meeting, _summarizer, _result = _summarize(tmp_path, output_format)

        anchors = _anchors(meeting)

        assert anchors, "anchoring must find the JWT / Lambda / Confluence tokens on this transcript"
        for token, occurrences in anchors.items():
            assert occurrences
            for occurrence in occurrences:
                assert token.lower() in occurrence["context"].lower()

    def test_the_anchors_are_the_same_whichever_format_stored_the_transcript(self, tmp_path, output_format):
        reference_dir = tmp_path / "reference"
        reference_dir.mkdir()
        reference_meeting, _, _ = _summarize(reference_dir, "markdown")
        meeting, _, _ = _summarize(tmp_path, output_format)

        assert set(_anchors(meeting)) == set(_anchors(reference_meeting))

    def test_the_summary_is_written_in_the_configured_format(self, tmp_path, output_format):
        meeting, _, _ = _summarize(tmp_path, output_format)

        assert (meeting / ("summary.json" if output_format == "json" else "summary.md")).exists()


class TestTheSummarizerNeverReadsRawJson:
    def test_a_json_transcript_is_given_as_plain_text_like_the_live_pipeline_does(self, tmp_path):
        _meeting, summarizer, result = _summarize(tmp_path, "json")

        sent = summarizer.summarize.call_args.args[0]

        assert sent == result.full_text
        assert '"segments"' not in sent
        assert sent.lstrip()[0] != "{"

    def test_a_markdown_transcript_is_still_given_as_the_file_text(self, tmp_path):
        _meeting, summarizer, result = _summarize(tmp_path, "markdown")

        assert summarizer.summarize.call_args.args[0] == format_transcript(result)

    def test_the_language_still_comes_from_the_json_transcript(self, tmp_path):
        _meeting, summarizer, _result = _summarize(tmp_path, "json")

        assert summarizer.summarize.call_args.kwargs["language"] == "en"

    def test_a_name_that_is_in_the_json_transcript_is_not_reported_as_ungrounded(self, tmp_path, capsys):
        _summarize(tmp_path, "json")

        assert "not found in the transcript" not in capsys.readouterr().err

    def test_a_word_found_only_in_the_json_keys_does_not_ground_a_name(self, tmp_path, capsys):
        meeting = tmp_path / "2026-01-01_1200"
        meeting.mkdir()
        transcript = meeting / "transcript.json"
        transcript.write_text(format_transcript_json(_transcript()))
        config = Config()
        config.output.dir = str(tmp_path)
        config.output.format = "json"
        summarizer = mock.MagicMock()
        summarizer.is_available.return_value = True
        summarizer.summarize.return_value = "## Action Items\n- Segments will follow up.\n"
        summarizer.generate_title.return_value = ""

        with (
            mock.patch("clew.pipeline.create_summarizer", return_value=summarizer),
            mock.patch("clew.summarization.llama_cpp_summarizer._ensure_model"),
        ):
            run_summarize(config, str(transcript))

        assert "Segments" in capsys.readouterr().err

    def test_a_json_file_that_does_not_parse_falls_back_to_its_text(self, tmp_path):
        meeting = tmp_path / "2026-01-01_1200"
        meeting.mkdir()
        broken = meeting / "transcript.json"
        broken.write_text('{"segments": [ {"text": ')
        config = Config()
        config.output.dir = str(tmp_path)
        config.output.format = "json"
        summarizer = mock.MagicMock()
        summarizer.is_available.return_value = True
        summarizer.summarize.return_value = SUMMARY
        summarizer.generate_title.return_value = ""

        with (
            mock.patch("clew.pipeline.create_summarizer", return_value=summarizer),
            mock.patch("clew.summarization.llama_cpp_summarizer._ensure_model"),
        ):
            run_summarize(config, str(broken))

        assert summarizer.summarize.call_args.args[0] == broken.read_text()
