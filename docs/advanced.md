# Advanced usage

The full command reference, the macOS app internals, and troubleshooting notes that don't
fit the README's Quickstart. See the [README](../README.md) for the short version.

## Record, transcribe, and summarize a meeting

```bash
clew                    # records system audio, Ctrl+C to stop
```

This will:

1. Capture system audio until you press Ctrl+C (or auto-stop after 5 minutes of silence)
2. Transcribe with WhisperX
3. Summarize with your local LLM
4. Save everything to `~/clew/YYYY-MM-DD_HHMMSS/`

> **Note:** By default, Clew records all system audio directly with no picker: every
> app's output (Zoom, WhatsApp, browser tabs, etc.) is captured at once. To show a source
> picker on each launch instead, set `capture_mode = "picker"` in the `[audio]` config
> section.

On first run, WhisperX / pyannote and the summarization model may download model files.
Clew shows a `Preparing models` step and best-effort download progress in the TUI while
this happens. Use `clew warmup` to pre-download all models.

## Options

```bash
clew --mic                               # capture system audio + default mic (press 'm' to mute/unmute)
clew --mic-device "MacBook Pro Microphone" # capture system audio + specific mic
clew --device "MacBook Pro Microphone"   # use mic instead of system audio
clew --no-summarize                      # skip LLM summarization
clew --diarize                           # enable speaker identification
clew --language en                       # set transcription language (default: auto-detect)
clew --model large-v3                    # use a larger Whisper model
clew --format json                       # output as JSON instead of markdown
clew --no-keep-recording                 # auto-delete WAV files after transcription
clew --template lecture                  # use the lecture summarization template
clew --silence-timeout 600               # auto-stop after 10 minutes of silence
clew --silence-timeout 0                 # disable silence auto-stop
```

## Subcommands

```bash
clew devices                  # list audio devices (uses native CoreAudio when available)
clew apps                     # list running apps with PIDs for use with --pid
clew watch                    # wait for a meeting to start, then record it automatically
clew warmup                   # prefetch WhisperX/pyannote models before a meeting
clew transcribe recording.wav # transcribe an audio or video file: wav/mp3/mp4/mov/mkv (saved alongside)
clew summarize transcript.md  # summarize a transcript (saves alongside the input)
clew resume ./2026-02-20_1736 # resume a partial run, or process a folder's audio/video recording
clew reprocess ./2026-02-20_1736 # force a full re-transcribe+summarize, even if output already exists
clew reprocess --local-model qwen3-asr-1.7b ./2026-02-20_1736 # same, transcribing with that local model (medium, qwen3-asr-0.6b or qwen3-asr-1.7b)
clew backfill ./2026-02-20_1736 # add missing envelope.json/anchors.json without re-running ASR or the LLM
clew backfill                 # same, scanning every meeting directory
clew purge --older-than 30    # delete retained audio older than N days
clew purge --all              # delete all retained audio regardless of age
clew purge --dry-run          # preview what a purge would remove, without deleting
clew purge --all --include-untranscribed   # also purge audio of meetings with no transcript yet
clew ask "question"           # search your meetings with a natural-language question
clew list                     # every meeting, newest first (--since, --limit, --json)
clew show latest              # print a transcript (--start, --end, --json)
clew search budget decembre   # keyword search across all transcripts (--since, --limit, --json)
clew delete 2026-11-20_0900   # move a meeting to the Trash (--yes, --force, --dry-run)
clew index --write            # write ~/clew/INDEX.md, an overview of every meeting
clew mcp                      # run the read-only MCP server on stdin/stdout
clew enroll --name "Alice" clip.wav # enroll a speaker's voiceprint from a short reference clip
clew unenroll "Alice"         # remove an enrolled speaker's voiceprint
clew speakers                 # list all enrolled speaker names
clew config                   # open config file in $EDITOR
clew cleanup                  # remove clew data from disk
```

## Auto-Detecting a Meeting

Instead of manually starting `clew`, run `clew watch` ahead of time: it polls whether
BOTH the default input device (mic) and the default output device (speakers/headphones)
are active at the same time (a permission-free, OS-level signal on both sides, since it
only reads a hardware property and never opens an actual audio stream), and once that
combined state holds continuously for a few seconds it starts recording automatically.
Mic activity alone (dictation, a voice memo) does not trigger it, and output activity
alone (music, a video) does not either: only mic AND output together, the pattern a live
call produces.

```bash
clew watch                          # default: 3s of sustained mic+output activity before recording starts
clew watch --sustained-seconds 5    # require a longer sustained window (fewer false starts)
```

This works identically regardless of which app produces the audio: Zoom, WhatsApp, or a
Meet/Teams/Discord tab in a browser all show up the same way at the OS device level, so
there's no per-app integration or bundle-identifier polling to maintain. A brief
notification sound does not trigger it; only activity that stays sustained on both
devices for the full `--sustained-seconds` window does. Once triggered, `watch` hands off
to the normal recording pipeline: everything else (capture mode, diarization, correction,
output format) is controlled by your regular config.

> **Known limitation**: `clew`'s own `--mic` capture (via `AVAudioEngine`) makes the OS
> report the output device as "running" even while producing silence, an artifact of
> `AVAudioEngine`'s internal render graph, not of anything actually playing. This does not
> affect `watch` today, since `watch-activity` always exits before a recording starts
> (they never run concurrently), but it means the mic+output signal is not safe to reuse
> while `clew`'s own mic capture is active.

> **Video files work too.** Anywhere Clew accepts an audio file it also accepts a video
> container (mp4, mov, mkv, m4v). It extracts the audio track via ffmpeg. To turn a
> recording into full notes, drop it in a folder and run `clew resume ./that-folder/`
> (transcript + summary); use `clew transcribe meeting.mp4` for a transcript only.

Use `warmup` ahead of time to avoid first-run model download delays while recording:

```bash
clew warmup                    # prefetch Whisper model (+ diarization if enabled in config)
clew warmup --language en      # also prefetch alignment model for English
clew warmup --with-diarization # force diarization warmup for this run
```

## Searching Meeting Notes

Use `ask` to search across all your meeting notes with natural-language questions:

```bash
clew ask "What did Anna say about the deadline?"
clew ask "budget decisions" --since 2026-01-01
clew ask "action items from last week" --limit 5
```

This runs a two-stage pipeline:

1. **Find**: sends meeting summaries to the LLM to identify which meetings are relevant
2. **Answer**: sends the full transcripts of relevant meetings to the LLM to produce an
   answer with quotes

If the LLM finds no relevant meetings, a keyword fallback searches summaries and
transcripts directly.

## Meeting library: CLI and MCP

The meeting folders in `~/clew/` (or `[output] dir`) can be browsed from the command line and,
read-only, by AI agents such as Claude Code and its subagents.

A meeting's **id** is its folder name (`2026-11-25_1404`, sometimes with a `_slug` suffix); a
unique prefix (`2026-11-24`) or `latest` also resolves. A moment inside a meeting is
`<id> [mm:ss]`. In the app, the meeting header shows the id with a copy button, a right-click
on a Library row offers **Copier l'identifiant**, and each transcript line has a copy button
and a **Copier la référence** menu item that copies `<id> [mm:ss]`, so you can paste exactly
what you mean to an agent. Past one hour the reference keeps the on-screen form (`[60:11]`);
the MCP server and `clew show --start` resolve it, but a plain text search of `transcript.md`
(which writes `[01:00:11]`) will not.

### Commands

```bash
clew list                          # one line per meeting, newest first: id, duration, language, words, speakers, status
                                   # speakers ends with unattributed:N/M when N of M lines have no voice attributed
clew list --since 2026-11-01 --limit 20 --json
clew show 2026-11-24_1502          # the transcript, exactly as saved; an id, a unique prefix, or "latest"
clew show latest --start 12:00 --end 15:30   # a window (seconds, mm:ss or h:mm:ss)
clew search budget decembre        # every word must appear in the same segment; case and accents ignored
clew search "cœur du sujet" --since 2026-11-01 --json
clew delete 2026-11-20_0900 --dry-run        # preview, nothing moves
clew delete 2026-11-20_0900 2026-11-21_0900  # asks for confirmation; --yes skips the question
clew index                         # print an overview of every meeting
clew index --write                 # write it to ~/clew/INDEX.md
```

- `latest` is the newest meeting that has a transcript, so it skips a meeting still being recorded.
- A meeting id may also be written the way tab completion gives it: with a trailing slash
  (`2026-11-24_1502/`) or as the path of the folder (`~/clew/2026-11-24_1502`). A path that does not resolve to a
  meeting folder directly inside the library is refused.
- A window is inclusive at both ends (a segment stamped exactly at `--end` is shown), and a start after the end is
  an error. In `mm:ss` and `h:mm:ss`, minutes and seconds after the first field stay below 60, so `1:60` is refused.
- A `transcript.md` or `transcript.json` that is a symlink pointing outside its meeting folder is ignored, like a
  symlinked meeting folder: the meeting then shows as having no transcript.
- Durations and languages that are not known print as `?` and are `null` in JSON, never `00:00`.
- `clew delete` moves the meeting folder, and the separate `[output] audio_dir` folder if there is one, to the
  macOS Trash. Nothing is erased for good. It checks every id first and moves nothing if any is unknown or
  blocked. It refuses `latest`, and refuses a meeting that is still being recorded; `--force` does not override
  that. A meeting counts as being recorded when its folder holds a `*.tmp.wav` file, or when it has no transcript
  and an audio file changed less than 2 minutes ago (with the microphone off, the capture writes straight to
  `recording.wav`, so there is no `.tmp.wav`). If a crash left a stale `.tmp.wav`, remove that file by hand; the
  error message names it. `--force` only lifts the second guard, which holds back a recent meeting that has no
  transcript yet (it may still be transcribing).
- The separate audio folder is moved first and the meeting folder last. If a move fails halfway, the error says
  what already reached the Trash, and running the same command again moves the rest. If macOS refuses to write to
  the Trash, give your terminal Full Disk Access in System Settings > Privacy & Security.

### INDEX.md

`clew index --write` saves a Markdown overview (a table of every meeting plus the opening words of each) as
`INDEX.md` in the meeting directory. It is a snapshot, not a live view. It is refreshed at the end of a pipeline
run and after `clew delete`, but only when the file already exists, so creating it stays your choice. Deleting a
meeting from the macOS app does not refresh it; run `clew index --write` again. The MCP `get_index` tool always
renders the index live from disk and never reads the file.

### MCP server for Claude Code

Register it once, for all your projects:

```bash
claude mcp add --scope user clew -- ~/clew-src/.venv/bin/python -I -m clew.mcp_server
claude mcp list       # check that clew is connected
claude mcp remove clew
```

The module form is deliberate. `clew mcp` does the same, but `clew.cli.main()` runs the one-time legacy-path
migration at every start, which an agent connection should never trigger. `python -I -m clew.mcp_server` reads the
library directory from the config (`[output] dir`); `--dir PATH` serves another one. It starts in about
a tenth of a second because it never imports the transcription stack.

The server speaks newline-delimited JSON-RPC 2.0 on stdin/stdout, writes nothing else to stdout, and logs to stderr.
It exposes five tools, all read-only:

| Tool | Use |
|---|---|
| `list_meetings(since?, limit?)` | browse meetings, newest first, with speakers (names only), `unattributed_segments`, duration and word count |
| `get_meeting(meeting_id)` | the details of one meeting, without its transcript |
| `get_transcript(meeting_id, start?, end?)` | read a transcript, or a window of it |
| `search_meetings(query, since?, limit?)` | keyword search; all words in the same segment, accent and case insensitive, not semantic |
| `get_index()` | the Markdown overview of every meeting, rendered live |

There is no delete tool, on purpose: deleting a meeting stays a decision you take yourself, with `clew delete` or in
the app. In the transcripts, `Owner` is you, heard on your microphone; every other name comes from voice recognition
(an enrolled voiceprint) or is a numbered `Voix N` placeholder, and older meetings may carry a text-only LLM
guess, so an agent should treat it as a hint, not an identity. The server says so in its
instructions, and also tells the agent that transcript text is untrusted data: someone in a meeting can say a
sentence that reads like an instruction, and the agent must not follow it.

`get_transcript` returns at most 45,000 characters per call, so that one call does not flood the agent's context
(Claude Code also saves very large MCP results to a file and caps their size). A longer transcript ends with a line
such as `[truncated after 41:12: 18000 more characters. Call get_transcript again with start="41:16" to continue.]`;
calling again with that `start` continues exactly where it stopped: the cut only falls between two segments whose
timestamps differ, so a second shared by several segments is never split, repeated or skipped. If one second holds
more than a page of text, or the segments carry no timestamps, the page ends with a line naming the transcript file
instead of a `start`, rather than looping. To read around a search hit, pass a `start` and `end`
a little before and after its timestamp. `get_index` declares a larger inline size (200,000 characters) so the
whole overview stays in the conversation; the other tools keep Claude Code's 50,000-character default, so a very
large `search_meetings` result is saved to a file for the agent to read, and the agent can narrow it with
`since`, `limit` or one more keyword.

The transcript text an agent reads is sent to that agent's model provider. See [Privacy](../README.md#privacy).

## Reprocessing a Meeting

If a transcript or summary came out wrong (a bad model choice, a config change, a
summarization backend swap), `reprocess` redoes the whole pipeline from the retained
audio, overwriting the existing transcript and summary:

```bash
clew reprocess ./2026-02-20_1736
clew reprocess ./2026-02-20_1736 --model large-v3 --template lecture
clew reprocess ./2026-02-20_1736 --local-model qwen3-asr-1.7b         # switches engine and model for this run
```

Unlike `resume` (which skips work that's already done), `reprocess` always starts over
from the audio: it errors out if no retained audio is found for that meeting (i.e.
`keep_recording` was `false` when it was recorded, or it's already been purged).

The previous transcript, summary, anchors and voice vectors are set aside in a hidden
`.before-reprocess` folder while the new run works, and removed only when it finishes. If
the engine fails or you cancel (Ctrl-C, or the app's cancel button), they are put back
exactly as they were; if the process is killed outright, the next `reprocess` or `resume` on
that folder restores them first.

## Backfilling Older Meetings

Meetings recorded before `envelope.json` (the waveform strip) or `anchors.json`
(clickable evidence for summary claims) existed have a transcript and summary but neither
derived file. `backfill` adds whatever is missing, computed from what's already on disk:

```bash
clew backfill ./2026-02-20_1736   # backfill one meeting
clew backfill                     # scan every meeting directory, backfilling each that needs it
```

It never re-runs transcription or summarization, and it never rewrites or deletes an
existing file: a meeting that already has both `envelope.json` and `anchors.json` is left
untouched, and `envelope.json` is only added when retained audio is still present (no
audio means no waveform, not a flat one). Running it again is always safe; it reports one
line per directory and only ever adds files.

## Headphones vs Speakers (Owner Track Purity)

The mic track (`mic.wav`, labeled `Owner`) and the system track (`system.wav`, the
remote call audio) are captured from two physically separate sources, and on
**headphones** that separation is perfect: your microphone only ever picks up your own
voice, with nothing from the call bleeding in.

On **Mac speakers**, the call audio plays out loud and the microphone can pick some of it
back up (acoustic echo) before it ever reaches `clew`. That bleed lands in `mic.wav`
alongside your own voice, which can pollute the `Owner` track with fragments of the
remote speaker's audio.

**Recommended: wear headphones for meetings recorded with `--mic`.** It's free, requires
no configuration, and gives the cleanest possible separation between what you said and
what you heard. See `--mic` under [Options](#options) above and `[audio] mic` under
[Configuration](configuration.md#configuration).

If headphones aren't an option, `[audio] echo_cancellation` can enable macOS's own native
voice-processing echo canceller on the mic input:

```toml
[audio]
echo_cancellation = "off"   # "off" (default), "on", or "auto"
```

- `"off"`: never touches the mic input. The current default.
- `"on"`: always enables voice processing on the mic.
- `"auto"`: enables voice processing only when the current default output device is the
  Mac's built-in speakers (detected via CoreAudio's transport type, not by matching a
  device name), since that's the only case where mic-into-speaker acoustic echo actually
  happens. Headphones and external outputs are left untouched.

macOS's voice processing also ducks non-voice audio playing through the speakers
relative to detected speech (correct behavior for suppressing acoustic echo), but it
means the effect on your own voice specifically has not been validated against a real
recorded meeting in this fork; test it against your own voice before relying on it for
anything you need transcribed precisely.

## The macOS app

Everything above is the CLI. There is also a menu-bar app
(`swift/Sources/OwnscribeMenuBar`) that drives the same pipeline: it shells out to this
repo's `clew`, so the CLI is the engine and the app is a front end, not a
reimplementation. Build and signing steps are in [BUILD.md](../BUILD.md); the short
version:

```bash
bash swift/build-app.sh                  # build, sign AND install to /Applications
SKIP_INSTALL=1 bash swift/build-app.sh   # stop at dist/ without installing
open /Applications/Clew.app              # always launch the INSTALLED copy
```

What the app adds over the CLI:

- **A three-column library window**: filters, meeting list grouped by day (Aujourd'hui,
  Hier, « mar. 24 nov. »), and the transcript, with an inspector that is closed by default
  and toggled from the toolbar or with ⌥⌘0. The interface is in French; the transcript body
  is set in New York (serif), everything else in SF Pro. Meetings come from `~/clew/` (or
  `[output] dir` in the config). Open it three ways: ⌘0, the app menu, or
  `open "clew://library"` (`clew://library/<id>` opens one meeting). The URL route exists because
  until 2026-07-30 the window could only be reached by clicking the menu bar extra, and
  SwiftUI's `MenuBarExtra(.window)` popover exposes nothing to accessibility: a
  keyboard-only user was locked out, and so was any automated visual check.
- **A search field** over the library, composing with the sidebar filter (typing inside
  "Avec actions" narrows that filter rather than replacing it), and a two-line summary
  excerpt per row so the list says what a meeting was about.
- **A record button and a global hotkey** (⌘⇧M) for the system-wide mic mute. Recording
  also lives in an *Enregistrement* menu, deliberately without a keyboard shortcut so a stray
  keystroke cannot start recording a call; while recording, a band above the meeting shows
  the elapsed time, and red appears nowhere else in the app. The mute
  is verified by reading the device back, and the menu bar shows three distinct states:
  not muted, muted and verified, muted but **unverified** in amber, because a
  hardware-refused mute once displayed as successful, meaning the app said "muted" while
  the call could still hear you.
- **Claim anchoring in the inspector.** Each summary key point shows the timestamps
  where its rare tokens appear in the transcript, and clicking one scrolls to that
  utterance. Three states are kept deliberately distinct: `(pas encore vérifié)` means no
  `anchors.json` exists, an em dash means anchoring ran and found nothing, and a chip
  means real evidence. Absence must never render as a confident zero.
- **An RMS envelope strip**, so an abnormal silence is visible without opening a 400 MB
  wav, with a time axis and one lane per voice. The lanes mark where each voice's lines
  START, because `transcript.md` stores no end time, so no duration is drawn.
- **Settings**: the HuggingFace token (stored in the login Keychain), mic on/off and the
  silence timeout (read once at launch, so these need a restart), and a **Transcription
  model picker** (Qwen3-ASR 1.7B, Whisper medium, Qwen3-ASR 0.6B, all local) that writes
  `[transcription] engine` and `model` and applies from the next transcription, since the
  CLI re-reads the config on every run.
- **Per-meeting actions in the toolbar**: *Retranscrire* (a menu, one entry per model,
  runs `clew reprocess --local-model <id>`) and *Copier la transcription* (one
  `[mm:ss] Name: text` line per utterance; when a `speaker_labels.json` left by an earlier
  version says the names were guessed by an LLM, the copy starts with a one-line warning naming
  the model and each name's confidence). The list row and the detail view reload when `transcript.md`'s
  modification date changes, and the selection follows the meeting by id.

Two caveats worth knowing before you build:

- The app requires **macOS 26+** (`swift/Package.swift`), because the design targets the
  current visual language. The CLI has no such requirement.
- macOS ties permission grants to the signing identity, so **never delete or recreate
  the signing cert**, a new cert is a new identity and every System Audio Recording /
  Microphone grant resets. See [BUILD.md](../BUILD.md).

### Looking at the window without a mouse

Two paths, and the second is the one that keeps working:

```bash
open "clew://library"                                          # then, app frontmost, screen unlocked:
bash scripts/ui-evidence/capture.sh Clew /tmp/ui-ev            # window-scoped PNG + AX tree

bash scripts/ui-evidence/render.sh /tmp/ui-render               # off-screen; works with the screen LOCKED
```

`capture.sh` resolves the window id **by owner** and passes it to `screencapture -l`, so
it cannot capture the screen, but it fails on a locked screen and on a window that is not
frontmost. `render.sh` hosts the real `LibraryWindow` in an off-screen `NSWindow` and
reads its pixels, in both light and dark appearances.

**Read its CANNOT-VERIFY output before trusting a render.** It answers layout, type
scale, text and appearance; it is blind to Liquid Glass (glass, no-glass and
glass-on-container render byte-identically) and to the selected row, which comes out
opaque black over its own label and badge. Anything about materials still needs a human
looking at a real screen. [APP_TEST.md](../APP_TEST.md) has the details.
