#!/usr/bin/env python3
"""YuE Studio MCP server — Model Context Protocol tools for YuE2 / SheetSage2.

A deliberately small, dependency-free stdio MCP server. It speaks newline-delimited
JSON-RPC 2.0 on stdin/stdout (the MCP stdio transport) and drives the same long-lived
``tools/yue2_worker.py`` that the native YuE Studio app uses, so generations share the
worker's model cache, scheduler and JSON event protocol instead of reloading the model
on every call.

LM Studio (0.3.17+) reads ``~/.lmstudio/mcp.json``. Print a ready-to-paste block with:

    /path/to/.venv/bin/python tools/yue_studio_mcp.py --print-config

or install/merge it (with a ``.bak`` backup) with:

    /path/to/.venv/bin/python tools/yue_studio_mcp.py --install-lmstudio

Tools: generate_song, render_song, list_songs, get_song, read_score, write_score,
get_status, cancel_song, stop_all, transcribe_audio, transcription_status,
transcription_cancel, list_models, get_config.

This file only uses the standard library and is safe to run with the YuE venv
(which also has the YuE2 package via the repo's ``.pth``).
"""
from __future__ import annotations

import atexit
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from collections import deque
from pathlib import Path

SERVER_NAME = "yue-studio"
SERVER_VERSION = "0.1.0"
PROTOCOL_VERSION = "2025-06-18"

ROOT = Path(__file__).resolve().parents[1]
WORKER = Path(__file__).with_name("yue2_worker.py")
OUTPUT = Path(os.environ.get("YUE2_OUTPUT_DIR") or ROOT / "outputs" / "app").expanduser()

KNOWN_MODELS = [
    {"id": "m-a-p/YuE2-3B", "role": "Style + lyrics → symbolic plan → semantic tokens → acoustic latents (generation and regeneration)."},
    {"id": "goldhub/YuE2-RS-FTW-4.6B_v2", "role": "Current 38-layer 4.6B fine-tune; deeper and slower, same interface and tokenizer."},
    {"id": "goldhub/YuE2-RS-FTW-4.6B", "role": "First 38-layer 4.6B fine-tune, kept for comparison."},
    {"id": "m-a-p/YuE2-Vae", "role": "Default listening decoder: acoustic latents → stereo audio."},
    {"id": "m-a-p/YuE2-Vae-legacy", "role": "Benchmark decoder used to reproduce the recorded evaluation protocol."},
    {"id": "goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors",
     "role": "Grown x3 decoder: cleaner highs, float32, 60-frame tiles, about twice the decode time."},
    {"id": "goldhub/YuE2-VAE-RS-x3/VAE-RS",
     "role": "The 256 chain (U1 upscaler + D256 decoder): the author's cleanest decoder, float32, two files in one folder."},
    {"id": "m-a-p/SheetSage2", "role": "Audio → melody, chords, beats, key, structure, ABC and MIDI (covers / score inspection)."},
    {"id": "m-a-p/MERT-v2-FullSong", "role": "SheetSage2's automatically loaded encoder parent; continuous music features."},
    {"id": "m-a-p/MERT-v2-30s", "role": "Optional continuous feature extractor for short recordings."},
]


# ── Helpers ──────────────────────────────────────────────────────────────────

def log(msg: str) -> None:
    """Diagnostics go to stderr; stdout belongs to JSON-RPC."""
    sys.stderr.write(f"[yue-mcp] {msg}\n")
    sys.stderr.flush()


def read_json(path: Path):
    try:
        return json.loads(Path(path).read_text())
    except Exception:
        return None


def find_python() -> str:
    """The venv that has YuE2 installed: explicit env, repo .venv, then this interpreter."""
    explicit = os.environ.get("YUE2_PYTHON", "").strip()
    if explicit:
        return explicit
    candidates = [ROOT / ".venv" / "bin" / "python", Path.cwd() / ".venv" / "bin" / "python"]
    candidates += [p / ".venv" / "bin" / "python" for p in Path.cwd().resolve().parents]
    for candidate in candidates:
        if candidate.is_file():
            return str(candidate)
    return sys.executable


def _confined(path: Path) -> Path:
    """Resolve a user-supplied path and require it to stay inside the songs folder.

    The MCP server is driven by a language model, so a path in a tool call is untrusted:
    without this, ``write_score`` could overwrite any ``score.abc``-named file on the Mac.
    """
    root = OUTPUT.resolve()
    resolved = Path(path).expanduser().resolve()
    try:
        resolved.relative_to(root)
    except ValueError as exc:
        raise ValueError(f"path must be inside the songs folder {root}") from exc
    return resolved


def song_dir(value: str) -> Path:
    """Accept a song directory, an audio.flac path, or a run/songN path."""
    p = Path(str(value)).expanduser()
    if p.is_file():
        p = p.parent
    return _confined(p)


def song_audio(value: str) -> Path:
    d = song_dir(value)
    return _confined(d / "audio.flac")


def scan_songs(limit: int = 50) -> list[dict]:
    """Songs on disk: <output>/<run>/song<N>/ with audio.flac (ready) or saved tokens."""
    limit = max(1, min(int(limit), 500))
    songs: list[dict] = []
    if not OUTPUT.exists():
        return songs
    runs = sorted((p for p in OUTPUT.iterdir() if p.is_dir()), key=lambda p: p.name, reverse=True)
    for run in runs:
        for directory in sorted(run.glob("song*")):
            if not directory.is_dir():
                continue
            audio, semantic = directory / "audio.flac", directory / "semantic.npy"
            if not audio.exists() and not semantic.exists():
                continue
            request = read_json(directory / "request.json") or {}
            result = read_json(directory / "result.json") or {}
            tokens = read_json(directory / "tokens.json") or {}
            index = int(directory.name[4:]) if directory.name[4:].isdigit() else 0
            songs.append({
                "run": run.name,
                "song": index,
                "path": str(directory),
                "audio": str(audio) if audio.exists() else None,
                "status": "ready" if audio.exists() else "tokens-only",
                "title": result.get("title") or tokens.get("title") or request.get("title") or "",
                "quality": result.get("quality") or tokens.get("quality") or "full",
                "seed": request.get("seed", 0),
                "seconds": result.get("audio_seconds") or round((tokens.get("frames") or 0) / 25, 2),
                "truncated": bool(result.get("truncated")) or bool(tokens.get("truncated")),
                "has_score": (directory / "score.abc").exists(),
            })
            if len(songs) >= limit:
                return songs
    return songs


def song_detail(value: str) -> dict:
    d = song_dir(value)
    if not d.is_dir():
        raise ValueError(f"not a song directory: {d}")
    detail = {"path": str(d)}
    for name in ("request.json", "result.json", "tokens.json", "config.json"):
        obj = read_json(d / name)
        if obj is not None:
            detail[name[:-5]] = obj
    score = d / "score.abc"
    if score.exists():
        detail["score"] = score.read_text(encoding="utf-8", errors="replace")
    detail["files"] = sorted(p.name for p in d.iterdir() if p.is_file())
    return detail


# ── Worker process ───────────────────────────────────────────────────────────

class Worker:
    """One long-lived yue2_worker.py, driven over its JSON-line protocol."""

    def __init__(self, output_dir: Path):
        self.output_dir = output_dir
        self.proc: subprocess.Popen | None = None
        self.cv = threading.Condition()
        self.send_lock = threading.Lock()
        self.events: deque = deque(maxlen=400)
        self.started: list[dict] = []
        self.songs: dict[str, dict] = {}
        self.transcriptions: dict[str, dict] = {}
        self.ready = False
        self.connected = False
        self.seq = 0
        atexit.register(self.stop)

    # -- lifecycle ----------------------------------------------------------
    def alive(self) -> bool:
        return self.proc is not None and self.proc.poll() is None

    def ensure(self) -> None:
        if self.alive():
            return
        self.output_dir.mkdir(parents=True, exist_ok=True)
        env = os.environ.copy()
        env.setdefault("PYTHONUNBUFFERED", "1")
        env.setdefault("TQDM_DISABLE", "1")
        env["YUE2_OUTPUT_DIR"] = str(self.output_dir)
        python = find_python()
        log(f"starting worker: {python} {WORKER} (output={self.output_dir})")
        self.connected = False
        self.proc = subprocess.Popen(
            [python, "-u", str(WORKER)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, cwd=str(ROOT), env=env,
        )
        threading.Thread(target=self._read_stdout, daemon=True).start()
        threading.Thread(target=self._read_stderr, daemon=True).start()

    def stop(self) -> None:
        proc = self.proc
        if proc is None:
            return
        try:
            if proc.poll() is None:
                proc.stdin.write(json.dumps({"cmd": "quit"}) + "\n")
                proc.stdin.flush()
        except Exception:
            pass
        try:
            proc.wait(timeout=3)
        except Exception:
            try:
                proc.terminate()
            except Exception:
                pass
        self.proc = None
        self.connected = False

    # -- io -----------------------------------------------------------------
    def send(self, obj: dict) -> None:
        self.ensure()
        assert self.proc is not None and self.proc.stdin is not None
        with self.send_lock:
            self.proc.stdin.write(json.dumps(obj, ensure_ascii=False) + "\n")
            self.proc.stdin.flush()

    def _read_stdout(self) -> None:
        proc = self.proc
        assert proc is not None and proc.stdout is not None
        for line in proc.stdout:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                obj = {"event": "log", "message": line}
            self._handle(obj)
        with self.cv:
            self.connected = False
            self.cv.notify_all()

    def _read_stderr(self) -> None:
        proc = self.proc
        assert proc is not None and proc.stderr is not None
        for line in proc.stderr:
            sys.stderr.write(line)
            sys.stderr.flush()

    def _handle(self, obj: dict) -> None:
        event = obj.get("event")
        with self.cv:
            self.seq += 1
            obj["_seq"] = self.seq
            if event == "ready":
                self.ready = True
                self.connected = True
            elif event == "started":
                self.started.append(obj)
                for song in obj.get("songs", []):
                    self.songs[song["path"]] = {"stage": "queued", "progress": 0.0,
                                                "detail": "", "engine": "", "run": obj.get("job", ""),
                                                "title": obj.get("title", ""), "updated": time.time()}
            elif event in ("stage", "progress", "song", "failed"):
                path = obj.get("path", "")
                state = self.songs.setdefault(path, {"progress": 0.0})
                if obj.get("stage"):
                    state["stage"] = obj["stage"]
                if obj.get("detail") is not None:
                    state["detail"] = obj["detail"]
                if obj.get("fraction") is not None:
                    state["progress"] = obj["fraction"]
                if obj.get("engine") is not None:
                    state["engine"] = obj["engine"]
                if event == "song":
                    state["stage"] = "ready"
                    state["progress"] = 1.0
                    state["seconds"] = obj.get("seconds")
                if event == "failed":
                    state["stage"] = "failed"
                    state["detail"] = obj.get("message", "")
                state["updated"] = time.time()
            elif event == "transcribe":
                rid = obj.get("id", "")
                state = self.transcriptions.setdefault(rid, {})
                state.update({k: v for k, v in obj.items() if k not in {"event", "_seq"}})
                state["updated"] = time.time()
            self.events.append(obj)
            self.cv.notify_all()

    def wait(self, predicate, timeout: float):
        """Wait until predicate() returns non-None. Helpers read worker state under cv."""
        deadline = time.time() + max(0.0, timeout)
        with self.cv:
            while True:
                value = predicate()
                if value is not None:
                    return value
                remaining = deadline - time.time()
                if remaining <= 0:
                    return None
                self.cv.wait(min(remaining, 0.5))

    # -- events -------------------------------------------------------------
    def wait_event(self, since: int, events: set[str], timeout: float):
        def predicate():
            for item in self.events:
                if item.get("_seq", 0) > since and item.get("event") in events:
                    return item
            return None
        return self.wait(predicate, timeout)

    def recent(self, limit: int = 40) -> list[dict]:
        with self.cv:
            return [dict(e) for e in list(self.events)[-limit:]]

    def inflight(self) -> list[dict]:
        active = {"queued", "planning", "tokens", "synth", "decode"}
        with self.cv:
            return [{"path": p, **s} for p, s in self.songs.items() if s.get("stage") in active]


WORKER_STATE = Worker(OUTPUT)


# ── Tool implementations ─────────────────────────────────────────────────────

def tool_generate(args: dict) -> dict:
    style = str(args.get("style", "")).strip()
    lyrics = str(args.get("lyrics", "")).strip()
    if not style or not lyrics:
        raise ValueError("style and lyrics are required")
    request = {"cmd": "generate", "style": style, "lyrics": lyrics,
               "cot": args.get("cot", "full"), "seed": int(args.get("seed", 831001)),
               "random_seed": bool(args.get("random_seed", False)),
               "batch": int(args.get("batch", 1)), "max_tokens": int(args.get("max_tokens", 9000)),
               "quality": args.get("quality", "full"), "draft_steps": int(args.get("draft_steps", 8)),
               "engines": args.get("engines", "gpu+ane"),
               "instrumental": bool(args.get("instrumental", False)),
               "title": str(args.get("title", ""))}
    for key in ("abc", "abc_open", "cfg_scale", "ode_steps", "abc_sampling", "semantic_sampling"):
        if args.get(key) is not None:
            request[key] = args[key]
    since = WORKER_STATE.seq
    WORKER_STATE.send(request)
    event = WORKER_STATE.wait_event(since, {"started", "error", "failed"}, timeout=30)
    if not event:
        return {"queued": None, "worker_alive": WORKER_STATE.alive(),
                "note": "No started/error event within 30 s; the worker may still be loading. Use get_status."}
    if event.get("event") != "started":
        return {"queued": False, "error": event.get("message", "generation was not queued")}
    return {"queued": True, "job": event.get("job"), "output": event.get("output"),
            "title": event.get("title"), "songs": event.get("songs", []),
            "note": "Queued. Generation runs in the worker; use get_status or list_songs to follow progress."}


def tool_render(args: dict) -> dict:
    path = str(args.get("path", "")).strip()
    if not path:
        raise ValueError("path (a song directory or its audio.flac) is required")
    request = {"cmd": "render", "path": str(song_dir(path)), "quality": args.get("quality", "full"),
               "engines": args.get("engines", "gpu+ane")}
    if args.get("ode_steps") is not None:
        request["ode_steps"] = int(args["ode_steps"])
    since = WORKER_STATE.seq
    WORKER_STATE.send(request)
    event = WORKER_STATE.wait_event(since, {"started", "error", "failed"}, timeout=30)
    if not event:
        return {"queued": None, "worker_alive": WORKER_STATE.alive(),
                "note": "No started/error event within 30 s; use get_status."}
    if event.get("event") != "started":
        return {"queued": False, "error": event.get("message", "render was not queued")}
    return {"queued": True, "job": event.get("job"), "output": event.get("output"),
            "songs": event.get("songs", [])}


def tool_status(_args: dict) -> dict:
    inflight = WORKER_STATE.inflight()
    with WORKER_STATE.cv:
        transcriptions = {k: dict(v) for k, v in WORKER_STATE.transcriptions.items()}
        ready = WORKER_STATE.ready
        connected = WORKER_STATE.connected
        started = len(WORKER_STATE.started)
    return {
        "worker": {"alive": WORKER_STATE.alive(), "ready": ready, "connected": connected,
                   "python": find_python(), "output": str(WORKER_STATE.output_dir)},
        "jobs_started": started,
        "inflight": inflight,
        "transcriptions": transcriptions,
        "recent_events": WORKER_STATE.recent(25),
    }


def tool_list_songs(args: dict) -> dict:
    songs = scan_songs(int(args.get("limit", 30)))
    return {"output": str(OUTPUT), "count": len(songs), "songs": songs}


def tool_get_song(args: dict) -> dict:
    return song_detail(str(args.get("path", "")))


def tool_read_score(args: dict) -> dict:
    d = song_dir(str(args.get("path", "")))
    score = d / "score.abc"
    if not score.exists():
        raise ValueError(f"no score.abc in {d}")
    return {"path": str(score), "abc": score.read_text(encoding="utf-8", errors="replace")}


def tool_write_score(args: dict) -> dict:
    d = song_dir(str(args.get("path", "")))
    abc = args.get("abc")
    if not isinstance(abc, str):
        raise ValueError("abc (string) is required")
    if not d.is_dir():
        raise ValueError(f"not a song directory: {d}")
    score = d / "score.abc"
    if score.exists():
        shutil.copy2(score, score.with_suffix(".abc.bak"))
    score.write_text(abc, encoding="utf-8")
    return {"path": str(score), "bytes": len(abc.encode("utf-8")), "backup": str(score.with_suffix(".abc.bak"))}


def tool_cancel(args: dict) -> dict:
    path = str(args.get("path", "")).strip()
    if not path:
        raise ValueError("path is required")
    audio = song_audio(path)
    since = WORKER_STATE.seq
    WORKER_STATE.send({"cmd": "cancel", "path": str(audio)})
    event = WORKER_STATE.wait_event(since, {"error", "stage"}, timeout=5)
    if event and event.get("event") == "error":
        return {"cancelled": False, "error": event.get("message", "")}
    return {"cancelled": True, "path": str(audio)}


def tool_stop(_args: dict) -> dict:
    WORKER_STATE.send({"cmd": "stop"})
    return {"stopped": True, "note": "Stop requested for all queued/running songs."}


def tool_transcribe(args: dict) -> dict:
    audio = str(args.get("audio", "")).strip()
    if not audio:
        raise ValueError("audio (path to a recording) is required")
    rid = "mcp-" + str(int(time.time() * 1000))
    request = {"cmd": "transcribe", "id": rid, "audio": audio,
               "task": args.get("task", "melody-full"), "offline": bool(args.get("offline", False))}
    since = WORKER_STATE.seq
    WORKER_STATE.send(request)
    event = WORKER_STATE.wait_event(since, {"transcribe", "error"}, timeout=30)
    if event and event.get("event") == "error":
        return {"started": False, "error": event.get("message", "")}
    return {"started": True, "id": rid,
            "note": "SheetSage2 runs in its own environment; poll transcription_status with this id."}


def tool_transcription_status(args: dict) -> dict:
    rid = str(args.get("id", ""))
    with WORKER_STATE.cv:
        state = dict(WORKER_STATE.transcriptions.get(rid, {}))
    if not state:
        return {"id": rid, "found": False}
    state.pop("_seq", None)
    return {"id": rid, "found": True, **state}


def tool_transcription_cancel(args: dict) -> dict:
    WORKER_STATE.send({"cmd": "transcribe_cancel", "id": args.get("id", "")})
    return {"cancelled": True}


def tool_models(_args: dict) -> dict:
    return {"known": KNOWN_MODELS,
            "configured": {"model": os.environ.get("YUE2_MODEL_ID", "m-a-p/YuE2-3B"),
                           "vae": os.environ.get("YUE2_VAE_ID", ""),
                           "device": os.environ.get("YUE2_DEVICE", "auto")}}


def tool_config(_args: dict) -> dict:
    return {"python": find_python(), "worker": str(WORKER), "output": str(OUTPUT),
            "server": {"name": SERVER_NAME, "version": SERVER_VERSION, "protocol": PROTOCOL_VERSION},
            "env": {k: os.environ.get(k, "") for k in
                    ("YUE2_MODEL_ID", "YUE2_VAE_ID", "YUE2_DEVICE", "YUE2_OUTPUT_DIR", "YUE2_PYTHON")}}


# ── Tool catalog ─────────────────────────────────────────────────────────────

def schema(properties: dict, required=None) -> dict:
    return {"type": "object", "properties": properties,
            "required": required or [], "additionalProperties": False}


S = {"type": "string"}
N = {"type": "number"}
I = {"type": "integer"}
B = {"type": "boolean"}

TOOLS = [
    {"name": "generate_song", "handler": tool_generate,
     "description": "Queue a YuE2 song (style + lyrics → symbolic plan → semantic tokens → audio) on the shared worker. Returns immediately after the job is queued.",
     "inputSchema": schema({
         "style": {**S, "description": "Style/tags prompt, e.g. 'English, warm piano pop, female vocal, 88 BPM'."},
         "lyrics": {**S, "description": "Section-tagged lyrics ([Verse]/[Chorus]) or instrumental section markers."},
         "cot": {"type": "string", "enum": ["full", "melody", "off"], "description": "Planning mode: full ABC plan, melody-only plan, or no symbolic plan."},
         "seed": {**I, "description": "Base seed (default 831001)."},
         "random_seed": {**B, "description": "Derive a fresh base seed from the clock."},
         "batch": {**I, "description": "Songs per run (1-8)."},
         "max_tokens": {**I, "description": "Semantic token budget (1-9000)."},
         "quality": {"type": "string", "enum": ["draft", "full"], "description": "Draft is fast; full uses the full ODE/synthesis budget."},
         "draft_steps": {**I, "description": "ODE steps for draft quality (1-32)."},
         "ode_steps": {**I, "description": "ODE steps for full quality (1-128)."},
         "engines": {"type": "string", "enum": ["gpu", "gpu+ane"], "description": "Allow the Neural Engine (YuE Remote) or keep synthesis on the GPU."},
         "instrumental": {**B, "description": "Silence the vocal voice and use structure-only lyrics."},
         "title": {**S, "description": "Run title; names the output folder and is stored with the songs."},
         "abc": {**S, "description": "Optional ABC score used for conditioning, covers or melody seeding."},
         "abc_open": {**B, "description": "Treat abc as a hummed opening the planner continues."},
         "cfg_scale": {**N, "description": "Override the classifier-free guidance scale."},
         "abc_sampling": {"type": "object", "description": "ABC/planner sampling overrides (temperature, top_p, top_k, repetition_penalty, penalty_window, min_tokens, max_tokens)."},
         "semantic_sampling": {"type": "object", "description": "Semantic/song-token sampling overrides."},
     }, ["style", "lyrics"])},
    {"name": "render_song", "handler": tool_render,
     "description": "Synthesize audio from a song's saved tokens (e.g. render a draft at full quality) without re-planning.",
     "inputSchema": schema({
         "path": {**S, "description": "Song directory or its audio.flac."},
         "quality": {"type": "string", "enum": ["draft", "full"]},
         "engines": {"type": "string", "enum": ["gpu", "gpu+ane"]},
         "ode_steps": {**I},
     }, ["path"])},
    {"name": "get_status", "handler": tool_status,
     "description": "Worker health, in-flight songs with stage/progress, transcription states, and recent events.",
     "inputSchema": schema({})},
    {"name": "list_songs", "handler": tool_list_songs,
     "description": "List songs on disk under the output folder (newest runs first) with status, title, seed, duration and score availability.",
     "inputSchema": schema({"limit": {**I, "description": "Maximum songs to return (default 30)."}})},
    {"name": "get_song", "handler": tool_get_song,
     "description": "Read a song's request, result, tokens, config and ABC score.",
     "inputSchema": schema({"path": {**S, "description": "Song directory or audio.flac."}}, ["path"])},
    {"name": "read_score", "handler": tool_read_score,
     "description": "Read the ABC score saved beside a song.",
     "inputSchema": schema({"path": {**S}}, ["path"])},
    {"name": "write_score", "handler": tool_write_score,
     "description": "Replace a song's score.abc (the previous file is kept as score.abc.bak).",
     "inputSchema": schema({"path": {**S}, "abc": {**S, "description": "Full ABC score text."}}, ["path", "abc"])},
    {"name": "cancel_song", "handler": tool_cancel,
     "description": "Cancel a queued/running song by path.",
     "inputSchema": schema({"path": {**S}}, ["path"])},
    {"name": "stop_all", "handler": tool_stop,
     "description": "Stop all queued and running songs.", "inputSchema": schema({})},
    {"name": "transcribe_audio", "handler": tool_transcribe,
     "description": "Start SheetSage2 audio → ABC/MIDI transcription (needs the SheetSage2 environment).",
     "inputSchema": schema({
         "audio": {**S, "description": "Recording path (wav/flac/mp3)."},
         "task": {"type": "string", "enum": ["melody-full", "melody-vocal"]},
         "offline": {**B},
     }, ["audio"])},
    {"name": "transcription_status", "handler": tool_transcription_status,
     "description": "Poll a transcription started with transcribe_audio.",
     "inputSchema": schema({"id": {**S}}, ["id"])},
    {"name": "transcription_cancel", "handler": tool_transcription_cancel,
     "description": "Cancel a running transcription.", "inputSchema": schema({"id": {**S}})},
    {"name": "list_models", "handler": tool_models,
     "description": "List the YuE2 / SheetSage2 / MERT model catalog and current configured model, VAE and device.",
     "inputSchema": schema({})},
    {"name": "get_config", "handler": tool_config,
     "description": "Show the MCP server's python, worker path, output folder and YuE2 environment variables.",
     "inputSchema": schema({})},
]

TOOL_BY_NAME = {tool["name"]: tool for tool in TOOLS}


# ── JSON-RPC / MCP ───────────────────────────────────────────────────────────

def rpc_result(msg_id, result: dict) -> dict:
    return {"jsonrpc": "2.0", "id": msg_id, "result": result}


def rpc_error(msg_id, code: int, message: str) -> dict:
    return {"jsonrpc": "2.0", "id": msg_id, "error": {"code": code, "message": message}}


def handle(message: dict):
    """Return a response dict, or None for notifications."""
    method = message.get("method")
    msg_id = message.get("id")
    params = message.get("params") or {}

    if method == "initialize":
        requested = params.get("protocolVersion") or PROTOCOL_VERSION
        return rpc_result(msg_id, {
            "protocolVersion": requested,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
        })
    if method in ("notifications/initialized", "notifications/cancelled"):
        return None
    if method == "ping":
        return rpc_result(msg_id, {})
    if method == "tools/list":
        return rpc_result(msg_id, {"tools": [
            {"name": t["name"], "description": t["description"], "inputSchema": t["inputSchema"]}
            for t in TOOLS
        ]})
    if method == "tools/call":
        name = params.get("name", "")
        arguments = params.get("arguments") or {}
        tool = TOOL_BY_NAME.get(name)
        if tool is None:
            return rpc_error(msg_id, -32602, f"unknown tool: {name}")
        try:
            output = tool["handler"](arguments if isinstance(arguments, dict) else {})
            text = json.dumps(output, indent=2, ensure_ascii=False)
            return rpc_result(msg_id, {"content": [{"type": "text", "text": text}], "isError": False})
        except Exception as exc:  # tool errors are reported in-band, per MCP
            text = f"{type(exc).__name__}: {exc}"
            return rpc_result(msg_id, {"content": [{"type": "text", "text": text}], "isError": True})
    if method == "resources/list":
        return rpc_result(msg_id, {"resources": []})
    if method == "prompts/list":
        return rpc_result(msg_id, {"prompts": []})
    if method == "logging/setLevel":
        return rpc_result(msg_id, {})
    return rpc_error(msg_id, -32601, f"method not found: {method}")


def serve() -> int:
    log(f"ready (protocol {PROTOCOL_VERSION}); output={OUTPUT}; python={find_python()}")
    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        try:
            message = json.loads(raw)
        except json.JSONDecodeError:
            response = rpc_error(None, -32700, "parse error")
        else:
            if not isinstance(message, dict):
                response = rpc_error(None, -32600, "invalid request")
            else:
                response = handle(message)
        if response is not None:
            sys.stdout.write(json.dumps(response, ensure_ascii=False) + "\n")
            sys.stdout.flush()
    return 0


# ── LM Studio config helpers ─────────────────────────────────────────────────

def lmstudio_config() -> dict:
    return {"mcpServers": {SERVER_NAME: {
        "command": find_python(),
        "args": [str(WORKER.with_name("yue_studio_mcp.py"))],
        "env": {"YUE2_OUTPUT_DIR": str(OUTPUT)},
    }}}


def install_lmstudio() -> int:
    config_path = Path.home() / ".lmstudio" / "mcp.json"
    config_path.parent.mkdir(parents=True, exist_ok=True)
    existing: dict = {}
    if config_path.exists():
        try:
            existing = json.loads(config_path.read_text())
        except Exception:
            existing = {}
        shutil.copy2(config_path, config_path.with_suffix(".json.bak"))
    servers = existing.setdefault("mcpServers", {})
    servers.update(lmstudio_config()["mcpServers"])
    config_path.write_text(json.dumps(existing, indent=2, ensure_ascii=False) + "\n")
    log(f"installed '{SERVER_NAME}' into {config_path} (backup: {config_path.with_suffix('.json.bak')})")
    print(json.dumps({"installed": str(config_path), "server": SERVER_NAME}, indent=2))
    return 0


def main(argv: list[str]) -> int:
    if "--print-config" in argv:
        print(json.dumps(lmstudio_config(), indent=2, ensure_ascii=False))
        return 0
    if "--install-lmstudio" in argv:
        return install_lmstudio()
    if "--selftest" in argv:
        print(json.dumps({"tools": [t["name"] for t in TOOLS],
                          "python": find_python(), "output": str(OUTPUT)}, indent=2))
        return 0
    return serve()


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
