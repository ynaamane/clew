# Clew

*Clew is the thread through every meeting you attended. Pull it, and see what connects.*

Local-first meeting recording, transcription and summarization for macOS: a CLI and a native
menu-bar app. Audio, transcripts, voiceprints and summaries stay on your machine: no cloud,
no bots, no account.

[![License: PolyForm Noncommercial](https://img.shields.io/badge/license-PolyForm%20Noncommercial-orange.svg)](LICENSE.md)
[![Python 3.12+](https://img.shields.io/badge/python-3.12+-blue.svg)](https://www.python.org/downloads/)

<p align="center">
  <img src="docs/demo-pipeline.gif" alt="Clew recording and summarizing a meeting" width="750">
  <br><img src="docs/demo-ask.gif" alt="Clew answering a natural-language question across past meetings" width="700">
</p>

## What it does

- **System audio capture**: a native CoreAudio process tap (macOS 14.2+), with no virtual audio driver and no Screen Recording permission.
- **Your microphone on its own track** (`--mic`). When your speakers leak the other participants into your mic, those echoed lines are set aside in `mic_bleed.json` instead of being printed twice under your name.
- **Local transcription**: WhisperX by default, or Qwen3-ASR 1.7B / 0.6B on Apple Silicon through MLX, in its own pinned environment ([docs/local-transcription.md](docs/local-transcription.md)). Every engine runs on-device.
- **Voices from the audio, not guessed by an LLM**: your mic is always `Owner` (*Moi* in the app). With the optional pyannote model installed, the other participants are split by voice and matched against the voiceprints you enrolled; unknown voices become `Voix 1`, `Voix 2` in each meeting, and naming one once (`clew name-voice`, or *Nommer…* in the app) lets every later meeting recognise it. Without the model, their lines stay `Unknown`.
- **Local summaries**: structured meeting notes from a built-in model (Phi-4-mini), or Ollama, LM Studio, or any OpenAI-compatible server. Each key point links back to the transcript timestamps it came from (claim anchoring).
- **Ask your meetings**: natural-language questions across every past meeting, answered with quotes.
- **A meeting library for AI agents**: `clew list`, `show`, `search` and `index`, plus a read-only MCP server (`clew.mcp_server`), let Claude Code and its subagents find and read any transcript. `clew delete` moves a meeting to the Trash ([docs/advanced.md](docs/advanced.md#meeting-library-cli-and-mcp)).
- **The macOS app**: a library window with search, an inspector for the summary, the voices and the audio tracks, an envelope strip of the recording, a record button, and a system-wide mic mute (⌘⇧M) that is verified against the hardware. The interface is in French.
- **One command**: run `clew`, press Ctrl+C when the meeting ends, get a transcript and a summary. Recording also stops by itself after 5 minutes of silence (configurable).

## Install

### CLI

Requires macOS 14.2+, Python 3.12+, [uv](https://docs.astral.sh/uv/), ffmpeg
(`brew install ffmpeg`) and the Xcode Command Line Tools. Clew is not on PyPI (the name
`clew` belongs to an unrelated package), so install it from a checkout of this repository:

```bash
git clone https://github.com/ynaamane/clew ~/meeting-scribe   # the path the app looks for
cd ~/meeting-scribe
bash swift/build.sh                     # builds the audio capture helper, needed to record
uv sync
bash scripts/setup-qwen-mlx.sh          # optional: the Qwen3-ASR engine on Apple Silicon
uv tool install --editable .            # optional: a global `clew` command
```

### The app

Requires **macOS 26+** and the checkout above: the app is a front end that runs the CLI
from `~/meeting-scribe/.venv`. Download `Clew.app.zip` from the [latest release](https://github.com/ynaamane/clew/releases/latest),
unzip it and move `Clew.app` to `/Applications`. The build is self-signed and not notarized:
on first launch macOS refuses to open it, so go to **System Settings → Privacy & Security**
and click **Open Anyway** once. To build it yourself instead, run `bash swift/build-app.sh`
(see [BUILD.md](BUILD.md)).

### Voice recognition (optional)

Splitting the other participants by voice needs the pyannote diarization model, downloaded
once with a free Hugging Face token:

```bash
HF_TOKEN=hf_... bash scripts/setup-voice-models.sh
```

Then turn on *Distinguer les voix* in the app's Settings, or set `[diarization] enabled = true`
in the config.

Other summarization backends, Homebrew, and the full list of requirements and permissions:
[docs/configuration.md](docs/configuration.md).

## Quickstart

```bash
clew                                              # record system audio, Ctrl+C to stop
clew --mic --diarize                              # also record your mic and split the voices
clew ask "what did we decide about the budget?"   # ask across past meetings
clew list                                         # every meeting, newest first
clew show latest                                  # print the newest transcript
clew search budget decembre                       # keyword search across all transcripts
clew name-voice ~/clew/2026-11-20_0900 --label "Voix 2" --name "Alice"   # name a voice once
clew delete 2026-11-20_0900 --dry-run             # preview moving a meeting to the Trash
clew index --write                                # write ~/clew/INDEX.md, an overview for agents
clew watch                                        # start recording when a call begins
clew config                                       # open the config file
```

Full command reference and the macOS app: [docs/advanced.md](docs/advanced.md).
Config file, backends and templates: [docs/configuration.md](docs/configuration.md).

## Privacy

Clew sends no audio or transcript to any server and needs no cloud API. Everything stays
in `~/clew/` (or wherever `[output] dir` points). The network is used only to download the
models the first time. There is no account and no telemetry.

One opt-in exception: if you register the MCP server with an AI agent such as Claude Code
(see [docs/advanced.md](docs/advanced.md#meeting-library-cli-and-mcp)), any transcript text
the agent reads is sent to that agent's model provider. You run the registration yourself,
`claude mcp remove clew` undoes it, and the server is read-only.

## Legal and privacy notice

**Recording consent is your responsibility.** The rules differ by country and by US
state: some allow one participant to record, others require every participant to agree.
In France, recording private conversations without consent is a criminal offence under
article 226-1 of the Code pénal, and consent is presumed only when the recording happens
openly and participants are able to object. Saying at the start of a meeting that you are
recording is the simplest way to stay on the right side of most of these rules, and in
several jurisdictions it is what the law expects.

**Voiceprints are biometric data.** Splitting a recording by voice only numbers the
speakers of that meeting (`Voix 1`, `Voix 2`) and enrolls nobody. Naming someone is an
explicit, separate step: `clew enroll --name "Alice" clip.wav` or
`clew name-voice <meeting> --label "Voix 2" --name "Alice"` stores a voice embedding in
`~/.config/clew/voiceprints/voiceprints.json`. Under the GDPR, a voiceprint used to
recognise a specific person is special category data, and if you record work meetings you
are its controller. `clew speakers` lists who is enrolled, `clew unenroll "Alice"` removes
one person, and deleting that file removes everyone. `clew suggest-enrollment <meeting>`
only suggests names; it never enrolls anyone by itself.

Each meeting also keeps a `speaker_embeddings.json` next to its transcript, with one voice
embedding per speaker of that meeting, named or not. It is deleted with the retained audio,
by `keep_recording = false` or by `clew purge`.

This notice is informational and is not legal advice. If you record conversations with
clients, employees or patients, check your obligations with someone qualified in your
jurisdiction.

## What I inherited vs what I built

This project is a fork of [paberr/ownscribe](https://github.com/paberr/ownscribe) at
commit `fc8198e` (2026-07-20). 337 of the 418 commits on this branch are mine, all after
that fork point.

Built in this fork, not present upstream:

- **The SwiftUI menu-bar app** (`swift/Sources/OwnscribeMenuBar/`): the library window, the inspector, the envelope strip, recording, settings and the verified mute, on top of the same CLI pipeline. Upstream's `swift/` holds a single Swift file; this fork's `swift/Sources/` holds 127.
- **Voice recognition and naming**: voiceprint enrollment, per-meeting `Voix N` labels, naming a voice from the app or the CLI, and setting aside mic echo.
- **Local Qwen3-ASR transcription** on Apple Silicon, in a pinned environment.
- **Claim anchoring**: each summary key point links to the transcript timestamps where its source text appears, so a claim can be checked against the recording.
- **The meeting library** (CLI and read-only MCP server) for AI agents.
- **Hardware-verified microphone mute**: the system-wide mute is read back from the device after it is set, instead of trusting that the call succeeded.

## License

MIT for the code inherited from upstream, PolyForm Noncommercial 1.0.0 (free for
personal, research, and any other noncommercial use) for this fork's own additions.
Full text and the split between the two: [LICENSE.md](LICENSE.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development setup, tests and open contribution
areas. Local transcription engines: [setup and validation](docs/local-transcription.md).
