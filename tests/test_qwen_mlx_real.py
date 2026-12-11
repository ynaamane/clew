from __future__ import annotations

import shutil
import subprocess

import pytest

from clew.config import Config, QwenMlxConfig
from clew.pipeline import _create_transcriber

pytestmark = [pytest.mark.hardware, pytest.mark.macos]


def _production_config():
    config = Config()
    config.transcription.engine = "qwen_mlx"
    config.transcription.model = "qwen3-asr-0.6b"
    config.qwen_mlx = QwenMlxConfig()
    return config


def test_shipped_worker_environment_transcribes_real_speech(tmp_path, monkeypatch):
    from clew.transcription.audio_io import load_mono_16k

    transcriber = _create_transcriber(_production_config())
    assert transcriber.worker_python.is_file(), f"run scripts/setup-qwen-mlx.sh: no {transcriber.worker_python}"
    if (
        shutil.which("say") is None
        or "Thomas " not in subprocess.run(["say", "-v", "?"], capture_output=True, text=True).stdout
    ):
        pytest.skip("the French voice Thomas is needed to generate the speech stimulus")
    speech = tmp_path / "speech.wav"
    subprocess.run(
        ["say", "-v", "Thomas", "-o", str(speech), "--data-format=LEI16@16000", "Bonjour, nous parlons du budget."],
        check=True,
    )
    audio = load_mono_16k(speech)
    monkeypatch.setenv("PATH", "/usr/bin:/bin")

    rows = transcriber._run_worker(audio)

    text = " ".join(row["text"] for row in rows).lower()
    assert "budget" in text
    assert rows[0]["language"] == "fr"
