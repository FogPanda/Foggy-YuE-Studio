"""The YuE Studio MCP server exposes valid tools and reads song sidecars."""
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
_spec = importlib.util.spec_from_file_location("yue_studio_mcp", ROOT / "tools" / "yue_studio_mcp.py")
mcp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mcp)


def test_initialize_negotiates_protocol_and_lists_tools():
    init = mcp.handle({"jsonrpc": "2.0", "id": 1, "method": "initialize",
                       "params": {"protocolVersion": "2025-06-18", "capabilities": {}}})
    assert init["result"]["protocolVersion"] == "2025-06-18"
    assert init["result"]["capabilities"]["tools"]["listChanged"] is False

    listing = mcp.handle({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
    tools = listing["result"]["tools"]
    names = {tool["name"] for tool in tools}
    assert {"generate_song", "render_song", "get_status", "list_songs", "get_song",
            "read_score", "write_score", "cancel_song", "transcribe_audio"} <= names
    for tool in tools:
        assert tool["description"]
        assert tool["inputSchema"]["type"] == "object"
        assert isinstance(tool["inputSchema"]["properties"], dict)


def test_get_config_tool_call_is_in_band():
    response = mcp.handle({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                           "params": {"name": "get_config", "arguments": {}}})
    assert response["result"]["isError"] is False
    payload = json.loads(response["result"]["content"][0]["text"])
    assert payload["server"]["name"] == "yue-studio"
    assert payload["worker"].endswith("yue2_worker.py")


def test_unknown_tool_reports_an_error():
    response = mcp.handle({"jsonrpc": "2.0", "id": 4, "method": "tools/call",
                           "params": {"name": "nope", "arguments": {}}})
    assert response["error"]["code"] == -32602


def test_scan_songs_reads_sidecars(tmp_path, monkeypatch):
    monkeypatch.setattr(mcp, "OUTPUT", tmp_path)
    song = tmp_path / "20260101-000000-Test" / "song1"
    song.mkdir(parents=True)
    (song / "audio.flac").write_bytes(b"fLaC")
    (song / "request.json").write_text(json.dumps({"seed": 7, "style": "s", "lyrics": "l"}))
    (song / "result.json").write_text(json.dumps(
        {"title": "Test", "quality": "full", "audio_seconds": 12.5, "truncated": False}))
    (song / "score.abc").write_text("X:1\n")

    songs = mcp.scan_songs()
    assert len(songs) == 1
    assert songs[0]["title"] == "Test"
    assert songs[0]["status"] == "ready"
    assert songs[0]["seconds"] == 12.5
    assert songs[0]["has_score"] is True


def test_write_score_keeps_a_backup(tmp_path, monkeypatch):
    monkeypatch.setattr(mcp, "OUTPUT", tmp_path)
    song = tmp_path / "song1"
    song.mkdir()
    (song / "score.abc").write_text("old")
    result = mcp.tool_write_score({"path": str(song), "abc": "new"})
    assert (song / "score.abc").read_text() == "new"
    assert (song / "score.abc.bak").read_text() == "old"
    assert result["bytes"] == 3


def test_paths_outside_the_songs_folder_are_refused(tmp_path, monkeypatch):
    output = tmp_path / "output"
    output.mkdir()
    outside = tmp_path / "elsewhere" / "song1"
    outside.mkdir(parents=True)
    (outside / "score.abc").write_text("secret")
    monkeypatch.setattr(mcp, "OUTPUT", output)
    for call in (lambda: mcp.tool_write_score({"path": str(outside), "abc": "new"}),
                 lambda: mcp.tool_read_score({"path": str(outside)}),
                 lambda: mcp.song_audio(str(outside))):
        try:
            call()
        except ValueError as exc:
            assert "songs folder" in str(exc)
        else:
            raise AssertionError("a path outside the songs folder was accepted")
    assert (outside / "score.abc").read_text() == "secret"
