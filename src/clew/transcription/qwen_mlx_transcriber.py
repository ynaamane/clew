from __future__ import annotations

import json
import os
import subprocess
import tempfile
from pathlib import Path

from clew.config import QwenMlxConfig
from clew.transcription.models import Segment, TranscriptResult, Word
from clew.transcription.whisperx_transcriber import WhisperXTranscriber

REQUIREMENTS_FILE = Path(__file__).with_name("qwen_mlx_requirements.txt")
WORKER_FILE = Path(__file__).with_name("qwen_mlx_worker.py")


QWEN_MODEL_SIZES = {"qwen3-asr-1.7b": "1.7B", "qwen3-asr-0.6b": "0.6B"}


def qwen_model_size(model: str) -> str:
    size = QWEN_MODEL_SIZES.get((model or "").strip().lower())
    if size is None:
        raise ValueError(
            f"Unknown Qwen model {model!r} for engine = 'qwen_mlx'. "
            f"Set [transcription] model to one of: {', '.join(QWEN_MODEL_SIZES)}."
        )
    return size


class QwenMlxTranscriber(WhisperXTranscriber):
    def __init__(self, transcription_config, diarization_config=None, progress=None, qwen_config=None):
        super().__init__(transcription_config, diarization_config, progress=progress)
        self._qwen_config = qwen_config or QwenMlxConfig()
        self._size = qwen_model_size(transcription_config.model)

    @property
    def worker_python(self):
        return Path(self._qwen_config.python).expanduser()

    @property
    def engine(self):
        return f"Qwen3-ASR {self._size} MLX 8bit local"

    @property
    def model_repo(self):
        return f"mlx-community/Qwen3-ASR-{self._size}-8bit"

    def _require_worker_python(self):
        python = self.worker_python
        if not self._qwen_config.python or not python.is_file() or not os.access(python, os.X_OK):
            raise RuntimeError(
                f"Qwen MLX environment not found at {python}. "
                "Create it once with: bash scripts/setup-qwen-mlx.sh (from the clew source folder)"
            )
        return python

    def prepare_models(self, language=None):
        self._require_worker_python()
        self._configure_runtime_env()
        self._progress.begin("preparing_models")
        try:
            for code in ("fr", "en"):
                self._load_align_model(code)
            if self._diar_config and self._diar_config.enabled and self._diar_config.hf_token:
                self._load_diarization_pipeline()
            self._progress.complete("preparing_models")
        except Exception:
            self._progress.fail("preparing_models")
            raise

    def _run_worker(self, audio):
        import soundfile as sf

        from clew.transcription.audio_io import chunk_spans

        python = self._require_worker_python()
        with tempfile.TemporaryDirectory(prefix="clew-qwen-") as folder:
            chunks = []
            for i, (start, end) in enumerate(chunk_spans(audio, 25.0)):
                path = Path(folder) / f"{i:05d}.wav"
                sf.write(path, audio[start:end], 16000, subtype="PCM_16")
                chunks.append({"path": str(path), "start": start / 16000, "end": end / 16000})
            if not chunks:
                return []
            command = [str(python), "-I", str(WORKER_FILE)]
            env = {**os.environ, "HF_HUB_OFFLINE": "1", "HF_HUB_DISABLE_TELEMETRY": "1"}
            with (
                tempfile.TemporaryFile(mode="w+") as errors,
                subprocess.Popen(
                    command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errors, text=True, env=env
                ) as process,
            ):
                process.stdin.write(json.dumps({"chunks": chunks, "repo": self.model_repo}))
                process.stdin.close()
                rows = []
                try:
                    for line in process.stdout:
                        row = json.loads(line)
                        if "error" in row:
                            raise RuntimeError(f"Qwen MLX worker failed: {row['error']}")
                        rows.append(row)
                        self._progress.update("transcribing", 0.65 * len(rows) / len(chunks))
                    if process.wait() != 0:
                        errors.seek(0)
                        tail = "\n".join(errors.read().strip().splitlines()[-8:])
                        raise RuntimeError(
                            f"Qwen MLX worker failed (exit {process.returncode}) using {python}:\n{tail}"
                        )
                except BaseException:
                    process.terminate()
                    process.wait()
                    raise
                if len(rows) != len(chunks):
                    raise RuntimeError("Incomplete Qwen MLX response")
                return rows

    def _transcribe_inner(self, audio_path, want_diarize):
        import whisperx

        from clew.transcription.audio_io import load_mono_16k

        progress = self._progress
        progress.begin("transcribing")
        try:
            audio = load_mono_16k(audio_path)
            raw = self._run_worker(audio)
            segments = []
            characters_by_language: dict[str, int] = {}
            for i, row in enumerate(raw):
                language = row["language"]
                if not row["text"]:
                    continue
                if language:
                    characters_by_language[language] = characters_by_language.get(language, 0) + len(row["text"])
                aligned = [row]
                if language in ("fr", "en"):
                    model, metadata = self._load_align_model(language, step_key="transcribing")
                    aligned = whisperx.align([row], model, metadata, audio, device="cpu", return_char_alignments=False)[
                        "segments"
                    ]
                segments.extend(aligned)
                progress.update("transcribing", 0.65 + 0.35 * (i + 1) / len(raw))
            result = {"segments": segments}
            progress.complete("transcribing")
            if want_diarize and self._diar_config and self._diar_config.hf_token:
                result = self._diarize(audio, result)
            converted = []
            for row in result["segments"]:
                words = [
                    Word(
                        text=w.get("word", ""),
                        start=w.get("start", row["start"]),
                        end=w.get("end", row["end"]),
                        speaker=w.get("speaker"),
                        score=w.get("score", 0.0),
                    )
                    for w in row.get("words", [])
                ]
                converted.append(
                    Segment(
                        text=row["text"], start=row["start"], end=row["end"], speaker=row.get("speaker"), words=words
                    )
                )
            dominant_language = max(characters_by_language, key=characters_by_language.get, default="")
            return TranscriptResult(segments=converted, language=dominant_language, duration=len(audio) / 16000)
        except Exception:
            progress.fail("transcribing")
            raise
