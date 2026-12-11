from __future__ import annotations

from unittest.mock import Mock, patch

import numpy as np
import pytest

from clew.config import TranscriptionConfig
from clew.pipeline import _merge_dual_track_results
from clew.summarization.prompts import language_instruction
from clew.transcription.models import Segment, TranscriptResult


def _qwen_language(rows, tmp_path) -> str:
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    transcriber = QwenMlxTranscriber(TranscriptionConfig(model="qwen3-asr-1.7b"))

    def align(segments, model, metadata, audio, **kwargs):
        return {"segments": segments}

    with (
        patch("clew.transcription.audio_io.load_mono_16k", return_value=np.zeros(32000)),
        patch.object(transcriber, "_run_worker", return_value=rows),
        patch.object(transcriber, "_load_align_model", return_value=(Mock(), {})),
        patch("whisperx.align", side_effect=align),
    ):
        return transcriber._transcribe_inner(tmp_path / "clip.wav", want_diarize=False).language


def _row(text, language, start=0.0):
    return {"text": text, "start": start, "end": start + 1.0, "language": language}


class TestQwenStoresOneDominantCode:
    def test_a_mixed_meeting_is_labelled_with_the_language_that_carries_most_text(self, tmp_path):
        rows = [
            _row("Bonjour tout le monde, on commence la réunion budget.", "fr"),
            _row("ok", "en", 1.0),
            _row("Nous passons au deuxième point de l'ordre du jour.", "fr", 2.0),
        ]
        assert _qwen_language(rows, tmp_path) == "fr"

    def test_the_weight_is_text_not_the_order_languages_first_appeared(self, tmp_path):
        rows = [
            _row("Bonjour", "fr"),
            _row("So the main point is that we need to ship the migration before the end of the month.", "en", 1.0),
        ]
        assert _qwen_language(rows, tmp_path) == "en"

    def test_a_tie_goes_to_the_language_heard_first(self, tmp_path):
        assert _qwen_language([_row("abcd", "en"), _row("wxyz", "fr", 1.0)], tmp_path) == "en"

    def test_a_chunk_with_no_text_does_not_vote(self, tmp_path):
        rows = [_row("", "en"), _row("", "en", 1.0), _row("Bonjour", "fr", 2.0)]
        assert _qwen_language(rows, tmp_path) == "fr"

    def test_nothing_transcribed_leaves_the_language_unknown_not_a_guess(self, tmp_path):
        assert _qwen_language([_row("", "fr")], tmp_path) == ""

    def test_the_header_is_never_comma_joined(self, tmp_path):
        rows = [_row("Bonjour à tous", "fr"), _row("hello everyone", "en", 1.0), _row("buongiorno a tutti", "it", 2.0)]
        assert "," not in _qwen_language(rows, tmp_path)


def _result(language, *texts):
    segments = [Segment(start=float(i), end=float(i) + 0.5, text=t) for i, t in enumerate(texts)]
    return TranscriptResult(segments=segments, language=language, duration=float(len(texts)))


class TestTheDualTrackMergeKeepsALanguage:
    def test_an_empty_system_track_does_not_erase_the_mic_language(self):
        merged = _merge_dual_track_results(_result(""), _result("fr", "Bonjour tout le monde"), 0.0)
        assert merged.language == "fr"

    def test_a_track_with_text_but_no_detected_language_never_wins_over_a_known_one(self):
        system = _result("", "A long stretch of speech whose language the engine never reported.")
        merged = _merge_dual_track_results(system, _result("fr", "oui"), 0.0)
        assert merged.language == "fr"

    def test_a_system_language_with_no_mic_language_is_kept(self):
        merged = _merge_dual_track_results(_result("en", "hello there"), _result(""), 0.0)
        assert merged.language == "en"

    def test_when_both_agree_nothing_changes(self):
        merged = _merge_dual_track_results(_result("fr", "Bonjour"), _result("fr", "Salut"), 0.0)
        assert merged.language == "fr"

    def test_when_they_disagree_the_track_with_more_speech_decides(self):
        mic = _result("fr", "Bonjour tout le monde, je prends la parole pour présenter le budget de l'année.")
        merged = _merge_dual_track_results(_result("en", "ok"), mic, 0.0)
        assert merged.language == "fr"

    def test_the_system_track_decides_when_it_speaks_more(self):
        system = _result("en", "So the main point is that we need to ship the migration this month.")
        merged = _merge_dual_track_results(system, _result("fr", "oui"), 0.0)
        assert merged.language == "en"

    def test_an_equal_split_goes_to_the_system_track(self):
        merged = _merge_dual_track_results(_result("en", "abcd"), _result("fr", "wxyz"), 0.0)
        assert merged.language == "en"

    def test_a_track_with_a_language_but_no_text_does_not_outvote_a_speaking_one(self):
        merged = _merge_dual_track_results(_result("en"), _result("fr", "Bonjour"), 0.0)
        assert merged.language == "fr"


class TestTheSummaryPromptNeverSeesAList:
    @pytest.mark.parametrize("legacy", ["fr,en", "en,fr", "fr, en", " fr,en "])
    def test_a_header_written_by_an_older_version_still_names_one_language(self, legacy):
        assert language_instruction(legacy) == language_instruction(legacy.replace(" ", "").split(",")[0])

    def test_the_first_code_names_the_language(self):
        assert "French" in language_instruction("fr,en")
        assert "English" in language_instruction("en,fr")

    def test_a_single_code_is_unchanged(self):
        assert "French" in language_instruction("fr")

    def test_an_empty_language_still_forces_nothing(self):
        assert language_instruction("") == ""
        assert language_instruction(",") == ""
