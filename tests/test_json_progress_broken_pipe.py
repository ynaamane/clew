"""A transcription started by the app must outlive the app.

The menu-bar app reads the JSON progress lines from a pipe. When the app quits or is replaced mid
transcription the read end closes, the next progress write raises BrokenPipeError, and the whole
pipeline used to die with exit code 120 after the audio was already recorded.
"""

from __future__ import annotations

import os
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

import clew
from clew.progress import JsonProgress

SRC = Path(clew.__file__).resolve().parent.parent


class _BrokenStream:
    def __init__(self, error: Exception) -> None:
        self.error = error
        self.writes = 0

    def write(self, _text: str) -> int:
        self.writes += 1
        raise self.error

    def flush(self) -> None:
        raise self.error


@pytest.mark.parametrize("error", [BrokenPipeError(32, "Broken pipe"), OSError(9, "Bad file descriptor")])
def test_a_closed_stream_never_raises_into_the_pipeline(error):
    progress = JsonProgress()
    progress._stream = _BrokenStream(error)

    progress.begin("transcription")
    progress.update("transcription", 0.5)
    progress.set_detail("transcription", "x")
    progress.complete("transcription")
    progress.fail("transcription")


def test_a_closed_stream_is_not_written_to_again():
    progress = JsonProgress()
    stream = _BrokenStream(BrokenPipeError(32, "Broken pipe"))
    progress._stream = stream

    progress.begin("a")
    progress.update("a", 0.1)
    progress.update("a", 0.2)

    assert stream.writes == 1


def _run_child_whose_parent_closes_the_pipe(tmp_path: Path) -> tuple[int, str, str]:
    marker = tmp_path / "marker.txt"
    child = tmp_path / "child.py"
    child.write_text(
        textwrap.dedent(
            """
            import sys, time
            from clew.progress import JsonProgress

            progress = JsonProgress()
            progress.begin("transcription")
            time.sleep(1.0)
            for step in range(5):
                progress.update("transcription", step / 5)
                progress.set_detail("transcription", "chunk %d" % step)
            progress.complete("transcription")
            progress.fail("transcription")
            open(sys.argv[1], "w").write("transcription_completed")
            """
        )
    )
    env = {**os.environ, "PYTHONPATH": str(SRC)}
    process = subprocess.Popen(
        [sys.executable, str(child), str(marker)],
        stderr=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        env=env,
    )
    assert process.stderr is not None
    first_event = process.stderr.readline()
    process.stderr.close()
    returncode = process.wait(timeout=60)
    outcome = marker.read_text() if marker.exists() else "no marker"
    return returncode, outcome, first_event.decode()


def test_the_real_progress_class_survives_the_parent_closing_the_pipe(tmp_path):
    returncode, outcome, first_event = _run_child_whose_parent_closes_the_pipe(tmp_path)

    assert '"event": "begin"' in first_event, "the child never produced the first event the parent waits for"
    assert outcome == "transcription_completed", outcome
    assert returncode == 0, "exit 120 is Python failing to flush stderr at shutdown: the transcript would be lost"
