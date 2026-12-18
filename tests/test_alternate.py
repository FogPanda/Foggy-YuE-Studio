"""Same-seed, other-model request reconstruction from a saved song folder."""
import json
from pathlib import Path

import pytest

from yue2 import alternate
from yue2.protocol import SongRequest


def _song(tmp_path, *, quality="draft", steps=8, with_result=True, config=True):
    directory = tmp_path / "run" / "song1"
    directory.mkdir(parents=True)
    (directory / "request.json").write_text(json.dumps({
        "style": "hyperpop", "lyrics": "[Verse]\nhi", "cot": "full", "seed": 7306442,
        "abc": None, "cfg_scale": 1.25, "id": "song1", "abc_open": False}))
    if with_result:
        (directory / "result.json").write_text(json.dumps({
            "quality": quality, "ode_steps": steps, "title": "Network fray"}))
    (directory / "tokens.json").write_text(json.dumps({
        "quality": quality, "steps": steps, "title": "Network fray"}))
    if config:
        (directory / "config.json").write_text(json.dumps({"generation": {
            "abc": {"temperature": 0.6, "top_k": 20},
            "semantic": {"temperature": 0.95, "max_tokens": 8000}}}))
    return directory


def test_build_request_keeps_inputs_and_quality(tmp_path):
    directory = _song(tmp_path)
    built = alternate.build_request(directory, model_id="m-a-p/YuE2-3B")
    request = built["request"]
    assert isinstance(request, SongRequest)
    assert request.style == "hyperpop"
    assert request.lyrics == "[Verse]\nhi"
    assert request.cot == "full"
    assert request.seed == 7306442
    assert request.cfg_scale == 1.25
    assert request.id == "song1"
    assert built["quality"] == "draft"
    assert built["steps"] == 8
    assert built["title"] == "Network fray"
    assert built["seed"] == 7306442
    assert built["model"] == "m-a-p/YuE2-3B"
    assert built["abc_sampling"].temperature == 0.6
    assert built["abc_sampling"].top_k == 20
    assert built["abc_sampling"].top_p == 0.9          # untouched default kept
    assert built["semantic_sampling"].temperature == 0.95
    assert built["semantic_sampling"].max_tokens == 8000
    assert built["semantic_sampling"].top_k == 100     # untouched default kept
    assert built["instrumental"] is False


def test_build_request_keeps_instrumental_flag(tmp_path):
    directory = _song(tmp_path)
    tokens = json.loads((directory / "tokens.json").read_text())
    tokens["instrumental"] = True
    (directory / "tokens.json").write_text(json.dumps(tokens))
    assert alternate.build_request(directory)["instrumental"] is True


def test_build_request_falls_back_to_tokens_and_full_defaults(tmp_path):
    directory = _song(tmp_path, quality="full", steps=32, with_result=False, config=False)
    built = alternate.build_request(directory)
    assert built["quality"] == "full"
    assert built["steps"] == 32
    assert built["abc_sampling"].temperature == 0.7    # GenerationConfig defaults


def test_build_request_clamps_unknown_steps(tmp_path):
    directory = _song(tmp_path, quality="draft", steps=999)
    assert alternate.build_request(directory)["steps"] == 32


def test_build_request_requires_request_json(tmp_path):
    directory = tmp_path / "song1"
    directory.mkdir()
    with pytest.raises(FileNotFoundError):
        alternate.build_request(directory)


def test_model_short_labels():
    assert alternate.model_short_label("m-a-p/YuE2-3B") == "3B"
    assert alternate.model_short_label("goldhub/YuE2-RS-FTW-4.6B_v2") == "4.6B v2"
    assert alternate.model_short_label("goldhub/YuE2-RS-FTW-4.6B") == "4.6B v1"
    assert alternate.model_short_label("/models/my-model/") == "my-model"
