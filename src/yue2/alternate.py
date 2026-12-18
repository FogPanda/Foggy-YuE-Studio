"""Reproduce a finished song's inputs for a different checkpoint (same seed, same settings).

A song folder holds request.json (the exact SongRequest), config.json (the resolved
generation sampler settings) and result.json/tokens.json (quality and solver steps).
Rebuilding a request from them keeps everything except the model identical, so the two
songs differ only by the checkpoint that generated them.
"""
from __future__ import annotations

import dataclasses
import json
from pathlib import Path

from .protocol import GenerationConfig, SongRequest

KNOWN_MODEL_LABELS = (
    ("YuE2-RS-FTW-4.6B_v2", "4.6B v2"),
    ("YuE2-RS-FTW-4.6B", "4.6B v1"),
    ("YuE2-3B", "3B"),
)


def model_short_label(model_id):
    """A short human label for a model ID or path (used in run names and tags)."""
    text = str(model_id or "").replace("\\", "/").rstrip("/")
    for needle, label in KNOWN_MODEL_LABELS:
        if text.endswith(needle):
            return label
    tail = text.split("/")[-1] if text else ""
    return tail or "model"


def _read_json(path, default=None):
    path = Path(path)
    if not path.is_file():
        return default
    try:
        return json.loads(path.read_text())
    except Exception:
        return default


def _sampling(data, default):
    if not isinstance(data, dict):
        return default
    try:
        return dataclasses.replace(default, **{k: data[k] for k in data if k in default.__dataclass_fields__})
    except Exception:
        return default


def source_settings(directory):
    """The reproducible inputs stored beside a song."""
    directory = Path(directory)
    request = _read_json(directory / "request.json")
    if not isinstance(request, dict):
        raise FileNotFoundError(f"{directory}/request.json missing; the song's inputs are not saved")
    result = _read_json(directory / "result.json", {}) or {}
    tokens = _read_json(directory / "tokens.json", {}) or {}
    config = _read_json(directory / "config.json", {}) or {}
    quality = result.get("quality") or tokens.get("quality") or "full"
    if quality not in ("draft", "full"):
        quality = "full"
    steps = result.get("ode_steps", tokens.get("steps"))
    upper = 32 if quality == "draft" else 128
    try:
        steps = int(steps)
    except (TypeError, ValueError):
        steps = 8 if quality == "draft" else 32
    steps = max(1, min(upper, steps))
    instrumental = bool(result.get("instrumental") or tokens.get("instrumental"))
    return {"request": request, "result": result, "tokens": tokens, "config": config,
            "quality": quality, "steps": steps, "instrumental": instrumental,
            "title": str(result.get("title") or tokens.get("title") or "")}


def build_request(directory, *, model_id="m-a-p/YuE2-3B"):
    """A SongRequest for the same seed and settings, to be generated with ``model_id``.

    Returns a dict with ``request`` (SongRequest), ``abc_sampling``/``semantic_sampling``
    (Sampling objects or None), ``quality``, ``steps``, ``title``, ``seed`` and ``model``.
    The saved request is used as-is: its style/lyrics/score fields are already the values
    the original model saw (hum opening applied, instrumental tags added), so nothing is
    transformed a second time.
    """
    source = source_settings(directory)
    data = dict(source["request"])
    data["id"] = "song1"
    request = SongRequest(**{k: v for k, v in data.items() if k in SongRequest.__dataclass_fields__})
    defaults = GenerationConfig()
    generation = (source["config"] or {}).get("generation") or {}
    abc_sampling = _sampling(generation.get("abc"), defaults.abc)
    semantic_sampling = _sampling(generation.get("semantic"), defaults.semantic)
    return {"request": request, "abc_sampling": abc_sampling, "semantic_sampling": semantic_sampling,
            "quality": source["quality"], "steps": source["steps"], "title": source["title"],
            "instrumental": source["instrumental"], "seed": request.seed, "model": str(model_id)}
