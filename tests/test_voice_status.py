from __future__ import annotations

import json
from pathlib import Path
from unittest import mock

import numpy as np
import pytest
import soundfile as sf

from clew.config import Config
from clew.pipeline import _do_transcribe_and_summarize
from clew.speakers.voice_model import DIARIZATION_REPO
from clew.transcription.models import Segment, TranscriptResult
from clew.transcription.track_activity import active_fraction

SAMPLE_RATE = 8000


def _wav(path: Path, seconds: float, active: tuple[float, float] | None = None, amplitude: float = 0.1) -> None:
    data = np.zeros(int(seconds * SAMPLE_RATE), dtype="float32")
    if active is not None:
        start, end = (int(t * SAMPLE_RATE) for t in active)
        data[start:end] = amplitude * np.sin(np.arange(end - start) * 0.3)
    sf.write(str(path), data, SAMPLE_RATE, subtype="FLOAT")


def _install_model(hub: Path) -> None:
    snapshot = hub / f"models--{DIARIZATION_REPO.replace('/', '--')}" / "snapshots" / "rev"
    (snapshot / "segmentation").mkdir(parents=True)
    (snapshot / "embedding").mkdir()
    (snapshot / "config.yaml").write_text("version: 4\n")


def _config(*, enabled: bool = False, token: str = "") -> Config:
    config = Config()
    config.summarization.enabled = False
    config.progress_mode = "json"
    config.diarization.enabled = enabled
    config.diarization.hf_token = token
    return config


def _fake_transcriber(segments: list[Segment], embeddings: dict | None = None):
    transcriber = mock.Mock(engine="Qwen3-ASR 1.7B MLX 8bit local", last_speaker_embeddings=embeddings or {})
    transcriber.transcribe.return_value = TranscriptResult(segments=segments, duration=10)
    return transcriber


def _run(tmp_path: Path, config: Config, transcriber, hub: Path, audio: Path | None = None):
    audio = audio or tmp_path / "clip.wav"
    with (
        mock.patch("clew.pipeline._create_transcriber", return_value=transcriber) as create,
        mock.patch("clew.pipeline._generate_and_save_envelope"),
        mock.patch("clew.speakers.base.VOICEPRINT_DB_PATH", tmp_path / "voiceprints.json"),
        mock.patch.dict("os.environ", {"HF_HUB_CACHE": str(hub)}),
    ):
        _do_transcribe_and_summarize(config, audio, tmp_path, summarize=False)
    return create, json.loads((tmp_path / "transcription_engine.json").read_text())


class TestActiveFraction:
    def test_digital_silence_is_zero(self, tmp_path):
        _wav(tmp_path / "s.wav", 10.0)

        assert active_fraction(tmp_path / "s.wav") == 0.0

    def test_half_active_is_one_half(self, tmp_path):
        _wav(tmp_path / "s.wav", 10.0, active=(0.0, 5.0))

        assert active_fraction(tmp_path / "s.wav") == pytest.approx(0.5, abs=0.06)

    def test_an_unreadable_file_is_unknown_not_zero(self, tmp_path):
        (tmp_path / "s.wav").write_bytes(b"nope")

        assert active_fraction(tmp_path / "s.wav") is None


class TestVoiceStatusInEngineInfo:
    def test_off_by_default_and_a_single_file_has_no_mic_only_claim(self, tmp_path):
        _create, info = _run(
            tmp_path, _config(), _fake_transcriber([Segment(text="a", start=0, end=1)]), tmp_path / "hub"
        )

        assert info["voices"] == {"status": "off"}
        assert "mic_only" not in info
        assert info["engine"] == "Qwen3-ASR 1.7B MLX 8bit local"
        assert info["fallback_used"] is False

    def test_enabled_without_the_model_degrades_instead_of_crashing_and_says_so(self, tmp_path, capsys):
        config = _config(enabled=True, token="hf_x")

        create, info = _run(tmp_path, config, _fake_transcriber([Segment(text="a", start=0, end=1)]), tmp_path / "hub")

        assert info["voices"] == {"status": "model_missing"}
        assert create.call_args.args[0].diarization.enabled is False
        assert (tmp_path / "transcript.md").exists()
        assert "setup-voice-models.sh" in capsys.readouterr().err

    def test_the_users_own_config_object_is_left_untouched(self, tmp_path):
        config = _config(enabled=True, token="hf_x")

        _run(tmp_path, config, _fake_transcriber([Segment(text="a", start=0, end=1)]), tmp_path / "hub")

        assert config.diarization.enabled is True

    def test_enabled_without_a_token_is_reported_as_no_token(self, tmp_path, capsys):
        _install_model(tmp_path / "hub")

        create, info = _run(
            tmp_path, _config(enabled=True), _fake_transcriber([Segment(text="a", start=0, end=1)]), tmp_path / "hub"
        )

        assert info["voices"] == {"status": "no_token"}
        assert create.call_args.args[0].diarization.enabled is False
        assert "token" in capsys.readouterr().err.lower()

    def test_ready_runs_diarization_and_reports_how_many_voices_were_told_apart(self, tmp_path):
        _install_model(tmp_path / "hub")
        segments = [
            Segment(text="a", start=0, end=1, speaker="SPEAKER_00"),
            Segment(text="b", start=1, end=2, speaker="SPEAKER_01"),
            Segment(text="c", start=2, end=3, speaker="SPEAKER_00"),
        ]
        transcriber = _fake_transcriber(segments, {"SPEAKER_00": [1.0, 0.0], "SPEAKER_01": [0.0, 1.0]})

        create, info = _run(tmp_path, _config(enabled=True, token="hf_x"), transcriber, tmp_path / "hub")

        assert info["voices"] == {"status": "ok", "speakers": 2}
        assert create.call_args.args[0].diarization.enabled is True
        assert "**Voix 1**" in (tmp_path / "transcript.md").read_text()


class TestMicOnlyFlag:
    def _dual(self, tmp_path: Path, *, system_active: tuple[float, float] | None) -> None:
        for name in ("recording.wav",):
            (tmp_path / name).touch()
        _wav(tmp_path / "system.wav", 20.0, active=system_active)
        _wav(tmp_path / "mic.wav", 20.0, active=(2.0, 18.0))

    def _transcriber(self):
        transcriber = mock.Mock(engine="e", last_speaker_embeddings={})
        transcriber.transcribe.side_effect = [
            TranscriptResult(segments=[], duration=20),
            TranscriptResult(segments=[Segment(text="bonjour à tous", start=2, end=5)], duration=20),
        ]
        return transcriber

    def test_a_silent_system_track_marks_the_meeting_as_mic_only_and_never_relabels(self, tmp_path):
        self._dual(tmp_path, system_active=None)

        _create, info = _run(tmp_path, _config(), self._transcriber(), tmp_path / "hub", tmp_path / "recording.wav")

        assert info["mic_only"] is True
        assert "**Owner**" in (tmp_path / "transcript.md").read_text()

    def test_a_system_track_with_real_content_is_not_mic_only(self, tmp_path):
        self._dual(tmp_path, system_active=(0.0, 12.0))

        _create, info = _run(tmp_path, _config(), self._transcriber(), tmp_path / "hub", tmp_path / "recording.wav")

        assert info["mic_only"] is False


class TestVoiceCountIgnoresTheOwner:
    def test_the_owner_heard_on_the_mic_is_not_a_voice_that_was_told_apart(self, tmp_path):
        _install_model(tmp_path / "hub")
        _wav(tmp_path / "system.wav", 20.0, active=(0.0, 12.0))
        _wav(tmp_path / "mic.wav", 20.0, active=(2.0, 18.0))
        (tmp_path / "recording.wav").touch()
        transcriber = mock.Mock(engine="e", last_speaker_embeddings={"SPEAKER_00": [1.0, 0.0]})
        transcriber.transcribe.side_effect = [
            TranscriptResult(segments=[Segment(text="remote", start=0, end=2, speaker="SPEAKER_00")], duration=20),
            TranscriptResult(segments=[Segment(text="bonjour à tous", start=2, end=5)], duration=20),
        ]

        _create, info = _run(
            tmp_path, _config(enabled=True, token="hf_x"), transcriber, tmp_path / "hub", tmp_path / "recording.wav"
        )

        assert info["voices"] == {"status": "ok", "speakers": 1}


class TestAnUnreadableSystemTrackIsUnknownNotMicOnly:
    def test_a_system_file_that_cannot_be_measured_leaves_the_flag_out_instead_of_claiming_silence(self, tmp_path):
        (tmp_path / "recording.wav").touch()
        (tmp_path / "system.wav").write_bytes(b"not audio")
        _wav(tmp_path / "mic.wav", 20.0, active=(2.0, 18.0))
        transcriber = mock.Mock(engine="e", last_speaker_embeddings={})
        transcriber.transcribe.side_effect = [
            TranscriptResult(segments=[], duration=20),
            TranscriptResult(segments=[Segment(text="bonjour à tous", start=2, end=5)], duration=20),
        ]

        _create, info = _run(tmp_path, _config(), transcriber, tmp_path / "hub", tmp_path / "recording.wav")

        assert "mic_only" not in info


class TestIsMicOnly:
    def test_silent_active_and_unreadable_are_three_different_answers(self, tmp_path):
        from clew.transcription.track_activity import is_mic_only

        _wav(tmp_path / "silent.wav", 10.0)
        _wav(tmp_path / "active.wav", 10.0, active=(0.0, 8.0))
        (tmp_path / "broken.wav").write_bytes(b"nope")

        assert is_mic_only(tmp_path / "silent.wav") is True
        assert is_mic_only(tmp_path / "active.wav") is False
        assert is_mic_only(tmp_path / "broken.wav") is None
