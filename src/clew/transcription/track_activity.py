"""How much of an audio track carries any signal at all."""

from __future__ import annotations

from pathlib import Path

ACTIVE_RMS_THRESHOLD = 1e-3
MIC_ONLY_ACTIVE_FRACTION = 0.05


def active_fraction(audio_path: Path, window_seconds: float = 0.5, rms_threshold: float = ACTIVE_RMS_THRESHOLD):
    """Share of fixed windows whose RMS reaches rms_threshold, or None when the file cannot be read.

    None is deliberate: an unreadable track is unknown, never "silent"."""
    import numpy as np
    import soundfile as sf

    try:
        with sf.SoundFile(str(audio_path)) as f:
            window = max(1, round(window_seconds * f.samplerate))
            total = 0
            active = 0
            while True:
                data = f.read(window, dtype="float32")
                if data.size == 0:
                    break
                if data.ndim > 1:
                    data = data.mean(axis=1)
                total += 1
                if float(np.sqrt(np.mean(np.square(data)))) >= rms_threshold:
                    active += 1
    except Exception:
        return None
    return active / total if total else None


def is_mic_only(system_path: Path) -> bool | None:
    fraction = active_fraction(system_path)
    return None if fraction is None else fraction < MIC_ONLY_ACTIVE_FRACTION
