"""Decode one saved latent through each available decoder and report what it costs.

The latent is the same file for every decoder, so this is an exact A/B of the finish:
nothing is regenerated and no seed drifts. Written for the 256 chain, but it also
measures the stock VAE and YuE2-VAE-RS x3 on the same slice.

    python tools/bench_decoders.py outputs/app/<run>/song1/latent.npy --seconds 60
    python tools/bench_decoders.py <latent.npy> --decoder chain --device mps

Costs are wall seconds per minute of audio, with the raw peak of each decoder's output
(the released decoders are unclipped; the app applies one gain when the peak exceeds
0.989, which this prints but does not apply).
"""
from __future__ import annotations

import argparse
import time
from pathlib import Path

import numpy as np
import torch

STOCK = "m-a-p/YuE2-Vae"
X3 = "goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors"
CHAIN = "goldhub/YuE2-VAE-RS-x3/VAE-RS"
HOP, FRAME_RATE = 1920, 25


def load_latent(path, seconds):
    z = np.load(path)
    if z.shape[-1] != 64 and z.shape[0] == 64:
        z = z.T
    if z.shape[-1] != 64:
        raise SystemExit(f"{path}: expected [T,64] latents, got {z.shape}")
    frames = min(len(z), int(seconds * FRAME_RATE))
    return torch.from_numpy(np.ascontiguousarray(z[:frames].T)).float().unsqueeze(0), frames


def build(name, device):
    from yue2.storage import chain_files, resolve_vae
    if name == "stock":
        from yue2.modeling_vae import YuE2VAE
        return YuE2VAE.from_pretrained(STOCK, decoder_only=True, device=device, local_files_only=True)
    if name == "x3":
        from yue2.vae_rs import load_decoder
        return load_decoder(resolve_vae(X3, local_files_only=True), device=device)
    if name == "chain":
        from yue2.vae_rs256 import load_chain
        files = chain_files(resolve_vae(CHAIN, local_files_only=True))
        if files is None:
            raise SystemExit(f"{CHAIN}: no U1 + D256 found; run the app once with that decoder")
        return load_chain(*files, device=device)
    raise SystemExit(f"unknown decoder {name!r}")


def run(name, z, device):
    model = build(name, device)
    chain = hasattr(model, "upscale")
    start = time.perf_counter()
    with torch.inference_mode():
        if chain:
            audio = model.decode_tiled(z, output_device="cpu")
        else:
            halo = max(16, model.required_halo(1024))
            audio = model.decode_tiled(z, core_frames=1024, halo_frames=halo, output_device="cpu")
    elapsed = time.perf_counter() - start
    audio = audio.float()
    seconds = audio.shape[-1] / 48000
    peak = float(audio.abs().max())
    print(f"{name:6} {seconds:6.1f} s audio  {elapsed:7.1f} s wall  {elapsed / (seconds / 60):7.1f} s/audio-min  "
          f"peak {peak:.3f}  shape {tuple(audio.shape)}")
    return model


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("latent")
    parser.add_argument("--seconds", type=float, default=60.0)
    parser.add_argument("--decoder", choices=("stock", "x3", "chain", "all"), default="all")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--threads", type=int, default=4)
    args = parser.parse_args()
    torch.set_num_threads(args.threads)
    z, frames = load_latent(Path(args.latent).expanduser(), args.seconds)
    print(f"latent {tuple(z.shape)} = {frames} frames = {frames / FRAME_RATE:.1f} s on {args.device}")
    for name in ("stock", "x3", "chain") if args.decoder == "all" else (args.decoder,):
        run(name, z, args.device)


if __name__ == "__main__":
    main()
