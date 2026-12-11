from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

from clew.pipeline import _transcribe_dual_track
from clew.transcription.models import Segment, TranscriptResult

SAMPLE_RATE = 8000
DURATION = 60.0

REMOTE_SENTENCE = "voici notre feuille de route pour le prochain trimestre"
OTHER_SENTENCE = "je vais partager mon écran dans une minute"


def _wav(path: Path, spans: list[tuple[float, float, float]], seconds: float = DURATION) -> None:
    data = np.zeros(int(seconds * SAMPLE_RATE), dtype="float32")
    for start, end, amplitude in spans:
        t = np.arange(int((end - start) * SAMPLE_RATE))
        data[int(start * SAMPLE_RATE) : int(start * SAMPLE_RATE) + len(t)] = amplitude * np.sin(t * 0.3)
    sf.write(str(path), data, SAMPLE_RATE, subtype="FLOAT")


def _seg(text: str, start: float, end: float) -> Segment:
    return Segment(text=text, start=start, end=end)


class _Transcriber:
    def __init__(self, system: list[Segment], mic: list[Segment]):
        self.last_speaker_embeddings: dict = {}
        self._results = {"system": system, "mic": mic}

    def transcribe(self, path: Path, diarize: bool | None = None) -> TranscriptResult:
        key = "mic" if path.name == "mic.wav" else "system"
        return TranscriptResult(segments=list(self._results[key]), language="fr", duration=DURATION)


def _run(tmp_path: Path, system: list[Segment], mic: list[Segment], *, mic_amp, system_amp, offset: float = 0.0):
    system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
    spans_for = lambda segments, amp: [(s.start, s.end, amp) for s in segments]  # noqa: E731
    _wav(system_path, spans_for(system, system_amp))
    _wav(mic_path, spans_for(mic, mic_amp))
    result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, offset, tmp_path)
    owner_texts = [seg.text for seg in result.segments if seg.speaker == "Owner"]
    sidecar_path = tmp_path / "mic_bleed.json"
    sidecar = json.loads(sidecar_path.read_text()) if sidecar_path.exists() else None
    return owner_texts, sidecar


class TestBleedIsDroppedButNeverLost:
    def test_a_quiet_duplicate_of_louder_remote_speech_leaves_the_transcript(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(REMOTE_SENTENCE, 10.5, 14.5)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == []
        assert sidecar["count"] == 1
        assert sidecar["lines"][0]["text"] == REMOTE_SENTENCE
        assert sidecar["lines"][0]["start"] == pytest.approx(10.5)
        assert sidecar["lines"][0]["system_rms"] > 1.5 * sidecar["lines"][0]["mic_rms"]

    def test_a_noisy_transcription_of_the_same_words_is_still_a_duplicate(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg("voici notre feuille de route pour le trimestre", 10.0, 14.0)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == []
        assert sidecar["count"] == 1

    def test_the_sidecar_count_matches_exactly_the_lines_dropped(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 5.0, 9.0), _seg("nous allons passer au point suivant maintenant", 30.0, 34.0)]
        mic = [
            _seg(REMOTE_SENTENCE, 5.0, 9.0),
            _seg(OTHER_SENTENCE, 18.0, 22.0),
            _seg("nous allons passer au point suivant maintenant", 30.0, 34.0),
        ]
        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(5.0, 9.0, 0.2), (30.0, 34.0, 0.2)])
        _wav(mic_path, [(5.0, 9.0, 0.02), (18.0, 22.0, 0.2), (30.0, 34.0, 0.02)])

        result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, 0.0, tmp_path)

        assert [seg.text for seg in result.segments if seg.speaker == "Owner"] == [OTHER_SENTENCE]
        sidecar = json.loads((tmp_path / "mic_bleed.json").read_text())
        assert sidecar["count"] == 2
        assert len(sidecar["lines"]) == 2


class TestRealOwnerSpeechIsKept:
    def test_a_short_backchannel_that_echoes_the_remote_is_kept(self, tmp_path):
        system = [_seg("oui d'accord", 10.0, 12.0)]
        mic = [_seg("oui d'accord", 10.0, 12.0)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == ["oui d'accord"]
        assert sidecar is None

    def test_the_owner_repeating_remote_words_while_louder_than_the_remote_is_kept(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(REMOTE_SENTENCE, 10.5, 14.5)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.2, system_amp=0.05)

        assert owner == [REMOTE_SENTENCE]
        assert sidecar is None

    def test_a_remote_dominant_span_with_different_words_is_kept(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(OTHER_SENTENCE, 10.5, 14.5)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == [OTHER_SENTENCE]
        assert sidecar is None

    def test_a_line_that_only_half_matches_the_remote_words_is_kept(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        half = "voici notre feuille de demain matin tout le monde"
        mic = [_seg(half, 10.0, 14.0)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == [half]
        assert sidecar is None

    def test_a_duplicate_far_from_the_remote_line_in_time_is_kept(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 5.0, 9.0)]
        mic = [_seg(REMOTE_SENTENCE, 40.0, 44.0)]
        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(5.0, 9.0, 0.2), (40.0, 44.0, 0.2)])
        _wav(mic_path, [(40.0, 44.0, 0.02)])

        result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, 0.0, tmp_path)

        assert [seg.text for seg in result.segments if seg.speaker == "Owner"] == [REMOTE_SENTENCE]


class TestTrackAlignment:
    def test_a_positive_mic_offset_is_applied_before_comparing_the_tracks(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 30.0, 34.0)]
        mic = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(30.0, 34.0, 0.2)])
        _wav(mic_path, [(10.0, 14.0, 0.02)])

        result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, 20.0, tmp_path)

        assert [seg for seg in result.segments if seg.speaker == "Owner"] == []
        assert json.loads((tmp_path / "mic_bleed.json").read_text())["count"] == 1

    def test_a_negative_mic_offset_is_applied_before_comparing_the_tracks(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(REMOTE_SENTENCE, 30.0, 34.0)]
        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(10.0, 14.0, 0.2)])
        _wav(mic_path, [(30.0, 34.0, 0.02)])

        result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, -20.0, tmp_path)

        assert [seg for seg in result.segments if seg.speaker == "Owner"] == []
        assert json.loads((tmp_path / "mic_bleed.json").read_text())["count"] == 1


class TestEvidenceIsRequired:
    def test_an_unreadable_system_track_drops_nothing(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        (tmp_path / "system.wav").write_bytes(b"not audio")
        _wav(tmp_path / "mic.wav", [(10.0, 14.0, 0.02)])

        result = _transcribe_dual_track(
            _Transcriber(system, mic), tmp_path / "system.wav", tmp_path / "mic.wav", 0.0, tmp_path
        )

        assert [seg.text for seg in result.segments if seg.speaker == "Owner"] == [REMOTE_SENTENCE]
        assert not (tmp_path / "mic_bleed.json").exists()

    def test_a_stale_sidecar_from_an_earlier_run_is_removed_when_nothing_is_dropped(self, tmp_path):
        (tmp_path / "mic_bleed.json").write_text('{"version": 1, "count": 9, "lines": []}')
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(OTHER_SENTENCE, 20.0, 24.0)]

        _owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.2, system_amp=0.2)

        assert sidecar is None


class TestMixedModeLeavesNoStaleSidecar:
    def test_a_mixed_transcription_removes_the_bleed_file_of_an_earlier_dual_track_run(self, tmp_path):
        from unittest import mock

        from clew.config import Config
        from clew.pipeline import _do_transcribe_and_summarize

        (tmp_path / "mic_bleed.json").write_text('{"version": 1, "count": 3, "lines": []}')
        (tmp_path / "recording.wav").touch()
        (tmp_path / "transcription_input.json").write_text('{"mode": "mixed"}')
        config = Config()
        config.summarization.enabled = False
        config.progress_mode = "json"
        transcriber = mock.Mock(engine="e", last_speaker_embeddings={})
        transcriber.transcribe.return_value = TranscriptResult(segments=[Segment(text="a", start=0, end=1)], duration=1)

        with (
            mock.patch("clew.pipeline._create_transcriber", return_value=transcriber),
            mock.patch("clew.pipeline._generate_and_save_envelope"),
        ):
            _do_transcribe_and_summarize(config, tmp_path / "recording.wav", tmp_path, summarize=False)

        assert not (tmp_path / "mic_bleed.json").exists()


class TestEchoThatLagsTheRemoteLine:
    def test_a_mic_line_a_few_seconds_after_the_remote_segment_ended_is_still_the_same_echo(self, tmp_path):
        system = [_seg(REMOTE_SENTENCE, 10.0, 14.0)]
        mic = [_seg(REMOTE_SENTENCE, 17.0, 21.0)]
        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(10.0, 22.0, 0.2)])
        _wav(mic_path, [(17.0, 21.0, 0.02)])

        result = _transcribe_dual_track(_Transcriber(system, mic), system_path, mic_path, 0.0, tmp_path)

        assert [seg for seg in result.segments if seg.speaker == "Owner"] == []
        assert json.loads((tmp_path / "mic_bleed.json").read_text())["count"] == 1


class TestWordsAreComparedWithoutAccentsOrPunctuation:
    def test_accents_and_punctuation_in_one_transcription_do_not_hide_a_duplicate(self, tmp_path):
        system = [_seg("ete deja tres eleve apres reunion generale preparee", 10.0, 14.0)]
        mic = [_seg("Été déjà très élevé, après réunion générale préparée !", 10.0, 14.0)]

        owner, sidecar = _run(tmp_path, system, mic, mic_amp=0.02, system_amp=0.2)

        assert owner == []
        assert sidecar["count"] == 1


class TestAnUnreadableMicTrackKeepsEveryLine:
    def test_a_mic_file_that_cannot_be_measured_drops_nothing(self, tmp_path):
        from clew.transcription.mic_bleed import split_mic_bleed

        system_path, mic_path = tmp_path / "system.wav", tmp_path / "mic.wav"
        _wav(system_path, [(10.0, 14.0, 0.2)])
        mic_path.write_bytes(b"not audio")
        system_result = TranscriptResult(segments=[_seg(REMOTE_SENTENCE, 10.0, 14.0)], duration=DURATION)
        mic_result = TranscriptResult(segments=[_seg(REMOTE_SENTENCE, 10.0, 14.0)], duration=DURATION)

        kept, dropped = split_mic_bleed(mic_result, system_result, mic_path, system_path, 0.0)

        assert [seg.text for seg in kept.segments] == [REMOTE_SENTENCE]
        assert dropped == []
