"""Decoder bake-off: loudness matching and take writing (no model weights needed)."""
import json
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

from yue2 import bakeoff


def test_match_loudness_equalises_rms_and_respects_the_ceiling():
    slow = np.full((4800, 2), 0.1, dtype=np.float32)
    loud = np.full((4800, 2), 0.2, dtype=np.float32)
    matched, rms, gains = bakeoff.match_loudness({"a": slow, "b": loud}, ceiling=0.989)
    rms_a = float(np.sqrt(np.mean(matched["a"].astype(np.float64) ** 2)))
    rms_b = float(np.sqrt(np.mean(matched["b"].astype(np.float64) ** 2)))
    assert rms_a == pytest.approx(rms_b, rel=1e-6)
    assert gains["a"] == pytest.approx(1.0)
    assert gains["b"] == pytest.approx(0.5)

    # A take that cannot be brought up to the common RMS without clipping is capped.
    quiet = np.full((4800, 2), 0.001, dtype=np.float32)
    spikey = np.zeros((4800, 2), dtype=np.float32)
    spikey[0, 0] = 0.9
    spikey[1:, :] = 0.05
    matched, _, gains = bakeoff.match_loudness({"quiet": quiet, "spikey": spikey}, ceiling=0.989)
    assert float(np.max(np.abs(matched["spikey"]))) <= 0.989 + 1e-6
    assert gains["spikey"] * 0.9 <= 0.989 + 1e-6


def _fake_sine(amplitude):
    t = np.arange(4800, dtype=np.float32) / bakeoff.SAMPLE_RATE
    wave = amplitude * np.sin(2 * np.pi * 220 * t)
    return np.stack([wave, wave], axis=1).astype(np.float32)


def test_run_writes_loudness_matched_takes_and_metadata(monkeypatch, tmp_path):
    song = tmp_path / "song1"
    song.mkdir()
    np.save(song / "latent.npy", np.zeros((30, 64), dtype=np.float32))
    fake = [
        {"id": "stock", "label": "Stock", "decoder": "YuE2-Vae", "path": Path("stock")},
        {"id": "chain-256", "label": "Chain", "decoder": "Chain", "path": Path("chain")},
    ]

    def fake_decode(latent, path, *, device="cpu", core_frames=1024, on_progress=None):
        if on_progress is not None:
            on_progress(1, 1)
        return _fake_sine(0.3 if str(path) == "chain" else 0.1)

    monkeypatch.setattr(bakeoff, "decode", fake_decode)
    progress = []
    meta = bakeoff.run(song, device="cpu", decoders=fake, on_progress=lambda f, d: progress.append((f, d)))

    assert [t["id"] for t in meta["takes"]] == ["stock", "chain-256"]
    assert (song / "takes" / "stock.flac").is_file()
    assert (song / "takes" / "chain-256.flac").is_file()
    saved = json.loads((song / "takes" / "meta.json").read_text())
    assert saved["sample_rate"] == 48000
    assert saved["takes"][0]["seconds"] == pytest.approx(0.1, abs=0.001)
    rms = [t["rms"] for t in saved["takes"]]
    assert rms[0] == pytest.approx(rms[1], rel=1e-3)
    assert all(t["peak"] <= 0.989 + 1e-4 for t in saved["takes"])
    assert all(t["decode_seconds"] >= 0 for t in saved["takes"])
    assert progress and progress[-1][0] == 1.0
    info = sf.info(str(song / "takes" / "stock.flac"))
    assert info.samplerate == 48000 and info.channels == 2


def test_run_requires_an_available_decoder(monkeypatch, tmp_path):
    song = tmp_path / "song1"
    song.mkdir()
    np.save(song / "latent.npy", np.zeros((10, 64), dtype=np.float32))
    monkeypatch.setattr(bakeoff, "available_decoders", lambda **kwargs: [])
    with pytest.raises(RuntimeError, match="No decoders"):
        bakeoff.run(song, device="cpu")


def test_load_meta_returns_none_without_takes(tmp_path):
    assert bakeoff.load_meta(tmp_path) is None
