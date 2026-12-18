"""Decode one saved song sketch through every available decoder, loudness-matched.

The song's ``latent.npy`` is the same input for every decoder, so the takes differ only
in the finish: nothing is regenerated and no seed drifts. Each take is written as
``takes/<id>.flac`` beside the song, with a ``takes/meta.json`` recording what was
measured and the gain applied to match loudness. The stock, x3 v3.1 and 256-chain
decoders all apply the same single-gain rule as the pipeline (0.989 peak ceiling).
"""
from __future__ import annotations

import json
import time
from pathlib import Path

import numpy as np

from .storage import chain_files, resolve_vae, write_json

SAMPLE_RATE = 48000
CEILING = 0.989

# Order is the menu order: the two released decoders, then the author's chain.
DECODERS = (
    {"id": "stock", "label": "Stock YuE2-Vae",
     "decoder": "YuE2-Vae", "vae": "m-a-p/YuE2-Vae"},
    {"id": "x3-v3.1", "label": "VAE-RS x3 v3.1",
     "decoder": "YuE2-VAE-RS x3", "vae": "goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors"},
    {"id": "chain-256", "label": "VAE-RS 256 chain",
     "decoder": "YuE2-VAE-RS 256 chain (U1 + D256)", "vae": "goldhub/YuE2-VAE-RS-x3/VAE-RS"},
)


def available_decoders(*, local_files_only=True):
    """The catalog entries whose weights are present, each with its resolved path."""
    found = []
    for entry in DECODERS:
        try:
            path = resolve_vae(entry["vae"], local_files_only=local_files_only)
        except Exception:
            continue
        found.append({**entry, "path": path})
    return found


def _load(path, device):
    path = Path(path)
    files = chain_files(path)
    if files is not None:
        from .vae_rs256 import load_chain
        return load_chain(*files, device=device), True
    if path.is_file():
        from .vae_rs import load_decoder
        return load_decoder(path, device=device), False
    from .modeling_vae import YuE2VAE
    return YuE2VAE.from_pretrained(str(path), decoder_only=True, device=device, local_files_only=True), False


def decode(latent, path, *, device="cpu", core_frames=1024, on_progress=None):
    """Decode ``latent`` [T,64] through the decoder at ``path``; returns float32 [samples, 2]."""
    import torch
    z = torch.as_tensor(latent, dtype=torch.float32)
    if z.ndim == 2 and z.shape[1] == 64:
        z = z.T.unsqueeze(0)
    if z.ndim != 3 or z.shape[0] != 1 or z.shape[1] != 64:
        raise ValueError(f"Expected latents [T,64], got {tuple(np.shape(latent))}")
    model, chain = _load(path, device)
    try:
        with torch.inference_mode():
            if chain:
                audio = model.decode_tiled(z, output_device="cpu", on_progress=on_progress)
            else:
                required = getattr(model, "required_halo", None)
                halo = max(16, required(core_frames)) if callable(required) else 16
                audio = model.decode_tiled(z, core_frames=core_frames, halo_frames=halo,
                                           output_device="cpu", on_progress=on_progress)
            if not torch.isfinite(audio).all():
                raise ValueError("VAE produced non-finite audio")
            if chain:
                peak = float(audio.abs().max())
                if peak > CEILING:
                    audio = audio * (CEILING / peak)
        return audio[0].float().clamp(-1, 1).T.contiguous().cpu().numpy()
    finally:
        try:
            model.to("cpu")
        except Exception:
            pass
        del model
        if torch.backends.mps.is_available():
            torch.mps.empty_cache()
        elif torch.cuda.is_available():
            torch.cuda.empty_cache()


def match_loudness(takes, ceiling=CEILING):
    """Scale every take to the common (quietest) RMS, never above ``ceiling`` peak.

    Returns ``(matched, rms, gains)``: matched audio arrays, original RMS per take and the
    linear gain applied to each. A take whose scaled peak would exceed the ceiling is
    limited to the ceiling instead, so no take clips and none is louder than another.
    """
    rms, peaks = {}, {}
    for key, audio in takes.items():
        a = np.asarray(audio, dtype=np.float64)
        rms[key] = float(np.sqrt(np.mean(a * a))) if a.size else 0.0
        peaks[key] = float(np.max(np.abs(a))) if a.size else 0.0
    positive = [value for value in rms.values() if value > 0]
    target = min(positive) if positive else 0.0
    matched, gains = {}, {}
    for key, audio in takes.items():
        gain = target / rms[key] if rms[key] > 0 and target > 0 else 1.0
        if peaks[key] * gain > ceiling:
            gain = ceiling / peaks[key] if peaks[key] > 0 else 1.0
        matched[key] = (np.asarray(audio, dtype=np.float32) * gain).astype(np.float32)
        gains[key] = float(gain)
    return matched, rms, gains


def load_latent(directory):
    path = Path(directory) / "latent.npy"
    if not path.is_file():
        raise FileNotFoundError(f"{path} missing; this song has no saved sketch")
    latent = np.load(path, allow_pickle=False)
    if latent.ndim != 2 or 64 not in latent.shape:
        raise ValueError(f"{path}: expected a [T,64] sketch, got {latent.shape}")
    return latent


def run(directory, *, device="cpu", core_frames=1024, local_files_only=True,
        on_progress=None, decoders=None):
    """Decode the song's sketch through each available decoder and write loudness-matched takes.

    ``on_progress(fraction, detail)`` is called before each decoder and on each tile.
    Returns the metadata dict also written to ``takes/meta.json``.
    """
    import soundfile as sf
    directory = Path(directory)
    latent = load_latent(directory)
    chosen = list(decoders if decoders is not None else available_decoders(local_files_only=local_files_only))
    if not chosen:
        raise RuntimeError("No decoders are available locally; download one in the app first")
    takes_dir = directory / "takes"
    takes_dir.mkdir(parents=True, exist_ok=True)
    raw, seconds, decode_seconds, details = {}, {}, {}, {}
    count = len(chosen)

    def progress(fraction, detail):
        if on_progress is not None:
            on_progress(max(0.0, min(1.0, fraction)), detail)

    for index, entry in enumerate(chosen):
        label = entry["label"]
        progress(index / count, f"decoding with {label}")
        tiles = [0, 1]

        def tile_progress(done, total, _index=index, _label=label):
            tiles[0] = min(total, done) if total else 1
            tiles[1] = max(1, total or 1)
            progress((_index + tiles[0] / tiles[1]) / count, f"decoding with {_label} · tile {done}/{total}")

        start = time.perf_counter()
        audio = decode(latent, entry["path"], device=device, core_frames=core_frames,
                       on_progress=tile_progress)
        decode_seconds[entry["id"]] = time.perf_counter() - start
        raw[entry["id"]] = audio
        seconds[entry["id"]] = len(audio) / SAMPLE_RATE
        details[entry["id"]] = entry

    matched, rms, gains = match_loudness(raw)
    takes = []
    for entry in chosen:
        key = entry["id"]
        file_name = f"{key}.flac"
        sf.write(takes_dir / file_name, matched[key], SAMPLE_RATE, subtype="PCM_24")
        audio_seconds = seconds[key]
        takes.append({
            "id": key,
            "label": entry["label"],
            "decoder": entry["decoder"],
            "file": file_name,
            "seconds": round(audio_seconds, 3),
            "decode_seconds": round(decode_seconds[key], 2),
            "s_per_audio_min": round(decode_seconds[key] / max(audio_seconds / 60, 1e-6), 2),
            "peak": round(float(np.max(np.abs(matched[key]))), 4),
            "rms": round(float(np.sqrt(np.mean(matched[key].astype(np.float64) ** 2))), 5),
            "gain_db": round(20 * float(np.log10(gains[key])) if gains[key] > 0 else 0.0, 2),
        })
    meta = {
        "sample_rate": SAMPLE_RATE,
        "seconds": round(max(seconds.values()), 3),
        "loudness_rms": round(float(target_rms(matched)), 5) if matched else 0.0,
        "takes": takes,
    }
    write_json(takes_dir / "meta.json", meta)
    progress(1.0, "done")
    return meta


def target_rms(matched):
    values = []
    for audio in matched.values():
        a = np.asarray(audio, dtype=np.float64)
        values.append(float(np.sqrt(np.mean(a * a))) if a.size else 0.0)
    positive = [v for v in values if v > 0]
    return min(positive) if positive else 0.0


def load_meta(directory):
    path = Path(directory) / "takes" / "meta.json"
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text())
    except Exception:
        return None
