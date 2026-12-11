"""build-app.sh must never pkill the installed app while a meeting is being recorded or transcribed."""

from __future__ import annotations

import os
import subprocess
import uuid
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
GUARD = ROOT / "scripts" / "live-work-guard.sh"


def _run_guard(
    tmp_path: Path,
    *args: str,
    config: str | None = None,
    pattern: str | None = None,
    use_default_pattern: bool = False,
):
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    env = {
        **os.environ,
        "HOME": str(home),
        "LIVE_WORK_PROCESS_PATTERN": pattern or f"no-such-process-{uuid.uuid4().hex}",
    }
    env.pop("CLEW_OUTPUT_DIR", None)
    if use_default_pattern:
        env.pop("LIVE_WORK_PROCESS_PATTERN")
    env["CLEW_CONFIG_FILE"] = str(tmp_path / "absent.toml")
    if config is not None:
        config_file = tmp_path / "config.toml"
        config_file.write_text(config)
        env["CLEW_CONFIG_FILE"] = str(config_file)
    return subprocess.run(["bash", str(GUARD), *args], capture_output=True, text=True, env=env, timeout=30)


def test_an_idle_library_lets_the_script_continue(tmp_path):
    library = tmp_path / "lib"
    (library / "2026-01-01_0900_done").mkdir(parents=True)
    (library / "2026-01-01_0900_done" / "recording.wav").write_bytes(b"x")

    result = _run_guard(tmp_path, str(library))

    assert result.returncode == 0, result.stderr


@pytest.mark.parametrize("relative", ["recording.wav.mic.tmp.wav", "2026-01-01_0900_live/recording.wav.sys.tmp.wav"])
def test_a_temporary_capture_blocks_the_replacement(tmp_path, relative):
    library = tmp_path / "lib"
    live = library / relative
    live.parent.mkdir(parents=True)
    live.write_bytes(b"x")

    result = _run_guard(tmp_path, str(library))

    assert result.returncode == 1
    assert "recording is in progress" in result.stderr


def test_a_running_transcription_blocks_the_replacement(tmp_path):
    marker = f"clew-guard-test-{uuid.uuid4().hex}"
    child = subprocess.Popen(["bash", "-c", f"exec -a {marker} sleep 30"])
    try:
        library = tmp_path / "lib"
        library.mkdir()

        result = _run_guard(tmp_path, str(library), pattern=marker)

        assert result.returncode == 1
        assert "transcription is running" in result.stderr
    finally:
        child.kill()
        child.wait()


@pytest.mark.parametrize("subcommand", ["resume", "reprocess", "transcribe", "summarize", "name-voice"])
def test_the_default_pattern_recognises_every_command_the_app_launches(tmp_path, subcommand):
    child = subprocess.Popen(["bash", "-c", f"exec -a '/opt/clew-src/.venv/bin/clew {subcommand} /x' sleep 30"])
    try:
        library = tmp_path / "lib"
        library.mkdir()

        result = _run_guard(tmp_path, str(library), use_default_pattern=True)

        assert result.returncode == 1, result.stderr
        assert "transcription is running" in result.stderr
    finally:
        child.kill()
        child.wait()


def test_the_library_is_read_from_the_config_with_the_tilde_expanded(tmp_path):
    home = tmp_path / "home"
    live = home / "meetings" / "2026-01-01_0900_live" / "recording.wav.mic.tmp.wav"
    live.parent.mkdir(parents=True)
    live.write_bytes(b"x")

    result = _run_guard(tmp_path, config='[output]\ndir = "~/meetings"\n')

    assert result.returncode == 1, result.stderr
    assert "recording is in progress" in result.stderr


def test_build_app_asks_the_guard_before_it_quits_the_installed_app():
    script = (ROOT / "swift" / "build-app.sh").read_text()

    guard = script.index("live-work-guard.sh")
    quit_app = script.index('pkill -f "$MENUBAR_BIN"')
    assert guard < quit_app
    assert "FORCE_QUIT" in script
