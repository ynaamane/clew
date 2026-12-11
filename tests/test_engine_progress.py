from __future__ import annotations

import json

from clew.progress import JsonProgress
from clew.transcription.engine_progress import EngineProgress


def details(capsys) -> list[str]:
    events = [json.loads(line) for line in capsys.readouterr().err.splitlines()]
    return [event["detail"] for event in events if event["event"] == "detail"]


def test_the_engine_name_is_shown_as_soon_as_transcription_begins(capsys):
    progress = EngineProgress(JsonProgress())
    progress.engine_detail = "Moteur : Qwen3-ASR 1.7B"

    progress.begin("transcribing")

    assert details(capsys) == ["Moteur : Qwen3-ASR 1.7B"]


def test_a_step_detail_is_appended_to_the_engine_name(capsys):
    progress = EngineProgress(JsonProgress())
    progress.engine_detail = "Moteur : Qwen3-ASR 1.7B"

    progress.set_detail("transcribing", "morceau 2/5")

    assert details(capsys) == ["Moteur : Qwen3-ASR 1.7B · morceau 2/5"]


def test_the_engine_name_survives_a_progress_update(capsys):
    progress = EngineProgress(JsonProgress())
    progress.engine_detail = "Moteur : Qwen3-ASR 1.7B"

    progress.update("transcribing", 0.5)

    assert details(capsys) == ["Moteur : Qwen3-ASR 1.7B"]


def test_other_steps_are_passed_through_untouched(capsys):
    progress = EngineProgress(JsonProgress())
    progress.engine_detail = "Moteur : Qwen3-ASR 1.7B"

    progress.set_detail("summarizing", "titre")

    assert details(capsys) == ["titre"]


def test_without_an_engine_name_the_detail_is_just_the_step_detail(capsys):
    progress = EngineProgress(JsonProgress())

    progress.set_detail("transcribing", "morceau 1/2")

    assert details(capsys) == ["morceau 1/2"]


def test_unknown_attributes_reach_the_wrapped_progress(capsys):
    progress = EngineProgress(JsonProgress())

    progress.complete("transcribing")

    events = [json.loads(line) for line in capsys.readouterr().err.splitlines()]
    assert events == [{"event": "complete", "step": "transcribing"}]
