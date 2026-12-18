# Performance and model/decoder choices

How this fork spends its time, what the numbers are, and when a bigger model or a
different decoder is worth it. Measured on the development Mac (Apple Silicon, 64 GB,
MPS + Neural Engine, MLX 8-bit token engine) with the app build of 0.6.0.

The plain-language explanations are at the end; the tables come first.

## How a song is made

| stage | what it does | recorded in |
|---|---|---|
| plan / score | AR writes the structure, chords and ABC melody | log only (`Scores planned …`) |
| AR (semantic) | AR writes 25 discrete tokens per second of music | `songN/tokens.json` (per song) |
| NAR | flow matching turns those tokens into the acoustic latent | `result.json › timing.nar_seconds` |
| VAE decode | the decoder turns the latent into 48 kHz stereo | `result.json › timing.vae_seconds` |

`result.json › timing.semantic.seconds` is **batch wall time**, repeated on every song
of a batch; per-song AR time and throughput are in `tokens.json`. The plan stage is not
persisted, so its timing has no historical baseline — only runs after this was noticed
can be compared.

RTF below is compute seconds divided by audio seconds. It excludes the plan stage.

## Models

Same prompts, same seeds, same decoders; grouped over every completed render in
`outputs/app` (32 songs at the time of writing).

| config | songs | AR tok/s | NAR s / audio min | VAE s / audio min | compute s / song | RTF |
|---|---|---|---|---|---|---|
| 3B · stock · draft 8 | 21 | 33.7 | 31.3 | 4.9 | 337 | 1.33 |
| 3B · stock · full 32 | 3 | 38.9 | 119.6 | 4.9 | 742 | 2.50 |
| 4.6B v1 · stock · draft 8 | 1 | 24.7 | 39.0 | 6.1 | 436 | 1.76 |
| 4.6B v1 · stock · full 32 | 1 | 28.0 | 118.8 | 5.9 | 584 | 2.97 |
| 4.6B v1 · x3 · draft 8 | 4 | 23.3 | 41.1 | 9.5 | 438 | 1.91 |
| 4.6B v1 · x3 · full 32 | 1 | 24.1 | 138.6 | 6.3 | 756 | 3.45 |
| 4.6B v2 · x3 · draft 8 | 4 | 23.0 | 43.5 | 7.8 | 504 | 1.95 |

What the table says:

- **v2 costs the same as v1.** 23.2 vs 23.3 tok/s, NAR and decode within 3 %. The
  extra training is free at inference.
- **4.6B costs ~31 % of AR throughput** (33.7 → 23.3 tok/s) and lifts RTF from
  1.33 to 1.9. On this machine a 4-minute draft is about 5 min on 3B, 7.5 min on 4.6B.
- **Full quality triples the NAR cost** (41 → 139 s per audio minute) because its
  32 solver steps are ~4× the 8 draft steps. That is the biggest single lever on wall
  time, larger than 3B vs 4.6B.

Per-song detail for the v2 batch (`20261214-224722-Network-fray`, 17.2 min of audio):

| song | audio | AR tok/s | AR s | NAR s/min | VAE s/min | RTF |
|---|---|---|---|---|---|---|
| song1 | 3:44 | 23.2 | 241 | 36.6 | 7.8 | 1.82 |
| song2 | 3:11 | 23.4 | 204 | 38.7 | 10.0 | 1.88 |
| song3 | 4:18 | 23.0 | 281 | 43.5 | 10.3 | 1.98 |
| song4 | 6:00 | 22.2 | 406 | 50.3 | 4.7 | 2.04 |

song4 is the longest and the only plan that hit the token ceiling with the longest
audio; its NAR cost scales with length, its decode did not (later starts).

## Decoders

The decoder runs once per song, on every song, and costs far less than generation.
Its effect is on the finish: highs, frame hum, bass.

| decoder | weights | decode cost | notes |
|---|---|---|---|
| stock `YuE2-Vae` | 506 MB | ~5 s / audio min | warm, slightly soft highs |
| `YuE2-VAE-RS` x3 v3.1 | 803 MB | ~9.5 s / audio min | clearer highs, strong sub-bass |
| `YuE2-VAE-RS` 256 chain | 852 MB (U1 39 + D256 813) | see below | U1 upscales the latent, D256 decodes it; the author's cleanest |

The vendor's own ranking (YuE2-VAE-RS kit, 13 Dec 2026), by ear and by measured frame
hum: **1. the 256 chain**, 2. x3_v2, 3. x3_v3.1 ("a strong sub-bass; the mids may
distort"), 4. x3_v3.2 (frame hum; only for heavy music). Ruach Studio's v2 card uses the
chain for 66 of its 72 demo takes. On 24 takes, the chain had the lower frame hum in 19
of 24 and won 18 of 19 direct comparisons.

### The 256 chain in this fork

Select it in the writing form's **Model & decoder** section or Settings ▸ Runtime:
`goldhub/YuE2-VAE-RS-x3/VAE-RS` (the folder, not a file). Only U1 and D256 are
downloaded. The chain:

- takes the same 64 × 25 Hz latent as every other decoder, so **no regeneration is
  needed** to compare it — re-render a finished song from its saved `latent.npy`;
- tiles itself at 750 latent frames per tile, so the decoder-tile setting does not
  apply to it;
- runs float32 and applies one gain for the whole song when the peak exceeds 0.989
  (the released decoders are unclipped), instead of clamping peaks;
- is PyTorch-only; the ggml/ComfyUI engines cannot run it.

Measured locally on song1's saved latent (60 s slice, 1,500 frames, CPU float32,
4 threads, `tools/bench_decoders.py`):

| decoder | wall | s / audio min | peak |
|---|---|---|---|
| stock | 16.9 s | 16.9 | 0.857 |
| x3 v3.1 | 19.5 s | 19.5 | 0.831 |
| 256 chain | 16.1 s | 16.1 | 0.992 |

The chain is the *fastest* of the three here: D256 reads the wide latent behind a
stride-2 conv, so its body runs on the same 25 Hz frame count as x3, and U1 adds little.
Its output is hotter (peak 0.992), which is why the app applies the single 0.989 gain.

These are CPU numbers; the app decodes on the GPU, where the ordering by decoder work is
the same and the absolute cost is roughly half. Re-run on MPS with
`--device mps` when the machine is idle.

## What this means in practice

- **Exploring:** 3B + stock decoder. You are listening to the song, not the finish.
- **Keeping:** 4.6B v2 + the decoder you prefer. v2 is free versus v1; 4.6B costs
  about 30 % of token time over 3B.
- **Draft vs full** matters more than any model or decoder choice: full quality is
  ~3× the NAR time, and it is the only stage that can fix a merely-okay draft.
- **Decoder A/B** is cheap and exact: the latent is already on disk (song1's is
  5,591 × 64 floats, 1.4 MB), and the decoder is deterministic. Decode the same file
  twice and compare.

## Plain language

**The three parts.** AR writes the song in shorthand — structure, chords, melody,
where the singer breathes. That is the songwriting. NAR turns the shorthand into
sound — instruments, timbre, the mix. The VAE turns the sound into an audio file.
Only the last step changes with the decoder; only the first changes with 3B vs 4.6B.

**3B vs 4.6B.** The same songwriter after more study: same vocabulary, more experience
at keeping a long song on the rails and making the arrangement less generic. It will
not fix weak lyrics, a vague style line or a bad seed; it makes a better version of
whatever you asked for. Voices are not its focus.

**NAR** (non-autoregressive) starts from noise of the finished length and refines the
whole song at once, `ode_steps` times (8 draft, 32 full), instead of one token after
another. Cost scales with steps × length, which is why full quality is ~3.4× the NAR
time while the AR time does not change.

**The VAE** compresses 48 kHz stereo to 64 channels at 25 frames/s (hop 1920 samples,
40 ms per frame) and back. At render time only the decoder half runs: the NAR already
produced the latent, so the decoder reconstructs, it cannot add music. Its flaws —
soft highs, 150 Hz frame hum, distorted mids — are what you hear, but it cannot rescue
a bad arrangement. x3 is a bigger decoder for the same latent space; the chain is a
wider latent (128 channels at 50 Hz) produced by U1 and decoded by D256.

## In the app

Two of these experiments are built into each finished song's ⋯ menu:

- **Compare decoders…** decodes the song's saved sketch through each locally available
  decoder (stock, x3 v3.1, 256 chain). The takes are matched to the same loudness
  (quietest take as target, never above the 0.989 peak ceiling), saved beside the song
  as `takes/<id>.flac` with `takes/meta.json`, and playable side by side. Nothing is
  regenerated and no seed drifts.
- **Re-render with another model…** rebuilds the exact saved request from
  `request.json`, `config.json`, `result.json` and `tokens.json` (style, lyrics, seed,
  score, instrumental state, sampling, quality and steps) and generates it with the
  chosen model in a new run folder. The original is untouched. It waits for the queue
  to be empty so a running song is never disturbed.

## Reproduction

Every number here comes from the JSON the worker writes:

```python
import json, pathlib
for result in sorted(pathlib.Path("outputs/app").glob("*/song*/result.json")):
    song = result.parent
    data = json.loads(result.read_text())
    ar = json.loads((song / "tokens.json").read_text())["timing"]
    print(song.name, round(ar["output_tps"], 1),
          round(data["timing"]["nar_seconds"]), round(data["timing"]["vae_seconds"]),
          round(data["audio_seconds"]))
```

`tools/bench_decoders.py` decodes one saved latent through each available decoder and
prints the wall time and peak, so decoder costs can be compared without a render.
