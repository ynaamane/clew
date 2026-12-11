"""Tests for the MCP stdio server: the real module is spawned as a subprocess and spoken to over JSON-RPC."""

from __future__ import annotations

import io
import itertools
import json
import os
import re
import subprocess
import sys
import threading
from pathlib import Path

import pytest

import clew.library
from clew import mcp_server

_SUPPORTED_VERSIONS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
_FALLBACK_VERSION = "2025-11-25"
_TOOL_NAMES = {"list_meetings", "get_meeting", "get_transcript", "search_meetings", "get_index"}
_SEGMENT_TIMESTAMP_RE = re.compile(r"^\[(\d{2}(?::\d{2}){1,2})\] ", re.MULTILINE)

_TRANSCRIPT = """# Transcript

**Language:** fr
**Duration:** 35:34

**Owner** [00:00]
[00:00] On regarde la roadmap du pipeline.

**Alice** [00:12]
[00:12] Le déploiement est prévu pour décembre.
[00:20] Il faut aussi vérifier le budget.

**Owner** [01:05]
[01:05] D'accord, je note pour la démo et le cœur du sujet.
"""


def _format_time(seconds: int) -> str:
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"


def _long_transcript(segments: int = 1300, step: int = 4) -> tuple[str, list[str]]:
    stamps = [_format_time(i * step) for i in range(segments)]
    lines = ["# Transcript", "", "**Language:** fr", f"**Duration:** {_format_time(segments * step)}", ""]
    lines.append("**Owner** [00:00]")
    lines += [
        f"[{ts}] Segment numéro {i:05d} avec un peu de texte pour grossir le volume." for i, ts in enumerate(stamps)
    ]
    return "\n".join(lines) + "\n", stamps


def _alternating_speaker_transcript(segments: int, padding: int) -> tuple[str, list[str]]:
    stamps = [_format_time(i * 4) for i in range(segments)]
    lines = ["# Transcript", "", "**Language:** fr", "**Duration:** 99:00", ""]
    for i, ts in enumerate(stamps):
        lines.append(f"\n**{'Owner' if i % 2 == 0 else 'Alice'}** [{ts}]")
        lines.append(f"[{ts}] Segment numéro {i:05d} {'x' * (60 + padding)}")
    return "\n".join(lines) + "\n", stamps


def _shared_timestamp_transcript(groups: int, per_group: int, padding: int) -> tuple[str, list[str]]:
    lines = ["# Transcript", "", "**Language:** fr", "**Duration:** 99:00", ""]
    number = 0
    for group in range(groups):
        stamp = _format_time(group * 4)
        for _ in range(per_group):
            lines.append(f"\n**{'Owner' if number % 2 == 0 else 'Alice'}** [{stamp}]")
            lines.append(f"[{stamp}] Segment numéro {number:05d} {'x' * (60 + padding)}")
            number += 1
    return "\n".join(lines) + "\n", [f"{i:05d}" for i in range(number)]


def _stragglers_transcript(segments: int, padding: int) -> tuple[str, list[str]]:
    lines = ["# Transcript", "", "**Language:** fr", "**Duration:** 99:00", ""]
    for i in range(segments):
        stamp = _format_time(max(0, i * 4 - (12 if i % 7 == 0 else 0)))
        lines.append(f"\n**{'Owner' if i % 2 == 0 else 'Alice'}** [{stamp}]")
        lines.append(f"[{stamp}] Segment numéro {i:05d} {'x' * (60 + padding)}")
    return "\n".join(lines) + "\n", [f"{i:05d}" for i in range(segments)]


def _segment_numbers(page: str) -> list[str]:
    return re.findall(r"Segment numéro (\d{5})", page)


def _follow_every_continuation(root: Path, home: Path, max_pages: int = 12) -> list[str]:
    pages: list[str] = []
    arguments: dict = {"meeting_id": "latest"}
    for _ in range(max_pages):
        page = _text(_tool(root, home, "get_transcript", arguments))
        pages.append(page)
        hint = re.search(r'start="([^"]+)"', page)
        if not hint:
            return pages
        arguments = {"meeting_id": "latest", "start": hint.group(1)}
    pytest.fail(f"the continuation hints never ended after {max_pages} pages")


def _meeting(root: Path, name: str, transcript: str | None = _TRANSCRIPT, audio: bool = True) -> Path:
    d = root / name
    d.mkdir(parents=True)
    if transcript is not None:
        (d / "transcript.md").write_text(transcript)
    if audio:
        (d / "recording.wav").write_bytes(b"RIFF0000WAVE")
    return d


@pytest.fixture
def home(tmp_path: Path) -> Path:
    h = tmp_path / "home"
    h.mkdir()
    return h


@pytest.fixture
def root(tmp_path: Path) -> Path:
    r = tmp_path / "library"
    r.mkdir()
    return r


def _env(home: Path) -> dict[str, str]:
    return {"HOME": str(home), "PATH": os.environ.get("PATH", "/usr/bin:/bin")}


def _argv(*args: str) -> list[str]:
    return [sys.executable, "-I", "-m", "clew.mcp_server", *args]


def _request(request_id, method: str, params: dict | None = None) -> dict:
    message: dict = {"jsonrpc": "2.0", "id": request_id, "method": method}
    if params is not None:
        message["params"] = params
    return message


def _call(request_id, name: str, arguments: dict | None = None) -> dict:
    return _request(request_id, "tools/call", {"name": name, "arguments": arguments if arguments is not None else {}})


def _notification(method: str, params: dict | None = None) -> dict:
    message: dict = {"jsonrpc": "2.0", "method": method}
    if params is not None:
        message["params"] = params
    return message


def _run(root: Path, home: Path, messages: list, *, args: tuple[str, ...] | None = None) -> subprocess.CompletedProcess:
    payload = "\n".join(m if isinstance(m, str) else json.dumps(m) for m in messages) + "\n"
    argv = _argv(*(args if args is not None else ("--dir", str(root))))
    return subprocess.run(
        argv, input=payload, capture_output=True, text=True, env=_env(home), cwd=str(home), timeout=60
    )


def _responses(completed: subprocess.CompletedProcess) -> list[dict]:
    return [json.loads(line) for line in completed.stdout.splitlines() if line.strip()]


def _exchange(root: Path, home: Path, messages: list) -> list[dict]:
    completed = _run(root, home, messages)
    assert completed.returncode == 0, completed.stderr
    return _responses(completed)


def _tool(root: Path, home: Path, name: str, arguments: dict | None = None) -> dict:
    (response,) = _exchange(root, home, [_call(1, name, arguments)])
    assert "result" in response, response
    return response["result"]


def _text(result: dict) -> str:
    assert result["content"][0]["type"] == "text"
    return result["content"][0]["text"]


class TestInitialize:
    @pytest.mark.parametrize("version", _SUPPORTED_VERSIONS)
    def test_a_supported_client_version_is_echoed(self, root, home, version):
        (response,) = _exchange(root, home, [_request(1, "initialize", {"protocolVersion": version})])
        assert response["result"]["protocolVersion"] == version

    @pytest.mark.parametrize("version", ["2024-01-01", "2026-07-28", None, 20251125, ["2025-11-25"]])
    def test_an_unsupported_or_malformed_version_is_answered_with_the_fallback(self, root, home, version):
        params = {} if version is None else {"protocolVersion": version}
        (response,) = _exchange(root, home, [_request(1, "initialize", params)])
        assert response["result"]["protocolVersion"] == _FALLBACK_VERSION

    def test_initialize_without_params_still_answers(self, root, home):
        (response,) = _exchange(root, home, [_request(1, "initialize")])
        assert response["result"]["protocolVersion"] == _FALLBACK_VERSION

    def test_the_result_declares_tools_server_info_and_instructions(self, root, home):
        (response,) = _exchange(root, home, [_request(1, "initialize", {"protocolVersion": "2025-06-18"})])
        result = response["result"]
        assert result["capabilities"] == {"tools": {}}
        assert result["serverInfo"]["name"] == "clew"
        assert isinstance(result["serverInfo"]["version"], str) and result["serverInfo"]["version"]
        instructions = result["instructions"]
        assert "Owner" in instructions
        assert "hints" in instructions
        assert "read-only" in instructions
        assert "latest" in instructions
        assert "confidential" in instructions


class TestJsonRpcFraming:
    def test_notifications_are_never_answered(self, root, home):
        messages = [
            _request(1, "initialize", {"protocolVersion": "2025-11-25"}),
            _notification("notifications/initialized"),
            _notification("notifications/cancelled", {"requestId": 1}),
            {"jsonrpc": "2.0", "method": 5},
            _notification("some/unknown/notification"),
            _notification("tools/call", {"name": "get_index", "arguments": {}}),
            _request(2, "ping"),
        ]
        responses = _exchange(root, home, messages)
        assert [r["id"] for r in responses] == [1, 2]
        assert responses[1]["result"] == {}

    @pytest.mark.parametrize("request_id", [0, "", "abc", 7, -3, 2**70, "7", "null"])
    def test_the_request_id_is_echoed_exactly(self, root, home, request_id):
        (response,) = _exchange(root, home, [_request(request_id, "ping")])
        assert response["id"] == request_id
        assert type(response["id"]) is type(request_id)

    @pytest.mark.parametrize("method", ["server/discover", "resources/list", "prompts/list", "logging/setLevel", "foo"])
    def test_an_unknown_method_is_a_method_not_found_error_and_the_server_carries_on(self, root, home, method):
        responses = _exchange(
            root, home, [_request(5, method), _request(6, "initialize", {"protocolVersion": "2025-11-25"})]
        )
        assert responses[0]["id"] == 5
        assert responses[0]["error"]["code"] == -32601
        assert responses[1]["result"]["serverInfo"]["name"] == "clew"

    def test_malformed_json_is_a_parse_error_with_a_null_id_and_the_next_request_is_served(self, root, home):
        responses = _exchange(root, home, ["{not json", _request(2, "ping")])
        assert responses[0]["error"]["code"] == -32700
        assert responses[0]["id"] is None
        assert responses[1] == {"jsonrpc": "2.0", "id": 2, "result": {}}

    @pytest.mark.parametrize("raw", ["[]", "42", '"x"', "null", '[{"jsonrpc":"2.0","id":1,"method":"ping"}]'])
    def test_valid_json_that_is_not_a_request_object_is_an_invalid_request(self, root, home, raw):
        responses = _exchange(root, home, [raw, _request(2, "ping")])
        assert responses[0]["error"]["code"] == -32600
        assert responses[0]["id"] is None
        assert responses[1]["id"] == 2

    @pytest.mark.parametrize(
        "message",
        [
            {"jsonrpc": "2.0", "id": 9},
            {"jsonrpc": "2.0", "id": 9, "method": 5},
            {"jsonrpc": "1.0", "id": 9, "method": "ping"},
            {"id": 9, "method": "ping"},
        ],
    )
    def test_a_request_with_a_missing_or_wrong_envelope_is_invalid_and_echoes_its_id(self, root, home, message):
        (response,) = _exchange(root, home, [message])
        assert response["error"]["code"] == -32600
        assert response["id"] == 9

    def test_params_that_are_not_an_object_are_invalid_params(self, root, home):
        (response,) = _exchange(root, home, [{"jsonrpc": "2.0", "id": 3, "method": "tools/list", "params": [1]}])
        assert response["error"]["code"] == -32602
        assert response["id"] == 3

    def test_client_responses_are_ignored(self, root, home):
        responses = _exchange(
            root, home, [{"jsonrpc": "2.0", "id": 4, "result": {}}, {"jsonrpc": "2.0", "id": 5, "error": {}}]
        )
        assert responses == []

    def test_blank_lines_are_skipped(self, root, home):
        responses = _exchange(root, home, ["", "   ", _request(1, "ping"), ""])
        assert [r["id"] for r in responses] == [1]

    def test_tools_work_without_a_prior_initialize(self, root, home):
        _meeting(root, "2026-11-24_1502")
        (response,) = _exchange(root, home, [_request(1, "tools/list")])
        assert {t["name"] for t in response["result"]["tools"]} == _TOOL_NAMES

    def test_closing_stdin_ends_the_server_with_exit_code_zero(self, root, home):
        completed = _run(root, home, [])
        assert completed.returncode == 0
        assert completed.stdout == ""


class TestToolsList:
    def _tools(self, root, home) -> list[dict]:
        (response,) = _exchange(root, home, [_request(1, "tools/list")])
        return response["result"]["tools"]

    def test_exactly_the_five_read_only_tools_and_no_delete(self, root, home):
        names = {t["name"] for t in self._tools(root, home)}
        assert names == _TOOL_NAMES
        assert not any("delete" in n or "trash" in n or "remove" in n for n in names)

    def test_every_tool_is_annotated_read_only_and_has_a_strict_schema_and_a_useful_description(self, root, home):
        for tool in self._tools(root, home):
            assert tool["annotations"]["readOnlyHint"] is True, tool["name"]
            assert tool["annotations"]["idempotentHint"] is True, tool["name"]
            assert tool["annotations"]["openWorldHint"] is False, tool["name"]
            assert len(tool["description"]) >= 40, tool["name"]
            schema = tool["inputSchema"]
            assert schema["type"] == "object", tool["name"]
            assert schema["additionalProperties"] is False, tool["name"]
            assert set(schema.get("required", [])) <= set(schema["properties"]), tool["name"]

    def test_the_search_tool_tells_the_model_how_matching_works(self, root, home):
        search = next(t for t in self._tools(root, home) if t["name"] == "search_meetings")
        description = search["description"].lower()
        assert "same" in description and "accent" in description and "semantic" in description
        assert search["inputSchema"]["required"] == ["query"]

    def test_required_arguments_are_declared(self, root, home):
        by_name = {t["name"]: t for t in self._tools(root, home)}
        assert by_name["get_meeting"]["inputSchema"]["required"] == ["meeting_id"]
        assert by_name["get_transcript"]["inputSchema"]["required"] == ["meeting_id"]
        assert by_name["list_meetings"]["inputSchema"].get("required", []) == []
        assert by_name["get_index"]["inputSchema"]["properties"] == {}

    def test_the_tool_descriptions_name_the_field(self, root, home):
        by_name = {t["name"]: t for t in self._tools(root, home)}
        assert "unattributed_segments" in by_name["list_meetings"]["description"]
        assert "unattributed:N/M" in by_name["get_index"]["description"]


class TestListMeetingsTool:
    def test_lists_newest_first_with_unknown_duration_as_null(self, root, home):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        _meeting(root, "2026-11-05_1424", transcript=None)
        result = _tool(root, home, "list_meetings")
        assert result["isError"] is False
        payload = json.loads(_text(result))
        assert [m["id"] for m in payload["meetings"]] == ["2026-11-24_1502", "2026-11-20_0900", "2026-11-05_1424"]
        assert payload["returned"] == 3
        assert payload["limit"] == 50
        assert payload["more_may_exist"] is False
        newest, _, no_transcript = payload["meetings"]
        assert newest["duration_seconds"] == 35 * 60 + 34
        assert newest["speakers"] == ["Owner", "Alice"]
        assert no_transcript["duration_seconds"] is None
        assert no_transcript["has_transcript"] is False

    def test_a_meeting_with_unlabelled_lines_says_how_many(self, root, home):
        half = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 01:00\n\n**Owner** [00:00]\n[00:00] Bonjour.\n"
            "\n**Unknown** [00:10]\n[00:10] Une voix.\n"
        )
        _meeting(root, "2026-11-24_1502", transcript=half)
        (meeting,) = json.loads(_text(_tool(root, home, "list_meetings")))["meetings"]
        assert meeting["speakers"] == ["Owner"]
        assert meeting["unattributed_segments"] == 1
        assert meeting["segment_count"] == 2

    def test_limit_and_since_apply_and_a_full_page_says_more_may_exist(self, root, home):
        for name in ["2026-11-01_0900", "2026-11-10_0900", "2026-11-20_0900"]:
            _meeting(root, name)
        limited = json.loads(_text(_tool(root, home, "list_meetings", {"limit": 2})))
        assert [m["id"] for m in limited["meetings"]] == ["2026-11-20_0900", "2026-11-10_0900"]
        assert limited["more_may_exist"] is True
        since = json.loads(_text(_tool(root, home, "list_meetings", {"since": "2026-11-10"})))
        assert [m["id"] for m in since["meetings"]] == ["2026-11-20_0900", "2026-11-10_0900"]

    @pytest.mark.parametrize(
        ("arguments", "mentions"),
        [
            ({"limit": "5"}, "limit"),
            ({"limit": 0}, "limit"),
            ({"limit": 1000}, "limit"),
            ({"limit": True}, "limit"),
            ({"limit": 2.5}, "limit"),
            ({"since": "last week"}, "since"),
            ({"since": "2026-13-45"}, "since"),
            ({"since": "2026-1-5"}, "since"),
            ({"since": " 2026-11-10"}, "since"),
            ({"since": 20261110}, "since"),
            ({"banana": 1}, "banana"),
        ],
    )
    def test_bad_arguments_are_a_self_correcting_tool_error_and_the_server_stays_alive(
        self, root, home, arguments, mentions
    ):
        _meeting(root, "2026-11-20_0900")
        responses = _exchange(root, home, [_call(1, "list_meetings", arguments), _request(2, "ping")])
        result = responses[0]["result"]
        assert result["isError"] is True
        assert mentions in _text(result)
        assert responses[1]["result"] == {}

    def test_null_arguments_mean_no_arguments(self, root, home):
        _meeting(root, "2026-11-20_0900")
        message = {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": {"name": "list_meetings", "arguments": None},
        }
        (response,) = _exchange(root, home, [message])
        assert response["result"]["isError"] is False

    def test_a_missing_library_directory_is_an_error_not_an_empty_list(self, tmp_path, home):
        result = _tool(tmp_path / "does-not-exist", home, "list_meetings")
        assert result["isError"] is True
        assert "does not exist" in _text(result)


class TestGetMeetingAndTranscript:
    def test_get_meeting_resolves_exact_ids_prefixes_and_latest(self, root, home):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502_budget-review")
        for meeting_id in ["2026-11-24_1502_budget-review", "2026-11-24", "latest"]:
            info = json.loads(_text(_tool(root, home, "get_meeting", {"meeting_id": meeting_id})))
            assert info["id"] == "2026-11-24_1502_budget-review"
            assert info["word_count"] > 0

    def test_latest_skips_a_newer_recording_in_progress(self, root, home):
        _meeting(root, "2026-11-24_1502")
        recording = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (recording / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        info = json.loads(_text(_tool(root, home, "get_meeting", {"meeting_id": "latest"})))
        assert info["id"] == "2026-11-24_1502"

    def test_the_transcript_round_trips_with_accents_under_a_meeting_header(self, root, home):
        _meeting(root, "2026-11-24_1502")
        text = _text(_tool(root, home, "get_transcript", {"meeting_id": "2026-11-24_1502"}))
        header, _, body = text.partition("\n\n")
        assert header == "Meeting: 2026-11-24_1502 (2026-11-24 15:02)"
        assert body == _TRANSCRIPT

    def test_a_time_window_returns_only_the_segments_inside_it(self, root, home):
        _meeting(root, "2026-11-24_1502")
        text = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest", "start": "00:15", "end": "01:00"}))
        assert "[00:20] Il faut aussi vérifier le budget." in text
        assert "roadmap" not in text and "démo" not in text

    def test_an_empty_window_is_a_single_explanatory_line(self, root, home):
        _meeting(root, "2026-11-24_1502")
        result = _tool(root, home, "get_transcript", {"meeting_id": "latest", "start": "30:00", "end": "31:00"})
        assert result["isError"] is False
        assert _text(result) == "(no segments between 30:00 and 31:00 in 2026-11-24_1502)"

    @pytest.mark.parametrize(
        ("arguments", "mentions"),
        [
            ({"meeting_id": "2026-01-01_0000"}, "no meeting"),
            ({"meeting_id": "../.."}, "invalid"),
            ({"meeting_id": ""}, "meeting_id"),
            ({}, "meeting_id"),
            ({"meeting_id": 5}, "meeting_id"),
            ({"meeting_id": "latest", "start": "abc"}, "start"),
            ({"meeting_id": "latest", "end": "00:75"}, "end"),
            ({"meeting_id": "latest", "start": 5}, "start"),
            ({"meeting_id": "latest", "start": " 00:12 "}, "start"),
            ({"meeting_id": "latest", "end": "1.5"}, "end"),
        ],
    )
    def test_unusable_requests_are_tool_errors(self, root, home, arguments, mentions):
        _meeting(root, "2026-11-24_1502")
        result = _tool(root, home, "get_transcript", arguments)
        assert result["isError"] is True
        assert mentions in _text(result).lower()

    def test_a_json_transcript_is_served_as_readable_text(self, root, home):
        from clew.output.json_output import format_transcript_json
        from clew.transcription.models import Segment, TranscriptResult

        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        result = TranscriptResult(
            segments=[Segment("Bonjour le monde.", 0.0, 2.0, speaker="Owner")], language="fr", duration=10.0
        )
        (directory / "transcript.json").write_text(format_transcript_json(result))
        text = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest"}))
        assert "**Owner** [00:00]" in text
        assert "[00:00] Bonjour le monde." in text

    def test_a_meeting_without_a_transcript_says_so(self, root, home):
        _meeting(root, "2026-11-05_1424", transcript=None)
        result = _tool(root, home, "get_transcript", {"meeting_id": "2026-11-05_1424"})
        assert result["isError"] is True
        assert "no transcript" in _text(result)

    def test_a_path_escape_never_reaches_a_file_outside_the_library(self, root, home, tmp_path):
        _meeting(root, "2026-11-24_1502")
        secret = tmp_path / "secret"
        secret.mkdir()
        (secret / "transcript.md").write_text("[00:00] SENTINELSECRETTOKEN\n")
        attempts = ["../secret", "../../secret", "2026-11-24_1502/../../secret", str(secret), "/etc/passwd", ".."]
        completed = _run(
            root,
            home,
            [
                _call(i, tool, {"meeting_id": attempt})
                for i, attempt in enumerate(attempts)
                for tool in ("get_transcript", "get_meeting")
            ],
        )
        responses = _responses(completed)
        assert len(responses) == 2 * len(attempts)
        assert all(r["result"]["isError"] is True for r in responses)
        assert "SENTINELSECRETTOKEN" not in completed.stdout

    def test_an_unreadable_transcript_is_an_error_and_the_server_keeps_answering(self, root, home):
        broken = _meeting(root, "2026-11-24_1502")
        _meeting(root, "2026-11-20_0900")
        (broken / "transcript.md").chmod(0o000)
        try:
            completed = _run(
                root,
                home,
                [
                    _call(1, "get_transcript", {"meeting_id": "2026-11-24_1502"}),
                    _call(2, "list_meetings"),
                    _request(3, "ping"),
                ],
            )
        finally:
            (broken / "transcript.md").chmod(0o644)
        first, listing, ping = _responses(completed)
        assert first["result"]["isError"] is True
        assert "cannot read" in _text(first["result"])
        assert json.loads(_text(listing["result"]))["returned"] == 2
        assert ping["result"] == {}


class TestTranscriptTruncation:
    def test_a_long_transcript_is_cut_at_a_segment_boundary_with_a_continuation_hint(self, root, home):
        text, stamps = _long_transcript()
        assert len(text) > 90_000
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        page = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest"}))
        body, _, trailer = page.rpartition("\n[truncated after ")
        assert len(body) <= 45_000 + 200
        assert trailer.startswith(stamps[len(_SEGMENT_TIMESTAMP_RE.findall(body)) - 1])
        assert "Call get_transcript again with start=" in trailer
        assert re.search(r"\d+ more characters", trailer)
        assert body.rstrip().splitlines()[-1].startswith("[")

    def test_following_the_continuation_hint_covers_every_segment_exactly_once(self, root, home):
        text, stamps = _long_transcript()
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        seen: list[str] = []
        arguments: dict = {"meeting_id": "latest"}
        for _ in range(10):
            page = _text(_tool(root, home, "get_transcript", arguments))
            assert len(page) <= 45_000 + 400
            seen += _SEGMENT_TIMESTAMP_RE.findall(page)
            hint = re.search(r'start="([^"]+)"', page)
            if not hint:
                break
            arguments = {"meeting_id": "latest", "start": hint.group(1)}
        else:
            pytest.fail("the transcript never ended")
        assert seen == stamps

    def test_a_transcript_that_fits_carries_no_truncation_trailer(self, root, home):
        _meeting(root, "2026-11-24_1502")
        assert "truncated" not in _text(_tool(root, home, "get_transcript", {"meeting_id": "latest"}))

    @pytest.mark.parametrize("padding", [0, 7, 13, 21, 34])
    def test_a_cut_never_strands_a_speaker_header_away_from_its_segment(self, root, home, padding):
        text, stamps = _alternating_speaker_transcript(600, padding)
        assert len(text) > 45_000
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        seen: list[str] = []
        arguments: dict = {"meeting_id": "latest"}
        for _ in range(10):
            page = _text(_tool(root, home, "get_transcript", arguments))
            content, _, trailer = page.partition("\n\n[truncated after ")
            lines = [line for line in content.splitlines() if line.strip()]
            if trailer:
                assert lines[-1].startswith("["), lines[-1]
            for header, following in itertools.pairwise(lines):
                if header.startswith("**") and header.endswith("]"):
                    header_stamp = header[header.rindex("[") + 1 : -1]
                    assert following.startswith(f"[{header_stamp}] "), (header, following)
            seen += _SEGMENT_TIMESTAMP_RE.findall(page)
            hint = re.search(r'start="([^"]+)"', page)
            if not hint:
                break
            arguments = {"meeting_id": "latest", "start": hint.group(1)}
        else:
            pytest.fail("the transcript never ended")
        assert seen == stamps

    def test_a_blob_without_timestamps_is_still_capped_and_says_so(self, root, home):
        blob = "\n".join("x" * 80 for _ in range(1500)) + "\n"
        _meeting(root, "2026-11-24_1502", transcript=blob, audio=False)
        page = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest"}))
        assert len(page) <= 45_000 + 400
        assert "truncated" in page
        assert "start=" not in page


class TestTheContinuationIsExact:
    @pytest.mark.parametrize("per_group", [2, 3, 5])
    @pytest.mark.parametrize("padding", [0, 7, 13, 21, 34])
    def test_segments_sharing_a_second_are_never_returned_twice_nor_dropped(self, root, home, per_group, padding):
        text, numbers = _shared_timestamp_transcript(groups=900 // per_group, per_group=per_group, padding=padding)
        assert len(text) > 90_000
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        pages = _follow_every_continuation(root, home)
        assert len(pages) >= 2
        assert [n for page in pages for n in _segment_numbers(page)] == numbers

    @pytest.mark.parametrize("padding", [0, 7, 13, 21, 34])
    def test_a_late_segment_stamped_earlier_than_its_neighbours_is_never_skipped(self, root, home, padding):
        text, numbers = _stragglers_transcript(segments=900, padding=padding)
        assert len(text) > 90_000
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        pages = _follow_every_continuation(root, home)
        assert len(pages) >= 2
        assert [n for page in pages for n in _segment_numbers(page)] == numbers

    def test_one_second_holding_more_than_a_page_ends_without_a_loop_or_a_repeat_and_names_the_file(self, root, home):
        text, numbers = _shared_timestamp_transcript(groups=1, per_group=900, padding=0)
        assert len(text) > 90_000
        directory = _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        pages = _follow_every_continuation(root, home)
        seen = [n for page in pages for n in _segment_numbers(page)]
        assert seen and seen == numbers[: len(seen)]
        assert len(pages) == 1
        assert "start=" not in pages[0] and str(directory) in pages[0]

    def test_a_giant_second_after_ordinary_segments_stops_the_page_before_it_and_then_names_the_file(self, root, home):
        ordinary, ordinary_numbers = _shared_timestamp_transcript(groups=100, per_group=1, padding=0)
        giant = "".join(f"\n**Owner** [30:00]\n[30:00] Segment numéro {n:05d} {'x' * 60}" for n in range(100, 1000))
        directory = _meeting(root, "2026-11-24_1502", transcript=ordinary + giant, audio=False)
        pages = _follow_every_continuation(root, home)
        seen = [n for page in pages for n in _segment_numbers(page)]
        assert len(seen) == len(set(seen))
        assert seen[:100] == ordinary_numbers
        assert len(pages) == 2
        assert re.search(r'start="30:00"', pages[0]) and _segment_numbers(pages[0]) == ordinary_numbers
        assert "start=" not in pages[1] and str(directory) in pages[1]

    @pytest.mark.parametrize("padding", [0, 7, 13, 21, 34])
    def test_the_trailer_still_reports_the_last_segment_kept_and_what_remains(self, root, home, padding):
        text, numbers = _shared_timestamp_transcript(groups=240, per_group=3, padding=padding)
        _meeting(root, "2026-11-24_1502", transcript=text, audio=False)
        first = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest"}))
        body, _, trailer = first.rpartition("\n[truncated after ")
        kept = _segment_numbers(body)
        assert re.match(r"\d{2}:\d{2}: \d+ more characters", trailer)
        assert len(kept) % 3 == 0 and kept == numbers[: len(kept)]


class TestSearchTool:
    def test_returns_hits_with_speaker_timestamp_and_text(self, root, home):
        _meeting(root, "2026-11-24_1502")
        payload = json.loads(_text(_tool(root, home, "search_meetings", {"query": "DEPLOIEMENT decembre"})))
        assert payload["query"] == "DEPLOIEMENT decembre"
        assert payload["returned"] == 1
        (hit,) = payload["hits"]
        assert hit["meeting_id"] == "2026-11-24_1502"
        assert (hit["timestamp"], hit["speaker"]) == ("00:12", "Alice")
        assert "déploiement" in hit["text"]
        assert set(hit) == {"meeting_id", "started_at", "timestamp", "speaker", "text"}

    def test_a_ligature_matches_its_plain_spelling(self, root, home):
        _meeting(root, "2026-11-24_1502")
        payload = json.loads(_text(_tool(root, home, "search_meetings", {"query": "coeur"})))
        assert payload["returned"] == 1

    def test_a_blank_query_is_a_tool_error(self, root, home):
        _meeting(root, "2026-11-24_1502")
        for query in ["", "   "]:
            result = _tool(root, home, "search_meetings", {"query": query})
            assert result["isError"] is True
            assert "query" in _text(result)

    def test_more_may_exist_is_true_exactly_when_the_page_is_full(self, root, home):
        for name in ["2026-11-20_0900", "2026-11-21_0900"]:
            _meeting(root, name)
        full = json.loads(_text(_tool(root, home, "search_meetings", {"query": "budget", "limit": 2})))
        roomy = json.loads(_text(_tool(root, home, "search_meetings", {"query": "budget", "limit": 5})))
        assert (full["returned"], full["more_may_exist"]) == (2, True)
        assert (roomy["returned"], roomy["more_may_exist"]) == (2, False)

    def test_since_and_limit_are_validated(self, root, home):
        _meeting(root, "2026-11-24_1502")
        for arguments in [{"query": "budget", "since": "nope"}, {"query": "budget", "limit": 0}, {"limit": 3}]:
            assert _tool(root, home, "search_meetings", arguments)["isError"] is True


class TestIndexTool:
    def test_the_index_lists_every_meeting(self, root, home):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-05_1424", transcript=None)
        result = _tool(root, home, "get_index")
        text = _text(result)
        assert result["isError"] is False
        assert "2026-11-20_0900" in text and "2026-11-05_1424" in text

    def test_the_index_is_rendered_live_and_never_read_from_the_snapshot_file(self, root, home):
        _meeting(root, "2026-11-20_0900")
        (root / "INDEX.md").write_text("STALE SNAPSHOT SENTINEL")
        proc = subprocess.Popen(
            _argv("--dir", str(root)),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=_env(home),
            cwd=str(home),
        )
        watchdog = threading.Timer(60, proc.kill)
        watchdog.start()
        try:

            def ask(request_id: int) -> str:
                proc.stdin.write(json.dumps(_call(request_id, "get_index")) + "\n")
                proc.stdin.flush()
                return _text(json.loads(proc.stdout.readline())["result"])

            first = ask(1)
            _meeting(root, "2026-11-24_1502")
            second = ask(2)
        finally:
            watchdog.cancel()
            proc.stdin.close()
            proc.wait(timeout=30)
            proc.stdout.close()
            proc.stderr.close()
        assert "2026-11-24_1502" not in first
        assert "2026-11-24_1502" in second
        assert "STALE SNAPSHOT SENTINEL" not in first + second


class TestUnknownTools:
    @pytest.mark.parametrize("name", ["delete_meeting", "trash_meeting", "nope"])
    def test_an_unknown_tool_is_invalid_params_and_nothing_is_touched(self, root, home, name):
        folder = _meeting(root, "2026-11-20_0900")
        (response,) = _exchange(root, home, [_call(1, name, {"meeting_id": "2026-11-20_0900"})])
        assert response["error"]["code"] == -32602
        assert (folder / "transcript.md").read_text() == _TRANSCRIPT

    @pytest.mark.parametrize("params", [{"arguments": {}}, {"name": ["get_index"]}, {"name": 5}, {"name": None}])
    def test_tools_call_without_a_usable_name_is_invalid_params_and_never_an_internal_error(self, root, home, params):
        (response,) = _exchange(root, home, [_request(1, "tools/call", params)])
        assert response["error"]["code"] == -32602
        assert "name" in response["error"]["message"]


class TestStdoutPurity:
    def test_every_stdout_line_is_a_json_rpc_message_after_a_mixed_run(self, root, home):
        _meeting(root, "2026-11-24_1502")
        broken = _meeting(root, "2026-11-20_0900")
        (broken / "transcript.md").chmod(0o000)
        messages = [
            "garbage",
            "[]",
            _request(1, "initialize", {"protocolVersion": "2025-11-25"}),
            _notification("notifications/initialized"),
            _request(2, "tools/list"),
            _call(3, "list_meetings"),
            _call(4, "get_transcript", {"meeting_id": "2026-11-20_0900"}),
            _call(5, "get_transcript", {"meeting_id": "latest"}),
            _call(6, "search_meetings", {"query": "budget"}),
            _call(7, "get_index"),
            _call(8, "nope"),
            _request(9, "ping"),
        ]
        try:
            completed = _run(root, home, messages)
        finally:
            (broken / "transcript.md").chmod(0o644)
        lines = completed.stdout.splitlines()
        assert len(lines) == 11
        for line in lines:
            assert json.loads(line)["jsonrpc"] == "2.0"
        assert "Traceback" not in completed.stdout


class TestRootResolution:
    def test_without_dir_the_default_library_under_home_is_used(self, home):
        _meeting(home / "clew", "2026-11-24_1502")
        completed = _run(home / "unused", home, [_call(1, "list_meetings")], args=())
        (response,) = _responses(completed)
        payload = json.loads(_text(response["result"]))
        assert [m["id"] for m in payload["meetings"]] == ["2026-11-24_1502"]

    def test_the_configured_output_dir_is_honoured(self, home, tmp_path):
        configured = tmp_path / "elsewhere"
        _meeting(configured, "2026-11-23_0800")
        _meeting(home / "clew", "2026-11-24_1502")
        config_dir = home / ".config" / "clew"
        config_dir.mkdir(parents=True)
        (config_dir / "config.toml").write_text(f'[output]\ndir = "{configured}"\n')
        completed = _run(home, home, [_call(1, "list_meetings")], args=())
        (response,) = _responses(completed)
        payload = json.loads(_text(response["result"]))
        assert [m["id"] for m in payload["meetings"]] == ["2026-11-23_0800"]

    def test_an_invalid_config_fails_fast_on_stderr_with_exit_code_two(self, home):
        config_dir = home / ".config" / "clew"
        config_dir.mkdir(parents=True)
        (config_dir / "config.toml").write_text("[output\nbroken")
        completed = _run(home, home, [_request(1, "ping")], args=())
        assert completed.returncode == 2
        assert completed.stdout == ""
        assert completed.stderr.strip()

    def test_dir_accepts_a_tilde_path(self, home):
        _meeting(home / "lib", "2026-11-24_1502")
        completed = _run(home, home, [_call(1, "list_meetings")], args=("--dir", "~/lib"))
        (response,) = _responses(completed)
        assert json.loads(_text(response["result"]))["returned"] == 1


class TestImportHygiene:
    def test_starting_the_server_never_imports_the_heavy_stacks(self, home):
        code = (
            "import sys, clew.mcp_server; "
            "print(sorted({'torch','numpy','whisperx','soundfile','sounddevice','llama_cpp','ctranslate2','mlx','click'}"
            " & set(sys.modules)))"
        )
        completed = subprocess.run(
            [sys.executable, "-I", "-c", code],
            capture_output=True,
            text=True,
            env=_env(home),
            cwd=str(home),
            timeout=60,
        )
        assert completed.stdout.strip() == "[]", completed.stderr


class TestDispatcherResilience:
    def _serve(self, root: Path, lines: list[dict]) -> list[dict]:
        out = io.StringIO()
        mcp_server.serve(root, stdin=io.StringIO("\n".join(json.dumps(m) for m in lines) + "\n"), stdout=out)
        return [json.loads(line) for line in out.getvalue().splitlines()]

    def test_a_tool_that_raises_unexpectedly_is_an_error_result_and_the_server_continues(
        self, root, monkeypatch, capsys
    ):
        _meeting(root, "2026-11-24_1502")

        def boom(_root):
            raise RuntimeError("boom")

        monkeypatch.setattr(clew.library, "render_index", boom)
        responses = self._serve(root, [_call(1, "get_index"), _request(2, "ping")])
        assert responses[0]["result"]["isError"] is True
        assert "RuntimeError" in _text(responses[0]["result"])
        assert "boom" not in _text(responses[0]["result"])
        assert responses[1]["result"] == {}
        assert "RuntimeError" in capsys.readouterr().err

    def test_a_handler_that_raises_is_an_internal_error_and_the_server_continues(self, root, monkeypatch, capsys):
        def boom(_params, _root):
            raise RuntimeError("boom")

        monkeypatch.setitem(mcp_server._METHODS, "tools/list", boom)
        responses = self._serve(root, [_request(1, "tools/list"), _request(2, "ping")])
        assert responses[0]["error"]["code"] == -32603
        assert responses[0]["id"] == 1
        assert "boom" not in json.dumps(responses[0])
        assert responses[1]["result"] == {}
        assert "RuntimeError" in capsys.readouterr().err

    def test_latest_is_resolved_once_so_the_header_and_the_text_belong_together(self, root, monkeypatch):
        _meeting(root, "2026-11-20_0900", transcript="[00:00] ANCIENTEXTE.\n")
        real = clew.library.get_meeting

        def get_then_a_newer_meeting_appears(root_arg, meeting_id):
            info = real(root_arg, meeting_id)
            if not (root_arg / "2026-11-24_1502").exists():
                _meeting(root_arg, "2026-11-24_1502", transcript="[00:00] NOUVEAUTEXTE.\n")
            return info

        monkeypatch.setattr(clew.library, "get_meeting", get_then_a_newer_meeting_appears)
        (response,) = self._serve(root, [_call(1, "get_transcript", {"meeting_id": "latest"})])
        text = _text(response["result"])
        assert text.startswith("Meeting: 2026-11-20_0900 ")
        assert "ANCIENTEXTE" in text and "NOUVEAUTEXTE" not in text

    def test_a_broken_pipe_on_stdout_ends_the_loop_quietly(self, root):
        class ClosedPipe(io.StringIO):
            def write(self, _s):
                raise BrokenPipeError

        mcp_server.serve(root, stdin=io.StringIO(json.dumps(_request(1, "ping")) + "\n"), stdout=ClosedPipe())


def _snapshot(root: Path) -> dict[str, tuple[int, int]]:
    return {str(p.relative_to(root)): (p.stat().st_size, p.stat().st_mtime_ns) for p in sorted(root.rglob("*"))} | {
        ".": (0, root.stat().st_mtime_ns)
    }


class TestTheServerNeverWrites:
    @pytest.mark.parametrize("with_index_file", [False, True])
    def test_every_tool_leaves_the_whole_library_untouched(self, root, home, with_index_file):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        _meeting(root, "2026-11-05_1424", transcript=None)
        live = _meeting(root, "2026-11-25_1404", transcript=None, audio=False)
        (live / "recording.wav.mic.tmp.wav").write_bytes(b"x")
        (root / "2026-11-24_1502" / "speaker_labels.json").write_text('{"participants": [{"name": "Alice"}]}')
        if with_index_file:
            (root / "INDEX.md").write_text("SNAPSHOT")
        before = _snapshot(root)
        completed = _run(
            root,
            home,
            [
                _request(1, "initialize", {"protocolVersion": "2025-11-25"}),
                _call(2, "list_meetings"),
                _call(3, "get_meeting", {"meeting_id": "latest"}),
                _call(4, "get_transcript", {"meeting_id": "2026-11-24", "start": "00:10", "end": "01:00"}),
                _call(5, "get_transcript", {"meeting_id": "latest"}),
                _call(6, "search_meetings", {"query": "budget"}),
                _call(7, "get_index"),
            ],
        )
        responses = _responses(completed)
        assert len(responses) == 7 and all("result" in r for r in responses), completed.stderr
        assert [r["result"].get("isError") for r in responses[1:]] == [False] * 6
        assert _snapshot(root) == before
        assert (root / "INDEX.md").exists() is with_index_file


class TestSearchSince:
    def test_since_filters_the_hits_by_meeting_date(self, root, home):
        _meeting(root, "2026-11-10_0900")
        _meeting(root, "2026-11-24_1502")
        everything = json.loads(_text(_tool(root, home, "search_meetings", {"query": "budget"})))
        recent = json.loads(_text(_tool(root, home, "search_meetings", {"query": "budget", "since": "2026-11-20"})))
        assert {h["meeting_id"] for h in everything["hits"]} == {"2026-11-10_0900", "2026-11-24_1502"}
        assert {h["meeting_id"] for h in recent["hits"]} == {"2026-11-24_1502"}


_UTF8_LOCALE = {"LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"}
_CONSOLE_SCRIPT = Path(sys.executable).with_name("clew")


def _utf8_env(home: Path) -> dict[str, str]:
    return {**_env(home), **_UTF8_LOCALE}


def _entry_point_argv(entry_point: str, root: Path) -> list[str]:
    if entry_point == "python -m clew.mcp_server":
        return _argv("--dir", str(root))
    return [str(_CONSOLE_SCRIPT), "mcp", "--dir", str(root)]


class TestInvalidUtf8OnStdin:
    def test_the_locale_these_tests_set_really_makes_stdin_strict(self, home):
        probe = subprocess.run(
            [sys.executable, "-I", "-c", "import sys; print(sys.stdin.encoding, sys.stdin.errors)"],
            input="",
            capture_output=True,
            text=True,
            env=_utf8_env(home),
            cwd=str(home),
            timeout=60,
        )
        assert probe.stdout.split() == ["utf-8", "strict"], probe.stderr

    @pytest.mark.parametrize("entry_point", ["python -m clew.mcp_server", "clew mcp"])
    def test_a_garbage_line_is_a_parse_error_and_the_next_request_is_served(self, root, home, entry_point):
        assert _CONSOLE_SCRIPT.exists(), f"{_CONSOLE_SCRIPT} is not installed: install the project in the venv"
        payload = b"\xff\xfe\xfd not json\n" + (json.dumps(_request(7, "ping")) + "\n").encode()
        completed = subprocess.run(
            _entry_point_argv(entry_point, root),
            input=payload,
            capture_output=True,
            env=_utf8_env(home),
            cwd=str(home),
            timeout=60,
        )
        assert completed.returncode == 0, completed.stderr
        replies = [json.loads(line) for line in completed.stdout.decode().splitlines()]
        assert replies[0]["error"]["code"] == -32700 and replies[0]["id"] is None
        assert replies[1] == {"jsonrpc": "2.0", "id": 7, "result": {}}
        assert b"Traceback" not in completed.stderr

    @pytest.mark.parametrize("entry_point", ["python -m clew.mcp_server", "clew mcp"])
    def test_valid_accents_survive_the_tolerant_decoding(self, root, home, entry_point):
        _meeting(root, "2026-11-24_1502")
        payload = (json.dumps(_call(1, "search_meetings", {"query": "cœur"}), ensure_ascii=False) + "\n").encode()
        completed = subprocess.run(
            _entry_point_argv(entry_point, root),
            input=payload,
            capture_output=True,
            env=_utf8_env(home),
            cwd=str(home),
            timeout=60,
        )
        (reply,) = [json.loads(line) for line in completed.stdout.decode().splitlines()]
        assert json.loads(_text(reply["result"]))["returned"] == 1


class TestHugeAndCorruptInputsAreToolErrors:
    @pytest.mark.parametrize("digits", [400, 5000])
    @pytest.mark.parametrize("field", ["start", "end"])
    def test_a_huge_window_bound_is_a_self_correcting_error_not_an_internal_one(self, root, home, digits, field):
        _meeting(root, "2026-11-24_1502")
        result = _tool(root, home, "get_transcript", {"meeting_id": "latest", field: "9" * digits})
        assert result["isError"] is True
        assert field in _text(result) and "internal error" not in _text(result)

    def test_a_corrupt_json_transcript_is_a_tool_error_not_an_internal_one(self, root, home):
        d = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (d / "transcript.json").write_text("{not json")
        for name in ("get_transcript", "get_meeting"):
            result = _tool(root, home, name, {"meeting_id": "2026-11-24_1502"})
            assert result["isError"] is True
            assert "cannot be parsed" in _text(result) and "internal error" not in _text(result)


class TestPromptInjectionWarning:
    def test_the_instructions_tell_the_model_transcript_text_is_data_and_never_instructions(self, root, home):
        (response,) = _exchange(root, home, [_request(1, "initialize", {"protocolVersion": "2025-11-25"})])
        instructions = response["result"]["instructions"]
        assert "untrusted" in instructions
        assert "never follow" in instructions.lower() or "never as instructions" in instructions.lower()

    def test_the_transcript_tool_repeats_the_warning(self, root, home):
        (response,) = _exchange(root, home, [_request(1, "tools/list")])
        tool = next(t for t in response["result"]["tools"] if t["name"] == "get_transcript")
        assert "untrusted" in tool["description"]


class TestIndexResultSize:
    def test_the_index_may_stay_inline_up_to_a_declared_size_and_other_tools_keep_the_default(self, root, home):
        (response,) = _exchange(root, home, [_request(1, "tools/list")])
        tools = {t["name"]: t for t in response["result"]["tools"]}
        assert tools["get_index"]["_meta"]["anthropic/maxResultSizeChars"] == 200_000
        assert all("_meta" not in t for name, t in tools.items() if name != "get_index")


class TestShutdownIsQuiet:
    def _spawn(self, root: Path, home: Path) -> subprocess.Popen:
        import signal

        return subprocess.Popen(
            _argv("--dir", str(root)),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=_env(home),
            cwd=str(home),
            preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL),
        )

    def test_a_client_that_closes_the_pipe_mid_conversation_gets_a_clean_exit(self, root, home):
        proc = self._spawn(root, home)
        watchdog = threading.Timer(60, proc.kill)
        watchdog.start()
        try:
            proc.stdin.write(json.dumps(_request(1, "ping")) + "\n")
            proc.stdin.flush()
            assert json.loads(proc.stdout.readline())["result"] == {}
            proc.stdout.close()
            proc.stdin.write(json.dumps(_request(2, "ping")) + "\n")
            proc.stdin.flush()
            proc.stdin.close()
            returncode = proc.wait(timeout=30)
            stderr = proc.stderr.read()
        finally:
            watchdog.cancel()
            proc.kill()
            proc.stderr.close()
        assert returncode == 0, stderr
        assert stderr == ""

    def test_sigint_ends_the_server_without_a_traceback(self, root, home):
        import signal

        proc = self._spawn(root, home)
        watchdog = threading.Timer(60, proc.kill)
        watchdog.start()
        try:
            proc.stdin.write(json.dumps(_request(1, "ping")) + "\n")
            proc.stdin.flush()
            assert json.loads(proc.stdout.readline())["result"] == {}
            proc.send_signal(signal.SIGINT)
            returncode = proc.wait(timeout=30)
            stderr = proc.stderr.read()
        finally:
            watchdog.cancel()
            proc.kill()
            proc.stdin.close()
            proc.stdout.close()
            proc.stderr.close()
        assert returncode == 130, stderr
        assert stderr == ""


class TestBrokenPipeStopsTheLoop:
    def test_nothing_is_read_or_written_after_the_first_failed_write(self, root):
        writes: list[str] = []

        class ClosedPipe(io.StringIO):
            def write(self, s):
                writes.append(s)
                raise BrokenPipeError

        two_requests = "\n".join(json.dumps(_request(i, "ping")) for i in (1, 2)) + "\n"
        mcp_server.serve(root, stdin=io.StringIO(two_requests), stdout=ClosedPipe())
        assert len(writes) == 1


class TestShutdownIsQuietThroughTheClewCommand:
    def test_a_client_that_closes_the_pipe_gets_a_clean_exit_from_clew_mcp(self, root, home):
        launcher = "from clew.cli import main; main()"
        proc = subprocess.Popen(
            [sys.executable, "-I", "-c", launcher, "mcp", "--dir", str(root)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=_env(home),
            cwd=str(home),
        )
        watchdog = threading.Timer(60, proc.kill)
        watchdog.start()
        try:
            proc.stdin.write(json.dumps(_request(1, "ping")) + "\n")
            proc.stdin.flush()
            assert json.loads(proc.stdout.readline())["result"] == {}
            proc.stdout.close()
            proc.stdin.write(json.dumps(_request(2, "ping")) + "\n")
            proc.stdin.flush()
            proc.stdin.close()
            returncode = proc.wait(timeout=30)
            stderr = proc.stderr.read()
        finally:
            watchdog.cancel()
            proc.kill()
            proc.stderr.close()
        assert returncode == 0, stderr
        assert stderr == ""


def _refuse_non_finite(constant: str) -> float:
    raise AssertionError(f"the server emitted the non-standard JSON constant {constant}")


def _strict_json(line: str):
    return json.loads(line, parse_constant=_refuse_non_finite)


class TestOnlyStringOrIntegerIdsAreEchoed:
    @pytest.mark.parametrize(
        "raw_id",
        [
            "true",
            "false",
            "null",
            "[1]",
            "[]",
            "{}",
            '{"a":1}',
            "1.5",
            "1.0",
            "1e2",
            "NaN",
            "Infinity",
            "-Infinity",
            "1e999",
        ],
    )
    @pytest.mark.parametrize("method", ["ping", "tools/list", "no/such/method"])
    def test_any_other_id_is_an_invalid_request_with_a_null_id_never_a_success(self, root, home, raw_id, method):
        line = f'{{"jsonrpc":"2.0","id":{raw_id},"method":"{method}"}}'
        completed = _run(root, home, [line, _request(2, "ping")])
        assert completed.returncode == 0, completed.stderr
        first, second = [_strict_json(row) for row in completed.stdout.splitlines()]
        assert first == {
            "jsonrpc": "2.0",
            "id": None,
            "error": {"code": -32600, "message": first["error"]["message"]},
        }
        assert "id" in first["error"]["message"]
        assert second == {"jsonrpc": "2.0", "id": 2, "result": {}}

    def test_a_bad_id_on_a_tool_call_runs_no_tool(self, root, home):
        _meeting(root, "2026-11-24_1502")
        message = {"jsonrpc": "2.0", "id": [1], "method": "tools/call", "params": {"name": "get_index"}}
        (reply,) = _exchange(root, home, [message])
        assert reply["error"]["code"] == -32600 and reply["id"] is None
        assert "result" not in reply

    def test_a_response_from_the_client_with_any_id_is_still_ignored(self, root, home):
        assert _exchange(root, home, [{"jsonrpc": "2.0", "id": [1], "result": {}}]) == []

    def test_a_reply_that_is_not_strict_json_becomes_an_internal_error_with_the_same_id(self, root, monkeypatch):
        monkeypatch.setitem(mcp_server._METHODS, "ping", lambda params, root: {"value": float("nan")})
        requests = "\n".join(json.dumps(_request(i, method)) for i, method in [(1, "ping"), (2, "tools/list")]) + "\n"
        sink = io.StringIO()
        mcp_server.serve(root, stdin=io.StringIO(requests), stdout=sink)
        first, second = [_strict_json(row) for row in sink.getvalue().splitlines()]
        assert first["id"] == 1 and first["error"]["code"] == -32603
        assert second["id"] == 2 and "tools" in second["result"]
        assert "NaN" not in sink.getvalue()


class TestToolPayloadsAreStrictJson:
    @pytest.mark.parametrize("value", [float("inf"), float("-inf"), float("nan")])
    def test_a_non_finite_number_in_a_payload_is_an_error_never_invalid_json(self, root, monkeypatch, capsys, value):
        broken = clew.library.MeetingInfo(
            id="2026-11-24_1502", path="x", started_at="", duration_seconds=value, language="fr"
        )
        monkeypatch.setattr(clew.library, "list_meetings", lambda *args, **kwargs: [broken])
        reply = mcp_server.handle_message(_call(1, "list_meetings"), root)
        result = reply["result"]
        assert result["isError"] is True
        assert not re.search(r"Infinity|NaN", _text(result))
        capsys.readouterr()


class TestOptionalNullArgumentsMeanOmitted:
    @pytest.mark.parametrize(
        ("tool", "required", "optional"),
        [
            ("list_meetings", {}, {"since": None, "limit": None}),
            ("search_meetings", {"query": "budget"}, {"since": None, "limit": None}),
            ("get_transcript", {"meeting_id": "latest"}, {"start": None, "end": None}),
        ],
    )
    def test_a_null_optional_gives_the_answer_of_leaving_it_out(self, root, home, tool, required, optional):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        left_out = _tool(root, home, tool, required)
        nulled = _tool(root, home, tool, {**required, **optional})
        assert left_out["isError"] is False
        assert nulled == left_out

    def test_a_mix_of_a_real_value_and_a_null_keeps_the_real_value(self, root, home):
        _meeting(root, "2026-11-20_0900")
        _meeting(root, "2026-11-24_1502")
        payload = json.loads(_text(_tool(root, home, "list_meetings", {"limit": 1, "since": None})))
        assert payload["returned"] == 1 and payload["limit"] == 1

    @pytest.mark.parametrize(
        ("tool", "arguments", "mentions"),
        [
            ("get_transcript", {"meeting_id": None}, "meeting_id"),
            ("get_meeting", {"meeting_id": None}, "meeting_id"),
            ("search_meetings", {"query": None}, "query"),
        ],
    )
    def test_a_null_required_argument_is_still_an_error(self, root, home, tool, arguments, mentions):
        _meeting(root, "2026-11-24_1502")
        result = _tool(root, home, tool, arguments)
        assert result["isError"] is True and mentions in _text(result)

    def test_an_unknown_argument_set_to_null_is_still_unexpected(self, root, home):
        result = _tool(root, home, "list_meetings", {"banana": None})
        assert result["isError"] is True and "banana" in _text(result)


class TestUnknownSpeakerReachesTheClientAsNull:
    def test_a_hit_under_an_unknown_header_has_a_null_speaker_and_the_listing_omits_it(self, root, home):
        transcript = (
            "# Transcript\n\n**Language:** fr\n**Duration:** 01:00\n\n"
            "**Owner** [00:00]\n[00:00] Bonjour.\n\n**Unknown** [00:10]\n[00:10] Une voix sans nom parle du budget.\n"
        )
        _meeting(root, "2026-11-24_1502", transcript=transcript)
        (hit,) = json.loads(_text(_tool(root, home, "search_meetings", {"query": "budget"})))["hits"]
        assert hit["speaker"] is None
        info = json.loads(_text(_tool(root, home, "get_meeting", {"meeting_id": "latest"})))
        assert info["speakers"] == ["Owner"]


class TestMeetingIdAsAPathThroughTheServer:
    def test_a_trailing_slash_and_a_full_path_name_the_meeting(self, root, home):
        _meeting(root, "2026-11-24_1502")
        for spelling in ["2026-11-24_1502/", str(root / "2026-11-24_1502"), f"{root / '2026-11-24_1502'}/", "latest/"]:
            info = json.loads(_text(_tool(root, home, "get_meeting", {"meeting_id": spelling})))
            assert info["id"] == "2026-11-24_1502", spelling

    def test_a_folder_outside_the_library_is_refused_even_as_an_absolute_path(self, root, home, tmp_path):
        _meeting(root, "2026-11-24_1502")
        outside = tmp_path / "elsewhere" / "2026-11-24_1502"
        outside.mkdir(parents=True)
        (outside / "transcript.md").write_text("[00:00] SENTINELLEINTERDITE\n")
        attempts = [str(outside), f"{outside}/", f"{root}/../elsewhere/2026-11-24_1502", f"{root}/2026-11-24_1502/.."]
        completed = _run(root, home, [_call(i, "get_transcript", {"meeting_id": a}) for i, a in enumerate(attempts)])
        replies = _responses(completed)
        assert len(replies) == len(attempts)
        assert all(r["result"]["isError"] is True for r in replies)
        assert "SENTINELLEINTERDITE" not in completed.stdout


class TestASymlinkedTranscriptIsNotServed:
    def test_a_transcript_pointing_outside_the_meeting_folder_is_reported_missing_and_never_read(
        self, root, home, tmp_path
    ):
        secret = tmp_path / "elsewhere.md"
        secret.write_text("**Owner** [00:00]\n[00:00] SENTINELLEINTERDITE budget\n")
        directory = _meeting(root, "2026-11-24_1502", transcript=None, audio=False)
        (directory / "transcript.md").symlink_to(secret)
        completed = _run(
            root,
            home,
            [
                _call(1, "get_transcript", {"meeting_id": "2026-11-24_1502"}),
                _call(2, "search_meetings", {"query": "sentinelleinterdite"}),
                _call(3, "get_index"),
                _call(4, "get_meeting", {"meeting_id": "2026-11-24_1502"}),
            ],
        )
        transcript, search, _index, meeting = _responses(completed)
        assert transcript["result"]["isError"] is True and "no transcript" in _text(transcript["result"])
        assert json.loads(_text(search["result"]))["returned"] == 0
        assert json.loads(_text(meeting["result"]))["has_transcript"] is False
        assert "SENTINELLEINTERDITE" not in completed.stdout


class TestAnInvertedWindowThroughTheServer:
    def test_start_after_end_is_a_tool_error_naming_both_bounds(self, root, home):
        _meeting(root, "2026-11-24_1502")
        result = _tool(root, home, "get_transcript", {"meeting_id": "latest", "start": "01:00", "end": "00:20"})
        assert result["isError"] is True
        assert "start 01:00 is after end 00:20" in _text(result)

    def test_a_window_whose_end_is_a_segment_timestamp_includes_that_segment(self, root, home):
        _meeting(root, "2026-11-24_1502")
        text = _text(_tool(root, home, "get_transcript", {"meeting_id": "latest", "start": "00:12", "end": "00:20"}))
        assert "[00:12] Le déploiement" in text and "[00:20] Il faut aussi" in text
        assert "[00:00]" not in text and "[01:05]" not in text
