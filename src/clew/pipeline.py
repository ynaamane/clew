"""Pipeline orchestration: record -> transcribe -> summarize -> output."""

from __future__ import annotations

import logging
import re
import select
import shutil
import signal
import sys
import termios
import threading
import time
import tty
import unicodedata
from datetime import datetime
from pathlib import Path

import click

from clew.config import Config
from clew.correction import correct_transcript
from clew.library import in_progress_reason, is_temporary_recording_file
from clew.progress import (
    DownloadProgressEvent,
    JsonProgress,
    PipelineProgress,
    download_event_fraction,
    format_download_progress,
)
from clew.speakers.persisted import SPEAKER_EMBEDDINGS_FILENAME
from clew.summarization import create_summarizer
from clew.summarization.anchoring import anchor_summary_claims
from clew.summarization.anchors_output import save_anchors
from clew.summarization.base import SummarizationContextError
from clew.summarization.grounding import find_ungrounded_names

# A standard WAV file header (RIFF + fmt + data chunk header) is 44 bytes.
# Files at or below this size contain no audio frames.
_WAV_HEADER_SIZE = 44


def _progress_class(config: Config) -> type:
    """Pick the progress display class based on config.progress_mode."""
    return JsonProgress if config.progress_mode == "json" else PipelineProgress


def _check_audio_silence(audio_path: Path) -> None:
    """Stop when the whole recording is silent, the signature of a missing Screen Recording permission.

    A file that merely starts quietly passes: only a peak of ~0 across every sample counts."""
    try:
        import numpy as np
        import soundfile as sf
    except ImportError:
        return  # Skip check if deps not available

    try:
        with sf.SoundFile(audio_path) as audio_file:
            if audio_file.frames == 0:
                return
            peak = 0.0
            for block in audio_file.blocks(blocksize=audio_file.samplerate * 10, dtype="float32"):
                peak = max(peak, float(np.max(np.abs(block))))
                if peak >= 1e-6:
                    break
    except Exception:
        return  # Don't block pipeline on check failure

    if peak < 1e-6:
        click.echo(
            "\nError: Recorded audio is completely silent (peak amplitude ~0).\n"
            "This usually means Screen Recording permission is missing.\n"
            "Fix: System Settings > Privacy & Security > Screen Recording "
            "— enable your terminal app, then restart it.\n",
            err=True,
        )
        raise SystemExit(1)


_RMS_SILENCE_THRESHOLD = 1e-5


def _track_rms(audio_path: Path) -> float | None:
    """Compute RMS amplitude over the first 5s of audio_path, or None if unreadable."""
    try:
        import numpy as np
        import soundfile as sf
    except ImportError:
        return None

    try:
        info = sf.info(audio_path)
        frames_to_read = min(int(info.samplerate * 5), info.frames)
        data, _ = sf.read(audio_path, frames=frames_to_read, dtype="float32")
        return float(np.sqrt(np.mean(np.square(data))))
    except Exception:
        return None


def _check_dual_track_silence(system_path: Path, mic_path: Path) -> None:
    """Warn (without blocking) if either retained track is silent, naming which one."""
    system_rms = _track_rms(system_path)
    mic_rms = _track_rms(mic_path)

    system_silent = system_rms is not None and system_rms < _RMS_SILENCE_THRESHOLD
    mic_silent = mic_rms is not None and mic_rms < _RMS_SILENCE_THRESHOLD

    if system_silent and mic_silent:
        click.echo(
            "\nWarning: Both system audio and microphone tracks are silent "
            "(RMS ~0). Check Screen Recording AND Microphone permissions.",
            err=True,
        )
    elif system_silent:
        click.echo(
            "\nWarning: System audio track is silent (RMS ~0), microphone is not. "
            "Check Screen Recording permission — remote speakers may be missing "
            "from the transcript.",
            err=True,
        )
    elif mic_silent:
        click.echo(
            "\nWarning: Microphone track is silent (RMS ~0), system audio is not. "
            "Check Microphone permission — your own segments may be missing "
            "from the transcript.",
            err=True,
        )


def _get_output_dir(config: Config) -> Path:
    """Create and return a timestamped output directory."""
    base = config.output.resolved_dir
    timestamp = datetime.now().strftime("%Y-%m-%d_%H%M")
    out_dir = base / timestamp
    out_dir.mkdir(parents=True, exist_ok=True)
    return out_dir


def _get_output_audio_dir(config: Config, out_dir: Path) -> Path:
    """Create and return the audio directory for a run, mirroring out_dir's name."""
    audio_dir = config.output.resolved_audio_dir / out_dir.name
    audio_dir.mkdir(parents=True, exist_ok=True)
    return audio_dir


_DATED_MEETING_PREFIX_RE = re.compile(r"^(\d{4}-\d{2}-\d{2}_\d{4})(?:_.*)?$")


def _rename_output_dir(directory: Path, title_slug: str) -> Path:
    """Append title slug to directory name. Returns the new path, or the
    original if renaming isn't safely possible (e.g. the target already
    exists with content, or the directory lives outside a renamable tree)."""
    base_name = directory.name
    if match := _DATED_MEETING_PREFIX_RE.match(base_name):
        base_name = match.group(1)
    new_dir = directory.parent / f"{base_name}_{title_slug}"
    suffix = 2
    while new_dir != directory and new_dir.exists() and any(new_dir.iterdir()):
        new_dir = directory.parent / f"{base_name}_{title_slug}-{suffix}"
        suffix += 1
    try:
        directory.rename(new_dir)
        return new_dir
    except OSError:
        logging.getLogger(__name__).debug("Could not rename output directory", exc_info=True)
        return directory


def _create_recorder(config: Config):
    """Create the appropriate audio recorder based on config."""
    if config.audio.backend == "coreaudio" and not config.audio.device:
        from clew.audio.coreaudio import CoreAudioRecorder

        recorder = CoreAudioRecorder(
            mic=config.audio.mic,
            mic_device=config.audio.mic_device,
            capture_mode=config.audio.capture_mode,
            silence_timeout=config.audio.silence_timeout,
            capture_backend=config.audio.capture_backend,
            echo_cancellation=config.audio.echo_cancellation,
        )
        if recorder.is_available():
            return recorder
        click.echo("Core Audio helper not found, falling back to sounddevice.")

    from clew.audio.sounddevice_recorder import SoundDeviceRecorder

    device = config.audio.device or None
    # Try to parse as int (device index)
    if isinstance(device, str) and device.isdigit():
        device = int(device)
    return SoundDeviceRecorder(device=device, silence_timeout=config.audio.silence_timeout)


def _create_transcriber(config: Config, progress=None):
    """Create the configured transcriber (whisperx default, or canary_mlx for the A/B pilot)."""
    if config.transcription.engine == "qwen_mlx":
        from clew.transcription.engine_progress import EngineProgress
        from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

        progress = EngineProgress(progress)
        try:
            transcriber = QwenMlxTranscriber(
                config.transcription, config.diarization, progress=progress, qwen_config=config.qwen_mlx
            )
        except ValueError as error:
            click.echo(f"Error: {error}", err=True)
            raise SystemExit(1) from None
        progress.engine_detail = f"Moteur : {transcriber.engine}"
        return transcriber

    if config.transcription.engine == "canary_mlx":
        from clew.transcription.canary_mlx_transcriber import CanaryMlxTranscriber, is_available

        if not is_available():
            click.echo(
                "Error: [transcription] engine = 'canary_mlx' requires `uv` on PATH "
                "(used to run the mlx-audio overlay subprocess). Install uv or switch "
                "back to engine = 'whisperx'.",
                err=True,
            )
            raise SystemExit(1)
        return CanaryMlxTranscriber(config.transcription, config.canary, progress=progress)

    from clew.transcription.engine_progress import EngineProgress
    from clew.transcription.whisperx_transcriber import WhisperXTranscriber

    progress = EngineProgress(progress)
    progress.engine_detail = f"Moteur : WhisperX local / {config.transcription.model}"
    diar_config = config.diarization if config.diarization.enabled else None
    return WhisperXTranscriber(config.transcription, diar_config, progress=progress)


_OWNER_SPEAKER_LABEL = "Owner"


def _find_dual_tracks(audio_path: Path) -> tuple[Path, Path] | None:
    """Return (system_path, mic_path) next to audio_path if both were retained, else None."""
    system_path = audio_path.parent / "system.wav"
    mic_path = audio_path.parent / "mic.wav"
    if system_path.exists() and mic_path.exists():
        return system_path, mic_path
    return None


def _dual_track_paths(audio_path: Path) -> tuple[Path, ...]:
    """Return every retained-track/sidecar path next to audio_path that actually exists."""
    candidates = (
        audio_path.parent / "system.wav",
        audio_path.parent / "mic.wav",
        audio_path.parent / "track_alignment.json",
    )
    return tuple(p for p in candidates if p.exists())


def _read_mic_start_offset(audio_path: Path) -> float:
    """Read mic_start_offset_seconds from track_alignment.json next to audio_path, or 0.0."""
    import json

    sidecar_path = audio_path.parent / "track_alignment.json"
    try:
        data = json.loads(sidecar_path.read_text())
        return float(data.get("mic_start_offset_seconds", 0.0))
    except (OSError, ValueError, TypeError):
        return 0.0


def _shift_result(result, offset: float):
    """Return a copy of result with every segment/word start/end shifted by offset seconds."""
    from dataclasses import replace

    shifted_segments = []
    for seg in result.segments:
        shifted_words = [replace(w, start=w.start + offset, end=w.end + offset) for w in seg.words]
        shifted_segments.append(replace(seg, start=seg.start + offset, end=seg.end + offset, words=shifted_words))
    return replace(result, segments=shifted_segments)


_MIC_SEGMENT_SILENCE_THRESHOLD = 1e-4

# Above the hard silence cutoff but still near-total silence: a real 2026-08-03 repro
# measured 0.0163 RMS here and produced the canonical Whisper silence hallucination as
# the sole Owner turn. Comfortably below normal speech (the test suite's "loud" fixture
# sits around 0.0707) so it never widens into a text-wide filter.
_QUASI_SILENCE_RMS_THRESHOLD = 0.03

# Canonical Whisper hallucinations on silent/near-silent audio, sourced from
# training-data caption credits (YouTube auto-caption boilerplate baked into the
# training corpus). Widely documented, e.g. openai/whisper hallucination-on-silence
# issues and the "Careless Whisper" (Koenecke et al. 2024) hallucination survey.
# Kept conservative -- normalized-exact match only, and only ever consulted inside
# the quasi-silence RMS band above.
_KNOWN_HALLUCINATION_PHRASES = frozenset(
    {
        "sous titrage societe radio canada",
        "sous titres realises par la communaute d amara org",
        "sous titres par la communaute d amara org",
        "merci d avoir regarde cette video",
        "merci d avoir regarde la video",
        "merci d avoir regarde",
        "abonnez vous a la chaine",
        "n hesitez pas a vous abonner",
        "thanks for watching",
        "thank you for watching",
        "please subscribe",
        "subtitles by the amara org community",
        "captions by the amara org community",
    }
)


def _normalize_for_hallucination_match(text: str) -> str:
    """Lowercase, strip accents/punctuation, collapse whitespace for hallucination matching."""
    decomposed = unicodedata.normalize("NFKD", text)
    ascii_only = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    letters_and_digits = re.sub(r"[^a-z0-9]+", " ", ascii_only.lower())
    return " ".join(letters_and_digits.split())


def _is_known_hallucination(text: str) -> bool:
    """True if text normalizes to a known Whisper silence-hallucination phrase."""
    return _normalize_for_hallucination_match(text) in _KNOWN_HALLUCINATION_PHRASES


def gate_silent_mic_segments(result, mic_path: Path, threshold: float = _MIC_SEGMENT_SILENCE_THRESHOLD):
    """Drop segments whose corresponding span in mic_path is acoustically silent, and drop
    known Whisper hallucinations produced over a quasi-silent (but not hard-silent) span.

    Complements the manual mute: even if the mic isn't muted (forgotten, or a mute
    that only reached the call app and not the recording), a genuinely silent mic
    span should never produce an Owner line. A span that is quiet but not hard-silent
    (see _QUASI_SILENCE_RMS_THRESHOLD) can still trigger Whisper's well-documented
    silence hallucination -- those known phrases are dropped too, but ONLY in that
    near-silence band, so real speech elsewhere is never touched. Gates emission only
    -- never fabricates a segment that wasn't there. Returns result unchanged if
    mic_path is unreadable.
    """
    from dataclasses import replace

    try:
        import numpy as np
        import soundfile as sf

        data, sample_rate = sf.read(mic_path, dtype="float32")
    except Exception:
        return result

    if data.ndim > 1:
        data = data.mean(axis=1)

    kept_segments = []
    for seg in result.segments:
        start_frame = max(0, int(seg.start * sample_rate))
        end_frame = min(len(data), int(seg.end * sample_rate))
        if start_frame >= end_frame:
            continue
        span_rms = float(np.sqrt(np.mean(np.square(data[start_frame:end_frame]))))
        if span_rms < threshold:
            continue
        if span_rms < _QUASI_SILENCE_RMS_THRESHOLD and _is_known_hallucination(seg.text):
            continue
        kept_segments.append(seg)

    return replace(result, segments=kept_segments)


def _tag_speaker(result, speaker_label: str):
    """Return a copy of result with every segment's speaker set to speaker_label."""
    from dataclasses import replace

    tagged_segments = [replace(seg, speaker=speaker_label) for seg in result.segments]
    return replace(result, segments=tagged_segments)


def _merge_dual_track_results(system_result, mic_result, mic_offset: float):
    """Merge a diarized system-track result with an owner-tagged mic-track result into one timeline.

    mic_offset is mic's start time minus system's start time. Whichever track started
    first anchors the merged timeline at 0; the other is shifted forward by the absolute
    offset, so segment starts are never negative regardless of which engine came up first.
    """
    from dataclasses import replace

    if mic_offset >= 0:
        shifted_system = system_result
        shifted_mic = _shift_result(mic_result, mic_offset)
        duration = max(system_result.duration, mic_result.duration + mic_offset)
    else:
        shifted_system = _shift_result(system_result, -mic_offset)
        shifted_mic = mic_result
        duration = max(system_result.duration - mic_offset, mic_result.duration)

    tagged_mic = _tag_speaker(shifted_mic, _OWNER_SPEAKER_LABEL)
    all_segments = sorted(
        [*shifted_system.segments, *tagged_mic.segments],
        key=lambda seg: seg.start,
    )
    language = _dominant_language(system_result, mic_result)
    return replace(system_result, segments=all_segments, duration=duration, language=language)


def _dominant_language(*results) -> str:
    """The language that carries the most text across the tracks; the earlier track wins a tie, and a
    track that said nothing never outvotes one that did."""
    characters_by_language: dict[str, int] = {}
    for result in results:
        if result.language:
            spoken = sum(len(seg.text) for seg in result.segments)
            characters_by_language[result.language] = characters_by_language.get(result.language, 0) + spoken
    return max(characters_by_language, key=characters_by_language.get, default="")


def _relabel_speakers_with_voice_identities(result, cluster_embeddings: dict[str, list[float]]) -> tuple:
    """Rename each diarized cluster to the enrolled voice it matches, or to a stable
    "Voix N" when it matches nobody, and return the per-cluster identities so
    speaker_embeddings.json can record what every label stands for."""
    from dataclasses import replace

    from clew.speakers.base import VoiceprintDB
    from clew.speakers.matching import resolve_clusters

    if not isinstance(cluster_embeddings, dict):
        return result, {}

    first_speech: dict[str, float] = {}
    for seg in result.segments:
        if seg.speaker is not None:
            first_speech[seg.speaker] = min(seg.start, first_speech.get(seg.speaker, seg.start))
    if not cluster_embeddings and not first_speech:
        return result, {}

    identities = resolve_clusters(cluster_embeddings, VoiceprintDB.load(), first_speech)

    def label_of(raw: str | None) -> str | None:
        return identities[raw].label if raw in identities else raw

    relabeled_segments = [
        replace(
            seg,
            speaker=label_of(seg.speaker),
            words=[replace(w, speaker=label_of(w.speaker)) for w in seg.words],
        )
        for seg in result.segments
    ]
    return replace(result, segments=relabeled_segments), identities


def _write_speaker_embeddings(meeting_dir: Path, cluster_embeddings: dict[str, list[float]], identities: dict) -> None:
    """ADD-only: never overwrites an existing speaker_embeddings.json -- run_reprocess
    is the one explicit-rewrite path, and it unlinks the file itself before
    re-running (see run_reprocess). Writes nothing when nothing was diarized, or
    when cluster_embeddings isn't really a dict (a loosely mocked transcriber's
    default attribute, in tests)."""
    import json

    from clew.speakers.persisted import build_payload

    if not isinstance(cluster_embeddings, dict) or not (cluster_embeddings or identities):
        return

    out_path = meeting_dir / SPEAKER_EMBEDDINGS_FILENAME
    if out_path.exists():
        return

    out_path.write_text(json.dumps(build_payload(cluster_embeddings, identities)))


def _transcribe_and_identify(transcriber, audio_path: Path, out_dir: Path):
    """Transcribe a track, relabel any diarized clusters with enrolled speaker
    names, and persist the cluster embeddings (ADD-only) to out_dir -- the same
    meeting directory run_enroll_cluster and run_reprocess use, which is NOT
    always audio_path.parent (config.output.audio_dir can point audio and text
    output at different directories)."""
    result = transcriber.transcribe(audio_path)
    cluster_embeddings = transcriber.last_speaker_embeddings
    relabeled, identities = _relabel_speakers_with_voice_identities(result, cluster_embeddings)
    _write_speaker_embeddings(out_dir, cluster_embeddings, identities)
    return relabeled


def _transcribe_dual_track(transcriber, system_path: Path, mic_path: Path, mic_offset: float, out_dir: Path):
    """Transcribe system.wav (diarized+identified per config) and mic.wav (owner, never diarized), merged."""
    system_result = _transcribe_and_identify(transcriber, system_path, out_dir)
    mic_result = transcriber.transcribe(mic_path, diarize=False)
    mic_result = gate_silent_mic_segments(mic_result, mic_path)
    mic_result = _set_aside_mic_bleed(system_result, mic_result, system_path, mic_path, mic_offset, out_dir)
    return _merge_dual_track_results(system_result, mic_result, mic_offset)


def _set_aside_mic_bleed(
    system_result, mic_result, system_path: Path, mic_path: Path, mic_offset: float, out_dir: Path
):
    """Move mic lines that are the remote voices leaking into the microphone out of the
    transcript and into mic_bleed.json, so nothing is lost and the Owner label stays honest."""
    import json

    from clew.transcription.mic_bleed import BLEED_FILENAME, split_mic_bleed

    sidecar_path = out_dir / BLEED_FILENAME
    sidecar_path.unlink(missing_ok=True)
    kept_result, dropped = split_mic_bleed(mic_result, system_result, mic_path, system_path, mic_offset)
    if dropped:
        sidecar_path.write_text(json.dumps({"version": 1, "count": len(dropped), "lines": dropped}, ensure_ascii=False))
    return kept_result


LEGACY_SPEAKER_LABELS_FILENAME = "speaker_labels.json"


def _with_diarization_disabled(config: Config) -> Config:
    from dataclasses import replace

    return replace(config, diarization=replace(config.diarization, enabled=False))


def _announce_voice_status(status: str) -> None:
    from clew.speakers.voice_model import STATUS_MODEL_MISSING, STATUS_NO_TOKEN

    if status == STATUS_NO_TOKEN:
        click.echo("Voice recognition skipped: no Hugging Face token configured.", err=True)
    elif status == STATUS_MODEL_MISSING:
        click.echo(
            "Voice recognition skipped: the diarization model is not installed. "
            "Run: bash scripts/setup-voice-models.sh",
            err=True,
        )


def _voices_info(status: str, result) -> dict:
    from clew.speakers.voice_model import STATUS_READY

    if status != STATUS_READY:
        return {"status": status}
    told_apart = {seg.speaker for seg in result.segments if seg.speaker and seg.speaker != _OWNER_SPEAKER_LABEL}
    return {"status": "ok", "speakers": len(told_apart)}


def _announce_engine_notice(config: Config) -> None:
    if config.engine_notice:
        click.echo(config.engine_notice, err=True)


def _download_summarization_model(
    model_name: str,
    progress: PipelineProgress,
    step_key: str,
) -> Path:
    """Download the summarization GGUF model, feeding progress into the TUI."""
    from clew.summarization.llama_cpp_summarizer import _ensure_model

    def _on_progress(event: DownloadProgressEvent) -> None:
        fraction = download_event_fraction(event)
        if fraction is not None:
            progress.update(step_key, fraction)
        formatted = format_download_progress(event, include_percent=fraction is None)
        if formatted:
            progress.set_detail(step_key, formatted)

    return _ensure_model(model_name, on_progress=_on_progress)


def _format_output(config: Config, transcript_result, summary_text: str | None = None) -> tuple[str, str | None]:
    """Format transcript and optional summary. Returns (transcript_str, summary_str)."""
    if config.output.format == "json":
        from clew.output.json_output import format_transcript_json

        return format_transcript_json(transcript_result), summary_text
    else:
        from clew.output.markdown import format_summary, format_transcript

        tx = format_transcript(transcript_result)
        sm = format_summary(summary_text) if summary_text else None
        return tx, sm


_LIGATURES = str.maketrans({"œ": "oe", "æ": "ae", "ß": "ss"})


def _slugify(text: str, max_length: int = 50) -> str:
    """Convert text to a filesystem-safe slug."""
    slug = text.lower().strip().translate(_LIGATURES)
    slug = unicodedata.normalize("NFKD", slug)
    slug = re.sub(r"[^a-z0-9\s-]", "", slug)
    slug = re.sub(r"[\s]+", "-", slug)
    slug = re.sub(r"-+", "-", slug)
    slug = slug.strip("-")
    return slug[:max_length].rstrip("-")


def _generate_and_save_envelope(audio_path: Path, out_dir: Path) -> None:
    """Generate and save RMS envelope for timeline visualization."""
    import json

    from clew.audio.envelope import generate_envelope_from_file

    envelope = generate_envelope_from_file(audio_path, n_buckets=500)
    if envelope is None:
        return
    envelope_path = out_dir / "envelope.json"
    envelope_path.write_text(json.dumps({"envelope": envelope.tolist()}))


def _generate_title_slug(summary: str, summarizer) -> str:
    """Generate a title slug from a summary. Returns empty string on failure."""
    try:
        title = summarizer.generate_title(summary)
        if _is_llm_refusal(title):
            return ""
        return _slugify(title)
    except Exception:
        logging.getLogger(__name__).warning("Could not generate title", exc_info=True)
        return ""


_REFUSAL_OPENERS = (
    "im-",
    "i-cannot-",
    "i-need-",
    "i-dont-",
    "i-apologize-",
    "sorry-but-",
    "sorry-i-",
    "i-am-sorry-",
)

_REFUSAL_PHRASES = (
    "please-provide",
    "cannot-summarize",
    "unable-to-summarize",
    "nothing-to-summarize",
)


def _is_llm_refusal(title: str) -> bool:
    """Detect if the title is an LLM refusal/apology rather than an actual title.

    Structural, not a bare-substring list: a refusal is a SENTENCE (a first-person
    disclaimer, a direct question, or an imperative request for input), a real title is
    a PHRASE. Runs on the raw title before _slugify, so punctuation (a question mark) is
    still available as a signal; the opener/phrase checks reuse _slugify itself so they
    see exactly the normalized form a real title would be judged against.
    """
    if "?" in title:
        return True

    slug = _slugify(title)
    if slug.startswith(_REFUSAL_OPENERS):
        return True
    return any(phrase in slug for phrase in _REFUSAL_PHRASES)


def run_pipeline(config: Config) -> None:
    """Run the full pipeline: record, transcribe, summarize, output."""
    out_dir = _get_output_dir(config)
    audio_dir = _get_output_audio_dir(config, out_dir)
    audio_path = audio_dir / "recording.wav"

    # 1. Record
    recorder = _create_recorder(config)

    from clew.audio.coreaudio import CoreAudioRecorder

    can_mute = isinstance(recorder, CoreAudioRecorder) and config.audio.mic
    is_tty = sys.stdin.isatty()

    hints = []
    if can_mute and is_tty:
        hints.append("Press 'm' to mute/unmute mic.")
    silence_timeout = config.audio.silence_timeout
    if silence_timeout > 0:
        mins, secs = divmod(int(silence_timeout), 60)
        if mins > 0 and secs > 0:
            hints.append(f"Auto-stops after {mins}m {secs}s of silence.")
        elif mins > 0:
            hints.append(f"Auto-stops after {mins}m of silence.")
        else:
            hints.append(f"Auto-stops after {silence_timeout}s of silence.")
    hints.append("Press Ctrl+C to stop.")
    click.echo(f"Starting recording... {' '.join(hints)}\n")
    recorder.start(audio_path)

    start_time = time.time()
    stop_event = False

    def on_interrupt(sig, frame):
        nonlocal stop_event
        stop_event = True

    original_handler = signal.getsignal(signal.SIGINT)
    signal.signal(signal.SIGINT, on_interrupt)

    old_termios = None
    if can_mute and is_tty:
        old_termios = termios.tcgetattr(sys.stdin)
        tty.setcbreak(sys.stdin.fileno())

    warned_no_data = False
    try:
        while not stop_event and recorder.is_recording:
            elapsed = time.time() - start_time
            mins, secs = divmod(int(elapsed), 60)
            mute_indicator = "  [MIC MUTED]" if recorder.is_muted else ""
            click.echo(
                f"\r  Recording: {mins:02d}:{secs:02d}{mute_indicator}\033[K",
                nl=False,
            )
            if (
                not warned_no_data
                and elapsed >= 3
                and audio_path.exists()
                and audio_path.stat().st_size <= _WAV_HEADER_SIZE
            ):
                click.echo(
                    "\n\n  Warning: No audio data received yet.\n",
                    err=True,
                )
                warned_no_data = True
            if old_termios is not None:
                readable, _, _ = select.select([sys.stdin], [], [], 0.5)
                if readable:
                    ch = sys.stdin.read(1)
                    if ch in ("m", "M"):
                        recorder.toggle_mute()
                    elif ch == "\x03":
                        stop_event = True
            else:
                time.sleep(0.5)
    finally:
        if old_termios is not None:
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, old_termios)
        signal.signal(signal.SIGINT, original_handler)

    recorder.stop()
    if getattr(recorder, "silence_timed_out", False):
        click.echo("\n\nRecording auto-stopped after silence timeout.")
    else:
        click.echo("\n\nStopping recording...")

    if not audio_path.exists() or audio_path.stat().st_size <= _WAV_HEADER_SIZE:
        click.echo(
            "Error: No audio was captured. Make sure audio is playing on your system, "
            "or use --device to capture mic-only.",
            err=True,
        )
        raise SystemExit(1)

    click.echo(f"Audio saved to {audio_path}\n")

    # Check for silent audio before spending time on transcription
    # Skip if the recorder already reported a silence warning (CoreAudio helper)
    dual_tracks = _find_dual_tracks(audio_path)
    if dual_tracks:
        _check_dual_track_silence(*dual_tracks)
    elif not getattr(recorder, "silence_warning", False):
        _check_audio_silence(audio_path)

    # 2. Transcribe
    _do_transcribe_and_summarize(config, audio_path, out_dir)


def run_transcribe(config: Config, audio_file: str) -> None:
    """Transcribe an audio file and save the transcript alongside the input."""
    audio_path = Path(audio_file).resolve()
    _check_audio_silence(audio_path)
    out_dir = audio_path.parent
    out_dir.mkdir(parents=True, exist_ok=True)
    _do_transcribe_and_summarize(config, audio_path, out_dir, summarize=False)


def run_warmup(config: Config) -> None:
    """Prefetch transcription/diarization models without processing audio."""
    diar_enabled = config.diarization.enabled and bool(config.diarization.hf_token)
    hf_token_warning = config.diarization.enabled and not config.diarization.hf_token
    local_sum = config.summarization.enabled and config.summarization.backend == "local"

    _announce_engine_notice(config)
    with _progress_class(config)(
        diarize=False,
        summarize=False,
        transcribe=False,
        include_prepare=True,
        download_summarizer=local_sum,
    ) as progress:
        try:
            transcriber = _create_transcriber(config, progress=progress)
        except ImportError:
            click.echo(
                "Error: WhisperX is not installed. Install with:\n  uv pip install 'clew[transcription]'",
                err=True,
            )
            raise SystemExit(1) from None

        transcriber.prepare_models(language=config.transcription.language or None)

        if local_sum:
            progress.begin("downloading_model")
            try:
                _download_summarization_model(config.summarization.model, progress, "downloading_model")
                progress.complete("downloading_model")
            except Exception as exc:
                progress.fail("downloading_model")
                click.echo(f"Error: {exc}", err=True)
                raise SystemExit(1) from None

    click.echo(f"Whisper model ready: {config.transcription.model}")
    if config.transcription.language:
        click.echo(f"Alignment model ready: {config.transcription.language}")
    else:
        click.echo("Alignment model not preloaded (language auto-detect).")

    if diar_enabled:
        click.echo("Diarization pipeline ready.")
    elif hf_token_warning:
        click.echo(
            "Warning: Diarization enabled but no HF token configured. Skipping diarization warmup.",
            err=True,
        )

    if local_sum:
        click.echo(f"Summarization model ready: {config.summarization.model}")


_MARKDOWN_LANGUAGE_LINE_RE = re.compile(r"^\*\*Language:\*\*\s*(\S+)", re.MULTILINE)


def _detect_transcript_language(transcript_text: str) -> str | None:
    """Best-effort language extraction from an already-saved transcript file (markdown or
    JSON, per output.format) -- both formats round-trip TranscriptResult.language, see
    output/markdown.py and output/json_output.py. Returns None if absent/unreadable, never
    forcing a language `run_summarize` can't infer."""
    import json

    try:
        data = json.loads(transcript_text)
    except (ValueError, TypeError):
        data = None
    if isinstance(data, dict):
        return data.get("language") or None

    if match := _MARKDOWN_LANGUAGE_LINE_RE.search(transcript_text):
        return match.group(1)
    return None


def run_summarize(config: Config, transcript_file: str) -> None:
    """Summarize a transcript file and save the summary alongside the input."""
    transcript_path = Path(transcript_file).resolve()
    transcript_text = transcript_path.read_text()
    language = _detect_transcript_language(transcript_text)
    summary_input = _transcript_text_for_summary(transcript_path, transcript_text)

    try:
        summarizer = create_summarizer(config)
    except ImportError as exc:
        click.echo(f"Error: {exc}", err=True)
        raise SystemExit(1) from None
    if not summarizer.is_available():
        if config.summarization.backend == "local":
            click.echo(
                f"Error: Local summarization model '{config.summarization.model}' is not available.",
                err=True,
            )
        else:
            click.echo(
                f"Error: {config.summarization.backend} is not reachable at {config.summarization.host}. "
                "Is the server running?",
                err=True,
            )
        raise SystemExit(1)

    from clew.output.markdown import format_summary

    out_dir = transcript_path.parent
    local_sum = config.summarization.backend == "local"

    try:
        with _progress_class(config)(
            transcribe=False,
            diarize=False,
            summarize=True,
            download_summarizer=local_sum,
        ) as progress:
            progress.begin("summarizing")
            if local_sum:
                progress.begin("downloading_model")
                try:
                    _download_summarization_model(
                        config.summarization.model,
                        progress,
                        "downloading_model",
                    )
                    progress.complete("downloading_model")
                except Exception:
                    progress.fail("downloading_model")
                    click.echo(
                        f"Error: Failed to download summarization model '{config.summarization.model}'.\n"
                        "Check your internet connection and try again.",
                        err=True,
                    )
                    raise SystemExit(1) from None
            try:
                summary = summarizer.summarize(summary_input, language=language)
            except SummarizationContextError as exc:
                progress.fail("summarizing")
                click.echo(f"Error: {exc}", err=True)
                raise SystemExit(1) from None
            ungrounded_names = find_ungrounded_names(summary, summary_input)
            title_slug = _generate_title_slug(summary, summarizer)
            progress.complete("summarizing")
    finally:
        summarizer.close()

    if ungrounded_names:
        click.echo(
            "\nWarning: the summary mentions names not found in the transcript: "
            f"{', '.join(ungrounded_names)}. Review before trusting action items/decisions.",
            err=True,
        )

    summary_md = format_summary(summary)
    ext = "json" if config.output.format == "json" else "md"
    summary_path = out_dir / f"summary.{ext}"
    summary_path.write_text(summary_md)

    save_anchors(anchor_summary_claims(summary, _transcript_text_for_anchoring(transcript_path)), out_dir)

    for candidate in ("recording.wav", "system.wav"):
        audio_path = out_dir / candidate
        if audio_path.is_file():
            _generate_and_save_envelope(audio_path, out_dir)
            break

    if title_slug:
        out_dir, old_out_dir = _rename_output_dir(out_dir, title_slug), out_dir
        # If a separate audio_dir is configured, rename like out_dir, but only
        # if audio_dir actually exists -- run_summarize can run on a transcript
        # regardless of a recording -- and if out_dir was renamed successfully.
        # Require the transcript to live in the output tree so summarizing a
        # transcript elsewhere cannot rename an unrelated audio directory whose
        # name happens to match.
        if config.output.uses_separate_audio_dir and old_out_dir.parent == config.output.resolved_dir:
            audio_dir = config.output.resolved_audio_dir / old_out_dir.name
            if audio_dir.is_dir() and out_dir != old_out_dir:
                _rename_output_dir(audio_dir, title_slug)

    summary_path = out_dir / f"summary.{ext}"

    click.echo(f"\n{summary_md}")
    click.echo(f"Summary saved to {summary_path}")


def _do_transcribe_and_summarize(
    config: Config,
    audio_path: Path,
    out_dir: Path,
    summarize: bool = True,
) -> Path:
    """Shared logic for transcribe + optional summarize. Returns the folder the meeting ended up in."""
    import json

    input_choice = out_dir / "transcription_input.json"
    input_mode = json.loads(input_choice.read_text()).get("mode") if input_choice.exists() else "dual"
    if input_mode not in ("mixed", "dual"):
        raise ValueError("Invalid transcription input mode; expected mixed or dual")
    if input_mode == "mixed":
        audio_path = audio_path.parent / "recording.wav"
        if not audio_path.is_file():
            raise FileNotFoundError("The selected mixed recording.wav is missing")

    from clew.speakers.voice_model import STATUS_READY, voice_recognition_status

    voices_status = voice_recognition_status(config.diarization)
    diar_enabled = voices_status == STATUS_READY
    if config.diarization.enabled and not diar_enabled:
        config = _with_diarization_disabled(config)
    sum_enabled = summarize and config.summarization.enabled
    correction_enabled = config.correction.enabled

    summary = None
    summary_str = None
    title_slug = ""
    sum_unavailable = False
    sum_failed = False
    sum_failed_reason: str | None = None
    correction_unavailable = False
    correction_failed = False
    ungrounded_names: list[str] = []

    local_sum = sum_enabled and config.summarization.backend == "local"
    needs_llm = sum_enabled or correction_enabled

    _announce_engine_notice(config)
    _announce_voice_status(voices_status)
    with _progress_class(config)(
        diarize=diar_enabled,
        summarize=sum_enabled,
        download_summarizer=local_sum,
    ) as progress:
        try:
            transcriber = _create_transcriber(config, progress=progress)
        except ImportError:
            click.echo(
                "Error: WhisperX is not installed. Install with:\n  uv pip install 'clew[transcription]'",
                err=True,
            )
            raise SystemExit(1) from None

        dual_tracks = _find_dual_tracks(audio_path) if input_mode == "dual" else None
        mic_only = None
        if dual_tracks:
            system_path, mic_path = dual_tracks
            mic_offset = _read_mic_start_offset(audio_path)
            result = _transcribe_dual_track(transcriber, system_path, mic_path, mic_offset, out_dir)
            from clew.transcription.track_activity import is_mic_only

            mic_only = is_mic_only(system_path)
        else:
            result = _transcribe_and_identify(transcriber, audio_path, out_dir)
            from clew.transcription.mic_bleed import BLEED_FILENAME

            (out_dir / BLEED_FILENAME).unlink(missing_ok=True)
        voices_info = _voices_info(voices_status, result)

        (out_dir / LEGACY_SPEAKER_LABELS_FILENAME).unlink(missing_ok=True)

        summarizer = None
        if needs_llm:
            try:
                summarizer = create_summarizer(config)
            except ImportError as exc:
                click.echo(f"Error: {exc}", err=True)
                raise SystemExit(1) from None

        try:
            if correction_enabled:
                if summarizer is not None and summarizer.is_available():
                    try:
                        result = correct_transcript(summarizer, result, config.correction.max_length_delta_ratio)
                    except Exception:
                        correction_failed = True
                else:
                    correction_unavailable = True

            # Save transcript — silent, no echo
            transcript_str, _ = _format_output(config, result)
            ext = "json" if config.output.format == "json" else "md"
            transcript_path = out_dir / f"transcript.{ext}"
            transcript_path.write_text(transcript_str)
            engine = getattr(transcriber, "engine", None)
            if not isinstance(engine, str):
                engine = f"{config.transcription.engine} / {config.transcription.model}"
            engine_info = {"engine": engine, "fallback_used": False, "voices": voices_info}
            if mic_only is not None:
                engine_info["mic_only"] = mic_only
            (out_dir / "transcription_engine.json").write_text(json.dumps(engine_info))
            progress.set_detail("transcribing", f"Moteur : {engine}")

            # Generate envelope for timeline visualization
            _generate_and_save_envelope(audio_path, out_dir)

            if sum_enabled and summarizer is not None:
                if not summarizer.is_available():
                    sum_unavailable = True
                else:
                    try:
                        progress.begin("summarizing")
                        if local_sum:
                            progress.begin("downloading_model")
                            _download_summarization_model(
                                config.summarization.model,
                                progress,
                                "downloading_model",
                            )
                            progress.complete("downloading_model")
                        summary = summarizer.summarize(result.full_text, language=result.language or None)
                        ungrounded_names = find_ungrounded_names(summary, result.full_text)

                        from clew.output.markdown import format_transcript

                        transcript_md = format_transcript(result)
                        anchors = anchor_summary_claims(summary, transcript_md)
                        save_anchors(anchors, out_dir)
                        _, summary_str = _format_output(config, result, summary)
                        summary_path = out_dir / f"summary.{ext}"
                        summary_path.write_text(summary_str or summary)
                        title_slug = _generate_title_slug(summary, summarizer)
                        progress.complete("summarizing")
                    except SummarizationContextError as exc:
                        progress.fail("summarizing")
                        sum_failed = True
                        sum_failed_reason = str(exc)
                    except Exception:
                        progress.fail("summarizing")
                        sum_failed = True
        finally:
            if summarizer is not None:
                summarizer.close()

    # --- All user-facing output after TUI exits ---
    click.echo(f"Transcript saved to {transcript_path}")

    if correction_unavailable:
        click.echo(
            "\nWarning: Correction pass enabled but the summarization backend is not reachable. "
            "Skipping correction; transcript is uncorrected.",
            err=True,
        )
    elif correction_failed:
        click.echo(
            "\nWarning: Correction pass failed. Transcript is saved uncorrected.",
            err=True,
        )

    if sum_unavailable:
        if config.summarization.backend == "local":
            click.echo(
                f"\nWarning: Local summarization model '{config.summarization.model}' is not available. "
                "Skipping summarization.",
                err=True,
            )
        else:
            click.echo(
                f"\nWarning: {config.summarization.backend} is not reachable "
                f"at {config.summarization.host}. "
                "Skipping summarization. Is the server running?",
                err=True,
            )
    elif sum_failed:
        reason = f" {sum_failed_reason}" if sum_failed_reason else ""
        click.echo(
            f"\nWarning: Summarization failed.{reason} "
            f"Transcript is saved at {transcript_path}\n"
            f"Resume with: clew resume {out_dir}",
            err=True,
        )

    if ungrounded_names:
        click.echo(
            "\nWarning: the summary mentions names not found in the transcript: "
            f"{', '.join(ungrounded_names)}. Review before trusting action items/decisions.",
            err=True,
        )

    if summary is not None:
        click.echo(f"Summary saved to {out_dir / f'summary.{ext}'}")
        click.echo(f"\n{summary_str or summary}")
        if title_slug:
            out_dir, old_out_dir = _rename_output_dir(out_dir, title_slug), out_dir
            audio_dir = audio_path.parent
            # If the audio lives in its own directory (separate audio_dir
            # configured and the recording not colocated with the text output,
            # as when resuming a directory recorded before audio_dir was set),
            # rename it like out_dir, but only if out_dir was renamed
            # successfully.
            if config.output.uses_separate_audio_dir and audio_dir != old_out_dir:
                if out_dir != old_out_dir:
                    audio_dir = _rename_output_dir(audio_dir, title_slug)
            # Otherwise the audio follows out_dir: adjust audio_dir and
            # audio_path according to the new name of out_dir.
            else:
                audio_dir = out_dir
            audio_path = audio_dir / audio_path.name
    elif not summarize:
        click.echo(f"\n{transcript_str}")

    # Delete recording if configured — use the (possibly renamed) audio_path
    if not config.output.keep_recording and audio_path.exists():
        for retained_path in (audio_path, *_dual_track_paths(audio_path)):
            retained_path.unlink(missing_ok=True)
        (out_dir / SPEAKER_EMBEDDINGS_FILENAME).unlink(missing_ok=True)
        # Also remove the parent directory if it is now empty, which is expected
        # when a separate audio_dir is configured.
        if not any(audio_path.parent.iterdir()):
            audio_path.parent.rmdir()
        click.echo(f"Recording deleted (keep_recording=false): {audio_path}")

    try:
        from clew.library import refresh_index_if_present

        refresh_index_if_present(config.output.resolved_dir, out_dir)
    except Exception:
        logging.getLogger(__name__).debug("Could not refresh the meeting index", exc_info=True)

    return out_dir


_AUDIO_EXTENSIONS = {".wav", ".mp3", ".m4a", ".flac", ".ogg", ".webm"}
# Video containers whose audio track ffmpeg/WhisperX can decode (e.g. meeting recordings).
_VIDEO_EXTENSIONS = {".mp4", ".m4v", ".mov", ".mkv"}
_MEDIA_EXTENSIONS = _AUDIO_EXTENSIONS | _VIDEO_EXTENSIONS


def _find_audio(directory: Path) -> Path | None:
    """Find an audio or video file in directory, preferring 'recording.wav'."""
    recording = directory / "recording.wav"
    if recording.exists():
        return recording
    for f in sorted(directory.iterdir()):
        if f.is_file() and f.suffix.lower() in _MEDIA_EXTENSIONS and not is_temporary_recording_file(f):
            return f
    return None


def _find_transcript(directory: Path) -> Path | None:
    """Find a transcript file in directory."""
    for ext in ("md", "json"):
        path = directory / f"transcript.{ext}"
        if path.exists():
            return path
    return None


def _find_summary(directory: Path) -> Path | None:
    """Find a summary file in directory."""
    for ext in ("md", "json"):
        path = directory / f"summary.{ext}"
        if path.exists():
            return path
    return None


def run_resume(config: Config, directory: str) -> None:
    """Resume a partially-completed pipeline in the given directory."""
    dir_path = Path(directory).resolve()
    if not dir_path.is_dir():
        click.echo(f"Error: {dir_path} is not a directory.", err=True)
        raise SystemExit(1)

    _restore_stashed_outputs(dir_path)
    audio = _resolve_retained_audio(config, dir_path)
    transcript = _find_transcript(dir_path)
    summary = _find_summary(dir_path)

    if transcript and summary:
        click.echo("Nothing to resume — transcript and summary already exist.")
        return

    if not audio and not transcript:
        click.echo(
            f"Error: No audio or transcript found in {dir_path}.\nA recording or transcript is needed to resume.",
            err=True,
        )
        raise SystemExit(1)

    if transcript:
        # Have transcript, missing summary — summarize only
        click.echo(f"Found transcript: {transcript}")
        click.echo("Resuming: summarize only.\n")
        run_summarize(config, str(transcript))
    else:
        # Have audio, missing transcript (and summary) — full transcribe + summarize
        click.echo(f"Found audio: {audio}")
        click.echo("Resuming: transcribe + summarize.\n")
        _do_transcribe_and_summarize(config, audio, dir_path)


def _validated_voice_name(name: str) -> str:
    from clew.speakers.naming import clean_voice_name, reserved_name_error

    cleaned = clean_voice_name(name)
    if not cleaned:
        click.echo("Error: --name cannot be empty.", err=True)
        raise SystemExit(1)
    reserved = reserved_name_error(cleaned)
    if reserved:
        click.echo(f"Error: {reserved}", err=True)
        raise SystemExit(1)
    return cleaned


def run_enroll(config: Config, name: str, audio_file: str) -> None:
    """Enroll a speaker's voiceprint from a short reference clip."""
    from clew.speakers.base import VoiceprintDB
    from clew.speakers.embedding import SpeakerEmbedder

    name = _validated_voice_name(name)
    if not config.diarization.hf_token:
        click.echo(
            "Error: Enrollment requires a HuggingFace token (same one diarization uses).\n"
            "Set HF_TOKEN env var or hf_token in config.",
            err=True,
        )
        raise SystemExit(1)

    audio_path = Path(audio_file).resolve()
    embedder = SpeakerEmbedder(config.diarization.hf_token)

    try:
        embedding = embedder.embed_file(audio_path)
    except Exception as exc:
        click.echo(f"Error: Failed to compute voiceprint: {exc}", err=True)
        raise SystemExit(1) from None

    db = VoiceprintDB.load()
    db.upsert(name, embedding)
    db.save()

    sample_count = next((len(vp.embeddings) for vp in db.voiceprints if vp.name == name), 1)
    plural = "" if sample_count == 1 else "s"
    click.echo(f"Enrolled '{name}' from {audio_path} ({sample_count} sample{plural} now)")


def _load_persisted_cluster_embedding(meeting_dir: Path, cluster: str) -> list[float] | None:
    """The vector speaker_embeddings.json already holds for `cluster` -- given as the raw
    diarization id or as the label the transcript shows -- if that file exists and has it:
    the no-re-embed, no-token path run_enroll_cluster prefers."""
    from clew.speakers.persisted import raw_cluster_for, read_persisted

    persisted = read_persisted(meeting_dir)
    raw = raw_cluster_for(persisted, cluster)
    if persisted is None or raw is None:
        return None
    return persisted.clusters.get(raw)


def _visible_label_for_cluster(meeting_dir: Path, cluster: str, speakers_present: list[str]) -> str | None:
    if cluster in speakers_present:
        return cluster
    from clew.speakers.persisted import read_persisted

    persisted = read_persisted(meeting_dir)
    label = persisted.identities.get(cluster, {}).get("label") if persisted else None
    return label if label in speakers_present else None


def _resolve_cluster_embedding(config: Config, meeting_dir: Path, transcript, cluster: str) -> tuple:
    """Return (embedding, source_description) for `cluster`: a persisted vector
    when speaker_embeddings.json already has one (no model load, no HF token),
    otherwise cut and embed a clean reference clip via clew.speakers.cluster_audio
    (block A1) in a temporary directory that's always cleaned up."""
    persisted = _load_persisted_cluster_embedding(meeting_dir, cluster)
    if persisted is not None:
        return persisted, "persisted embedding"

    if not config.diarization.hf_token:
        click.echo(
            "Error: Enrollment requires a HuggingFace token (same one diarization uses).\n"
            "Set HF_TOKEN env var or hf_token in config.",
            err=True,
        )
        raise SystemExit(1)

    import tempfile

    from clew.speakers.cluster_audio import write_cluster_clip
    from clew.speakers.embedding import SpeakerEmbedder

    with tempfile.TemporaryDirectory() as tmp_dir:
        clip_path = Path(tmp_dir) / "clip.wav"
        try:
            clip_duration = write_cluster_clip(meeting_dir, transcript, cluster, clip_path)
        except FileNotFoundError:
            click.echo(
                "Error: retained audio is missing, run enroll from a clip instead.",
                err=True,
            )
            raise SystemExit(1) from None
        except ValueError:
            click.echo(
                f"Error: cluster '{cluster}' has no long mid-run turn to enroll from.",
                err=True,
            )
            raise SystemExit(1) from None

        embedder = SpeakerEmbedder(config.diarization.hf_token)
        try:
            embedding = embedder.embed_file(clip_path)
        except Exception as exc:
            click.echo(f"Error: Failed to compute voiceprint: {exc}", err=True)
            raise SystemExit(1) from None

    return embedding, f"re-embedded clip of {clip_duration:.1f}s"


def run_enroll_cluster(config: Config, directory: str, cluster: str, name: str) -> None:
    """Confirm an enrollment for one diarized cluster of an already-transcribed
    meeting: either a suggest-enrollment candidate or a cluster the user
    identified themselves. Reuses the meeting's persisted cluster embedding when
    available; otherwise cuts and re-embeds a clean reference clip from the
    retained audio (block A1). Never writes into the meeting directory."""
    from clew.speakers.base import VoiceprintDB
    from clew.speakers.enrollment_suggest import load_transcript_result

    dir_path = Path(directory).resolve()
    if not dir_path.is_dir():
        click.echo(f"Error: {dir_path} is not a directory.", err=True)
        raise SystemExit(1)

    name = _validated_voice_name(name)

    try:
        transcript = load_transcript_result(dir_path)
    except FileNotFoundError as exc:
        click.echo(f"Error: {exc}", err=True)
        raise SystemExit(1) from None

    speakers_present = sorted({seg.speaker for seg in transcript.segments if seg.speaker is not None})
    visible_label = _visible_label_for_cluster(dir_path, cluster, speakers_present)
    if visible_label is None:
        present = ", ".join(speakers_present) if speakers_present else "(none)"
        click.echo(
            f"Error: cluster '{cluster}' not found in {dir_path}. Speakers present: {present}",
            err=True,
        )
        raise SystemExit(1)
    cluster = visible_label

    embedding, source_desc = _resolve_cluster_embedding(config, dir_path, transcript, cluster)

    db = VoiceprintDB.load()
    db.upsert(name, embedding)
    db.save()

    sample_count = next((len(vp.embeddings) for vp in db.voiceprints if vp.name == name), 1)
    plural = "" if sample_count == 1 else "s"
    click.echo(
        f"Enrolled '{name}' from cluster {cluster} of {dir_path} ({sample_count} sample{plural} now, {source_desc})"
    )


def run_name_voice(config: Config, directory: str, label: str, name: str) -> None:
    """Give an unnamed voice ("Voix N") of an already-transcribed meeting its real name:
    enroll the meeting's stored vector for that voice, then rewrite only that label's
    speaker headers in the transcript. Every other label, Owner included, is left alone."""
    from clew.speakers.base import VoiceprintDB
    from clew.speakers.enrollment_suggest import _find_transcript_file, load_transcript_result
    from clew.speakers.naming import UNRESOLVED_VOICE_LABEL_RE
    from clew.speakers.voice_naming import record_voice_named, rename_label_in_transcript

    dir_path = Path(directory).resolve()
    if not dir_path.is_dir():
        click.echo(f"Error: {dir_path} is not a directory.", err=True)
        raise SystemExit(1)

    name = _validated_voice_name(name)

    try:
        transcript = load_transcript_result(dir_path)
    except FileNotFoundError as exc:
        click.echo(f"Error: {exc}", err=True)
        raise SystemExit(1) from None

    speakers_present = sorted({seg.speaker for seg in transcript.segments if seg.speaker is not None})
    if label not in speakers_present or not UNRESOLVED_VOICE_LABEL_RE.fullmatch(label):
        present = ", ".join(speakers_present) if speakers_present else "(none)"
        click.echo(
            f"Error: '{label}' is not an unnamed voice of {dir_path}. Speakers present: {present}",
            err=True,
        )
        raise SystemExit(1)

    embedding, source_desc = _resolve_cluster_embedding(config, dir_path, transcript, label)

    db = VoiceprintDB.load()
    db.upsert(name, embedding)
    db.save()

    transcript_path = _find_transcript_file(dir_path)
    renamed = rename_label_in_transcript(transcript_path, label, name)
    record_voice_named(dir_path, label, name)

    sample_count = next((len(vp.embeddings) for vp in db.voiceprints if vp.name == name), 1)
    plural = "" if sample_count == 1 else "s"
    click.echo(
        f"Named '{label}' as '{name}' in {dir_path} "
        f"({renamed} speaker header{'' if renamed == 1 else 's'} rewritten, "
        f"{sample_count} sample{plural} now, {source_desc})"
    )


def run_unenroll(name: str) -> None:
    """Remove an enrolled speaker's voiceprint."""
    from clew.speakers.base import VoiceprintDB

    db = VoiceprintDB.load()
    if db.remove(name):
        db.save()
        click.echo(f"Removed voiceprint for '{name}'")
    else:
        click.echo(f"No enrolled voiceprint found for '{name}'", err=True)
        raise SystemExit(1)


def run_list_enrolled() -> None:
    """List all enrolled speaker names."""
    from clew.speakers.base import VoiceprintDB

    db = VoiceprintDB.load()
    if not db.voiceprints:
        click.echo("No enrolled speakers.")
        return
    for vp in db.voiceprints:
        click.echo(vp.name)


def run_watch(config: Config, sustained_seconds: float) -> None:
    """Watch for sustained mic+output activity together, then record+transcribe+summarize."""
    import subprocess

    from clew.audio.coreaudio import _find_binary

    binary = _find_binary()
    if binary is None:
        click.echo(
            "Error: ownscribe-audio binary not found. Run: bash swift/build.sh",
            err=True,
        )
        raise SystemExit(1)

    click.echo(f"Watching for a meeting to start (mic+output active for {sustained_seconds:.0f}s)...")

    process = subprocess.Popen(
        [str(binary), "watch-activity", "--sustained-seconds", str(sustained_seconds)],
        stdout=subprocess.PIPE,
        text=True,
    )
    detected = False
    try:
        for line in process.stdout:
            if line.strip() == "[MEETING_DETECTED]":
                detected = True
                break
        process.wait(timeout=5)
    finally:
        if process.poll() is None:
            process.terminate()

    if not detected:
        click.echo(
            "Error: watch-activity exited without detecting a meeting.",
            err=True,
        )
        raise SystemExit(1)

    click.echo("Meeting detected — starting recording.\n")
    run_pipeline(config)


def _separate_audio_folder(config: Config, directory: Path) -> Path | None:
    if not config.output.uses_separate_audio_dir:
        return None
    candidate = config.output.resolved_audio_dir / directory.name
    if candidate != directory and candidate.is_dir():
        return candidate
    return None


def _resolve_retained_audio(config: Config, directory: Path) -> Path | None:
    """Find retained audio for a meeting directory, checking a separate audio_dir if configured."""
    audio = _find_audio(directory)
    if audio is None:
        candidate = _separate_audio_folder(config, directory)
        if candidate is not None:
            audio = _find_audio(candidate)
    return audio


def _announce_untranscribed_kept(directories: list[Path]) -> None:
    if not directories:
        return
    click.echo(
        f"Kept the audio of {len(directories)} meeting(s) with no transcript yet "
        "(it is the only copy). Pass --include-untranscribed to purge them too:"
    )
    for directory in directories:
        click.echo(f"  {directory.name}")
    click.echo()


def run_reprocess(config: Config, directory: str) -> None:
    """Force a full re-transcribe+summarize from retained audio, even if output already exists."""
    dir_path = Path(directory).resolve()
    if not dir_path.is_dir():
        click.echo(f"Error: {dir_path} is not a directory.", err=True)
        raise SystemExit(1)

    audio = _resolve_retained_audio(config, dir_path)

    if audio is None:
        click.echo(
            f"Error: No retained audio found in {dir_path}.\n"
            "Reprocessing requires the original recording -- check `keep_recording` "
            "was true when this meeting was recorded.",
            err=True,
        )
        raise SystemExit(1)

    _restore_stashed_outputs(dir_path)
    _stash_outputs_for_reprocess(dir_path)

    click.echo(f"Reprocessing from: {audio}\n")
    previous_sigterm = _raise_on_sigterm_while_reprocessing()
    try:
        finished_in = _do_transcribe_and_summarize(config, audio, dir_path)
    except BaseException:
        _restore_stashed_outputs(dir_path)
        raise
    finally:
        _restore_sigterm(previous_sigterm)
    _discard_stash(finished_in if isinstance(finished_in, Path) else dir_path)


_REPROCESS_STASH_DIRNAME = ".before-reprocess"


def _outputs_replaced_by_reprocess() -> tuple[str, ...]:
    from clew.transcription.mic_bleed import BLEED_FILENAME

    return (
        "transcript.md",
        "transcript.json",
        "summary.md",
        "summary.json",
        SPEAKER_EMBEDDINGS_FILENAME,
        "anchors.json",
        BLEED_FILENAME,
        "transcription_engine.json",
    )


def _stash_outputs_for_reprocess(directory: Path) -> None:
    stash = directory / _REPROCESS_STASH_DIRNAME
    stash.mkdir(exist_ok=True)
    for name in _outputs_replaced_by_reprocess():
        source = directory / name
        if source.exists():
            source.replace(stash / name)


def _restore_stashed_outputs(directory: Path) -> None:
    """Put the pre-reprocess outputs back, discarding whatever a failed run left under the same names.

    A stash that holds nothing means there was nothing to protect, so the new run's partial
    output is left alone."""
    stash = directory / _REPROCESS_STASH_DIRNAME
    if not stash.is_dir():
        return
    names = _outputs_replaced_by_reprocess()
    kept = [name for name in names if (stash / name).exists()]
    if kept:
        for name in names:
            (directory / name).unlink(missing_ok=True)
        for name in kept:
            (stash / name).replace(directory / name)
    shutil.rmtree(stash, ignore_errors=True)


def _discard_stash(directory: Path) -> None:
    shutil.rmtree(directory / _REPROCESS_STASH_DIRNAME, ignore_errors=True)


def _raise_on_sigterm_while_reprocessing():
    if threading.current_thread() is not threading.main_thread():
        return None

    def on_sigterm(signum, frame):
        raise SystemExit(128 + signum)

    return signal.signal(signal.SIGTERM, on_sigterm)


def _restore_sigterm(previous) -> None:
    if previous is not None:
        signal.signal(signal.SIGTERM, previous)


_SUMMARY_MD_HEADER = "# Meeting Summary\n\n"


def _raw_summary_text_for_anchoring(summary_path: Path) -> str:
    """Recover the raw summary text anchor_summary_claims originally ran against.

    format_summary's '# Meeting Summary' header is not reversible through any existing reader:
    _do_transcribe_and_summarize's json path omits it, but run_summarize adds it regardless of
    output.format. Stripping unconditionally (rather than branching on file extension) covers
    both write paths with one rule.
    """
    content = summary_path.read_text()
    if content.startswith(_SUMMARY_MD_HEADER):
        return content[len(_SUMMARY_MD_HEADER) :].rstrip("\n")
    return content


def _load_transcript_result_from_json(text: str):
    """Reconstruct a TranscriptResult from the JSON produced by format_transcript_json."""
    import json

    from clew.transcription.models import Segment, TranscriptResult, Word

    data = json.loads(text)
    segments = [
        Segment(
            text=seg["text"],
            start=seg["start"],
            end=seg["end"],
            speaker=seg.get("speaker"),
            words=[
                Word(
                    text=w["text"],
                    start=w["start"],
                    end=w["end"],
                    speaker=w.get("speaker"),
                    score=w.get("score", 0.0),
                )
                for w in seg.get("words", [])
            ],
        )
        for seg in data.get("segments", [])
    ]
    return TranscriptResult(segments=segments, language=data.get("language", ""), duration=data.get("duration", 0.0))


def _transcript_text_for_summary(transcript_path: Path, content: str) -> str:
    """What the summarizer reads: a markdown transcript as the file holds it, a JSON one as the plain
    text of its segments, the same input _do_transcribe_and_summarize gives it."""
    if transcript_path.suffix != ".json":
        return content
    try:
        return _load_transcript_result_from_json(content).full_text
    except (ValueError, KeyError, TypeError):
        return content


def _transcript_text_for_anchoring(transcript_path: Path) -> str:
    """Reconstruct the timestamped markdown text anchor_summary_claims expects.

    A markdown transcript file is already byte-identical to format_transcript's output, so it is
    read as-is. A JSON transcript is deserialized back into a TranscriptResult and run through
    the same production format_transcript used everywhere else anchoring happens, rather than
    matching against the raw JSON text (which carries no markdown timestamp markers at all).
    """
    import json

    content = transcript_path.read_text()
    if transcript_path.suffix != ".json":
        return content

    from clew.output.markdown import format_transcript

    try:
        result = _load_transcript_result_from_json(content)
    except (json.JSONDecodeError, KeyError, TypeError):
        return content

    return format_transcript(result)


def _backfill_directory(config: Config, dir_path: Path) -> str:
    """Add missing envelope.json/anchors.json to one meeting directory.

    ADD-only: never rewrites or deletes transcript.*, summary.*, or an existing envelope.json /
    anchors.json. Idempotent: a directory that already has both is left untouched. Never runs
    ASR or the LLM -- both derived files are computed from what is already on disk.
    """
    transcript = _find_transcript(dir_path)
    summary = _find_summary(dir_path)
    if transcript is None or summary is None:
        return f"{dir_path.name}: skipped (no transcript+summary)"

    envelope_path = dir_path / "envelope.json"
    anchors_path = dir_path / "anchors.json"
    if envelope_path.exists() and anchors_path.exists():
        return f"{dir_path.name}: skipped (already has envelope.json and anchors.json)"

    added = []

    if not envelope_path.exists():
        audio = _resolve_retained_audio(config, dir_path)
        if audio is not None:
            _generate_and_save_envelope(audio, dir_path)
            if envelope_path.exists():
                added.append("envelope.json")

    if not anchors_path.exists():
        transcript_text = _transcript_text_for_anchoring(transcript)
        summary_text = _raw_summary_text_for_anchoring(summary)
        anchors = anchor_summary_claims(summary_text, transcript_text)
        save_anchors(anchors, dir_path)
        added.append("anchors.json")

    if added:
        return f"{dir_path.name}: added {', '.join(added)}"
    return f"{dir_path.name}: skipped (no retained audio for envelope.json)"


def run_backfill(config: Config, directory: str | None = None) -> None:
    """Add missing envelope.json/anchors.json to meetings that already have transcript+summary.

    Scans every directory under config.output.resolved_dir when directory is omitted. ADD-only
    and idempotent -- see _backfill_directory. Never re-runs ASR or the LLM.
    """
    if directory is not None:
        dir_path = Path(directory).resolve()
        if not dir_path.is_dir():
            click.echo(f"Error: {dir_path} is not a directory.", err=True)
            raise SystemExit(1)
        dirs = [dir_path]
    else:
        base = config.output.resolved_dir
        dirs = sorted(d for d in base.iterdir() if d.is_dir()) if base.is_dir() else []

    if not dirs:
        click.echo("No meetings found to backfill.")
        return

    for dir_path in dirs:
        click.echo(_backfill_directory(config, dir_path))


def run_purge(
    config: Config,
    older_than_days: int | None,
    purge_all: bool,
    dry_run: bool,
    include_untranscribed: bool = False,
) -> None:
    """Delete retained audio according to the retention policy (keep-N-days, forever, or --all)."""
    effective_days = config.output.retention_days if older_than_days is None else older_than_days

    if not purge_all and effective_days <= 0:
        click.echo(
            "Retention policy is 'keep forever' (retention_days=0) and --all was not given.\n"
            "Nothing to purge. Pass --all to remove all retained audio regardless of age, "
            "or set retention_days / --older-than to a positive number of days.",
        )
        return

    base = config.output.resolved_dir
    if not base.is_dir():
        click.echo("No retained audio is eligible for purging.")
        return

    eligible: list[tuple[Path, Path]] = []
    kept_untranscribed: list[Path] = []
    for directory in sorted(d for d in base.iterdir() if d.is_dir()):
        audio = _resolve_retained_audio(config, directory)
        if audio is None:
            continue
        if not purge_all and (time.time() - audio.stat().st_mtime) / 86400 < effective_days:
            continue
        if not include_untranscribed and _find_transcript(directory) is None:
            kept_untranscribed.append(directory)
            continue
        if in_progress_reason(directory, _separate_audio_folder(config, directory)):
            continue
        eligible.append((directory, audio))

    _announce_untranscribed_kept(kept_untranscribed)

    if not eligible:
        click.echo("No retained audio is eligible for purging.")
        return

    for directory, audio in eligible:
        if dry_run:
            click.echo(f"Would remove: {directory}")
            continue
        for retained_path in (audio, *_dual_track_paths(audio)):
            retained_path.unlink(missing_ok=True)
        (directory / SPEAKER_EMBEDDINGS_FILENAME).unlink(missing_ok=True)
        click.echo(f"Removed retained audio: {directory}")

    if dry_run:
        click.echo(f"\n{len(eligible)} meeting(s) would be purged (dry run — nothing deleted).")
    else:
        click.echo(f"\nPurged retained audio from {len(eligible)} meeting(s).")
