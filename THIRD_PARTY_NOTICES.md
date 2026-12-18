# Third-party code notices

The Oobleck VAE and SnakeBeta implementation in `modeling_vae.py` is derived
from stable-audio-tools commit `a6ae0cdf8b2eb1567a4b42ceadddec3712d99d45`.
The module hierarchy, weight normalization and activation equations preserve
the checkpoint's original inference implementation.

- Oobleck / stable-audio-tools: Copyright (c) 2023 Stability AI, MIT.
  Full text: `licenses/stable-audio-tools-MIT.txt`.
- SnakeBeta / BigVGAN: Copyright (c) 2022 NVIDIA CORPORATION, MIT.
  Full text: `licenses/SnakeBeta-NVIDIA-MIT.txt`.

The YuE2-VAE-RS x3 decoder implementation in `vae_rs.py` is derived from
`yue2_vae_rs.py` in the YuE2-VAE-RS kit by Viktor Zhuromskyy / Ruach Studio
(https://github.com/igrbible/Ruach_Studio). The architecture, weight-norm
folding and tiling math are theirs, Apache-2.0.

- YuE2-VAE-RS integration code: Copyright 2026 Viktor Zhuromskyy, Ruach Studio,
  Apache License 2.0. Full text: `licenses/ruach-studio-Apache-2.0.txt`.
- The 256 chain in `vae_rs256.py` (U1 latent upscaler + D256 decoder) is
  derived from `yue2_vae_rs256.py` in the same kit, same author and licence.
- The YuE2-VAE-RS weights are adapted from m-a-p's YuE2-Vae and remain
  CC BY-NC 4.0; YuE Studio downloads them only when the user selects that
  decoder. Credit YuE2 and m-a-p, and Ruach Studio for the fine-tune.

These notices cover the identified source code and retain its original licenses.
The YuE2 model checkpoint weights are separately licensed under CC BY-NC 4.0;
see MODEL_LICENSE for the scope and full terms. This does not relicense third-party code.

The SheetSage2 checkpoint weights (m-a-p/SheetSage2, together with their
MERT-v2-FullSong base encoder) are licensed CC BY-NC 4.0. YuE Studio downloads
them on demand, only when the user first invokes the transcription feature.
