from __future__ import annotations

import types
from pathlib import Path
from unittest import mock

import pytest

from clew.config import DiarizationConfig
from clew.speakers.voice_model import (
    DIARIZATION_REPO,
    STATUS_MODEL_MISSING,
    STATUS_NO_TOKEN,
    STATUS_OFF,
    STATUS_READY,
    diarization_snapshot_dir,
    hub_cache_dir,
    voice_recognition_status,
)


def _install_snapshot(hub: Path, revision: str = "abc123", *, complete: bool = True) -> Path:
    snapshot = hub / f"models--{DIARIZATION_REPO.replace('/', '--')}" / "snapshots" / revision
    snapshot.mkdir(parents=True)
    (snapshot / "config.yaml").write_text("version: 4\n")
    if complete:
        (snapshot / "segmentation").mkdir()
        (snapshot / "embedding").mkdir()
    return snapshot


class TestHubCacheDir:
    def test_hub_cache_variable_wins(self, tmp_path):
        env = {"HF_HUB_CACHE": str(tmp_path / "a"), "HF_HOME": str(tmp_path / "b")}

        assert hub_cache_dir(env) == tmp_path / "a"

    def test_hf_home_uses_its_hub_subfolder(self, tmp_path):
        assert hub_cache_dir({"HF_HOME": str(tmp_path)}) == tmp_path / "hub"

    def test_default_is_the_user_cache(self):
        assert hub_cache_dir({}) == Path("~/.cache/huggingface/hub").expanduser()


class TestDiarizationSnapshotDir:
    def test_absent_cache_is_none(self, tmp_path):
        assert diarization_snapshot_dir(tmp_path / "nothing") is None

    def test_complete_snapshot_is_found(self, tmp_path):
        snapshot = _install_snapshot(tmp_path)

        assert diarization_snapshot_dir(tmp_path) == snapshot

    def test_a_snapshot_missing_its_embedding_model_is_not_usable(self, tmp_path):
        snapshot = _install_snapshot(tmp_path)
        (snapshot / "embedding").rmdir()

        assert diarization_snapshot_dir(tmp_path) is None

    def test_a_snapshot_without_its_config_is_not_usable(self, tmp_path):
        snapshot = _install_snapshot(tmp_path)
        (snapshot / "config.yaml").unlink()

        assert diarization_snapshot_dir(tmp_path) is None

    def test_an_unrelated_model_in_the_cache_is_not_mistaken_for_it(self, tmp_path):
        other = tmp_path / "models--someone--else" / "snapshots" / "x"
        other.mkdir(parents=True)
        (other / "config.yaml").write_text("x")
        (other / "segmentation").mkdir()
        (other / "embedding").mkdir()

        assert diarization_snapshot_dir(tmp_path) is None

    def test_the_revision_the_main_ref_points_to_is_preferred(self, tmp_path):
        old = _install_snapshot(tmp_path, "old")
        current = _install_snapshot(tmp_path, "current")
        refs = old.parent.parent / "refs"
        refs.mkdir()
        (refs / "main").write_text("old")

        assert diarization_snapshot_dir(tmp_path) == old
        assert current.exists()


class TestVoiceRecognitionStatus:
    def test_disabled_is_off_even_with_a_token_and_a_model(self, tmp_path):
        _install_snapshot(tmp_path)

        status = voice_recognition_status(DiarizationConfig(enabled=False, hf_token="t"), tmp_path)

        assert status == STATUS_OFF

    def test_enabled_without_token_is_no_token(self, tmp_path):
        _install_snapshot(tmp_path)

        assert voice_recognition_status(DiarizationConfig(enabled=True), tmp_path) == STATUS_NO_TOKEN

    def test_enabled_with_token_but_no_model_on_disk_is_model_missing(self, tmp_path):
        assert voice_recognition_status(DiarizationConfig(enabled=True, hf_token="t"), tmp_path) == STATUS_MODEL_MISSING

    def test_enabled_with_token_and_model_is_ready(self, tmp_path):
        _install_snapshot(tmp_path)

        assert voice_recognition_status(DiarizationConfig(enabled=True, hf_token="t"), tmp_path) == STATUS_READY


class TestDiarizationPipelineLoadsFromTheLocalSnapshot:
    def _load(self, hub: Path):
        import torch  # noqa: F401

        from clew.config import TranscriptionConfig
        from clew.transcription.whisperx_transcriber import WhisperXTranscriber

        class _Progress:
            def __getattr__(self, _name):
                return lambda *a, **k: None

        diar = DiarizationConfig(enabled=True, hf_token="hf_test_token")
        transcriber = WhisperXTranscriber(TranscriptionConfig(), diar, progress=_Progress())
        fake_pipeline = mock.MagicMock(return_value=mock.sentinel.model)

        def passthrough(_step_key, _label, fn, *args, **kwargs):
            return fn(*args, **kwargs)

        with (
            mock.patch.dict(
                "sys.modules", {"whisperx.diarize": types.SimpleNamespace(DiarizationPipeline=fake_pipeline)}
            ),
            mock.patch.object(transcriber, "_capture_download_output", side_effect=passthrough),
            mock.patch.dict("os.environ", {"HF_HUB_CACHE": str(hub)}),
        ):
            transcriber._load_diarization_pipeline()
        return fake_pipeline.call_args.kwargs

    def test_an_installed_snapshot_is_loaded_by_path_so_no_network_is_needed(self, tmp_path):
        snapshot = _install_snapshot(tmp_path)

        kwargs = self._load(tmp_path)

        assert kwargs["model_name"] == str(snapshot)

    def test_without_a_snapshot_the_hub_name_is_left_to_the_library_default(self, tmp_path):
        kwargs = self._load(tmp_path)

        assert "model_name" not in kwargs

    @pytest.mark.parametrize("revision", ["abc", "def"])
    def test_the_token_is_still_passed(self, tmp_path, revision):
        _install_snapshot(tmp_path, revision)

        assert self._load(tmp_path)["token"] == "hf_test_token"


class TestTheRepoIsTheOneDiarizationActuallyLoads:
    def test_the_repo_looked_for_on_disk_is_the_library_default_the_pipeline_would_download(self):
        import inspect

        import torch  # noqa: F401
        from whisperx.diarize import DiarizationPipeline

        assert f'"{DIARIZATION_REPO}"' in inspect.getsource(DiarizationPipeline.__init__)
