from __future__ import annotations

import json
import subprocess
import tomllib
from pathlib import Path
from unittest.mock import Mock, patch

import pytest
from click.testing import CliRunner

from clew.config import DEFAULT_CONFIG_TOML, Config, _merge_toml
from clew.transcription.models import Segment, TranscriptResult

RETIRED_ENGINE = "secure" + "gpt"

LEGACY_TOML = f"""\
[transcription]
model = "large-v3"
engine = "{RETIRED_ENGINE}"

[{RETIRED_ENGINE}]
model = "invented-cloud-model"
python = "~/invented/.venv/bin/python"
env_file = "~/.config/clew/{RETIRED_ENGINE}.env"
chunk_seconds = 25.0
concurrency = 4

[speaker_labeling]
enabled = true
model = "invented-labeling-model"
max_output_tokens = 1000

[diarization]
enabled = false
"""

SHIPPED_SCOPES = ["src", "swift/Sources", "swift/Tests", "tests", "docs", "scripts", "README.md", "CLAUDE.md"]


def legacy_config() -> Config:
    return _merge_toml(Config(), tomllib.loads(LEGACY_TOML))


class TestLegacyConfigStillLoads:
    def test_a_real_legacy_file_loads_through_config_load_and_runs_the_local_default(self, tmp_path, monkeypatch):
        config_file = tmp_path / "config.toml"
        config_file.write_text(LEGACY_TOML)
        monkeypatch.setattr("clew.config.CONFIG_PATH", config_file)

        config = Config.load()

        assert config.transcription.engine == "qwen_mlx"
        assert config.transcription.model == "qwen3-asr-1.7b"
        assert isinstance(config.engine_notice, str)
        assert "\n" not in config.engine_notice
        assert RETIRED_ENGINE in config.engine_notice
        assert "Qwen3-ASR 1.7B" in config.engine_notice

    def test_the_local_default_runs_the_one_point_seven_b_repo_not_the_small_one(self, tmp_path, monkeypatch):
        from clew.transcription.qwen_mlx_transcriber import QwenMlxTranscriber

        config = legacy_config()
        transcriber = QwenMlxTranscriber(config.transcription, qwen_config=config.qwen_mlx)

        assert transcriber.model_repo.endswith("1.7B-8bit")

    @pytest.mark.parametrize("engine", [RETIRED_ENGINE, "an-engine-nobody-built", ""])
    def test_any_engine_outside_the_local_ones_falls_back_to_qwen_with_one_notice(self, engine):
        config = _merge_toml(Config(), {"transcription": {"engine": engine, "model": "large-v3"}})

        assert config.transcription.engine == "qwen_mlx"
        assert config.transcription.model == "qwen3-asr-1.7b"
        assert config.engine_notice is not None

    @pytest.mark.parametrize(
        "engine,model", [("whisperx", "large-v3"), ("canary_mlx", "x"), ("qwen_mlx", "qwen3-asr-0.6b")]
    )
    def test_the_local_engines_are_left_exactly_as_configured(self, engine, model):
        config = _merge_toml(Config(), {"transcription": {"engine": engine, "model": model}})

        assert (config.transcription.engine, config.transcription.model) == (engine, model)
        assert config.engine_notice is None

    def test_a_file_without_a_transcription_section_keeps_the_dataclass_default_and_no_notice(self):
        config = _merge_toml(Config(), {"audio": {"mic": True}})

        assert config.transcription.engine == "whisperx"
        assert config.engine_notice is None

    def test_a_current_engine_next_to_orphan_legacy_sections_loads_untouched_without_a_notice(self):
        current = LEGACY_TOML.replace(f'engine = "{RETIRED_ENGINE}"', 'engine = "qwen_mlx"').replace(
            'model = "large-v3"', 'model = "qwen3-asr-1.7b"'
        )

        config = _merge_toml(Config(), tomllib.loads(current))

        assert (config.transcription.engine, config.transcription.model) == ("qwen_mlx", "qwen3-asr-1.7b")
        assert config.engine_notice is None

    def test_the_retired_sections_are_read_and_dropped(self):
        config = legacy_config()

        assert not hasattr(config, RETIRED_ENGINE)
        assert not hasattr(config, "speaker_labeling")

    def test_the_shipped_default_config_names_neither_retired_section(self):
        parsed = tomllib.loads(DEFAULT_CONFIG_TOML)

        assert RETIRED_ENGINE not in DEFAULT_CONFIG_TOML.lower()
        assert RETIRED_ENGINE not in parsed
        assert "speaker_labeling" not in parsed


def fake_transcriber() -> Mock:
    transcriber = Mock(engine="Qwen3-ASR 1.7B MLX 8bit local", last_speaker_embeddings={})
    transcriber.transcribe.return_value = TranscriptResult(
        segments=[Segment(text="Bonjour tout le monde", start=0, end=2)], language="fr", duration=2
    )
    return transcriber


def forbidden_subprocess(*_args, **_kwargs):
    raise AssertionError("no child process may run: the transcript is final once the engine returns")


class TestPipelineRunsWithoutAnyLabelingPass:
    def run_pipeline(self, config: Config, folder: Path) -> None:
        from clew.pipeline import _do_transcribe_and_summarize

        config.summarization.enabled = False
        config.progress_mode = "json"
        with (
            patch("clew.pipeline._create_transcriber", return_value=fake_transcriber()),
            patch("clew.pipeline._generate_and_save_envelope"),
            patch("subprocess.run", side_effect=forbidden_subprocess) as run,
            patch("subprocess.Popen", side_effect=forbidden_subprocess) as popen,
        ):
            _do_transcribe_and_summarize(config, folder / "clip.wav", folder, summarize=False)
        assert run.call_count == 0 and popen.call_count == 0

    def test_a_legacy_labeling_config_writes_the_transcript_and_no_sidecar(self, tmp_path):
        self.run_pipeline(legacy_config(), tmp_path)

        assert "Bonjour tout le monde" in (tmp_path / "transcript.md").read_text()
        assert json.loads((tmp_path / "transcription_engine.json").read_text())["engine"].startswith("Qwen3-ASR")
        assert not (tmp_path / "speaker_labels.json").exists()

    def test_a_stale_sidecar_from_the_old_pass_is_removed_by_a_fresh_transcription(self, tmp_path):
        (tmp_path / "speaker_labels.json").write_text(json.dumps({"source": "llm", "participants": []}))

        self.run_pipeline(Config(), tmp_path)

        assert not (tmp_path / "speaker_labels.json").exists()

    def test_the_notice_is_printed_once_on_stderr(self, tmp_path, capsys):
        self.run_pipeline(legacy_config(), tmp_path)

        lines = [line for line in capsys.readouterr().err.splitlines() if "no longer supported" in line]
        assert len(lines) == 1
        assert RETIRED_ENGINE in lines[0]

    def test_a_current_config_prints_no_notice(self, tmp_path, capsys):
        self.run_pipeline(Config(), tmp_path)

        assert "no longer supported" not in capsys.readouterr().err

    def test_reprocess_clears_the_stale_sidecar_through_the_real_entry_point(self, tmp_path):
        from clew.pipeline import run_reprocess

        (tmp_path / "recording.wav").write_bytes(b"RIFF")
        (tmp_path / "speaker_labels.json").write_text(json.dumps({"source": "llm", "participants": []}))
        config = legacy_config()
        config.summarization.enabled = False
        config.progress_mode = "json"
        with (
            patch("clew.pipeline._create_transcriber", return_value=fake_transcriber()),
            patch("clew.pipeline._generate_and_save_envelope"),
            patch("subprocess.run", side_effect=forbidden_subprocess),
        ):
            run_reprocess(config, str(tmp_path))

        assert not (tmp_path / "speaker_labels.json").exists()
        assert "Bonjour tout le monde" in (tmp_path / "transcript.md").read_text()

    def test_warmup_prints_the_same_single_notice(self, capsys):
        from clew.pipeline import run_warmup

        config = legacy_config()
        config.summarization.enabled = False
        config.progress_mode = "json"
        with patch("clew.pipeline._create_transcriber", return_value=fake_transcriber()):
            run_warmup(config)

        lines = [line for line in capsys.readouterr().err.splitlines() if "no longer supported" in line]
        assert len(lines) == 1


class TestCommandLine:
    def invoke(self, args: list[str], config: Config | None = None):
        with patch("clew.cli.Config.load", return_value=config or Config()):
            return CliRunner().invoke(self.cli(), args)

    @staticmethod
    def cli():
        from clew.cli import cli

        return cli

    def test_the_label_speakers_command_is_gone(self, tmp_path):
        result = self.invoke(["label-speakers", str(tmp_path)])

        assert result.exit_code == 2
        assert "No such command" in result.output

    def test_the_cloud_model_flag_of_reprocess_is_gone(self, tmp_path):
        result = self.invoke(["reprocess", "--" + RETIRED_ENGINE + "-model", "any", str(tmp_path)])

        assert result.exit_code == 2
        assert "No such option" in result.output

    @pytest.mark.parametrize(
        "model,engine", [("medium", "whisperx"), ("qwen3-asr-0.6b", "qwen_mlx"), ("qwen3-asr-1.7b", "qwen_mlx")]
    )
    def test_the_local_choice_works_from_a_legacy_config_and_drops_its_notice(self, tmp_path, model, engine):
        with patch("clew.pipeline.run_reprocess") as run:
            result = self.invoke(["reprocess", "--local-model", model, str(tmp_path)], config=legacy_config())

        assert result.exit_code == 0, result.output
        actual = run.call_args.args[0]
        assert (actual.transcription.engine, actual.transcription.model) == (engine, model)
        assert actual.engine_notice is None

    def test_reprocess_without_a_choice_keeps_the_legacy_notice_for_the_pipeline_to_print(self, tmp_path):
        with patch("clew.pipeline.run_reprocess") as run:
            result = self.invoke(["reprocess", str(tmp_path)], config=legacy_config())

        assert result.exit_code == 0, result.output
        assert run.call_args.args[0].engine_notice is not None


def test_no_shipped_file_names_the_retired_engine():
    root = Path(__file__).resolve().parents[1]
    listing = subprocess.run(
        ["git", "ls-files", "-co", "--exclude-standard", "--", *SHIPPED_SCOPES],
        cwd=root,
        capture_output=True,
        text=True,
    )
    if listing.returncode != 0:
        pytest.skip("not a git checkout")
    offenders = [
        name
        for name in listing.stdout.splitlines()
        if (root / name).is_file() and RETIRED_ENGINE in (root / name).read_text(errors="ignore").lower()
    ]
    assert offenders == []
