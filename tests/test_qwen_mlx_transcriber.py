from __future__ import annotations

from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

import numpy as np
import pytest

from clew.config import Config, TranscriptionConfig
from clew.pipeline import _create_transcriber


def test_qwen_choice_builds_the_local_engine():
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    config = Config()
    config.transcription.engine = "qwen_mlx"
    config.transcription.model = "qwen3-asr-1.7b"
    assert isinstance(_create_transcriber(config), QwenMlxTranscriber)


def test_qwen_aligns_each_detected_language_and_preserves_segments(tmp_path):
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    transcriber = QwenMlxTranscriber(TranscriptionConfig(model="qwen3-asr-0.6b"))
    raw = [
        {"text": "Bonjour", "start": 0, "end": 1, "language": "fr"},
        {"text": "Hello", "start": 1, "end": 2, "language": "en"},
    ]

    def align(segments, model, metadata, audio, **kwargs):
        return {
            "segments": [{**s, "words": [{"word": s["text"], "start": s["start"], "end": s["end"]}]} for s in segments]
        }

    with (
        patch("clew.transcription.audio_io.load_mono_16k", return_value=np.zeros(32000)),
        patch.object(transcriber, "_run_worker", return_value=raw),
        patch.object(transcriber, "_load_align_model", return_value=(Mock(), {})) as load,
        patch("whisperx.align", side_effect=align),
    ):
        result = transcriber._transcribe_inner(tmp_path / "clip.wav", want_diarize=False)
    assert result.language == "fr"
    assert [s.text for s in result.segments] == ["Bonjour", "Hello"]
    assert len(result.segments[1].words) == 1
    assert [c.args[0] for c in load.call_args_list] == ["fr", "en"]


def test_worker_uses_autodetection_and_chunk_time_offsets():
    from clew.transcription.qwen_mlx_worker import transcribe_chunks

    model = Mock()
    model.generate.return_value = SimpleNamespace(text="Bonjour hello", language=["French"])
    rows = list(transcribe_chunks(model, [{"path": "/tmp/clip.wav", "start": 12.0, "end": 20.0}]))
    assert rows[0]["start"] == 12.0
    assert rows[0]["end"] == 20.0
    assert rows[0]["language"] == "fr"
    assert rows[0]["text"] == "Bonjour hello"
    assert "language" not in model.generate.call_args.kwargs


def test_worker_keeps_text_when_language_is_not_detected():
    from clew.transcription.qwen_mlx_worker import transcribe_chunks

    for language in (None, []):
        model = Mock()
        model.generate.return_value = SimpleNamespace(text="Bonjour hello", language=language)
        rows = list(transcribe_chunks(model, [{"path": "/tmp/clip.wav", "start": 0, "end": 1}]))
        assert rows[0]["text"] == "Bonjour hello"
        assert rows[0]["language"] == ""


def _fake_python(tmp_path):
    python = tmp_path / "qwen-venv" / "bin" / "python"
    python.parent.mkdir(parents=True)
    python.write_text("#!/bin/sh\n")
    python.chmod(0o755)
    return python


def _launch_worker(transcriber, rows=None):
    import json
    from unittest.mock import MagicMock

    process = MagicMock()
    lines = rows if rows is not None else [{"text": "Bonjour", "start": 0, "end": 1, "language": "fr"}]
    process.stdout = iter([json.dumps(r) + "\n" for r in lines])
    process.wait.return_value = 0
    with (
        patch("clew.transcription.audio_io.chunk_spans", return_value=[(0, 16000)]),
        patch("subprocess.Popen") as launch,
    ):
        launch.return_value.__enter__.return_value = process
        result = transcriber._run_worker(np.zeros(16000, dtype="float32"))
    return launch, process, result


def test_larger_model_reaches_worker_request_and_provenance(tmp_path):
    import json

    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=str(_fake_python(tmp_path)))
    )
    _, process, rows = _launch_worker(transcriber)
    request = json.loads(process.stdin.write.call_args.args[0])
    assert request["repo"] == "mlx-community/Qwen3-ASR-1.7B-8bit"
    assert "1.7B" in transcriber.engine
    assert rows[0]["text"] == "Bonjour"


def test_worker_runs_in_its_dedicated_environment_without_uv(tmp_path):
    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    python = _fake_python(tmp_path)
    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=str(python))
    )
    launch, _, rows = _launch_worker(transcriber)
    command = launch.call_args.args[0]
    assert command[0] == str(python)
    assert command[1] == "-I"
    assert command[-1].endswith("qwen_mlx_worker.py")
    assert not any(Path(part).name == "uv" or part in ("--with", "--offline") for part in command)
    assert rows[0]["text"] == "Bonjour"


def test_missing_environment_fails_before_launch_and_names_the_setup(tmp_path):
    import pytest

    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    missing = tmp_path / "absent" / "bin" / "python"
    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=str(missing))
    )
    with patch("subprocess.Popen") as launch, pytest.raises(RuntimeError) as error:
        transcriber._run_worker(np.zeros(16000, dtype="float32"))
    launch.assert_not_called()
    assert str(missing) in str(error.value)
    assert "scripts/setup-qwen-mlx.sh" in str(error.value)


def test_configured_environment_reaches_the_launched_worker(tmp_path):
    python = _fake_python(tmp_path)
    config_file = tmp_path / "config.toml"
    config_file.write_text(
        f'[transcription]\nengine = "qwen_mlx"\nmodel = "qwen3-asr-1.7b"\n\n[qwen_mlx]\npython = "{python}"\n'
    )
    with patch("clew.config.CONFIG_PATH", config_file):
        transcriber = _create_transcriber(Config.load())
    launch, _, _ = _launch_worker(transcriber)
    assert launch.call_args.args[0][0] == str(python)


def test_default_environment_is_a_dedicated_venv_outside_the_uv_cache():
    from clew.config import Config

    python = Path(Config().qwen_mlx.python).expanduser()
    assert python.name == "python"
    assert ".cache" not in python.parts


def test_default_environment_agrees_across_dataclass_template_and_setup_script():
    import re
    import tomllib

    from clew.config import DEFAULT_CONFIG_TOML

    script = (Path(__file__).parents[1] / "scripts" / "setup-qwen-mlx.sh").read_text()
    script_venv = re.search(r'VENV="\$\{VENV_ARG:-\$HOME/([^}]+)\}"', script).group(1)
    template = tomllib.loads(DEFAULT_CONFIG_TOML.replace("__BILINGUAL_INITIAL_PROMPT__", ""))
    assert Config().qwen_mlx.python == f"~/{script_venv}/bin/python"
    assert template["qwen_mlx"]["python"] == Config().qwen_mlx.python


def _worker_python_script(tmp_path, body):
    python = tmp_path / "broken-venv" / "bin" / "python"
    python.parent.mkdir(parents=True)
    python.write_text("#!/bin/sh\n" + body)
    python.chmod(0o755)
    return python


def test_worker_crash_surfaces_its_own_stderr(tmp_path):
    import pytest

    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    python = _worker_python_script(
        tmp_path, "cat >/dev/null\necho 'dyld: Library not loaded: libmlx.dylib' >&2\nexit 1\n"
    )
    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=str(python))
    )
    with (
        patch("clew.transcription.audio_io.chunk_spans", return_value=[(0, 16000)]),
        pytest.raises(RuntimeError) as error,
    ):
        transcriber._run_worker(np.zeros(16000, dtype="float32"))
    assert "dyld: Library not loaded: libmlx.dylib" in str(error.value)


def test_worker_error_row_carries_the_exception_message(monkeypatch, capsys):
    import io
    import json
    import sys
    import types

    import pytest

    from clew.transcription.qwen_mlx_worker import main

    fake = types.ModuleType("mlx_audio.stt.utils")

    def load_model(repo):
        raise ModuleNotFoundError("No module named 'miniaudio'")

    fake.load_model = load_model
    monkeypatch.setitem(sys.modules, "mlx_audio", types.ModuleType("mlx_audio"))
    monkeypatch.setitem(sys.modules, "mlx_audio.stt", types.ModuleType("mlx_audio.stt"))
    monkeypatch.setitem(sys.modules, "mlx_audio.stt.utils", fake)
    monkeypatch.setattr(sys, "stdin", io.StringIO(json.dumps({"repo": "r", "chunks": []})))
    with pytest.raises(SystemExit):
        main()
    row = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
    assert row["error"] == "ModuleNotFoundError: No module named 'miniaudio'"


@pytest.mark.parametrize("value", ["", "DIRECTORY"])
def test_a_directory_or_empty_path_is_reported_as_a_missing_environment(tmp_path, value):
    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    configured = str(tmp_path) if value == "DIRECTORY" else value
    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=configured)
    )
    with patch("subprocess.Popen") as launch, pytest.raises(RuntimeError) as error:
        transcriber._run_worker(np.zeros(16000, dtype="float32"))
    launch.assert_not_called()
    assert "scripts/setup-qwen-mlx.sh" in str(error.value)


def test_warmup_reports_a_missing_environment_before_loading_anything(tmp_path):
    from clew.config import QwenMlxConfig
    from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

    transcriber = QwenMlxTranscriber(
        TranscriptionConfig(model="qwen3-asr-1.7b"), qwen_config=QwenMlxConfig(python=str(tmp_path / "none"))
    )
    with patch.object(transcriber, "_load_align_model") as align, pytest.raises(RuntimeError) as error:
        transcriber.prepare_models()
    align.assert_not_called()
    assert "scripts/setup-qwen-mlx.sh" in str(error.value)


def test_worker_requirements_pin_every_package_exactly():
    from clew.transcription.qwen_mlx_transcriber import REQUIREMENTS_FILE

    lines = [line.strip() for line in REQUIREMENTS_FILE.read_text().splitlines() if line.strip()]
    assert "mlx-audio==0.6.1" in lines
    assert "soundfile==0.13.1" in lines
    assert all("==" in line and not line.startswith("#") for line in lines)
    assert len(lines) == len({line.split("==")[0].lower().replace("_", "-") for line in lines})


def test_worker_main_loads_requested_model(monkeypatch, capsys):
    import io
    import json
    import sys
    import types

    from clew.transcription.qwen_mlx_worker import main

    loader = Mock()
    fake = types.ModuleType("mlx_audio.stt.utils")
    fake.load_model = loader
    monkeypatch.setitem(sys.modules, "mlx_audio", types.ModuleType("mlx_audio"))
    monkeypatch.setitem(sys.modules, "mlx_audio.stt", types.ModuleType("mlx_audio.stt"))
    monkeypatch.setitem(sys.modules, "mlx_audio.stt.utils", fake)
    monkeypatch.setattr(
        sys, "stdin", io.StringIO(json.dumps({"repo": "mlx-community/Qwen3-ASR-1.7B-8bit", "chunks": []}))
    )
    main()
    loader.assert_called_once_with("mlx-community/Qwen3-ASR-1.7B-8bit")
