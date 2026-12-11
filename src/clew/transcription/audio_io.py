from __future__ import annotations

from math import gcd
from pathlib import Path

SAMPLE_RATE = 16000


def load_mono_16k(audio_path: Path):
    import numpy as np
    import soundfile as sf
    from scipy.signal import resample_poly

    audio, sr = sf.read(str(audio_path), dtype="float32", always_2d=True)
    audio = audio.mean(axis=1)
    if sr != SAMPLE_RATE:
        g = gcd(sr, SAMPLE_RATE)
        audio = resample_poly(audio, SAMPLE_RATE // g, sr // g).astype(np.float32)
    return audio


def chunk_spans(audio, chunk_seconds: float) -> list[tuple[int, int]]:
    from faster_whisper.vad import VadOptions, get_speech_timestamps

    spans = get_speech_timestamps(
        audio, vad_options=VadOptions(max_speech_duration_s=chunk_seconds), sampling_rate=SAMPLE_RATE
    )
    max_len = int(chunk_seconds * SAMPLE_RATE)
    chunks: list[tuple[int, int]] = []
    for span in spans:
        start, end = span["start"], span["end"]
        if chunks and end - chunks[-1][0] <= max_len:
            chunks[-1] = (chunks[-1][0], end)
        else:
            chunks.append((start, end))
    return chunks
