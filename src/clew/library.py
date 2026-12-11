"""Read-side access to the meeting library on disk, shared by the CLI and the MCP server.

Everything here returns data and never prints. The only mutating operation is
``trash_meeting``, which moves folders to the Trash rather than deleting them.
"""

from __future__ import annotations

import json
import logging
import re
import shutil
import time
import unicodedata
from dataclasses import asdict, dataclass, field
from datetime import datetime
from pathlib import Path

logger = logging.getLogger(__name__)

_FOLDER_RE = re.compile(r"^(?P<date>\d{4}-\d{2}-\d{2})_(?P<hh>\d{2})(?P<mm>\d{2})(?:_(?P<slug>.+))?$")
_TIMESTAMP = r"(?:\d{2}:){1,2}\d{2}"
_HEADER_RE = re.compile(rf"^\*\*(?P<speaker>.+?)\*\*\s+\[(?P<ts>{_TIMESTAMP})\]\s*$")
_SEGMENT_RE = re.compile(rf"^\[(?P<ts>{_TIMESTAMP})\]\s(?P<text>.*)$")
_LANGUAGE_RE = re.compile(r"^\*\*Language:\*\*\s*(?P<language>\S+)")
_DURATION_RE = re.compile(rf"^\*\*Duration:\*\*\s*(?P<ts>{_TIMESTAMP})")
_IN_PROGRESS_SUFFIX = ".tmp.wav"
_AUDIO_SUFFIXES = (".wav", ".flac", ".m4a", ".mp3")
_FRESH_UNTRANSCRIBED_SECONDS = 2 * 3600
_RECENT_AUDIO_SECONDS = 120
_EXCERPT_CHARS = 240
INDEX_FILENAME = "INDEX.md"
_NO_SPEAKER_YET = object()
_USER_TIMESTAMP_RE = re.compile(r"[0-9]{1,6}(?::[0-9]{2}){0,2}")
_READ_ERRORS = (OSError, ValueError, KeyError)


class MeetingNotFound(LookupError):
    pass


class MeetingBusy(RuntimeError):
    pass


class InvalidArgument(ValueError):
    pass


class MeetingUnreadable(RuntimeError):
    pass


class TrashIncomplete(OSError):
    def __init__(self, error: OSError, trashed: list[Path]) -> None:
        super().__init__(error.errno, error.strerror, error.filename)
        self.trashed = trashed


@dataclass(frozen=True)
class MeetingInfo:
    id: str
    path: str
    started_at: str
    duration_seconds: float | None
    language: str
    speakers: list[str] = field(default_factory=list)
    segment_count: int = 0
    word_count: int = 0
    has_transcript: bool = False
    has_summary: bool = False
    has_audio: bool = False
    in_progress: bool = False
    engine: str | None = None
    excerpt: str = ""
    unreadable: bool = False
    names_attributed_by_llm: bool = False
    unattributed_segments: int = 0

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass(frozen=True)
class SearchHit:
    meeting_id: str
    started_at: str
    timestamp: str
    speaker: str | None
    text: str

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass(frozen=True)
class _ParsedLine:
    timestamp: str
    seconds: float
    speaker: str | None
    text: str


@dataclass(frozen=True)
class _ParsedTranscript:
    language: str
    duration: float | None
    lines: list[_ParsedLine]
    has_speaker_headers: bool


def _seconds(ts: str) -> float:
    parts = [int(p) for p in ts.split(":")]
    h, m, s = (0, *parts) if len(parts) == 2 else parts
    return float(h * 3600 + m * 60 + s)


def _shown(raw: object) -> str:
    text = repr(raw)
    return text if len(text) <= 60 else f"{text[:57]}..."


def parse_timestamp(raw: str) -> float:
    text = raw.strip() if isinstance(raw, str) else ""
    if not _USER_TIMESTAMP_RE.fullmatch(text):
        raise InvalidArgument(f"invalid timestamp {_shown(raw)}: use seconds (90), mm:ss (05:30) or h:mm:ss (1:05:30)")
    parts = [int(p) for p in text.split(":")]
    if any(p >= 60 for p in parts[1:]):
        raise InvalidArgument(
            f"invalid timestamp {_shown(raw)}: minutes and seconds after the first field stay below 60"
        )
    return float(parts[0]) if len(parts) == 1 else _seconds(text)


def parse_since(raw: str) -> str:
    try:
        return datetime.strptime(raw.strip(), "%Y-%m-%d").strftime("%Y-%m-%d")
    except (ValueError, AttributeError):
        raise InvalidArgument(f"invalid date {_shown(raw)}: use YYYY-MM-DD") from None


def _validate_limit(limit: int | None) -> None:
    if limit is not None and limit < 1:
        raise InvalidArgument(f"invalid limit {limit!r}: use a number of 1 or more")


def format_duration(seconds: float | None) -> str:
    if seconds is None:
        return "?"
    total = int(seconds)
    h, rem = divmod(total, 3600)
    m, s = divmod(rem, 60)
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"


def _started_at(name: str) -> str | None:
    match = _FOLDER_RE.match(name)
    if not match:
        return None
    return f"{match['date']} {match['hh']}:{match['mm']}"


def _stays_in_folder(directory: Path, candidate: Path) -> bool:
    return not candidate.is_symlink() or candidate.resolve().parent == directory.resolve()


def _transcript_path(directory: Path) -> Path | None:
    for name in ("transcript.md", "transcript.json"):
        candidate = directory / name
        try:
            if candidate.is_file() and _stays_in_folder(directory, candidate):
                return candidate
        except OSError:
            continue
    return None


def _json_transcript_as_markdown(path: Path) -> str:
    from clew.output.markdown import format_transcript
    from clew.speakers.enrollment_suggest import load_transcript_result

    return format_transcript(load_transcript_result(path.parent))


def _transcript_text(directory: Path) -> str | None:
    path = _transcript_path(directory)
    if path is None:
        return None
    if path.suffix == ".json":
        return _json_transcript_as_markdown(path)
    return path.read_text(errors="replace")


def _parse(text: str) -> _ParsedTranscript:
    language = ""
    duration: float | None = None
    speaker: str | None = None
    has_headers = False
    lines: list[_ParsedLine] = []
    for raw in text.splitlines():
        line = raw.rstrip()
        if m := _LANGUAGE_RE.match(line):
            language = m["language"]
        elif m := _DURATION_RE.match(line):
            duration = _seconds(m["ts"])
        elif m := _HEADER_RE.match(line):
            has_headers = True
            speaker = None if m["speaker"] == "Unknown" else m["speaker"]
        elif m := _SEGMENT_RE.match(line):
            lines.append(_ParsedLine(m["ts"], _seconds(m["ts"]), speaker, m["text"]))
        elif line.strip() and lines:
            last = lines[-1]
            lines[-1] = _ParsedLine(last.timestamp, last.seconds, last.speaker, f"{last.text}\n{line.strip()}")
    return _ParsedTranscript(language, duration, lines, has_headers)


def is_temporary_recording_file(path: Path) -> bool:
    return path.name.endswith(_IN_PROGRESS_SUFFIX)


def _temporary_recording_files(directory: Path) -> list[str]:
    return sorted(p.name for p in directory.iterdir() if is_temporary_recording_file(p))


def _has_recent_audio(directory: Path) -> bool:
    now = time.time()
    for path in directory.iterdir():
        if path.suffix not in _AUDIO_SUFFIXES:
            continue
        try:
            if now - path.stat().st_mtime < _RECENT_AUDIO_SECONDS:
                return True
        except OSError:
            continue
    return False


def in_progress_reason(directory: Path, audio_directory: Path | None = None) -> str | None:
    folders = [folder for folder in (directory, audio_directory) if folder is not None]
    for folder in folders:
        temporary = _temporary_recording_files(folder)
        if temporary:
            return (
                f"{directory.name} is still being recorded ({temporary[0]} exists). "
                "If no recording is running, remove that file by hand and retry."
            )
    if _transcript_path(directory) is None and any(_has_recent_audio(folder) for folder in folders):
        return (
            f"{directory.name} is probably still being recorded: its audio changed less than "
            f"{_RECENT_AUDIO_SECONDS // 60} minutes ago. Wait until the recording has stopped, then retry."
        )
    return None


def _is_in_progress(directory: Path) -> bool:
    return in_progress_reason(directory) is not None


def has_audio(directory: Path) -> bool:
    return any(p.suffix in _AUDIO_SUFFIXES and not is_temporary_recording_file(p) for p in directory.iterdir())


def _names_attributed_by_llm(directory: Path) -> bool:
    try:
        data = json.loads((directory / "speaker_labels.json").read_text())
    except (OSError, ValueError):
        return False
    return isinstance(data, dict) and data.get("source") == "llm"


def _engine(directory: Path) -> str | None:
    try:
        data = json.loads((directory / "transcription_engine.json").read_text())
    except (OSError, ValueError):
        return None
    engine = data.get("engine") if isinstance(data, dict) else None
    return engine if isinstance(engine, str) else None


def _unique_in_order(items: list[str | None]) -> list[str]:
    seen: dict[str, None] = {}
    for item in items:
        if item is not None:
            seen.setdefault(item, None)
    return list(seen)


def _meeting_dirs(root: Path) -> list[Path]:
    if not root.is_dir():
        return []
    dirs = [p for p in root.iterdir() if p.is_dir() and not p.is_symlink() and _FOLDER_RE.match(p.name)]
    return sorted(dirs, key=lambda p: p.name, reverse=True)


def _selected_dirs(root: Path, since: str | None) -> list[Path]:
    dirs = _meeting_dirs(root)
    if since is not None:
        cutoff = parse_since(since)
        dirs = [d for d in dirs if d.name[:10] >= cutoff]
    return dirs


def _info(directory: Path) -> MeetingInfo:
    text = _transcript_text(directory)
    parsed = _parse(text) if text is not None else _ParsedTranscript("", None, [], False)
    lines = parsed.lines
    excerpt = " ".join(" ".join(line.text for line in lines).split())[:_EXCERPT_CHARS]
    return MeetingInfo(
        id=directory.name,
        path=str(directory),
        started_at=_started_at(directory.name) or "",
        duration_seconds=parsed.duration,
        language=parsed.language,
        speakers=_unique_in_order([line.speaker for line in lines]),
        segment_count=len(lines),
        word_count=sum(len(line.text.split()) for line in lines),
        has_transcript=text is not None,
        has_summary=any((directory / n).is_file() for n in ("summary.md", "summary.json")),
        has_audio=has_audio(directory),
        in_progress=_is_in_progress(directory),
        engine=_engine(directory),
        excerpt=excerpt,
        names_attributed_by_llm=_names_attributed_by_llm(directory),
        unattributed_segments=sum(1 for line in lines if line.speaker is None),
    )


def unattributed_note(meeting: MeetingInfo) -> str:
    if not meeting.unattributed_segments:
        return ""
    return f"unattributed:{meeting.unattributed_segments}/{meeting.segment_count}"


def info_or_unreadable(directory: Path) -> MeetingInfo:
    try:
        return _info(directory)
    except _READ_ERRORS as error:
        logger.warning("cannot read meeting folder %s: %s", directory.name, error)
        return MeetingInfo(
            id=directory.name,
            path=str(directory),
            started_at=_started_at(directory.name) or "",
            duration_seconds=None,
            language="",
            unreadable=True,
        )


def list_meetings(root: Path, *, since: str | None = None, limit: int | None = None) -> list[MeetingInfo]:
    _validate_limit(limit)
    dirs = _selected_dirs(root, since)
    if limit is not None:
        dirs = dirs[:limit]
    return [info_or_unreadable(d) for d in dirs]


def _meeting_name(root: Path, meeting_id: str) -> str:
    cleaned = (meeting_id or "").strip().rstrip("/")
    if "/" not in cleaned:
        return cleaned
    try:
        candidate = Path(cleaned).expanduser()
        inside_library = candidate.parent.resolve() == root.resolve()
    except (OSError, RuntimeError):
        inside_library = False
    if not inside_library:
        raise MeetingNotFound(f"invalid meeting id: {meeting_id!r}")
    return candidate.name


def resolve_meeting(root: Path, meeting_id: str) -> Path:
    meeting_id = _meeting_name(root, meeting_id)
    dirs = _meeting_dirs(root)
    if meeting_id == "latest":
        transcribed = [d for d in dirs if _transcript_path(d) is not None]
        if not transcribed:
            raise MeetingNotFound(f"no transcribed meeting in {root}")
        return _inside(root, transcribed[0])
    if not meeting_id or "/" in meeting_id or meeting_id.startswith("."):
        raise MeetingNotFound(f"invalid meeting id: {meeting_id!r}")
    exact = [d for d in dirs if d.name == meeting_id]
    candidates = exact or [d for d in dirs if d.name.startswith(meeting_id)]
    if not candidates:
        raise MeetingNotFound(f"no meeting matches {meeting_id!r}")
    if len(candidates) > 1:
        names = ", ".join(d.name for d in candidates)
        raise MeetingNotFound(f"{meeting_id!r} is ambiguous: {names}")
    return _inside(root, candidates[0])


def _inside(root: Path, directory: Path) -> Path:
    if directory.is_symlink() or directory.resolve().parent != root.resolve():
        raise MeetingNotFound(f"{directory.name} is not inside {root}")
    return directory


def _unparseable(directory: Path, error: Exception) -> MeetingUnreadable:
    return MeetingUnreadable(f"{directory.name}: the transcript cannot be parsed ({type(error).__name__})")


def get_meeting(root: Path, meeting_id: str) -> MeetingInfo:
    directory = resolve_meeting(root, meeting_id)
    try:
        return _info(directory)
    except (ValueError, KeyError) as error:
        raise _unparseable(directory, error) from error


def read_transcript(root: Path, meeting_id: str, *, start: str | None = None, end: str | None = None) -> str:
    lo = parse_timestamp(start) if start is not None else float("-inf")
    hi = parse_timestamp(end) if end is not None else float("inf")
    if lo > hi:
        raise InvalidArgument(f"start {start.strip()} is after end {end.strip()}: the window is empty")
    directory = resolve_meeting(root, meeting_id)
    try:
        text = _transcript_text(directory)
    except (ValueError, KeyError) as error:
        raise _unparseable(directory, error) from error
    if text is None:
        raise MeetingNotFound(f"{directory.name} has no transcript yet")
    if start is None and end is None:
        return text
    parsed = _parse(text)
    out: list[str] = []
    current: object = _NO_SPEAKER_YET
    for line in parsed.lines:
        if not lo <= line.seconds <= hi:
            continue
        if parsed.has_speaker_headers and line.speaker != current:
            current = line.speaker
            out.append(f"\n**{line.speaker or 'Unknown'}** [{line.timestamp}]")
        out.append(f"[{line.timestamp}] {line.text}")
    if not out:
        return ""
    return "\n".join(out).lstrip("\n") + "\n"


def _fold(text: str) -> str:
    decomposed = unicodedata.normalize("NFKD", text)
    folded = "".join(c for c in decomposed if not unicodedata.combining(c)).casefold()
    return folded.replace("œ", "oe").replace("æ", "ae").replace("\u2019", "'").replace("\u2018", "'")


def search_meetings(root: Path, query: str, *, since: str | None = None, limit: int | None = 50) -> list[SearchHit]:
    _validate_limit(limit)
    dirs = _selected_dirs(root, since)
    terms = [_fold(t) for t in query.split() if t.strip()]
    if not terms:
        return []
    hits: list[SearchHit] = []
    for directory in dirs:
        try:
            text = _transcript_text(directory)
        except _READ_ERRORS as error:
            logger.warning("cannot search meeting folder %s: %s", directory.name, error)
            continue
        if text is None:
            continue
        for line in _parse(text).lines:
            folded = _fold(line.text)
            if all(term in folded for term in terms):
                hits.append(
                    SearchHit(
                        directory.name, _started_at(directory.name) or "", line.timestamp, line.speaker, line.text
                    )
                )
                if limit is not None and len(hits) >= limit:
                    return hits
    return hits


def _cell(text: str) -> str:
    return " ".join(text.split()).replace("|", "\\|")


def render_index(root: Path) -> str:
    meetings = list_meetings(root)
    out = [
        "# Clew meeting index",
        "",
        f"{len(meetings)} meetings in `{root}`, newest first. Generated {datetime.now():%Y-%m-%d %H:%M}.",
        "Each folder holds `transcript.md` (speaker headers `**Name** [mm:ss]`, one `[mm:ss] text` line per",
        "segment). `Owner` is the microphone of the person who recorded; other names come from voice",
        "recognition, or, on meetings marked `names by LLM`, from a text-only guess made by an earlier version",
        "of Clew. Treat names as hints, not identities. `unattributed:N/M` counts the lines (N of M) that no",
        "voice was attributed to: a meeting listing only `Owner` next to it is not a meeting where Owner spoke alone.",
        "This file is a snapshot: `clew index --write` refreshes it, and the MCP `get_index` tool renders it live.",
        "",
        "| Meeting | Started | Duration | Lang | Speakers | Words | Status |",
        "|---|---|---|---|---|---|---|",
    ]
    for m in meetings:
        status = []
        if m.unreadable:
            status.append("unreadable")
        elif m.in_progress:
            status.append("recording")
        elif not m.has_transcript:
            status.append("no transcript")
        if m.has_audio:
            status.append("audio")
        if m.names_attributed_by_llm:
            status.append("names by LLM")
        out.append(
            f"| {_cell(m.id)} | {m.started_at} | {format_duration(m.duration_seconds)} | {_cell(m.language) or '?'} | "
            f"{_cell(', '.join(filter(None, [*m.speakers, unattributed_note(m)]))) or '-'} | "
            f"{m.word_count} | {', '.join(status) or '-'} |"
        )
    out += ["", "## Openings", ""]
    for m in meetings:
        if m.excerpt:
            out.append(f"- **{m.id}**: {m.excerpt}")
    return "\n".join(out) + "\n"


def write_index(root: Path) -> Path:
    path = root / INDEX_FILENAME
    tmp = path.with_suffix(".md.tmp")
    try:
        tmp.write_text(render_index(root))
        tmp.replace(path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise
    return path


def refresh_index_if_present(root: Path, meeting_dir: Path | None = None) -> bool:
    if not (root / INDEX_FILENAME).is_file():
        return False
    if meeting_dir is not None and meeting_dir.resolve().parent != root.resolve():
        return False
    write_index(root)
    return True


def _busy_reason(directory: Path, audio_directory: Path | None = None) -> str | None:
    if _transcript_path(directory) is None:
        folders = [folder for folder in (directory, audio_directory) if folder is not None]
        newest = max(
            [folder.stat().st_mtime for folder in folders]
            + [p.stat().st_mtime for folder in folders for p in folder.iterdir()]
        )
        if time.time() - newest < _FRESH_UNTRANSCRIBED_SECONDS:
            return f"{directory.name} has no transcript yet and changed recently (it may still be transcribing)"
    return None


def _trash_destination(trash_dir: Path, name: str) -> Path:
    candidate = trash_dir / name
    n = 1
    while candidate.exists():
        n += 1
        candidate = trash_dir / f"{name} {n}"
    return candidate


@dataclass(frozen=True)
class TrashPlan:
    meeting: Path
    audio: Path | None
    blocker: str | None

    @property
    def sources(self) -> list[Path]:
        return [self.meeting] if self.audio is None else [self.audio, self.meeting]


def trash_plan(root: Path, meeting_id: str, *, audio_dir: Path | None = None, force: bool = False) -> TrashPlan:
    if _meeting_name(root, meeting_id) == "latest":
        raise InvalidArgument("refusing to trash 'latest': name the meeting id explicitly")
    directory = resolve_meeting(root, meeting_id)
    audio_meeting: Path | None = None
    if audio_dir is not None and audio_dir.resolve() != root.resolve():
        candidate = audio_dir / directory.name
        if candidate.is_dir() and not candidate.is_symlink():
            audio_meeting = candidate
    blocker = in_progress_reason(directory, audio_meeting)
    if blocker is None and not force:
        blocker = _busy_reason(directory, audio_meeting)
    return TrashPlan(directory, audio_meeting, blocker)


def trash_blockers(root: Path, meeting_id: str, *, audio_dir: Path | None = None, force: bool = False) -> str | None:
    return trash_plan(root, meeting_id, audio_dir=audio_dir, force=force).blocker


def trash_meeting(
    root: Path,
    meeting_id: str,
    *,
    audio_dir: Path | None = None,
    trash_dir: Path | None = None,
    force: bool = False,
) -> list[Path]:
    plan = trash_plan(root, meeting_id, audio_dir=audio_dir, force=force)
    if plan.blocker:
        raise MeetingBusy(plan.blocker)
    trash = trash_dir or Path.home() / ".Trash"
    moved: list[Path] = []
    for source in plan.sources:
        destination = _trash_destination(trash, source.name)
        try:
            shutil.move(str(source), str(destination))
        except OSError as error:
            reached_the_trash = moved + ([destination] if destination.exists() else [])
            if reached_the_trash:
                raise TrashIncomplete(error, reached_the_trash) from error
            raise
        moved.append(destination)
    return moved
