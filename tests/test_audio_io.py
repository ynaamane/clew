from __future__ import annotations

from pathlib import Path
from unittest import mock

import numpy as np
import pytest
import soundfile as sf

from clew.transcription import audio_io


def write_wav(path: Path, seconds: float, sample_rate: int, channels: int = 2) -> Path:
    t = np.arange(int(seconds * sample_rate)) / sample_rate
    tone = (0.25 * np.sin(2 * np.pi * 440 * t)).astype(np.float32)
    sf.write(str(path), np.stack([tone] * channels, axis=1), sample_rate, subtype="PCM_16")
    return path


class TestLoadMono16k:
    def test_resamples_to_16k_so_duration_is_preserved(self, tmp_path):
        wav = write_wav(tmp_path / "recording.wav", 70.0, 48000)

        audio = audio_io.load_mono_16k(wav)

        assert audio.dtype == np.float32
        assert len(audio) / audio_io.SAMPLE_RATE == pytest.approx(70.0, abs=0.01)

    def test_a_native_16k_file_is_not_resampled(self, tmp_path):
        wav = write_wav(tmp_path / "recording.wav", 2.0, 16000)

        assert len(audio_io.load_mono_16k(wav)) == 32000

    def test_stereo_is_averaged_to_one_channel(self, tmp_path):
        left = np.full(16000, 0.5, dtype=np.float32)
        right = np.full(16000, -0.1, dtype=np.float32)
        sf.write(str(tmp_path / "pan.wav"), np.stack([left, right], axis=1), 16000, subtype="FLOAT")

        audio = audio_io.load_mono_16k(tmp_path / "pan.wav")

        assert audio.ndim == 1
        assert audio.mean() == pytest.approx(0.2, abs=1e-4)


class TestChunkSpans:
    def spans(self, bounds, chunk_seconds=25.0):
        sr = audio_io.SAMPLE_RATE
        detected = [{"start": s * sr, "end": e * sr} for s, e in bounds]
        silence = np.zeros(60 * sr, dtype=np.float32)
        with mock.patch("faster_whisper.vad.get_speech_timestamps", return_value=detected):
            return [(s / sr, e / sr) for s, e in audio_io.chunk_spans(silence, chunk_seconds)]

    def test_groups_vad_spans_into_chunks_under_the_limit_cut_at_silences(self):
        chunks = self.spans([(0, 10), (11, 20), (22, 30), (31, 40), (45, 60)])

        assert chunks == [(0.0, 20.0), (22.0, 40.0), (45.0, 60.0)]
        assert all(end - start <= 25.0 for start, end in chunks)

    def test_no_speech_means_no_chunk(self):
        assert self.spans([]) == []

    def test_a_tighter_limit_splits_what_a_looser_one_groups(self):
        assert len(self.spans([(0, 10), (11, 20)], chunk_seconds=12.0)) == 2
        assert len(self.spans([(0, 10), (11, 20)], chunk_seconds=25.0)) == 1
