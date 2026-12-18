# Vendored from the YuE2-VAE-RS kit (yue2_vae_rs256.py), Copyright 2026 Viktor Zhuromskyy,
# Ruach Studio. Apache-2.0: see THIRD_PARTY_NOTICES.md and
# licenses/ruach-studio-Apache-2.0.txt. Weights are CC BY-NC 4.0 and are not part of this file.
"""YuE2-VAE-RS 256: the chain that reads YuE2's 64-number latents through a wider latent.

Every YuE2 model sings into m-a-p's 64-channel latent at 25 frames a second. That latent is
too narrow for what the model means: the marks are audible in every decoder that reads it
(frame hum, sand in the highs, a harsh cut on the kick, dips between harmonics). The chain
reads the same 64 numbers into a latent four times as rich (128 channels at 50 frames a
second) and decodes that:

    YuE2 latents [B, 64, T] at 25 Hz → U1, the latent upscaler → [B, 128, 2T] at 50 Hz
                                     → D256, the 256 decoder → audio [B, 2, 1920·T], 48 kHz

The encoder that defines the 256 latent is not part of the release and is not needed to
decode: U1 was taught to land on it, D256 to read it.

Float32 only, as the x3 kit. Load with :func:`load_chain`::

    from yue2.vae_rs256 import load_chain
    chain = load_chain(u1.safetensors, d256.safetensors, device="mps")
    audio = chain.decode_tiled(latents)        # [B, 64, T] -> [B, 2, 1920*T], unclipped
"""
from __future__ import annotations

import torch
from torch import nn
import torch.nn.functional as F

from . import vae_rs as K

__version__ = "1.0.0"

SAMPLE_RATE, HOP, LATENT_DIM = K.SAMPLE_RATE, K.HOP, K.LATENT_DIM
WIDE_DIM = 128                      # the 256 latent: 128 channels at 50 Hz (two per 1920-sample hop)
U1_PAD = 4                          # 25 Hz frames of edge context U1 is given at a latent's ends, as the kitchen decodes


class Res(nn.Module):
    def __init__(self, c, d):
        super().__init__()
        self.n = nn.GroupNorm(8, c)
        self.c1 = nn.Conv1d(c, c, 5, padding=2 * d, dilation=d)
        self.c2 = nn.Conv1d(c, c, 1)

    def forward(self, x):
        return x + self.c2(F.silu(self.c1(F.silu(self.n(x)))))


class U1(nn.Module):
    """The latent upscaler: [B, 64, T] at 25 Hz -> [B, 128, 2T] at 50 Hz."""

    def __init__(self, cin=LATENT_DIM, h=384, cout=WIDE_DIM):
        super().__init__()
        self.inp = nn.Conv1d(cin, h, 3, padding=1)
        self.a = nn.Sequential(*[Res(h, d) for d in (1, 2, 4, 8, 1, 2)])
        self.up = nn.Sequential(nn.Upsample(scale_factor=2, mode="nearest"), nn.Conv1d(h, h, 5, padding=2))
        self.b = nn.Sequential(*[Res(h, d) for d in (1, 2, 4, 1)])
        self.out = nn.Conv1d(h, cout, 3, padding=1)
        self.skip = nn.Conv1d(cin, cout, 1)
        self.requires_grad_(False)
        self.eval()

    def forward(self, x):
        return self.skip(x.repeat_interleave(2, -1)) + self.out(self.b(self.up(self.a(self.inp(x)))))


class D256Decoder(K.YuE2VAERSDecoder):
    """The x3 decoder's body (the same tensors) behind a stride-2 conv that reads the 50 Hz latent."""

    def __init__(self):
        super().__init__(K.CONFIGS["x3"])
        self.conv1 = nn.Conv1d(WIDE_DIM, K.WIDTHS[0], 13, stride=2, padding=6)
        self.requires_grad_(False)
        self.eval()

    def _latent(self, latent):
        latent = torch.as_tensor(latent)
        if latent.ndim == 2:
            latent = latent[None]
        if latent.ndim != 3 or latent.shape[1] != WIDE_DIM or latent.shape[-1] < 2:
            raise ValueError(f"expected the 256 latent [B, {WIDE_DIM}, 2T], got {tuple(latent.shape)}")
        if not torch.isfinite(latent).all():
            raise ValueError("the latent contains non-finite values")
        if self.conv1.weight.dtype != torch.float32:
            raise K.DecoderError("the decoder's weights must stay float32")
        return latent

    def natural_output_length(self, frames50):
        return HOP * ((int(frames50) + 1) // 2)

    def body_halo(self, core_frames=K.KITCHEN_CORE):
        """25 Hz frames of context each side for an exact tiled decode."""
        with torch.device("meta"):
            x3 = K.YuE2VAERSDecoder(K.CONFIGS["x3"])
        return max(16, x3.required_halo(core_frames)) + 4          # + the input conv's reach (13 taps at 50 Hz)

    @torch.inference_mode()
    def decode_tiled(self, latent, core_frames=K.KITCHEN_CORE, halo_frames=None, output_device="cpu", on_progress=None):
        """Tiles of core_frames (25 Hz) with halo_frames of context each side, the cores kept; a short latent whole."""
        latent = self._latent(latent)
        halo = self.body_halo(core_frames) if halo_frames is None else int(halo_frames)
        core = int(core_frames)
        frames = (latent.shape[-1] + 1) // 2
        total = HOP * frames
        audio = torch.empty((latent.shape[0], K.AUDIO_CHANNELS, total), dtype=torch.float32, device=output_device)
        if frames <= core + 2 * halo:
            audio.copy_(self.decode(latent)[..., :total].to(output_device))
            if on_progress is not None:
                on_progress(1, 1)
            return audio
        tiles = (frames + core - 1) // core
        for i, s in enumerate(range(0, frames, core)):
            e = min(s + core, frames)
            lo, hi = max(0, s - halo), min(frames, e + halo)
            y = self.decode(latent[..., 2 * lo:2 * hi])
            c0 = (s - lo) * HOP
            audio[..., s * HOP:e * HOP].copy_(y[..., c0:c0 + (e - s) * HOP].to(output_device))
            del y
            if on_progress is not None:
                on_progress(i + 1, tiles)
        return audio


class Chain256(nn.Module):
    """U1 then D256. ``upscale`` marks it for callers that let the chain tile itself."""

    def __init__(self, u1, d256):
        super().__init__()
        self.u1, self.d256 = u1, d256

    @property
    def device(self):
        return self.d256.conv1.weight.device

    @torch.inference_mode()
    def upscale(self, latent):
        """YuE2 latents [B, 64, T] (or [64, T]) -> the 256 latent [B, 128, 2T]."""
        latent = torch.as_tensor(latent)
        if latent.ndim == 2:
            latent = latent[None]
        if latent.ndim != 3 or latent.shape[1] != LATENT_DIM or latent.shape[-1] < 1:
            raise ValueError(f"expected YuE2 latents [B, {LATENT_DIM}, T], got {tuple(latent.shape)}")
        if not torch.isfinite(latent).all():
            raise ValueError("the latents contain non-finite values")
        x = latent.to(device=self.device, dtype=torch.float32)
        with K.exact_f32(self.device):
            return self.u1(F.pad(x, (U1_PAD, U1_PAD), mode="replicate"))[..., 2 * U1_PAD:-2 * U1_PAD]

    def decode_tiled(self, latent, output_device="cpu", on_progress=None, **kw):
        z = self.upscale(latent)
        with K.exact_f32(self.device):
            return self.d256.decode_tiled(z, output_device=output_device, on_progress=on_progress, **kw)

    def decode(self, latent):
        return self.decode_tiled(latent)


def _strip(path, prefix):
    from safetensors import safe_open
    with safe_open(str(path), framework="pt", device="cpu") as f:
        meta = dict(f.metadata() or {})
        keys = list(f.keys())
        take = [k for k in keys if k.startswith(prefix)] if prefix else [k for k in keys if not k.startswith("enc.")]
        out = {}
        for k in take:
            t = f.get_tensor(k)
            if t.dtype != torch.float32:
                raise K.DecoderError(f"{path}: {k} is {t.dtype}; float32 only")
            out[k[len(prefix):]] = t
    return meta, out


def load_d256(path, device="cpu"):
    """D256's file (bare decoder tensors, or a training snapshot's ``dec.*``) -> D256Decoder, every tensor checked."""
    meta, raw = _strip(path, "")
    if any(k.startswith("dec.") for k in raw):
        raw = {k[4:]: v for k, v in raw.items() if k.startswith("dec.")}
    if "conv1.parametrizations.weight.original1" in raw and raw["conv1.parametrizations.weight.original1"].shape[1] != WIDE_DIM:
        raise K.DecoderError(f"{path}: conv1 reads {raw['conv1.parametrizations.weight.original1'].shape[1]} channels: not the 256 decoder")
    dec = D256Decoder()
    dev = torch.device(device)
    if dev.type != "cpu":
        dec = dec.to(dev)
        raw = {k: v.to(dev) for k, v in raw.items()}
    K._fill(dec, raw, path)                                        # the x3 kit's checks: every tensor, its shape, nothing left over
    dec.metadata = meta
    return dec


def load_u1(path, device="cpu"):
    from safetensors.torch import load_file
    sd = load_file(str(path), device="cpu")
    bad = [k for k, v in sd.items() if v.dtype != torch.float32]
    if bad:
        raise K.DecoderError(f"{path}: {bad[0]} is not float32")
    u = U1()
    u.load_state_dict(sd, strict=True)
    return u.to(device)


def load_chain(u1_path, d256_path, device="cpu"):
    """The two released files -> Chain256 on ``device``, float32, eval."""
    return Chain256(load_u1(u1_path, device), load_d256(d256_path, device))
