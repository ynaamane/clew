"""Spot mic-track lines that are the remote voices leaking into the microphone.

On speakers (no headphones) the call bleeds into mic.wav, and everything transcribed from
that track is tagged Owner. A mic line is bleed only when three independent signals agree:
it is long enough to be more than a backchannel, its words are nearly all found in what the
system track said around the same time, and the system track was clearly louder than the mic
over that span. Any single signal alone also fits real owner speech, so none is enough.
"""

from __future__ import annotations

import difflib
import re
import unicodedata
from dataclasses import replace
from pathlib import Path

MIN_WORDS = 4
WINDOW_SECONDS = 6.0
MIN_WORD_COVERAGE = 0.7
SYSTEM_TO_MIC_ENERGY_RATIO = 1.5

BLEED_FILENAME = "mic_bleed.json"


def _words(text: str) -> list[str]:
    decomposed = unicodedata.normalize("NFKD", text)
    ascii_only = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]+", " ", ascii_only.lower()).split()


def _word_coverage(words: list[str], reference: list[str]) -> float:
    if not words or not reference:
        return 0.0
    matcher = difflib.SequenceMatcher(None, words, reference, autojunk=False)
    return sum(block.size for block in matcher.get_matching_blocks()) / len(words)


def _span_rms(audio_path: Path, start: float, end: float) -> float | None:
    import numpy as np
    import soundfile as sf

    try:
        with sf.SoundFile(str(audio_path)) as f:
            first = max(0, int(start * f.samplerate))
            last = min(f.frames, int(end * f.samplerate))
            if last <= first:
                return 0.0
            f.seek(first)
            data = f.read(last - first, dtype="float32")
    except Exception:
        return None
    if data.ndim > 1:
        data = data.mean(axis=1)
    return float(np.sqrt(np.mean(np.square(data)))) if data.size else 0.0


def split_mic_bleed(mic_result, system_result, mic_path: Path, system_path: Path, mic_offset: float):
    """Return (mic_result without its bleed lines, the dropped lines as dicts).

    Times are compared on the merged timeline: whichever track started later is shifted
    forward by the absolute offset, exactly as _merge_dual_track_results does. Missing or
    unreadable audio is missing evidence, so such a line is kept, never dropped.
    """
    mic_shift = max(0.0, mic_offset)
    system_shift = max(0.0, -mic_offset)
    system_spans = [
        (seg.start + system_shift, seg.end + system_shift, _words(seg.text)) for seg in system_result.segments
    ]

    kept = []
    dropped: list[dict] = []
    for seg in mic_result.segments:
        words = _words(seg.text)
        if len(words) < MIN_WORDS:
            kept.append(seg)
            continue

        merged_start, merged_end = seg.start + mic_shift, seg.end + mic_shift
        nearby = [
            word
            for start, end, system_words in system_spans
            if end >= merged_start - WINDOW_SECONDS and start <= merged_end + WINDOW_SECONDS
            for word in system_words
        ]
        coverage = _word_coverage(words, nearby)
        if coverage < MIN_WORD_COVERAGE:
            kept.append(seg)
            continue

        mic_rms = _span_rms(mic_path, seg.start, seg.end)
        system_rms = _span_rms(system_path, merged_start - system_shift, merged_end - system_shift)
        if mic_rms is None or system_rms is None or system_rms < SYSTEM_TO_MIC_ENERGY_RATIO * mic_rms:
            kept.append(seg)
            continue

        dropped.append(
            {
                "start": round(merged_start, 2),
                "end": round(merged_end, 2),
                "text": seg.text.strip(),
                "word_coverage": round(coverage, 2),
                "mic_rms": round(mic_rms, 5),
                "system_rms": round(system_rms, 5),
            }
        )

    return replace(mic_result, segments=kept), dropped
