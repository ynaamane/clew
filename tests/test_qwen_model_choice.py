from __future__ import annotations

import pytest

from clew.config import Config, TranscriptionConfig
from clew.pipeline import _create_transcriber
from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber


def _transcriber(model: str) -> QwenMlxTranscriber:
    return QwenMlxTranscriber(TranscriptionConfig(model=model))


class TestEveryAcceptedSpellingPicksTheSizeItNames:
    @pytest.mark.parametrize(
        "spelling",
        ["qwen3-asr-1.7b", "Qwen3-ASR-1.7B", "qwen3-asr-1.7B", "QWEN3-ASR-1.7B", "  qwen3-asr-1.7b  "],
    )
    def test_the_larger_model(self, spelling):
        transcriber = _transcriber(spelling)
        assert transcriber.engine == "Qwen3-ASR 1.7B MLX 8bit local"
        assert transcriber.model_repo == "mlx-community/Qwen3-ASR-1.7B-8bit"

    @pytest.mark.parametrize("spelling", ["qwen3-asr-0.6b", "Qwen3-ASR-0.6B", "QWEN3-ASR-0.6b"])
    def test_the_smaller_model(self, spelling):
        transcriber = _transcriber(spelling)
        assert transcriber.engine == "Qwen3-ASR 0.6B MLX 8bit local"
        assert transcriber.model_repo == "mlx-community/Qwen3-ASR-0.6B-8bit"


class TestAnythingElseIsRefusedNotRunAsTheSmallModel:
    @pytest.mark.parametrize(
        "model", ["large-v3", "gpt-4o-transcribe", "qwen3-asr-1.8b", "qwen3-asr", "", "whisper-large-v3"]
    )
    def test_the_constructor_names_the_accepted_ids(self, model):
        with pytest.raises(ValueError) as error:
            _transcriber(model)

        message = str(error.value)
        assert repr(model) in message
        assert "qwen3-asr-1.7b" in message
        assert "qwen3-asr-0.6b" in message

    def test_the_dataclass_default_is_a_whisper_model_and_is_refused_for_qwen(self):
        with pytest.raises(ValueError):
            QwenMlxTranscriber(TranscriptionConfig())


class TestThePipelineTurnsTheRefusalIntoAReadableExit:
    def test_a_qwen_engine_with_a_whisper_model_stops_with_a_message(self, capsys):
        config = Config()
        config.transcription.engine = "qwen_mlx"
        config.transcription.model = "large-v3"

        with pytest.raises(SystemExit) as stop:
            _create_transcriber(config)

        assert stop.value.code == 1
        error = capsys.readouterr().err
        assert "large-v3" in error
        assert "qwen3-asr-1.7b" in error
        assert "Traceback" not in error

    def test_a_valid_choice_builds_the_transcriber(self):
        config = Config()
        config.transcription.engine = "qwen_mlx"
        config.transcription.model = "Qwen3-ASR-1.7B"

        assert _create_transcriber(config).engine == "Qwen3-ASR 1.7B MLX 8bit local"
