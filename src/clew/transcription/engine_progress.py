from __future__ import annotations

from clew.progress import NullProgress


class EngineProgress:
    def __init__(self, progress=None):
        self._progress = progress or NullProgress()
        self.engine_detail = ""

    def __getattr__(self, name):
        return getattr(self._progress, name)

    def begin(self, key):
        self._progress.begin(key)
        if key == "transcribing":
            self.set_detail(key, None)

    def update(self, key, fraction):
        self._progress.update(key, fraction)
        if key == "transcribing":
            self.set_detail(key, None)

    def set_detail(self, key, text):
        if key == "transcribing" and self.engine_detail:
            text = f"{self.engine_detail} · {text}" if text else self.engine_detail
        self._progress.set_detail(key, text)
