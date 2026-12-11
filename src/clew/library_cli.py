"""CLI commands over the meeting library: list, show, search, delete, index and mcp."""

from __future__ import annotations

import json
import logging
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

import click

from clew import library

_DEFAULT_SEARCH_LIMIT = 50
_FULL_DISK_ACCESS_HINT = (
    "If macOS refused to write to the Trash, give your terminal Full Disk Access in "
    "System Settings > Privacy & Security."
)


@contextmanager
def _library_errors() -> Iterator[None]:
    try:
        yield
    except library.InvalidArgument as error:
        raise click.UsageError(str(error)) from error
    except (library.MeetingNotFound, library.MeetingBusy, library.MeetingUnreadable) as error:
        raise click.ClickException(str(error)) from error
    except OSError as error:
        raise click.ClickException(
            f"cannot read {error.filename or 'the library'}: {error.strerror or error}"
        ) from error


def _root(ctx: click.Context) -> Path:
    root = ctx.obj["config"].output.resolved_dir
    if not root.is_dir():
        raise click.ClickException(f"the meeting directory {root} does not exist")
    return root


def _print_json(payload: object) -> None:
    click.echo(json.dumps(payload, ensure_ascii=False, indent=2))


def _one_line(text: str) -> str:
    return " ".join(text.split())


def _count(number: int, noun: str) -> str:
    return f"{number} {noun}" if number == 1 else f"{number} {noun}s"


def _status(meeting: library.MeetingInfo) -> str:
    flags = []
    if meeting.unreadable:
        flags.append("unreadable")
    elif meeting.in_progress:
        flags.append("recording")
    elif not meeting.has_transcript:
        flags.append("no-transcript")
    if meeting.has_audio:
        flags.append("audio")
    if meeting.has_summary:
        flags.append("summary")
    return ",".join(flags) or "-"


def _list_line(meeting: library.MeetingInfo) -> str:
    words = f"{meeting.word_count}w" if meeting.has_transcript else "-"
    fields = [
        meeting.id,
        library.format_duration(meeting.duration_seconds),
        meeting.language or "?",
        words,
        ",".join(filter(None, [*meeting.speakers, library.unattributed_note(meeting)])) or "-",
        _status(meeting),
    ]
    return "  ".join(fields)


@click.command("list")
@click.option("--since", default=None, help="Only meetings on or after this date (YYYY-MM-DD).")
@click.option("--limit", type=click.IntRange(min=1), default=None, help="Show at most this many meetings.")
@click.option("--json", "as_json", is_flag=True, help="Print the meetings as JSON.")
@click.pass_context
def list_command(ctx: click.Context, since: str | None, limit: int | None, as_json: bool) -> None:
    """List every recorded meeting, newest first."""
    root = _root(ctx)
    with _library_errors():
        meetings = library.list_meetings(root, since=since, limit=limit)
    if as_json:
        _print_json([m.to_dict() for m in meetings])
        return
    if not meetings:
        message = f"No meetings match --since {since} in {root}." if since else f"No meetings in {root}."
        click.echo(message, err=True)
        return
    for meeting in meetings:
        click.echo(_list_line(meeting))


@click.command("show")
@click.argument("meeting_id")
@click.option("--start", default=None, help="Start of a window: seconds, mm:ss or h:mm:ss.")
@click.option("--end", default=None, help="End of a window: seconds, mm:ss or h:mm:ss.")
@click.option("--json", "as_json", is_flag=True, help="Print the meeting details and transcript as JSON.")
@click.pass_context
def show_command(ctx: click.Context, meeting_id: str, start: str | None, end: str | None, as_json: bool) -> None:
    """Print a meeting's transcript. MEETING_ID is an id, a unique prefix, or 'latest'."""
    root = _root(ctx)
    with _library_errors():
        info = library.get_meeting(root, meeting_id)
        text = library.read_transcript(root, info.id, start=start, end=end)
    if as_json:
        _print_json({"meeting": info.to_dict(), "transcript": text})
        return
    if not text:
        click.echo(f"No segments between {start or 'the beginning'} and {end or 'the end'} in {info.id}.", err=True)
        return
    click.echo(text, nl=False)


@click.command("search")
@click.argument("query", nargs=-1, required=True)
@click.option("--since", default=None, help="Only meetings on or after this date (YYYY-MM-DD).")
@click.option(
    "--limit",
    type=click.IntRange(min=1),
    default=_DEFAULT_SEARCH_LIMIT,
    show_default=True,
    help="Show at most this many hits.",
)
@click.option("--json", "as_json", is_flag=True, help="Print the hits as JSON.")
@click.pass_context
def search_command(ctx: click.Context, query: tuple[str, ...], since: str | None, limit: int, as_json: bool) -> None:
    """Search every transcript. All words must appear in the same segment, ignoring case and accents."""
    text = " ".join(query)
    if not text.strip():
        raise click.UsageError("give at least one non-blank keyword")
    root = _root(ctx)
    with _library_errors():
        hits = library.search_meetings(root, text, since=since, limit=limit)
    if as_json:
        _print_json([h.to_dict() for h in hits])
        return
    if not hits:
        click.echo("No match.", err=True)
        return
    for hit in hits:
        click.echo(f"{hit.meeting_id} [{hit.timestamp}] {hit.speaker or '-'}: {_one_line(hit.text)}")
    if len(hits) == limit:
        shown = "hit" if limit == 1 else f"{limit} hits"
        click.echo(f"Showing the first {shown}; raise --limit to see more.", err=True)


def _plan_deletions(root: Path, audio_dir: Path, meeting_ids: tuple[str, ...], force: bool) -> list[library.TrashPlan]:
    plans: dict[str, library.TrashPlan] = {}
    for meeting_id in meeting_ids:
        plan = library.trash_plan(root, meeting_id, audio_dir=audio_dir, force=force)
        plans.setdefault(plan.meeting.name, plan)
    return list(plans.values())


def _describe_deletion(plan: library.TrashPlan) -> list[str]:
    info = library.info_or_unreadable(plan.meeting)
    if info.unreadable:
        words = "unreadable transcript"
    else:
        words = _count(info.word_count, "word") if info.has_transcript else "no transcript"
    has_audio = info.has_audio or (plan.audio is not None and library.has_audio(plan.audio))
    audio = "audio" if has_audio else "no audio"
    lines = [f"  {info.id}  {library.format_duration(info.duration_seconds)}  {words}  {audio}"]
    if plan.audio is not None:
        lines.append(f"    + separate audio folder: {plan.audio}")
    if plan.blocker:
        lines.append("    BLOCKED")
    return lines


def _refresh_index_quietly(root: Path) -> None:
    try:
        library.refresh_index_if_present(root)
    except Exception:
        logging.getLogger(__name__).debug("Could not refresh the meeting index", exc_info=True)


def _partial_trash_note(name: str, error: OSError) -> str:
    if not isinstance(error, library.TrashIncomplete):
        return ""
    where = ", ".join(str(path) for path in error.trashed)
    return f"\nPart of {name} is already in the Trash ({where}). Run the same command again to move the rest."


def _move_to_trash(root: Path, audio_dir: Path, names: list[str], force: bool) -> None:
    moved: list[str] = []
    for name in names:
        try:
            library.trash_meeting(root, name, audio_dir=audio_dir, force=force)
        except (OSError, library.MeetingBusy, library.MeetingNotFound) as error:
            not_moved = [n for n in names if n not in moved]
            hint = f"\n{_FULL_DISK_ACCESS_HINT}" if isinstance(error, OSError) else ""
            raise click.ClickException(
                f"could not move {name} to the Trash: {error}\n"
                f"Moved: {', '.join(moved) or 'none'}. Not moved: {', '.join(not_moved)}."
                f"{hint}{_partial_trash_note(name, error)}"
            ) from error
        moved.append(name)
        click.echo(f"Moved to Trash: {name}")


@click.command("delete")
@click.argument("meeting_ids", nargs=-1, required=True)
@click.option("--yes", "-y", is_flag=True, help="Do not ask for confirmation.")
@click.option(
    "--force", is_flag=True, help="Also delete a recent meeting that has no transcript yet (never one being recorded)."
)
@click.option("--dry-run", is_flag=True, help="Show what would be moved to the Trash and stop.")
@click.pass_context
def delete_command(ctx: click.Context, meeting_ids: tuple[str, ...], yes: bool, force: bool, dry_run: bool) -> None:
    """Move meetings (transcript and recordings) to the Trash. Nothing is erased for good."""
    config = ctx.obj["config"]
    root = _root(ctx)
    audio_dir = config.output.resolved_audio_dir
    with _library_errors():
        plans = _plan_deletions(root, audio_dir, meeting_ids, force)
        descriptions = [line for plan in plans for line in _describe_deletion(plan)]
    blocked = [plan.blocker for plan in plans if plan.blocker]
    if blocked:
        click.echo(f"{len(plans)} meeting(s) selected, nothing will be moved:")
    else:
        click.echo(f"{len(plans)} meeting(s) would be moved to the Trash:")
    for line in descriptions:
        click.echo(line)
    if blocked:
        raise click.ClickException("nothing was moved:\n" + "\n".join(f"  {reason}" for reason in blocked))
    if dry_run:
        return
    if not yes:
        click.confirm(f"Move {len(plans)} meeting(s) to the Trash?", abort=True)
    _move_to_trash(root, audio_dir, [plan.meeting.name for plan in plans], force)
    _refresh_index_quietly(root)


@click.command("index")
@click.option(
    "--write", "write_file", is_flag=True, help="Write INDEX.md into the meeting directory instead of printing."
)
@click.pass_context
def index_command(ctx: click.Context, write_file: bool) -> None:
    """Print an overview of every meeting, or write it to INDEX.md with --write."""
    root = _root(ctx)
    with _library_errors():
        if write_file:
            click.echo(f"Wrote {library.write_index(root)}")
        else:
            click.echo(library.render_index(root), nl=False)


@click.command("mcp")
@click.option("--dir", "directory", type=click.Path(file_okay=False), default=None, help="Meeting directory to serve.")
@click.pass_context
def mcp_command(ctx: click.Context, directory: str | None) -> None:
    """Run the read-only MCP server on stdin/stdout so an AI agent can read your meetings."""
    from clew import mcp_server

    root = Path(directory).expanduser().resolve() if directory else ctx.obj["config"].output.resolved_dir
    ctx.exit(mcp_server.run(root))


LIBRARY_COMMANDS = (list_command, show_command, search_command, delete_command, index_command, mcp_command)
