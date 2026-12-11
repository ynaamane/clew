from __future__ import annotations

import contextlib
import json
import sys


def transcribe_chunks(model, chunks):
    for chunk in chunks:
        result = model.generate(chunk["path"], max_tokens=512, temperature=0.0, verbose=False)
        languages = result.language or ""
        language = languages[0] if isinstance(languages, list) and languages else languages
        language = {"French": "fr", "English": "en"}.get(language, "")
        yield {**chunk, "text": result.text.strip(), "language": language}


def main():
    request = json.load(sys.stdin)
    try:
        with contextlib.redirect_stdout(sys.stderr):
            from mlx_audio.stt.utils import load_model

            model = load_model(request.get("repo", "mlx-community/Qwen3-ASR-0.6B-8bit"))
        for row in transcribe_chunks(model, request["chunks"]):
            print(json.dumps(row, ensure_ascii=False), flush=True)
    except Exception as exc:
        print(json.dumps({"error": f"{type(exc).__name__}: {exc}"}), flush=True)
        raise SystemExit(1) from None


if __name__ == "__main__":
    main()
