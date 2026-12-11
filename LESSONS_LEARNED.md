# LESSONS_LEARNED — meeting-scribe

Bug journal + key decisions. Read before debugging. Format: what broke / root cause / fix / where.

## Architecture decisions (why the stack is what it is)

- **Fork ownscribe, don't greenfield.** It already ships the hardest part — macOS audio capture with separate mic+system taps, whisperx+pyannote pipeline, per-speaker Markdown/JSON output. Building from scratch was over-engineering.
- **Whisper large-v3, NOT turbo, NOT Parakeet, NOT Canary.** large-v3 wins on FR/EN. Turbo's pruned decoder is weaker on French. Parakeet has NO language conditioning → involuntarily TRANSLATES spontaneous French to English (silent falsification — disqualifying). Canary was a real A/B candidate (has source_lang) but the pilot on real code-switched audio showed it LOSES by 66pts on switch spans → whisperx stays default.
  **SUPERSEDED for the turbo half (2026-08-24, user decision):** the author's own repeated tests find turbo ≈ large-v3 on both FR and EN, and the BMAD audit found the original anti-turbo citation was an SEO blog mislabeling an English-only number (real spontaneous-French data: turbo ties or wins — TODO.md § Performance item 2). `model = "turbo"` is now set in this machine's `~/.config/clew/config.toml`; the CODE default stays `large-v3` (changing it is a separate, reviewable decision). The Parakeet/Canary halves stand unchanged.
- **Capture = CoreAudio process tap (macOS 14.2+), NOT ScreenCaptureKit.** SCK requires Screen Recording permission even for audio-only. The CoreAudio tap uses the audio-only permission (assures the user the app can't see the screen) AND is testable headless. SCK kept as a <14.2 fallback.
- **Your voice vs the call = TWO PHYSICAL SOURCES**, not diarization: your mic (what you send) = mic.wav = "Owner", the system tap (what you receive) = system.wav = diarized. Perfect separation by construction — but only on HEADPHONES (see echo below).
- **Diarization: pyannote community-1. Originally "on CPU, never MPS" — SUPERSEDED: `diarization.device = "auto"` prefers MPS since 2026-08-25 (see RESOLVED below).** The whole ASR path is CPU-bound anyway (CTranslate2 has no Metal backend), so forcing CPU costs nothing extra. MPS re-test deferred to the token pass.
  **PREMISE CORRECTED (2026-08-24, BMAD):** the Metal kernel that crashes pytorch#181650 was added to torch AFTER the 2.8.0 this project runs — MPS here is UNTESTED, not proven blocked, and two independent sources put the potential diarization gain at ~9-13x. The never-run parity gate (`scripts/verify_with_token.py check_mps_vs_cpu_diarization`) is the decision point; it must be extended with per-centroid norm+cosine cells first, because segment-set equality cannot see the zero-norm-centroid failure below.
  **RESOLVED (2026-08-25, gate run + flip shipped):** the extended gate ran against real audio — bit-faithful CPU/MPS parity (84/84 segments, per-centroid cosine 1.000000, no degenerate norm) and a measured **29.46x** on diarization (CPU 144.1s → MPS 4.9s on a 240s clip; mechanism verified per-stage: embeddings 30.7x, segmentation 22.8x — `.to("mps")` moves the WHOLE pipeline, which is why the 9-13x "embeddings-only" ceiling of ~11.6x was beaten). Diarization now defaults to MPS via `diarization.device = "auto"` (de08f45..0c49d33; graceful CPU fallback, loud ValueError on invalid config values). The original "never MPS" line above is fully superseded.
- **Naming reuses pyannote's own per-cluster embeddings** (DiarizationPipeline return_embeddings=True) — no separate ECAPA/SpeechBrain dependency.

## 2026-11-18 — a package-manager upgrade silently killed the local engine

- **What broke**: every local Qwen transcription after 2026-11-17 17:29; the recording existed,
  the transcript never did. **Root cause**: the worker ran as `uv run --offline --with
  mlx-audio==0.6.1`, i.e. its whole environment lived in uv's CACHE. Homebrew upgraded uv
  0.13.4 → 0.13.9, which reads new cache buckets (`simple-v28`, `wheels-v8`); the old entries were
  still on disk but invisible, and `--offline` turned that into a hard failure. The first
  explanation offered (the 0.13.0 cache-format note) was wrong — the old uv was already 0.13.4; what
  settled it was listing the buckets the new uv actually wrote. **Second defect behind the first**:
  only `mlx-audio` was pinned, so the re-resolution drifted 12 transitive packages (transformers
  5.20.2 → 5.23.0) with nobody validating it. **Fix**: a dedicated venv from a fully pinned closure
  (`qwen_mlx_requirements.txt`, `scripts/setup-qwen-mlx.sh`), launched as `python -I`, with no
  package manager on the runtime path. **Lesson**: a cache is not an installation — anything
  production needs at run time must live somewhere a tool upgrade cannot invalidate. And pin the
  CLOSURE, not the top-level package.
- **A gated real test that SKIPS on a missing environment turns a wrong default into a skip.**
  The first `tests/test_qwen_mlx_real.py` called `pytest.skip` when the venv was absent; the reviewer
  changed the default path to a wrong one and got 11 passed, 1 skipped. A hardware test someone runs
  on purpose must FAIL when the thing it exists to check is missing, and skip only on a platform
  condition it cannot control (here: the macOS voice `Thomas` used to generate the stimulus). Same
  review: three copies of one default (dataclass, config template, setup script) drifted
  independently under mutation until a test tied them together, and the worker's stderr went to a
  temp file nobody read — which is why the original failure surfaced as a generic message.
- **Two pre-existing reds that look like regressions.** `test_anchoring.py::
  test_pipeline_passes_a_timestamped_transcript_not_flat_text[markdown|json]` builds a real `Config`
  with `summarization.enabled = True` and never patches the model download, so it tries to fetch
  Phi-4-mini from huggingface.co and fails on the corporate proxy certificate (230 retry spinner lines).
  The two Swift real-fixture tests read `~/clew/2026-07-27_*`, which no longer exists on this
  machine. Neither is caused by a Qwen change; check the traceback before attributing a red.

## The 2026-08-25 team session — the BMAD plan executed, and what the reviews caught

- **`mock.patch.dict("sys.modules", {...})` erases modules first-imported INSIDE the block.** It
  snapshots the ENTIRE dict on `__enter__` and restores that snapshot on `__exit__` — so when
  production newly gained an unconditional `import torch`, every existing test wrapping that call
  path in a `sys.modules` patch (without torch imported first) silently wiped torch afterward,
  breaking UNRELATED tests several files downstream (`RuntimeError: ... already has a docstring`).
  Fix: hoist `import torch  # noqa: F401` above the patch. One pre-existing test in the repo already
  used this defensive pattern — whoever wrote it had hit this before and it went uncapitalized.
- **A stale `.pyc` can make a restored source lie.** Rapid sed-mutate → git-restore cycles within
  the same wall-clock second collide with `__pycache__`'s timestamp-based invalidation: the source
  reads `all(...)` while the interpreter runs the mutated `any(...)`. Caught only because the result
  was suspiciously wrong against the visible source. Purge `__pycache__` between mutate/restore
  cycles on the same file.
- **The verifier side of "confirming a value is not verifying its construction":** a reviewer
  INFIRMED a correct figure (12.458) because no artifact stored that number — while the audited
  sentence CONSTRUCTED it in plain sight (`144.097 − 131.639`). Retracted after recomputation. A
  verifier greps for stored values; a construction is checked by reading the sentence and redoing
  the arithmetic.
- **A code flip invalidates prose 98 lines away in the same file.** The MPS flip updated the config
  block of `docs/configuration.md` but a prose section below still said "Diarization always runs on
  CPU" — self-contradicting the same document. Only the independent doc review caught it. Grep the
  whole doc surface for the OLD behavior's phrasing after any default change.
- **Message crossings are survivable if the receiver checks disk first.** Two directives crossed
  reports in this session; the lane re-read the repo state before acting and answered "already fixed
  in <hash>, here is the proof" instead of re-implementing a stale instruction blind.

## The 2026-08-24 team session — a real 68-min meeting as the forcing function

- **BUG: a stale installed bundle records against migrated paths.** The 08-07 Clew rename shipped in
  git but `swift/build-app.sh` was never re-run: `/Applications/MeetingScribe.app` (built 08-03) kept
  running, could not find its migrated config, fell back to defaults, and recorded the day's real
  68-min meeting into legacy `~/ownscribe/` — then could not transcribe it (its resolver only knows
  `.venv/bin/ownscribe`, which the rename removed). The CLI migration is a deliberate no-op when
  `~/clew` exists, so the meeting sat orphaned. Recovery: quit old app, verify decoded audio, `mv`
  into `~/clew`, run the pipeline manually. Lesson: **a rename is not shipped until the artifact the
  user LAUNCHES is rebuilt** — same family as BUG5's "test the artifact production loads."
- **BUG (fixed, `e3f8d49`): `n_ctx=8192` hardcoded while `config.context_size` had zero consumers.**
  The config template even promised "0 = auto-detect from model" — never implemented. First meeting
  long enough (36,676 tokens) crashed `clew summarize` at the very end of the pipeline. Fix sizes the
  window to the real GGUF (`llama_model_n_ctx_train` = 131072 for phi-4-mini; beware
  `vocab_only=True` reports 0), raises a clear `SummarizationContextError` BEFORE inference, and
  invalidates a cached-smaller `Llama` instance. Third instance of the dead-consumer class
  (`silence_timeout`, sidebar counters) — **grep a config key to its consumer before trusting it.**
- **Environment fact: harness background tasks are killed at ~60 min, process group included, no
  marker written.** A first transcription run died at exactly 3600s mid-run; the launcher pattern
  (`run_in_background`) was the cage. Any job that can exceed the hour runs detached
  (`nohup … & disown`, re-parented to launchd) with DONE/FAILED marker files on disk as the ONLY
  completion signal. Also measured: outputs were all end-of-run, so the kill cost the whole hour —
  checkpointable stages (`clew transcribe` then `summarize`) are the cheap insurance.
- **Latent HIGH bug found by the BMAD's devil's advocate actually testing a speedup:** widening the
  pyannote stride can return an ALL-ZERO VBx centroid for a speaker (pyannote zero-pads;
  `matching.py` scores it 0.0 < 0.65) — the speaker becomes permanently un-nameable with speaker
  count, boundaries and DER all looking healthy. Dormant only because zero voiceprints are enrolled
  (the 08-07 `cleanup --all` fix purged all three — re-enroll before auto-naming can work again).
  Guard to build before ANY stride/engine/device change. Full verdict + ranked speedup plan:
  TODO.md § 2026-08-24; the four headline gain figures researchers brought back (8.5x, 22-32x, 30x,
  batch-size) were ALL wrong or void — only debate-surviving, locally-measured numbers were kept.
- **`PipelineProgress.__exit__` paints every step green above its own traceback** (reproduced with a
  live injected crash), and `fail()` renders a step as never-started — a real fix needs a "failed"
  visual state, not a one-liner. Explains why a dead run can look complete in scrollback.

## Looking is necessary and not sufficient (2026-07-30, the first real renders)

The rule above says a claim about appearance requires LOOKING. Half a day of acting on that
produced its complement: **an observation is not yet a defect.** Of seven findings from the first
visual review, re-checking each against the system and the code before building on it killed
**four**.

- **"The window is LIGHT, the mockup is DARK" was a fact about the MACHINE, not the code.**
  `AppleInterfaceStyle` absent from the global domain, `System Events → dark mode` = false,
  `AppleInterfaceStyleSwitchesAutomatically` = 1. No `preferredColorScheme` and no
  `NSRequiresAquaSystemAppearance` anywhere in the sources — the app was obeying the system, which
  is correct. It renders dark properly under `NSAppearance(named: .darkAqua)`. Filed as priority 1;
  "fixing" it would have overridden an explicit user setting and broken the light half of an
  auto-switching Mac. **A screenshot shows a system state and a code state superimposed, and says
  nothing about which produced what.**
- **"Speaker avatars are absent" and "no envelope strip" were both wrong** — both are built and
  wired (`MeetingDetailView.swift:129` and `:15-19`). They were invisible because **nothing in that
  column was rendering at all**: no meeting is selected by default. One finding explained two
  others, and the fix that mattered ("select a meeting") revealed two features already paid for
  rather than building anything.
- **"The search field is in the wrong column" was wrong, and so was the fix I then proposed.** It is
  on the right column with `placement: .toolbar`. I wrote that this was a one-argument change;
  rendering `.toolbar`, `.sidebar` and `.automatic` side by side produced **byte-identical** output
  (55218b ×3) — on macOS `NavigationSplitView` a `.searchable` field goes to the toolbar whatever
  you ask. Matching the mockup means dropping `.searchable` and losing `⌘F`, which is a decision,
  not a patch.
- **The one finding that survived survived because it was REPRODUCED**, not merely seen: the sidebar
  oval, reproduced off-screen from the real view tree.

**Equal byte counts are a smell, not a pass.** Two renders that "differed" matched at 44090b
because the element under test was missing from both. And `md5` on the first 8 bytes of a PNG
returns the PNG magic number for every file — a hash that always agrees is not a comparison.

**A capture path can require a human without saying so.** The documented review loop
(`open ownscribe://library` + `screencapture -l`) silently needs an unlocked screen: with the
screen locked the window reports `onscreen=no`, its AX window count drops to **0**, and
`screencapture -l` refuses it. An autonomous loop that only works while someone is sitting there
is not autonomous. Off-screen `NSWindow` + `NSHostingView` + `cacheDisplay` works locked — but
capture `contentView.superview` (**NSThemeFrame**), not `contentView`, or the titlebar and the
entire toolbar are absent from the image.

**Know what a harness CANNOT see, and print it.** Off-screen, `glassEffect` on a `List`,
`glassEffect` on a container, and **no glass at all** render byte-identically (one md5 for all
three). Selection highlights paint the row opaque black over its own icon, label and badge — which
nearly produced a false "the badge is missing" report against code that provably returns the count.
So the harness answers layout, type, text and appearance, and must refuse glass, materials and
anything on a selected row. An undocumented blind spot is worse than a missing tool: someone
renders a glass change, sees a clean rail, and certifies it. That is this file's opening lesson
wearing new tooling.

**A test can encode a bug as a requirement.** Reading a correct render found the header printing
`^[1 voix](inflect: true)` to the user — SwiftUI resolves inflection markup only in a literal, and
`Text(_:)` was handed a `String` variable. No suite could have caught it, because
`testTheCountKeepsItsInflectionMarkup` **asserted the broken string**, reasoning that "SwiftUI does
the pluralisation". A correct fix turned that test red. Second instance of this shape after the
avatar test that asserted a colour collision, and the tell is the same: a test whose rationale
explains why the wrong output is right.

**A guard against bad content can destroy good content, and its own tests will not say so.** A
refusal-detector meant to stop an LLM apology becoming a meeting title matched bare common words
(`transcript`, `need`, `please`) and erased **7 of 10** legitimate titles — in an app whose meetings
are often *about* transcripts. Both its tests passed, because both asserted only the true-positive
direction. **A filter needs tests in both directions or it is half-tested.** What fixed it was
structural rather than lexical: a refusal is a SENTENCE (first-person, question mark, imperative,
sentence punctuation mid-string), a title is a PHRASE — 1/14 false positives against 7/10. And
place the guard where the signal still exists: slugification destroys the punctuation and casing
the structural test depends on, so it must run on the RAW title.

## Verification lessons (2026-07-28, the Glass batch — 5 builders, 4 reopened tasks)

- **A claim about APPEARANCE requires LOOKING. This was violated TWICE in one day, the second time
  immediately after documenting the first.** Round one: `TODO.md` said the Glass design was
  delivered, on the strength of *"standard components carry Liquid Glass automatically"*. The
  deployment target had indeed been raised; the reasoning was that Glass therefore arrived free. It
  did not — Glass is a LAYOUT (avatars, envelope strip, type scale, glass on rails). The user opened
  the app and saw stock SwiftUI in seconds. Round two, hours later: the appearance work was done,
  the suite was green at 262, and the status line was rewritten to *"the window now looks like the
  design you validated"* — again with **nobody having looked**. The user rejected it on sight: "le
  design est pas bon du tout, tu n'as pas fait de vérif de design réel."
  The failure is not carelessness about a fact, it is **substituting an available proof for the
  required one**. A green suite, 3 `glassEffect` call sites and a symbol present in the binary all
  prove the code RUNS. None of them is evidence about how it READS. When the only honest answer is
  "nobody has looked", write that — "unverified" costs one line; a false claim costs the user's
  trust in every other line. Corollary: correcting a claim-without-evidence by writing a *different*
  claim-without-evidence is not a correction, it is the same error with new wording.
- **A capture seam is not enough if the PERMISSION CHECK still runs first.** The mic-hijack fix
  injected `makeSystemCapture`/`makeMicCapture` so no test constructs real hardware — but
  `start()` still called `runCoreAudioTapPermissionPreflight` *unconditionally*, before consulting
  the injected fake. That preflight **creates a real CoreAudio tap**; `coreaudiod` refuses it, and
  the churn is what renegotiates AirPods into the 24 kHz HFP profile. So a fully-faked test still
  reached the hardware, one layer above the seam everyone was looking at. Fixed by gating the
  preflight on `makeSystemCapture == nil` and extracting `systemPermissionCheck` as its own seam.
  **Measured, which is the only claim worth making here:** `/usr/bin/log show --last 60s | grep -cE
  'PauseIO|ResumeIO'` → **0 at rest and 0 after a full `swift test`** (it was 7920 before the seams
  existed). Mutation: removing the `makeSystemCapture == nil` gate turns the injection test RED
  while the non-regression test correctly stays green, because it injects no fake. The general
  shape: **enumerate everything `start()` does before it reaches your seam** — a seam placed
  correctly can still sit downstream of the side effect you were trying to avoid.
- **A test surviving a mutation only means something if it COULD have failed it.** A reviewer
  reported 5 `MeetingInspectorConfigFormatTests` as false greens because breaking *single*-quote
  TOML stripping left them all green. But those tests write `format = "markdown"` / `"json"` with
  **double** quotes — `grep -c "'"` on the file returns **0** — so the mutation changed a branch none
  of them reach. That is an **irrelevant mutation**, the opposite of a false green: a false green is
  "I broke what it guards and it did not notice", this was "I broke something else and the tests
  correctly did not care". The mutation that actually targeted their claim — `let filename =
  "summary.md"`, ignoring the parsed format — turned the suite **red with 7 failures**, with the
  two JSON tests firing and the three markdown ones correctly still green because they *assert*
  markdown. So the suite genuinely guards format resolution. One grep for the input that reaches
  the mutated line settles this in seconds, and the trap is strongest **immediately after a true
  finding**: the same reviewer's previous finding was real, and pattern-matching it onto a file with
  different inputs is how a good finding manufactures a false one.
- **"Another suite already covers it" is only true if that suite RUNS.** I waived 6
  `TestComputeRMSEnvelope` tests as redundant-but-harmless, on the grounds that the real e2e suite
  covers the same function on real data. An independent reviewer refuted it: that suite is
  `@pytest.mark.hardware`, so `scripts/check.sh` **skips** it. On every normal run — which is every
  run that gates a commit — those 6 tests are the *only* coverage `compute_rms_envelope` has. The
  waiver was not merely wrong, it was inverted: I had classified the load-bearing tests as the
  redundant ones. Before calling coverage redundant, check the *marker* on the suite you are
  crediting and whether the gate you care about executes it.
- **`tail` on a test run destroys the number you are trying to read, and inside a redirect it
  destroys it permanently.** Reading the Swift total with `swift test | tail -8` shows only the
  swift-testing block — 19 tests — because the XCTest bundle total is followed by hundreds of
  per-test lines. Worse: `swift test > file 2>&1 | tail -8` writes the *truncated* text to disk, so
  the real count is gone and cannot be recovered without re-running. I did this twice in one session
  and briefly believed a 291-test suite was 19 tests. **This package prints TWO independent totals**
  — an XCTest bundle line and a `Test run with N tests` line for swift-testing — so reading either
  alone understates the suite. Every "276 Swift" in this file's history was XCTest-only; the real
  figure is 291 passing + 4 skipped. Redirect the whole run to a file, then grep the file, and count
  test *cases* rather than summing `Executed N tests` lines (per-suite and per-bundle lines both
  match, so summing double-counts). Same family as the `timeout`-returns-127 trap: verify what the
  command actually DID before quoting what it said.
- **`pytest -k "Class::method"` silently selects NOTHING, and reports it as success.** `CLAUDE.md`
  documented `-k "TestRankMeetings::test_speaker_boost"` as the way to run a single test; measured, it
  gives `636 deselected in 0.23s` and **exit 0**. `-k` takes a boolean expression over names, so `::`
  matches no test — but a run that selected zero tests looks exactly like a run that passed, which is
  how it survived in the docs. The working forms are the path (`tests/test_search.py::TestRankMeetings::test_speaker_boost`)
  or `-k "TestRankMeetings and test_speaker_boost"`. Same family as the `timeout`-returns-127 trap:
  **check that the command DID the work before reading its exit code as a result** — for pytest, that
  means reading the selected/deselected counts, not just the green.
- **A stale number propagates through every reader, including auditors.** `TODO.md` and `HANDOFF.md`
  both carried "630 Python + 276 Swift" for long enough that a reviewer sent to audit the docs
  re-measured Python (catching 635) but *accepted* 276 from the document it was auditing — so the
  audit confirmed a wrong number as correct. An inherited figure is not evidence; re-derive each one
  in the turn you cite it.
- **`screencapture -x` full-screen is NOT a usable verification method here: it leaked confidential
  data on first use.** A full-screen capture records everything on the display, not just the app
  under test, and the one attempt captured confidential content unrelated to this project. Deleted
  immediately, but the exposure was real. Any visual verification must target the app window ALONE
  (`screencapture -l <windowid>`, or `-R` on its frame), never the desktop. And prefer asking the
  user to look over automating a screenshot of a machine whose screen holds other work.
- **Sabotage the production function, not the test.** Two builders reported COMPLETE on tests that
  guarded nothing. Replacing `loadEnvelope()` with `return nil` — W0-5 completely dead — left all
  SIX tests green, because they rebuilt `try? EnvelopeDocument(contentsOf:)` themselves and asserted
  on their own local variable. Reading the diff would never show this. The question is not "does the
  test pass" but "does the test fail when I break the thing it names".
- **A survived mutation, reported, is worth more than a passed one.** `builder-badge` predicted its
  call-site mutation would go red, ran it, got GREEN, and published that against its own prediction.
  That single honest report was more useful than the two "COMPLETE" claims I had to sabotage myself.
  The corollary: a builder that reports only green results has not run the mutation that would
  embarrass it.
- **A FALSE GREEN is as real as a false red, and rarer to suspect.** My first mutation of `BadgeText`
  came back green. Wrong conclusion available: "the test is dead". Truth: an agent had rewritten the
  file one second earlier, so the compiled binary held its restored code, not my mutation. Fix:
  `stat -f "%Sm %N" -t "%H:%M:%S" <file>; date +%H:%M:%S`, wait for ~40s of quiet, re-verify the
  mutation is ON DISK with `sed`, then measure. Without that I would have rejected a correct fix.
- **Sixth phantom red, same cause.** A builder declared itself blocked by a compile error in
  `SummaryDocument.swift`; `swift build` two minutes later: `Build complete! (0.16s)`. It had read a
  file another agent was mid-write. It then EDITED that file, which is how the next phantom gets
  manufactured. Sequencing rule that actually works: never let two agents own one file — block the
  task instead. Task #4 was held behind #2/#3 for exactly this and produced no phantom.
- **Also this batch:** a `Button` wired to an empty function body (fifth instance of "plumbed to a
  consumer never assigned"); the Python half of the same absent-vs-zero defect the UI had, sitting
  UPSTREAM where no reader could compensate; and `?? 0` at a render site silently defeating a
  deliberate `Int?` three commits after it was chosen. **When a type encodes "unknown", grep every
  render site for `??` before believing the guarantee holds.**

## The environment a Finder-launched app inherits is NOT your shell's (2026-07-30)

- **The app recorded a meeting it could never transcribe.** An 8-second real test capture
  succeeded — 48 kHz, `mic.wav` written, peak −17.8 dBFS — and the pipeline then exited 1 six
  seconds later with `Pipeline process exited with status 1`, reason logged as `<private>` by our
  own privacy redaction. Reproduced with `env -i PATH=/usr/bin:/bin`:
  **`Error: ffmpeg is not installed`**. `ffmpeg` lives in `/opt/homebrew/bin`; an app launched from
  Finder inherits launchd's minimal PATH, and `PipelineRunner` passed it straight to the child. So
  transcription worked from a terminal and could NEVER work from the app — and the failure lands
  *after* the audio exists, which is the expensive moment. Fixed by resolving the child's PATH
  (`ChildProcessPath`), not by special-casing ffmpeg: any external tool the CLI shells out to has
  the same exposure.
- **My first test for it proved nothing, and that is the transferable part.** It asserted against
  `ProcessInfo`'s PATH, which in a terminal-run suite ALREADY contains Homebrew — so resolved and
  inherited were identical and removing the fix left the test green. The bug and the bad test had
  the *same* root cause: both assumed the developer's environment. The fix was a seam that injects
  launchd's PATH and a test that drives the real child process and asserts on what the CHILD
  observed. Same mutation then killed 2.
- **Generalisation:** when a defect is "works for me, not in production", the test must reproduce
  the *environment*, not just the code path. Ask what production does NOT have that you do.

## An agent could not see the window, and it was our bug, not a permission (2026-07-30)

- **Asked what needed granting, the measured answer was nothing.** `AXIsProcessTrusted()` → `true`
  and `screencapture -l` already produced a PNG. Both permissions were long since granted. The
  blocker was the app: there was **no programmatic route to its own window**. SwiftUI's
  `MenuBarExtra(.window)` popover exposes NOTHING to accessibility (`AXPress` on the menu bar item
  returns success; the subtree is just `AXMenuBarItem "Audio Waveform"`), the bundle declared no
  URL scheme, the app menu offered only About/Settings/Services, and `⌘0` was declared on a
  `Button` **inside** the popover so it could not fire while the popover was closed.
- **So every design review in this project's history required a human with a mouse** — which is
  also a real keyboard-accessibility defect, not merely an agent inconvenience. Three attempts
  failed before the right fix: `AXPress` on the popover (opens, exposes nothing), `⌘0` via
  `CGEvent.postToPid` (the shortcut does not exist outside the popover), and an invented selector
  (`NSApp.sendAction` on a name nothing implements — would have failed silently). All three were
  thrown away rather than dressed up.
- **The fix that worked:** `ownscribe://library` handled at AppKit level via `NSAppleEventManager`,
  plus an app-menu command carrying `⌘0` at app scope. Deliberately NOT `.onOpenURL` on a scene: a
  handler attached to the popover would only exist while the popover is rendered — the identical
  trap one layer up. And the `CFBundleURLTypes` declaration is the load-bearing half, because macOS
  routes a scheme only to a bundle that claims it: the Swift code alone is inert. A test asserts the
  shipped plist declares what the router handles, and `build-app.sh` prints the scheme so a missing
  declaration cannot ship quietly.
- **Expo was evaluated and rejected** for this: it targets iOS/Android/web and explicitly not
  desktop, so it offers nothing to a native SwiftUI Mac app. What the research DID establish is the
  convention four independent tools converged on (Screenslop, Loupe, Peekaboo, JourneyTester):
  **never review Apple UI from source — capture screenshot + accessibility tree + logs, critique,
  fix, re-capture.** `scripts/ui-evidence/` implements the capture half with Apple APIs only.

## A test can pass while the function it names is fully sabotaged (2026-07-30)

- **21 green tests, zero coverage.** Four badge tests computed `count` and `hasUnknowns`
  themselves and passed them to `badgeText`, never calling `LibrarySidebar.sections` — the
  function production calls. Proof: sabotaging `sections()` to always claim the data was complete
  left **all 21 tests green**. Rewritten to go through `sections()`, the same sabotage kills 2.
  The tell is a test that constructs production's INPUT rather than production's input source.
- **A new function with tests and no callers is not a fix.** `UnanchoredClaimBadge` shipped with 4
  green tests, **zero production callers**, and logic returning nil for BOTH `nil` and `0` — it
  relocated the very merge it was written to remove. Same shape as `silence_timeout`, which was
  plumbed through four layers into a callback nobody assigned. Trace a feature to its consumer.
- **Five agents were killed mid-task by an API stream stall, and every one of the six lots needed
  correction before it could be trusted** — including two that reported "complete, tests green".
  Their work survived only because it was on disk. Two consequences: tell builders to commit
  partial progress every 15–20 minutes, and never merge a dead agent's output on the strength of
  its own report.
- **A reviewer's worktree can predate the code under review.** The design lot branched before five
  merges, so its "334 tests green" measured a tree without them, and its `MeetingRow` edit
  reintroduced the `nil`/`0` collapse fixed hours earlier. Check the branch point before believing
  any count from a worktree.

## The suite can DEFEND a bug (2026-07-29)

- **`SpeakerAvatarStyleTests.speakerEndingIn0GetsBlue` asserted the collision as intended
  behaviour.** `SpeakerAvatarStyle.color` routed every diarized label through `hasSuffix("0")`, so
  seven concurrent speakers collapsed to **two** colours and `SPEAKER_00`/`SPEAKER_10` shared an
  avatar. `TODO.md` had it filed as "unreachable on current data" — true, real transcripts hold only
  `_00` and `_01` — but the test made it worse than unguarded: a correct fix would have turned the
  suite RED, so the suite argued against repair. A named test asserting a known-wrong output is not
  coverage; it is a lock. When filing a defect as unreachable, grep whether a test PINS it.
- **The interesting bug was one layer under the one I set out to fix.** Parsing the index instead of
  the suffix, `Int("-1")` succeeds, and `palette[-1 % 7]` is `palette[-1]`, which **traps**: the
  mutation without an `index >= 0` guard exits on **signal 5**, `Fatal error: Index out of range`.
  A wrong avatar colour is cosmetic; a crash on a malformed label is not. Swift's `Int` also rejects
  `"1_2"` where **Python's accepts the underscore** — my first probe was a Python mirror of the Swift
  parse and gave the wrong answer for that input. Mirror a parse in the language that runs it, or
  the probe invents behaviour.
- **Three of my own replacement tests were unfalsifiable before they were fixed**, each caught by
  asking what could make it fail: `f(x) == f(x)` (a tautology); a version calling a
  `hashColorForTesting` shim, which is the forbidden test-only production method; then widening
  `private` → internal, which is that same move renamed. The honest version pins the colour the hash
  branch actually returns — measured, not assumed. Related trap avoided: an `|| label == "SPEAKER_ab"`
  escape clause, which would have made the assertion true by construction for the one input that
  disagreed. When an assertion needs an exception to pass, the claim is wrong, not the input.
- **A shared `/tmp` fixture can turn a real test vacuous.** `EnvelopeDocumentTests` reads
  `/tmp/ms-fixture/`, which is untracked and does not survive a reboot: moved aside, it exits **1**
  with `Code=260` instead of skipping, so `check.sh` goes red for no code reason. But the fix that
  regenerates it from a *different* recording is worse than the bug —
  `tests/test_anchoring_context_contains_token.py` consumes the same directory and pins 14 real
  anchors; the substitute source yields **0**, so its loop body never runs and a fully reverted
  context fix stays green. Verified by `md5` on both files and by counting anchors in each
  `anchors.json`. A fixture generator is production code for the test suite: regenerating it with
  plausible-but-different data silently deletes coverage while every test still passes.

## Bugs caught by REAL runs (not synthetic tests) — the highest-value catches

- **BUG0 (CRITICAL): the CoreAudio tap FROZE Zoom + no permission prompt fired.** First live-call test: starting the tap froze Zoom so hard the user couldn't join; Ctrl+C released it instantly. Root cause: the CLI binary had NO embedded Info.plist → no NSAudioCaptureUsageDescription → macOS had nothing to prompt with → the unauthorized tap stalled CoreAudio (~60s, per Chromium's documented behavior on the same API) which froze every audio client. Fix: embed the Info.plist via `-sectcreate __TEXT __info_plist` (verified present in the shipped binary via otool + strings) + a CGPreflightScreenCaptureAccess fail-loud guard before tap creation. On macOS 26.1+/27 the tap rides the existing Screen Recording grant, so no prompt fires on an already-granted machine (expected, not a bug). A synthetic tone test could NEVER have caught this — needed a real call with a real competing audio client.
- **BUG1: no speaker labels on `resume`.** Was the COMMAND, not the pipeline — `resume`/`reprocess` had no `--diarize` flag so diarization stayed off by default. Fix: thread `--diarize` through both. Lesson: verify a "broken feature" is actually enabled before debugging the engine.
- **BUG2: summary hallucinated names/action-items.** phi-4-mini invented John/Sarah/Mark + fake commitments on a 2-sentence transcript because the prompt's Action Items section gave no empty-case instruction. Fix: prompt forbids inventing + writes "None mentioned." for empty sections, PLUS deterministic grounding.py (warn-only, flags ungrounded capitalized words). Verified with real twice-repeated inference. Lesson: a summary LLM fills template gaps with fabrication — constrain the empty case explicitly + keep a code-level grounding net.
- **BUG3 (closed): mic↔system track offset -28s scrambles transcript order.** First real solo test: Owner line rendered at [59:51], transcript out of order. Root cause was NOT the offset computation — 3 independent measurements (acoustic cross-correlation 28.36s, host-time delta 28.28s, same-utterance-position-in-each-track's-own-timeline 28.29s) all converged, confirming `computeMicStartOffset`'s sign was correct: mic's `AVAudioEngine.start()` is called first and starts near-instantly, while the CoreAudio tap's async setup (`AudioHardwareCreateProcessTap` → `AudioHardwareCreateAggregateDevice` → IOProc → `AudioDeviceStart`) took ~28s longer to produce its first sample, so mic genuinely started first. The bug was one level up: `_merge_dual_track_results` always shifted mic forward by `mic_offset` and left system unshifted, which is only correct when `mic_offset >= 0`. A negative offset (mic started first) pushed mic's early segments to negative timestamps, which `_format_time`'s divmod silently mangled into `[59:51]`. `MergeAudioFiles.swift`'s AUDIO merge already branched on `offsetFrames >= 0` correctly — only the Python TRANSCRIPT merge lacked the equivalent branch, so `recording.wav` itself was never corrupted. Fix: `_merge_dual_track_results` now anchors the timeline to whichever track started first, shifting the OTHER one forward — mirroring the Swift audio merge. Verified against the real repro data (`~/clew/2026-07-24_1756_emerging-internet-force-impact/`) via `resume`: Owner now renders at [00:18], full chronological order. Lesson: when two async engines can start in either order, every downstream consumer of "the offset between them" needs the bidirectional branch, not just the one that happened to get exercised first.
- **BUG4: the menu-bar app could never record the owner's voice.** First real test of the installed .app (2026-07-27, solo in a Google Meet inside Dia): 33.5s captured, RMS exactly 0.0 on both channels, no transcript, no dual track. Two independent defects, and the reported symptom was neither. (a) `RecordingController.enableMic` defaulted to `false` and NOTHING in the app ever assigned it — no UI control, no settings path — so the mic track was structurally unreachable from the app while the CLI (`--mic`) was fine. (b) The silence itself was NOT a bug: alone in a Meet nobody else speaks, so the system output really was silent, and the owner's voice can only ever live in the mic track that (a) disabled. Discriminating the two required probing the SHIPPED bundle binary directly (`ownscribe-audio capture` while forcing real output) → peak 0.7588, proving tap + aggregate device + TCC grant all worked; then diffing the two call sites (`main.swift:608-618` vs `RecordingController.swift:77-89`) to show the capture sequence is byte-for-byte the same apart from `enableMic`. Lesson: a default-off flag with no writer is invisible to every test that constructs the object and drives it manually — assert on the DEFAULT the shipped path actually uses.
- **BUG5: the merge replayed the call at half speed.** `kSystemAudioSampleRate = 24000` (AudioLevels.swift) was used as the merge's `outputSampleRate` while capture writes at the hardware rate (48000 on this Mac). Because the mic path is resampled through `AVAudioConverter` but the system path is read raw, a 2s capture merged to a 4s file — voices deep and slowed, and every logged duration wrong by the same 2x (the shipped binary reported "22.0 seconds" for an 11.0s file). Same constant also fed `computeMicStartOffset`, i.e. a latent re-run of the BUG3 class. Fix: `outputSampleRate` follows `systemFile.processingFormat.sampleRate` (mic's as fallback for mic-only), and the tap reports duration from its own captured rate. The pre-existing offset tests hardcoded 24000 too, so they agreed with the bug and could never fail on it — the new tests write real 48k/44.1k WAVs and assert the merged file's duration and rate. Lesson: a test that reuses the constant under test is not a test; pin the OBSERVABLE (duration in seconds) instead.
- **The first real solo test (2026-07-24) is what proved the core works** AND surfaced BUG3 — system.wav captured real YouTube audio (-21dB), mic captured the user, diarization split Owner vs SPEAKER_00, summary grounded. Synthetic tests got the pipeline to "runs"; only real audio proved "works" + found the sync bug.

## Bugs caught during the build (by verification, not inspection)

- **13GB / 38.9h output from a 3s capture (pre-existing in ownscribe).** A CoreAudio tap temp file with real bytes but no `data` chunk (RIFF→JUNK→fmt→FLLR) fed a corrupt frame count into mergeAudioFiles. Fix: real frame-count check (`openAudioFileWithFrames`) instead of the byte-size heuristic. Git-stash-verified as pre-existing before fixing. Would have blown up on the first real call.
- **torchcodec fails to load (FFmpeg version mismatch).** Venv's torchcodec links FFmpeg 4-7 (libavutil.56-59); the machine has FFmpeg 8 (libavutil.60). Upgrading torchcodec needs torch≥2.9, conflicts with the torchaudio<2.9 pin → dead end. Fix: bypass torchcodec entirely — pyannote's Audio.**call** takes a preloaded `{"waveform","sample_rate"}` dict (checked FIRST, before the AudioDecoder path), which is exactly what _diarize() and whisperx.load_audio() already feed it. Pinned with a test asserting torchcodec never enters sys.modules.
- **Silent binary regression.** coreaudio.py downloaded ownscribe's UPSTREAM prebuilt binary when the local Swift build hadn't run (bin/ is gitignored) → separate-track retention silently regressed to merged-only, no error. Fix: `binary_supports_separate_tracks()` probe → fail loud instead of silently degrading.
- **mlx-audio ↔ whisperx dependency conflict (irreducible).** mlx-audio≥0.4.1 needs huggingface-hub≥1.0; whisperx caps <1.0. No config-only fix works (uv.lock pins one version project-wide regardless of extras/markers). Fix: Canary runs in a subprocess `uv run --with mlx-audio` overlay — never added to pyproject.toml. Base venv stays bit-identical.
- **AVAudioEngine self-pins the OUTPUT running-bit.** Starting a mic tap flips the default-output "running" bit true even in silence (framework render-graph artifact, not our code — bisected with 3 controls). Doesn't corrupt watch-activity today (watch + capture never run concurrently) but documented as a live constraint for any future concurrent consumer of that property.
- **W0-9 — You can record a whole meeting before learning nothing can transcribe it (2026-07-28).** `isCliAvailable` was computed correctly but had zero consumers. The user could start a recording, capture an entire meeting, then learn at processing time that the ownscribe CLI is missing — and the UI never said the audio survives. Unit of loss: an irreplaceable meeting. Fix: pre-flight check before recording start, plus a banner warning with corrected recovery text. The trap that would be easy to repeat: pointing users to `rec.sh redo <dir>` when the CLI is missing, when `redo` itself runs `.venv/bin/ownscribe` — the very binary whose absence caused the failure. Corrected banner orders it: *"Audio will be recorded but not transcribed — the ownscribe CLI is missing. Restore it, then run ./rec.sh redo <dir> to transcribe this meeting from its retained audio."* Safe → fix → recover. Recording is ALLOWED (not disabled) because the meeting is irreplaceable. Seam trap caught by test 8: `refreshCliAvailability()` originally clobbered `pipelineRunner` unconditionally, destroying the injected `pipelineRunnerFactory` and disarming the test seam. Fixed by checking if factory exists first and re-running it if present.
- **W0-4 — The sidebar's action and anchor filters are dead in production (2026-07-28).** The counts existed in the model (`actionItemsCount`, `unanchoredClaimsCount`) but no writer populated them, so both filters were always empty. Scoped as cheap (0.44 ms/refresh, no cache needed), but the trap is in the type: zero of six meetings on disk have `anchors.json`, so the counts must be `Int?` rather than `Int` — rendering an absent count as `0` claims *"all claims have evidence"* for meetings that were never checked, which is the W0-1 anti-hallucination signal failure. Absence → nil → grayed-out text or distinct UI state. Rule that generalizes: when a count's source file may not exist (a late-added feature file, a deferred check), make it `Int?` so absence cannot masquerade as zero.

## Process lessons

- **Empirical > recalled specs.** The Canary brief had 4/5 technical details wrong (they came from an HF model card, not the source): mlx-audio version (0.4.1 not 0.2.x), `language=` handling, `no_repeat_ngram_size` (doesn't exist), the "15s window" (conflated with a different model's VAD). All caught by reading the real source + isolated repro before writing code. Same for the "MPS broken" premise — the 2022 bug was fixed in torch 2.3; verified with a live repro on torch 2.8.
- **Disk is ground truth, not a message saying "we built X".** Two lead directives (CoreAudio tap; mic-activation trigger) were reported as decided/built but weren't in the code — caught by grepping the actual repo, not trusting the message.
- **Don't delete an artifact before independent verification.** The 60-min thermal results dir was cleaned up before the lead could verify it → had to reconstruct from the harness-persisted tool-output. Leave artifacts until signed off.
- **GDPR Art.9 (voiceprints = biometric data) is cleared for this use** (user confirmed authorized). Still: keep the repo PRIVATE, keep a "call is transcribed" notice, define a retention/purge policy.
- **A plumbed value is not a working feature.** The 2026-07-27 review's worst find: `silence_timeout` travelled config → AppState → controller → tap correctly, and the tap fired `onSilenceTimeout` into a nil optional because the CLI was its only assigner. Every link looked right in isolation. Trace a feature to its CONSUMER, not to the last assignment.
- **Four independent readings, four disjoint finding sets.** An automated review, a lead audit, an adversarial re-executing reviewer and a late planner ran on the same diff; each found defects the other three missed, and the highest-severity one surfaced two hours after the batch was declared done. Redundant review angles are not waste — but they only pay off if the later ones are not told "it's already been reviewed".
- **A test that fails then passes can still guard nothing.** Three of this batch's own tests were decorative, all caught by mutation, never by reading: a bare `XCTAssert(true)`; assertions on a spy property instead of the child process (`process.environment` could be deleted with all 3 tests green); and `XCTAssertFalse(phase == .recording(startedAt: Date()))`, which compares against a *fresh* `Date` so it is false in every state, including the one it exists to reject. Mutation-check the guard: break what it defends, watch it go red.
- **A test-only method in production is the same smell twice.** `lastProcessEnvironment` and `fireSilenceTimeoutForTest()` both existed solely for a test, and both let the test bypass the code under test. The second also retained a plaintext token in memory. If a test needs a seam, inject a fake at the boundary (`makeSystemCapture`, `mergeAudioFilesImpl`) rather than adding a hook that skips the real path.
- **Fixes interact.** Adding `cpu_threads` validation made `rec.sh`'s token check report "No HuggingFace token found" on a config with a valid token and an unrelated typo, because the shell read any non-zero exit as "missing". Neither task could reveal it alone; a cross-fix probe did.
- **The verification itself can fail silently.** `timeout` does not exist on macOS, so mutation runs returned EMPTY output that reads exactly like "the test passed". `swift/.build` copied to /tmp fails to *compile* (path-pinned module cache), which reads like "the test failed, so it discriminates". Python's `ownscribe.pth` hardcodes the main checkout, so an isolated copy silently imports the live tree. Prove which tree loaded and that the command actually ran before believing any result.

## Thermal (verified)

large-v3 CPU on this Mac: 165 back-to-back transcriptions over a real 3605s hour, mean RTF 0.717 (well under 1.0), peak RSS 9.3GB, zero thermal warnings across 122 samples. Sustained-hour envelope holds.
- **A green suite proves nothing about the call site.** The 2026-07-27 Glass batch shipped two features that were dead in production while their tests passed: claim anchoring returned `{}` on every real run because the call site passed `result.full_text` (one line, no timestamps) while six tests hand-built the timestamped markdown production never emits; and an envelope reference test re-implemented the file read inline, so replacing the production reader with `return zeros` left it green. Four instances of one shape in a single batch, including two of the lead's own replacement tests. Rule: the test must INVOKE production with production's own argument, and be parametrised over the config that changes that argument — `output.format` hid a JSON-only failure through three rounds of review.
- **A fix can be correct by luck.** Anchoring's false-positive fix was unreachable dead code (`rstrip()` then testing for a prefix ending in a space) and only *looked* fixed because English summary boilerplate does not appear in a French transcript. Against an English transcript the three original false positives returned. Then the presence-check replacement nearly reintroduced them from the other direction, because whisper sentence-cases every utterance — measured 72 of 72 — so the final rule counts only *mid-sentence* capitals as proper-noun evidence. When a guard passes, check whether it passes on the input distribution or only on the fixture.
- **Auditing a live working tree produces phantom failures.** Five times in one evening a reviewer caught the tree mid-write (1, 2, 3 failed, and once a whole-module `NameError` collection error that self-resolved in 35 s). None were defects. Disk mtime is what separates a race from a regression; a stable-for-N-seconds precondition before any suite run makes it mechanical.
- **The mute path is mutation-verified, so a future change has a baseline to fail against.** An independent Swift audit (2026-07-27) ran eight mutations over the shipped code and every guard held: collapsing `MuteIndicator` to always-verified → 1 red; cutting `restoreUnmutedOnQuit`'s retry loop to a single attempt → 1 red; and **dropping the verify-after-set read-back in `setSystemMuteVerified` → 6 reds**, making the guard the SKILL calls mandatory the most heavily tested thing in the file. Exit paths were enumerated by grep rather than assumed: `⌘Q`, force-quit and logout all route through `willTerminateNotification`, plus the SIGTERM/SIGINT sources and the menu Quit button — no uncovered path. If you touch this code, these are the mutations to re-run.
- **A fix that lands in source can still be absent from production, and BUG5 shipped that way for three days.** `coreaudio.py:_find_binary()` prefers `bin/ownscribe-audio` over anything in `.build`; `bin/` is gitignored (`.gitignore:27`) and only `swift/build.sh` copies into it. So after the BUG5 fix (`75d3061`, Jul 27 14:09) the binary the pipeline actually ran was still dated Jul 24 17:07. Measured on one real dual-track capture: `bin/` produced `recording.wav` **12.81s @24000Hz** from 48 kHz sources, `.build/` produced **5.52s @48000Hz**. The signature is visible in the user's own retained meetings — the two from July 24 are 24000Hz. **My new e2e tests could not see it, three ways:** they hardcoded the `.build` path; `--help` is byte-identical between the two binaries so the smoke test passed against the broken one; and they never passed `--mic`, so `mergeAudioFiles` — where BUG5 lives — was never reached at all. Worse, the duration bound I wrote could not have caught it even on the right binary: 12.81s from a ~5s capture sits inside `1.0 <= d <= 30.0`, while that assertion's own message claimed to guard the 2x class. Fixes: resolve the binary through production's own `_BINARY_CANDIDATES`, drive `--mic`, and assert the merged rate **equals** its sources' rather than bounding a duration; plus a `check.sh` gate comparing `bin/` against every Swift source. Rules: **ask which artifact production loads, not which one you just built**, and pin the observable that the bug changes (a rate) rather than one it merely perturbs (a duration). Found by an agent auditing my own tests adversarially — worth more than another feature.
- **Restoring a backup with `cp` refreshes the mtime and can hide the condition you are testing.** My first mutation of the staleness gate copied a stale binary back into `bin/` and the gate reported "ok" — I nearly concluded my own guard was decorative. The `cp` had stamped it with the current time, so it was no longer stale. Re-run with `touch -t 202607240000` and the gate failed correctly, naming the newer source file. When a mutation unexpectedly survives, verify the mutation actually took effect on the property being read — mtime, file size, a symbol — before believing the guard is at fault.
- **Widening a setter for a test is the banned test-only method under another name.** W0-7's first version changed `AppState.phase` from `public private(set)` to `public internal(set)` so four tests could write it — the same `forcePhaseForTesting` pattern deleted from that exact file hours earlier, except permanent and module-wide. The deeper problem was what the writes bought: `phase = .recording(startedAt:)` does not start a recording, because `recordingController.state` stays `.idle` and **nothing reconciles the two**. So the test proved "dismissFailure ignores an enum value", while its own assertion message claimed "must NOT abort a live recording". Reworked to reach `.failed` by driving a stop with no CLI available, and `.recording` through the capture seams; two tests were **dropped** rather than rewritten because `.processing` and `.done` are not reachable without the MainActor choreography that deadlocked twice that morning. The mutation count fell from a flattering 3 to an honest **1** — which is the truer measurement, not a weaker one. Ask of any forced state: can production produce this, and does anything downstream have to agree with it?
- **"Needs the user" is often "needs the right hardware attached".** The two mute checks were carried as user-only for days. The moment the AirPods disconnected and the built-in mic became the default, both became automatable — because the one case the suite genuinely cannot assert against is the documented macOS *Bluetooth* mute bug, where a red would not distinguish our logic from the platform. Now `RealHardwareMuteTests` mutes the real device, asserts, and mutation-verifies. The pattern that makes a dangerous real test safe: `setUp` records the state it found and skips if it cannot READ it (no restore is possible otherwise), `tearDown` restores it **and asserts the restore**, and the suite skips itself on the fragile hardware class. Verified the teardown holds on the failing path too — after a mutation run that went red, the mic was still restored. Before deferring a check to the user, ask which specific hardware condition blocks it and whether it currently holds.
- **A real end-to-end test earns its cost by correcting your assumptions, not by going green.** Writing `tests/test_real_capture_e2e.py` against the shipped `ownscribe-audio` immediately falsified three beliefs the mocked suite had let stand: the binary has no `--duration` flag (it records until SIGINT), it prints usage on **stderr** not stdout, and it writes **IEEE float32**, which Python's stdlib `wave` rejects with `unknown format: 3` — so the test must read via `soundfile`, the same float32 `envelope.py` deliberately depends on. All three were invisible to 617 passing tests that mock `subprocess`. One further trap: the tap records what the machine OUTPUTS, so on a muted or silent system it correctly produces a valid 48 kHz stereo float header with **zero frames** — my first version captured that silence and blamed the binary, when the fix was to PLAY audio during capture (`afplay`) so there is something to record. Mutation: replacing the playback with a sleep turns 2 of 5 red. And a mutation run inside a `git worktree` gave 5 instant reds that were a **false positive** — `.build` is gitignored, so the binary was absent; the giveaway was 0.44s versus the 16s a real capture takes.
- **The test suite hijacked the real microphone, and the object's CONSTRUCTOR was the culprit — not its `start()`.** The user reported the Mac's audio had gone bad; it tracked to `swift test`. Measured with `/usr/bin/log show | grep -cE 'PauseIO|ResumeIO'`: **0 cycles in the 20 s before a run, 7920 after**, and the AirPods Max input pinned at **24 kHz** (the HFP "phone call" profile) instead of 48 kHz, which dulls playback in every app until macOS renegotiates. Two ways in: the silence-timeout tests never set `isMicCaptureEnabled = false`, and a missing config file means **mic ON** by design (`mic ?? true`), so a temp `homeDir` silently opted them in; the merge tests set `enableMic = true` explicitly and injected no capture at all, opening a real mic *and* a real CoreAudio tap. **The instructive part: injecting a `startMicCapture` seam did not fix it** — bisection showed the same suites still cycling. `MicCapture` holds `private let engine = AVAudioEngine()` as a **stored property**, so the input device is claimed when the object is *constructed*, before any `start()` runs. For a type that grabs hardware in `init`, the seam must control **construction** (`makeMicCapture`), not just starting. Rules: a test that reaches `start()` must inject BOTH captures; a default-ON flag plus a temp home is a silent opt-in, so assert the default your tests inherit; and when a test genuinely needs hardware (`stop()` only merges with a live `micCapture`), gate it behind an env var and keep a hardware-free test for the same guarantee rather than losing the coverage. Diagnostic tool worth reusing: bisect suite-by-suite against the log counter — it named the source in one pass after two wrong hypotheses.
- **A first diagnosis that fits the evidence can still be the wrong cause.** I blamed a third-party notch app polling Bluetooth 7905 times in 20 minutes — real, measured, and correlated with the cycling. The user rejected it on better grounds: that app had run for days without trouble, and the problem began with my changes. **Correlation with a loud process beat causation from my own code**, and the user's temporal evidence was stronger than my volume evidence. When someone says "it started when you changed X", weigh that above a suspicious-looking bystander, and bisect your own work first.
- **When several consumers read one string, the cheap one passes and the expensive one is the real gate.** W0-6 (unique meeting directory) took six attempts, and every rejected one was green on its own tests. `MeetingSummary` derives two display values from the directory name: `displayDate` splits on `_` and needs `parts[1]` to be exactly `HHmm`, `displayTitle` takes `parts[2]` as the slug. **Every candidate name parsed the date; only one kept the title** — so a round-trip test built on `displayDate` (the obvious consumer, and the one the first bug broke) passed on every subsequent wrong answer. The four measured failures: `-2` appended to the minute field blanks the date; `_2` between timestamp and slug makes the title read `2_project review`; `-tmp2` blanks the date again; and a greedy `^(.+)_\d+$` strip pattern turns `2026-07-28_1234` into `2026-07-28`, because `1234` is itself `\d+` — that one would have blanked the date on EVERY meeting, collision or not, which is worse than the bug being fixed. Rules: **enumerate all consumers of a format before changing it** (`grep -rn lastPathComponent`), assert on the *output of each* rather than on the string's shape, and treat "it parses" as necessary and never sufficient. A regex or format string is free to probe — five lines of Python caught the greedy bug that four rounds of reasoning had waved through.
- **A test that types a value production just computed cannot see a format change.** The last W0-6 test hand-wrote `"2024-01-28_1310_project-technical-review-2"` two lines after building a real `MeetingOutputPaths` at that same instant, justified as "Swift cannot produce Python's output". Half true: the slug is Python's, but the timestamp was already in hand. Deriving it widened the mutation kill from 4 of 9 to **5 of 9** on the same file — the literal was silently costing a guard. If a test contains a date literal inside a directory name, it is asserting about a name the app may never emit.
- **A crash report names the frame that trapped, not the code that is wrong — and an agent's throwaway test can look exactly like a production defect.** A handoff from another session (`~/Desktop/handoff-xctest-coreaudio.md`, 2026-07-28) traced five `xctest` SIGTRAPs to `EnrolledSpeakerStore.names(in:)` and recommended replacing an `assertionFailure` on malformed input with a graceful return. Its measurements were sound — 4 crashes in 55 s, and CoreAudio/Bluetooth cycling at ~20x baseline (`BTAudioHALPlugin register` 1054/60s vs 52/60s at rest) tracked the presence of `xctest`, which is a real causal link worth knowing. But the recommended fix would have edited code that has no defect: `names(in:)` contains **zero** `assertionFailure` — it is two `try?`s returning `[]` — and `git log -p --all` on that file shows the string never appeared in its history. `_assertionFailure` is Swift's generic trap symbol for a runtime precondition, and the frame above it in the same stack is `Array._checkSubscript` → an out-of-bounds index. The `usedImages` path settles the provenance: every one of the five ran from `/private/tmp/*/ownscribe-audioPackageTests`, i.e. isolated **copies** made by review agents, not the repo — and the crashing frames belong to those agents' scratch test files (`DesignCheckClaim3Tests`, plus index-based assertions in `TranscriptDocumentTests`). The repo's own suite was green throughout (186 tests, 0 failures). Two rules from this: attribute a trap to the frame that *indexes*, not the one that *traps*, and check the crashing bundle's path before touching production — an audit copy under `/tmp` is not this codebase. Also: agents' throwaway tests that subscript an array (`doc.utterances[2]`) trap instead of failing, killing the whole `xctest` process and taking the run's results with it; prefer `XCTAssertEqual(doc.utterances.count, n)` first, or `.dropFirst().first`.
- **A test that needs a precise interleaving on a serial actor is the wrong instrument — and it deadlocks instead of failing.** Verifying that a finishing pipeline cannot clobber a live recording seemed to need the real interleaving: suspend `runPipeline` inside a fake runner's continuation, start a second recording, then resume. Two attempts HUNG — 23 minutes and 6 minutes — each holding the SwiftPM `.build` lock and blocking two other agents; the lead's own instruction to "model production's fire-and-forget `Task {}`" was the wrong advice and was retracted. Root cause read off a real backtrace (`lldb -p <pid> --batch -o "thread backtrace all"` → frames #7-#11 `XCTWaiter._synchronouslyWaitForTimeInterval` → `waitForExpectations`): `AppState`, the fake runner AND the `XCTestCase` body are all `@MainActor` while XCTest pumps a CFRunLoop on that same thread, so the three-way ordering the test required cannot be forced by `Task.yield()` — when it does not happen, the continuation is never resumed and the test hangs forever rather than reporting. Fix: extract the DECISION from the choreography — a pure `terminalPhase(after:completedWith:)` returning nil unless the phase is still `.processing`. Same claim, 7 tests, 0.001s, and it mutation-checks cleanly (success guard → 4 red, failure guard → 1 red, guarded independently). **A deadlocking test is worse than a failing one and must be deleted, not skipped:** it cannot report, and it blocks every other build on the machine. Corollary for diagnosis: this package's whole suite runs in ~38s, so a `swift test` past ~90s is hanging, not building — and `lldb` on the stuck pid names the cause in one command.
- **The fix for a lying indicator can create a worse lie.** Seeding `isMuted` from `readInputMute()` at launch closes a real defect (a mic muted by a crash or another app read as live, so you join a call believing you are heard). But `restoreUnmutedOnQuit` fires on every exit path, so seeding alone would make the app **silently unmute a mute the user made themselves in System Settings** when it quits — a false sense of mute in a live call, i.e. trading a stale display for the exact failure class the whole mute path exists to prevent. The state therefore has to distinguish a mute this app PERFORMED from one it merely OBSERVED; ownership is taken only when a set is confirmed by read-back, and an observed mute is displayed truthfully and never undone. Reverting `guard isMuted, appOwnsMute` to `guard isMuted` turns 2 tests red; reverting the seeding turns 8 red. Lesson: before making a display reflect reality, check every consumer that ACTS on that display.
- **Two properties passed 160 tests while being replaceable by a constant.** `AppState.isRecording` → `return false` left the whole suite green, yet its only consumer is the window's record button, which would then read "Enregistrer" during a live recording — UI asserting a state it never verified, the same class as the mute-icon bug fixed hours earlier. And removing `headerTimestamp = nil` from `TranscriptDocument`'s timestamped-line branch also left 160 green; it is not an equivalent mutant, because header → stamped line → bare line then invents an utterance AND places it out of chronological order (00:12 after 00:30). Latent, not live — the current formatter never emits that shape — but the transcript format already changed once, which is why that parser exists. Both now have tests that go red on those exact mutations. A property with a single consumer is exactly the shape that escapes coverage.

## 2026-08-03 — the audit that redirected a design rejection, and the batch that closed it

- **A visual verdict dates the BUNDLE and the DATA, not the code.** "Le design n'est pas bon" was
  rendered on an app built 2026-07-30 12:18:46 while 22 UI commits postdated it (`nm -a` on the
  installed binary: 0 `accessibilityIdentifier` symbols vs 10 in sources), on meetings that had
  no anchors/envelope to feed the design's two signature elements. Before auditing code against a
  mockup, `stat` the installed bundle vs `git log --since=<mtime>`, then check the data the UI
  needs exists. Both causes were fixable the same day (`build-app.sh`, `ownscribe backfill`); the
  code gaps were real too, but a third of the complaint was staleness and a third was data.
- **A claim about a modifier is a claim about its RECEIVER.** The inspector rewrite kept
  `.glassEffect()` on the same source line while dissolving the container above it — the receiver
  silently became the ScrollView, the exact anti-pattern being fixed in the sibling file, and the
  author honestly reported it "unmoved". Caught by lane cross-review, not by any test. Sequel:
  the guard's bare-literal matcher `.glassEffect()` declared "no glass" on explicit-shape calls
  `.glassEffect(.regular, in: .rect(...))` — proven live (an injected content-layer violation
  PASSED under the old matcher, failed under `.contains(".glassEffect(")`). When a call's
  spelling gains arguments anywhere, grep every guard that matches it by string.
- **`click at {x,y}` does not change a SwiftUI List's selection — and reports success anyway.**
  Driving the window for the e2e capture needed `set selected of row N of outline 1 ...` (path
  read from the capture's own axtree.txt). Verify the selection changed by reading the NEXT
  capture, never from the click's return. Also: the AX process name is `OwnscribeMenuBar`, not
  "MeetingScribe".
- **Zoom-mute does not stop this app's mic capture.** Zoom's mute gates what Zoom transmits; the
  app records the physical input device directly, so in-room the whole room lands in `mic.wav`
  labeled Owner unless the APP's master mute (or `mic = false`) is used. Documented with the
  in-room workflow in TODO item 10 after the user described his real setup (the room joins Zoom
  too → room voices arrive via `system.wav`, diarizable+nameable — join WITH computer audio or
  the tap records nothing).

## 2026-08-03 evening — the first real call, and what speaker forensics taught

- **A vocative EXCLUDES its speaker; a response only SUGGESTS.** The obvious read — "SPEAKER_02
  asks *qu'est-ce qui a changé, <prénom>*, SPEAKER_01 answers → SPEAKER_01 = the author" — was WRONG,
  refuted by [24:28] where the same voice-coherent cluster (0.782 across its two blocks) itself
  says "si vous êtes d'accord, <prénom>" mid-monologue. Exclusion evidence is hard; turn-taking
  evidence is soft. Build name-inference on exclusions first.
- **Both contradictory identity clues were the literal FIRST and LAST lines of the recording** —
  exactly where diarization mis-attributes most (warm-up, wrap-up overlap). Downweight boundary
  lines as evidence. The user's own hypothesis (he and colleague A talked simultaneously at the end)
  explained the final mis-attributed line: overlap in one mixed channel lands in whichever
  cluster is nearest, sometimes a third party's.
- **The unmuted mic seconds identify who is IN THE ROOM, not who the owner is.** mic[0:6s]
  matched SPEAKER_02 at 0.777 — tempting to read as "that's the owner". The timeline said
  SPEAKER_02 was the one TALKING during those seconds: the laptop mic samples whoever is
  audible nearby. Same measurement, opposite meaning — the cross-reference (what was happening
  at that timestamp) is what kept it honest. It became a usable physical-presence signal.
- **One question to the user can beat any amount of inference.** The 01/02 mapping was 50/50 on
  text and unresolvable by audio alone; "who was in the room with you?" settled it in one word,
  because the mic-presence measurement had converted a physical fact into a cluster identity.
  The auto-suggest feature should do the same: when evidence contradicts, ask the ONE
  discriminating question instead of guessing.
- **Same size ≠ same content.** `recording.wav` and `mic.wav` were byte-identical in SIZE
  (same format × same duration); `cmp` proved different bytes and RMS sampling proved the mix
  carried the meeting. Size equality is a hypothesis generator, never a conclusion.
- **For "is X displayed", the AX tree outranks a screenshot.** The window refused
  `screencapture` at that moment, but the AX dump gave `AXStaticText ="<name 1>"/"<name 2>"/"<name 3>"`
  at real coordinates in the LIVE app — text + position, no pixel interpretation. Know which
  evidence class the claim needs; sometimes the fallback is stronger than the preferred tool.
  (The off-screen render harness could NOT close this one: it isolates the home dir by design,
  so it never sees the real voiceprints DB — a documented blind spot, not a bug.)
- **The threshold got its first real numbers.** Within-speaker 0.725-0.957, worst cross-pair
  0.637 vs a 0.65 threshold — argmax matching absorbs it while both prints exist, but the
  0.013 margin is the empirical case for multi-sample voiceprints, written down before it
  bites.

## 2026-10-21 — first install on a corporate-managed Mac: no Hugging Face, a cloud engine instead (removed 2026-11-26)

- **`git+https://github.com/...` fails here with `Permission denied (publickey)`.** The global git config rewrites `https://github.com/` to SSH, and the only key is for the corporate GitHub host. Install from the archive instead (`uv tool install https://github.com/ynaamane/clew/archive/HEAD.zip`) or clone with `GIT_CONFIG_GLOBAL=/dev/null git clone https://...`.
- **The app finds the CLI at `~/meeting-scribe/.venv/bin/clew` (or `$CLEW_REPO_ROOT`), never on PATH** (`OwnscribeBinaryResolver.swift`). A `uv tool install` gives a working terminal `clew` and an app that says "CLI absent". Here `~/meeting-scribe` is a symlink to `~/clew-src`.
- **The corporate proxy has two layers.** First it re-signs TLS with its own CA (`CERTIFICATE_VERIFY_FAILED`), fixed by exporting the macOS keychains into a PEM and pointing `SSL_CERT_FILE`/`REQUESTS_CA_BUNDLE` at it. Then it redirects `huggingface.co`, `ollama.com`, `registry.ollama.ai` and `lmstudio.ai` to the corporate AI portal. That is policy, not a bug: do not route around it through public mirrors. `download.pytorch.org` is open, so the wav2vec2 alignment models do download.
- **Creating the config from `DEFAULT_CONFIG_TOML` silently turned the mic OFF.** The template says `mic = false`, while the app's no-config default is `mic ?? true`. The next real call recorded only `recording.wav`, so the user's voice and the Owner split were lost for good. Whenever you create a config for a user, diff its values against the defaults they were relying on.
- **A text-only LLM cannot be trusted as a diarizer.** Two different LLMs agreed on 54 % of segments of the same call, and one invented a participant the other never saw. Ship it labelled as a guess, never as fact; in practice it produced duplicated and generic names, and the pass was removed on 2026-11-26 in favour of voice recognition from the audio.
- **A mutation run gave a false RED through a stale `__pycache__` again** (the same trap as 2026-09-10): the mutant `0.0` and the original `0.9` have the same byte size and were written within the same second. Clear `__pycache__` or use `PYTHONDONTWRITEBYTECODE=1` between mutants.
- **Command Line Tools alone cannot build the app**: SwiftUI macros (`@State`) and XCTest ship only with Xcode. After installing it: `sudo xcode-select -s /Applications/Xcode.app`.
- **`scripts/setup-codesign-identity.sh` checks the `openssl` on PATH, not `$OPENSSL_BIN`**, so the documented `OPENSSL_BIN=...` workaround still fails on LibreSSL. Run it with `PATH=/opt/homebrew/opt/openssl@3/bin:$PATH`.
- **`build-app.sh` fails half-way on a managed `/Applications`**: `rm -rf /Applications/Clew.app` empties the bundle and then cannot unlink the directory (the user is not an admin), leaving an EMPTY app. Use `SKIP_INSTALL=1`, then `ditto dist/Clew.app /Applications/Clew.app` into the existing directory, then `codesign --verify` and `cmp` the binary by hand. Back up the old bundle first (`~/clew-backup/`).
- **The library views cached the transcript per meeting id**, so a reprocess or relabel stayed invisible until relaunch, and the user reported "names not assigned" when they were. Views now key on `transcriptModifiedAt`, and `LibrarySelection.resolve` matches by id; with value equality, a changed mtime would have made the selection jump to the first meeting.

## 2026-10-28 — A local wrapper kit for a managed network (not in the repository; details archived in `private/`)

- **A wrapper that must override a tool's endpoint has to beat the user's own settings file.** The tool's `settings.json` `env` outranks the shell, so unsetting shell variables silently bypassed the wrapper. Only a `--settings` layer wins, and since the port is dynamic the wrapper writes a per-run settings file (the value `"0"`, `""` and `"false"` all neutralise a boolean toggle).
- **With `HTTP(S)_PROXY` set and no `NO_PROXY`, a loopback call goes to the network proxy and hangs.** Verified bare (hangs) vs `NO_PROXY` in the settings layer (works).
- **A `claude -p` that hangs says nothing; put a logging proxy in the middle.** The causes were only visible by reading the request the client actually built. A plain `curl` worked from the start because it sent neither of the two things the far end rejected.
- **The real SDK validates its settings at import.** An "is the SDK installed?" probe must use `importlib.util.find_spec`. The real run caught this after 47 green tests, because the fake SDK imported cleanly; the fake now fails at import the same way.
- **A test fixture can contain the bug.** The fake SDK joined its fields with `|`, and the tricky-secret case contained a `|`. The fixture returns JSON now.
- **Keychain spike, abandoned for a `.env`, but worth remembering:** `security find-generic-password -w` prints the password as hex when it holds a non-ASCII byte, which cannot be told apart from a secret that is itself hex. Writing through `security -i` with `-X <hex>` keeps the secret out of `argv`; reading from a process with no controlling terminal needed no prompt.
- **Bash on macOS is 3.2:** no `${var^^}`, associative arrays or `mapfile`. Run installer tests with `/bin/bash`, not the Homebrew one on PATH.
- **A guard needs a test where the guard is the only thing standing.** The `$HOME` guard was bypassable (`$HOME//`, `$HOME/.`, a symlink to it) and only a missing marker file stopped `rm -rf`: plant the marker in the test. A path guard written with string comparison is also bypassed by APFS being case-insensitive (`$R/HOME` vs `$R/home`, `pwd -P` does not normalise case); compare with `[ a -ef b ]` and walk up from `$HOME`. A marker that is a symlink made the installer truncate its target through `: >marker` (accept only a regular file), and a newline or tab in the install path produced an invalid `settings.json` while the installer reported success.
- **`urllib` follows redirects and re-sends `Authorization`; `read1` on a `Content-Length` response that is cut short returns `b""` instead of raising,** only a chunked cut raises `IncompleteRead`.
- **A test harness can lie in three ways, all hit here.** A command launched with `&` from a non-interactive shell gets SIGINT *ignored*, and that disposition survives `exec`, so a Ctrl-C test inside it reached nobody (reset it with `signal.signal(SIGINT, SIG_DFL)` in the forked child). On macOS a process exiting with unread output on its pty blocks in `close`, even against SIGKILL: always drain the master until EIO before `waitpid`. A proxy under test that honours `HTTP_PROXY` makes a loopback fake server unreachable too, so isolate the leg you mean to test. And with a server that is down, "0 requests logged" can just mean the log is written after the reply.
- **Check what the far end RECEIVED, not that a request arrived.** A personal credential in the user's settings reached the fake server instead of the helper-provided one (24 characters vs 661), which would have failed against the real service and leaked a personal credential. The fake now logs header lengths, and the per-run settings layer blanks those variables.
- **Passing the parent pid beats asking for it.** A proxy that reads `os.getppid()` itself captures pid 1 if its parent has already died and then lives forever; the wrapper hands it `$$`. `disown` on the background proxy removes the "Terminated: 15" line bash prints on every exit.
- **A network being unreachable looks exactly like a kit bug.** The target host did not resolve while the VPN was off: check `dscacheutil -q host -a name <host>` before debugging.

## 2026-11-25 — "nothing before Nov 20", deletion, and agent access, built during a live recording

- **"I can't see older meetings" was a UI cap, not lost data.** `~/clew` held all 57 meetings back to 2026-10-21; the Library showed 10 because `RecentTranscriptsStore.recentMeetings(limit: 10)` was the default `AppState` used. List the disk before believing any absence in the UI. Removing the cap then exposed a cost the cap had hidden: every list change re-parsed every full `transcript.md` on the main thread (151-153 ms at 57 meetings, 1.93 s on a synthetic 636). An mtime-keyed `MeetingFactsCache` filled off-main brought it to about 4 ms (tester measurement, 3 warm passes, swiftc -O on the production files).
- **During a live recording, the repo IS production.** The app transcribes at meeting end through the editable `.venv/bin/clew`, so a half-written `cli.py` or a `uv sync` at that moment loses the meeting's transcript. Rules that held for a 59-minute recording: no `uv run/sync/add`, every `cli.py`/`pipeline.py` edit complete in one write followed by `clew --help`, Swift tests filtered only, no install until no `*.tmp.wav` is left. It transcribed fine. One slip: a reviewer ran `pytest` without `-m "not hardware"` and fired two real captures with an `afplay` chime. The mic meter stayed flat, but the bare command is never safe here.
- **A test env must reproduce the production LOCALE, not just the code path.** The invalid-UTF-8 test for the MCP server spawned the server with env `{HOME, PATH}`, which puts Python in the C locale, where stdin uses `surrogateescape` and never raises. So the test passed with the fix removed. Under `LANG=en_US.UTF-8`, the same bytes crashed `clew mcp` (exit 1) because the fix lived only in the module entry point. Same family as the Finder-PATH lesson: the environment is part of the input.
- **The backgrounded-pytest SIGINT trap recurred** (first seen 2026-10-28): `test_sigint_ends_the_server_without_a_traceback` hangs 30 s whenever pytest is launched with `&`, because the child inherits SIGINT as ignored. Reset `SIG_DFL` in the child, or skip when `signal.getsignal(SIGINT) is SIG_IGN`.
- **The documented CoreAudio meter counted itself.** `defendpointd` logs every process's argv, so `log show | grep -c PauseIO` matches its own command line. Use `| grep -E 'PauseIO|ResumeIO' | grep -vc defendpointd` (fixed in CLAUDE.md and the suite-hygiene skill).
- **Mutating code that a `python -I` subprocess runs needs a copied venv.** `-I` drops `PYTHONPATH`, so `_clew.pth` sends the subprocess back to the main checkout and every mutant "survives". The reviewer copied `.venv`, repointed `_clew.pth` and the shebang, and hash-checked the copy against the real file before and after each of 59 mutants.
- **A read-only MCP server plus a CLI is not duplication when both are thin.** All logic lives in `library.py`. MCP gives agents discoverable, permission-scoped read access and has no delete tool on purpose; the CLI carries delete and human use. Its instructions mark transcript text as untrusted, because a participant can speak an instruction aimed at the reading agent.

## 2026-11-26 — copyable meeting ids, a workflow killed by the network, a fake meeting in the render

- **A `not-converged` workflow with null review and test means "never ran", not "failed review".** The meeting-id batch died on a network outage: every agent after the planner hit `ENOTFOUND`, and 12 failures surfaced only as `{"status":"not-converged","review":null,"test":null,"build":null}`. Read the run's `<failures>` before believing anything about the code. The first builder had already written three files mid-work, so the recovery was to edit the builder prompt to audit the partial tree first, then resume with `resumeFromRunId`. The planner came back from cache and the batch converged in 3 rounds.
- **The off-screen render showed a fake meeting called "INDEX.md".** `RenderFixture.isolatedHome` (DesignRenderTests.swift) creates a FOLDER for every entry of `~/clew`, files included, so the new `INDEX.md` became a row and the count read 60 for 59 meetings. The app's own store keeps directories only (`isDirectoryKey`). Same rule as the 2026-07-30 visual review: a screenshot shows the tool's state and the code's state superimposed, so reproduce through the app's code path before filing a defect.
- **`capture.sh` saying "open its window with Cmd-0 first" can mean the screen is locked.** The window was open; the console was locked. Check `ioreg -n Root -d1 -a | grep -A1 IOConsoleLocked` before retrying, and fall back to `render.sh`. The render selects no meeting, so it cannot show the meeting header, the id or its copy button: those stay unverified until someone looks.
- **A copied reference keeps the on-screen timecode, which is not the file's.** Past one hour the app copies `<id> [60:11]` while `transcript.md` writes `[01:00:11]`. The MCP server and `clew show --start` resolve both (60 of 60 sampled past-hour lines), but a plain `grep` of the file does not. This was a deliberate choice, so the copied text matches what the user sees. Document it rather than "fix" it.

## 2026-11-26 — the Prise redesign: a mockup's copy, a width that was not a measure, data the file does not have

- **A mockup's safety copy must be checked against the real mute path, not adopted.** All three variants carried a mute-not-confirmed banner, and the two rated best for accessibility said things like "L'enregistrement continue" or "Seul l'enregistrement est coupé". The planner traced `applyMasterMute`: when the system mute is not confirmed, the app falls back to `setLocalMicMute`, which silences the user only in the RECORDING. So the mockup sentence was half true about the most dangerous silent failure (the user thinks the call cannot hear them). The shipped wording (`MuteWording`) depends on whether a recording is active, and says to mute in the call app as well. Designers write plausible copy; only the code knows which sentence is true.
- **"Cap the column at about 560 pt" was not a reading measure.** Measured with AppKit on a French sample, New York at 15 pt averages 6.80 pt per character, so 560 pt gives about 82 characters per line against the 55–70 target. The cap is now derived from a measuring test (`ReadingMeasure`). Specify a measure in characters and convert it per face and size; a width copied from a mockup in another font is a different measure.
- **A design element can need data the file does not store.** Prise draws per-voice lanes as speech intervals, but `transcript.md` stores only `[start]` per line, with no end. The lanes ship as onset ticks (one mark where each line starts), because drawing widths would have simulated data. Real intervals need the Python writer to emit an end time. Check the data model before accepting a mockup element; "it is in the design" is not a source.
- **`defaultSize(1280×800)` does nothing for an existing user.** SwiftUI applies it only when no saved window frame exists, so the user's previous 1080×660 window survives the install. Say so when claiming a new default size, or reset the frame deliberately.
- **Two reviewers with different lenses recommended different bases.** The visual reviewer chose Carnet (clearest single bright moment), the HIG reviewer chose Prise (most native, most accessible, best mute wording). Both were right on their own criterion. The user chose after seeing both arguments and the mockups opened in a browser, not through a question dialog (they rejected that). Present the disagreement; do not average it away.
- **Parallel verifiers on one Swift tree contend for the SwiftPM lock and for the files.** The visual reviewer's render queued about 4 minutes behind another agent's `swift test`, which looks like a hang (xctest at 0.3 % CPU) but is not. The code reviewer avoided interference by sabotaging production in a frozen copy (`/tmp/review-pristine` → `/tmp/review-clew`, about 197 mutations), confirming the live tree byte-identical afterwards. Mutate in a copy whenever another agent is running suites on the same tree.

## 2026-11-27 — recording and mute exit paths: a display flag is not the hardware

- **A guard on the display flag is not a guard on the hardware.** `restoreUnmutedOnQuit` began with `guard isMuted, appOwnsMute`, and `isMuted` is what the popover shows. After a refused unmute the flag said "live" while the device was still muted, so Cmd+Q, SIGTERM and the Quit button all skipped the one retry that mattered. Ownership of the hardware state (did the app change it, may it still be changed) is its own variable, read back from the device wherever possible. Even after the fix one case was still guarded by the flag: a refused unmute whose readback is unreadable. A mutation that put `isMuted` back survived until a test built exactly that device.
- **A mutation run with a hand-written test filter can report a survivor that is a filtered-out class.** `MuteOwnershipRuleTests` lives in `PipelineSettlementTests.swift`, a file whose other class has a different name; the regex named the file's first class only. Derive the filter from `grep "^final class"` over the files you mean to cover, then read every survivor as "bad test or bad filter" before writing a test.
- **An unread `Pipe()` on a child's stdout is a deadlock at 64 KB and a crash when the app exits.** `PipelineRunner` read stderr (progress) and wrapped stdout in a `Pipe` nobody read. The earlier fix made `JsonProgress` survive a closed stderr; the next write, `click.echo("Transcript saved to ...")`, still raised `BrokenPipeError` (exit 120) before the summary, title and index refresh. Reproduced with a three-line child before changing anything. When a child must outlive its parent, check every inherited descriptor, not the one the last bug named. `/dev/null` is the right sink for an output nobody consumes.
- **Moving a line so an early `return` fits can reorder a realtime teardown.** `MicCapture.stop()` released the file before removing the tap to make room for `guard let createdEngine else { return }`. The tap block writes to that file on the audio thread; removing the tap is what quiesces it. The reordering was invisible to every hardware-free test because the engine is never created there. A source-order guard names the sequence; the real proof needs a recording on hardware.
- **Every folder in the output directory is a meeting.** A start refused by a permission left an empty dated folder that the Library listed. Cleanup after a failed side effect has to remove what the attempt created, and only that: a second test keeps a folder that holds anything else.
- **A WAV that is never released is empty to every reader.** Measured with `AVAudioFile` float32 output: after 5 s, `exit(0)`, `_exit(0)` and SIGKILL all leave 1,924,096 bytes that `afinfo` reads as 0 s and `AVAudioFile.length` as 0. Quitting the app has to stop the captures before it terminates; a crash needs a header repair that is not built yet (see `TODO.md`).

## 2026-12-11 — the first public release of the fork (v0.14.0)

- **Inherited docs can describe code the fork no longer has.** The README said the Swift capture helper "is downloaded automatically on first run", and `docs/configuration.md` said `bash swift/build.sh` was "optional - auto-downloads if skipped". This fork has no download code: `coreaudio._find_binary` looks in `bin/`, `sys.prefix/bin`, a cache folder and `PATH`, and `run_watch` exits with "Run: bash swift/build.sh". So the advertised `uvx` install could transcribe and read the library, but never record. It was caught while rewriting the README for the release, by grepping `src/` for the download the text promised. Before a release, check each install and "it just works" sentence against the code, not against the previous README.
- **A workflow agent can hang on one API request with no error.** On 2026-11-27 the recording-mute builder logged an `api-request` at 10:37 and nothing for 54 minutes. No failure was recorded and no test process was running. The tell was the agent's `agent-<id>.jsonl` mtime, not the workflow status. Recovery followed the 2026-11-26 recipe: resume with `resumeFromRunId`, after adding a prompt note that lists the files the cut-off builder had already edited and tells the rerun to audit them first. The batch then needed one more resume after the session ended, and passed in round 2.
- **A machine with no git identity signs commits with the login and host name.** This Mac has no global `user.name` or `user.email`, so the first commit for the public repository would have carried the corporate login. All earlier commits used the author's personal identity, which is now set with `git config --local` in this checkout. Check `git config user.email` before the first commit on a new machine, and include the author line in the pre-push scan.
