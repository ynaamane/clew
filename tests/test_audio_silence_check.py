from __future__ import annotations

import numpy as np
import pytest
import soundfile as sf

from clew.pipeline import _check_audio_silence

SAMPLE_RATE = 16000


def _wav(path, silent_seconds: float, loud_seconds: float):
    silence = np.zeros(int(SAMPLE_RATE * silent_seconds), dtype="float32")
    t = np.arange(int(SAMPLE_RATE * loud_seconds)) / SAMPLE_RATE
    tone = (0.2 * np.sin(2 * np.pi * 220 * t)).astype("float32")
    sf.write(str(path), np.concatenate([silence, tone]), SAMPLE_RATE)
    return path


class TestAFileThatStartsQuietIsNotASilentRecording:
    def test_six_seconds_of_silence_before_the_speech_passes(self, tmp_path):
        _check_audio_silence(_wav(tmp_path / "lead-in.wav", silent_seconds=6, loud_seconds=20))

    def test_a_minute_of_silence_before_the_speech_passes(self, tmp_path):
        _check_audio_silence(_wav(tmp_path / "late.wav", silent_seconds=60, loud_seconds=2))

    def test_speech_from_the_first_second_passes(self, tmp_path):
        _check_audio_silence(_wav(tmp_path / "plain.wav", silent_seconds=0, loud_seconds=3))


class TestAnEntirelySilentFileStillStopsThePipeline:
    @pytest.mark.parametrize("seconds", [3, 12, 75])
    def test_all_zero_audio_of_any_length_exits_with_the_permission_hint(self, tmp_path, capsys, seconds):
        path = _wav(tmp_path / "silent.wav", silent_seconds=seconds, loud_seconds=0)

        with pytest.raises(SystemExit) as stop:
            _check_audio_silence(path)

        assert stop.value.code == 1
        assert "Screen Recording" in capsys.readouterr().err

    def test_a_single_faint_burst_late_in_the_file_is_enough_to_pass(self, tmp_path):
        samples = np.zeros(SAMPLE_RATE * 40, dtype="float32")
        samples[SAMPLE_RATE * 35] = 0.01
        path = tmp_path / "blip.wav"
        sf.write(str(path), samples, SAMPLE_RATE)

        _check_audio_silence(path)

    def test_an_unreadable_file_never_blocks_the_pipeline(self, tmp_path):
        broken = tmp_path / "broken.wav"
        broken.write_bytes(b"not a wav")

        _check_audio_silence(broken)
