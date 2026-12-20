<h1 align="center">Foggy YuE Studio</h1>

<p align="center"><strong>YuE2 music generation as a native Mac app, tuned for Apple Silicon.</strong></p>

YuE Studio turns a style line and lyrics into a complete song, on your own Mac, with no cloud
and no account. It is built on **YuE2**, the open song-generation model from
[Multimodal Art Projection](https://github.com/multimodal-art-projection/YuE): the model, its
weights and its licence are theirs, and the app downloads the weights from Hugging Face on first
launch. What this repository adds is the app, the pipeline that keeps the GPU and the Neural
Engine busy at the same time, and the engines that make the model run well on Apple Silicon.


## A personal fork

Foggy-YuE-Studio is my personal passion project: a fork of
[YuE Studio](https://github.com/tonywestonuk/YuE-Studio) by
[Tony Weston (@tonywestonuk)](https://github.com/tonywestonuk). The original app and its
Apple Silicon pipeline are his work; this fork adds my own workflow, decoder and reliability
changes on top. It is not the official YuE Studio project — for the original releases and
documentation, see [tonywestonuk/YuE-Studio](https://github.com/tonywestonuk/YuE-Studio).

### Fork additions

- **Themes.** Settings ▸ Appearance offers presets, a custom accent colour, and a
  light/dark/follow-system appearance. Themes only change the interface, never songs or decoder
  defaults.
- **Project folders.** Group songs in the list with lightweight project labels. Projects are
  metadata only: songs stay in their folders, and deleting a project never deletes music.
- **Lyrics helper.** The lyrics editor shows live counts for lines, sections, words and an
  approximate syllable total, and can append section markers such as `[Verse]` or `[Chorus]`.
- **Menu-bar player.** Play, pause, skip ten seconds or rewind the current song from the macOS
  menu bar while the main window is out of the way.
- **Queue finishing touches.** The Dock icon shows how many songs are active and bounces when the
  queue finishes. Packaged builds can also send a notification; this can be switched off in
  Settings ▸ Appearance.
- **Prompt remixing.** Mix the description from one saved prompt with the lyrics from another
  (or from the current form), choose planning and instrumental options, and apply the result to
  the writing form.
- **Setlists.** Group finished songs into named, ordered listening lists. Play a setlist from the
  songs toolbar; playback continues to the next song automatically, with previous/next controls
  in the transport bar and menu-bar player. Setlists are labels stored locally and never move or
  delete audio files.
- **Workbench tab.** Switch between **Studio** and **Workbench** at the top of the main window.
  Workbench is a dedicated view for working on existing songs: pick a song on the left and get
  its details plus labelled buttons for every action in the row's ⋯ menu — trim, reuse settings,
  save to the prompt library, show score, re-render, compare decoders, favorites, projects,
  setlists, audio/score/lyrics/package exports, Reveal in Finder, Copy path and move to Trash.
  The ⋯ menu stays in the song list for quick access.
- **Song trimming.** From a finished song's ⋯ menu or the Workbench tab, choose Trim song… to
  open the slicer trimmer in its own resizable window. It shows the whole song with a time ruler
  and waveform, FL Studio–style IN and OUT slice markers, Start and End sliders, and a separate
  Trimmed result strip of the kept section before you save. Press Preview, or click anywhere
  inside the selection to hear from that point up to the trim end. Trimming is non-destructive: a
  small `trim.json` sits beside the audio, playback and setlist playback stay within the selected
  range, and FLAC/WAV exports and song packages contain only the trimmed audio. Reset to full song
  restores the entire track.
- **Waveform transport and accurate playback.** The transport bar shows a waveform scrubber that
  spans the loaded song or just its trimmed range. Drag the slim handle above it up or down to
  make the waveform taller or shorter; the height is remembered between launches. Playback reads
  the audio file's real length and seeks accurately, and it stops at the end of the shown range
  rather than running past the time on the right. When a trimmed song ends, playback stops at the
  trim end or moves on to the next setlist song.
- **Export helpers.** Copy a song's saved lyrics, export them as a plain text file, or export a
  song package folder containing the audio, saved lyrics, ABC score and a small details file.
  Existing folders are never overwritten.
- **Queue manager and time left.** Open the queue from the action bar to see every waiting and
  running song with its progress and a rough "about 12 min" estimate from this Mac's finished
  timings, move waiting songs earlier or later, pause/resume the queue at a safe step, or cancel
  one song without stopping the rest.
- **Lyrics follow view.** With a finished song loaded in the transport bar, press Follow lyrics
  for large lines that follow playback by the clock. Timing uses line length and the playback
  clock, not audio analysis, so glitches or chopped vocals cannot throw it off; a manual offset,
  click-to-seek and Sync from here line it up with the singing. The offset is remembered for each
  song until you reset it.

- **Foggy the panda mascot.** A little chibi panda drawn in SwiftUI floats anywhere in the main
  window. Drag him to move him; point at him to reveal the corner resize handle, then drag it (or
  pinch) to resize, and his position
  and size are remembered. Right-click for Small, Medium and Large sizes, Reset position and size,
  or Hide Foggy. He also watches the first setup and sits at the bottom of the help guide. He
  always wears his blue hoodie and follows light/dark appearance, and holds still when Reduce
  Motion is on. Switch off Show Foggy the panda in Settings ▸ Appearance to hide him everywhere.
  The **Midnight** Foggy illustration is the app icon.

See [`FORK_TODO.md`](FORK_TODO.md) for proposed features beyond the ones implemented here.

### Foggy artwork and icon previews

Foggy is drawn entirely with SwiftUI shapes in
[`Mascot.swift`](app/YuEStudio/Sources/YuEStudio/Mascot.swift); the app ships no bitmap mascot
and uses no image-generation service. The 1024 × 1024 icon concepts in
[`assets/icon-ideas/`](assets/icon-ideas/README.md) are rendered straight from that same code
with SwiftUI's `ImageRenderer`. Regenerate all three previews at any time with:

```bash
bash assets/icon-ideas/render.sh
```

The [artwork guide](assets/icon-ideas/README.md) documents every layer, coordinate and colour,
the rendering pipeline, the chosen Midnight app icon and how to update both when Foggy changes.

## The app

- **Queue songs and watch them move** through Planning, Tokenizing, Synthing and Rendering, with
  live throughput for each stage. Finished songs stay listed across restarts; songs whose tokens
  were saved but never synthesized can be finished later.
- **Draft in minutes, render when you like it.** Drafts use 8 solver steps on the GPU; "Render
  full quality" reuses the same tokens and seed at 32 steps on the Neural Engine. Presets at 12
  and 16 steps are nearly indistinguishable and take about half the time.
- **Choose the model and decoder.** The model field accepts YuE2-3B, the deeper 38-layer
  YuE2-RS-FTW-4.6B (v1 or the current v2), or a local folder; the decoder field accepts the
  stock VAE, the grown YuE2-VAE-RS x3 (cleaner highs, float32, about twice the decode time) or
  the YuE2-VAE-RS 256 chain (U1 + D256, the author's cleanest decoder, about 850 MB of extra
  weights and a slower decode). They sit in the writing form's "Model & decoder" section and
  in Settings ▸ Runtime (Cmd-,), and apply after a worker restart.
- **Optional add-ons.** Settings ▸ Runtime exposes the token engine (MLX 8-bit or
  PyTorch), the decoder tile size (512 or 1024 latent frames), and idle unload, plus one-click
  selections for the 4.6B model and the VAE-RS x3 decoder. Defaults stay on Auto, so a 16 GB Mac
  only opts into the faster 8-bit path when you choose it. The pane shows what Auto resolved to
  and a "Restart required" badge when a change is waiting.
- **Instrumental switch** for songs without vocals.
- **First-run installer**: a private Python runtime, this package, and the model weights (about
  7 GB), installed once under Application Support. The weights can live elsewhere, such as an
  external SSD: choose the folder on the installer screen or later in Settings (Cmd-,), which
  offers to move already downloaded models there.

### Requirements for this fork

- An Apple Silicon Mac (M1 or newer) and macOS 14 Sonoma or later. Intel Macs are not supported.
- **Memory:** 16 GB works with the default 3B model and Full (GPU), which is the lightest setup.
  32 GB or more is comfortable and turns on the overlapping GPU + Neural Engine path, MLX token
  decoding and larger song batches automatically. The optional 4.6B model with GPU + Neural
  Engine is a heavy, 64 GB-class setup (the worker's budget is about 24 GB).
- **Disk:** about 10 GB free for the first run: the app payload, a private Python 3.12 runtime,
  packages, and the default `m-a-p/YuE2-3B` + VAE weights (about 7 GB). Optional extras need
  much more room: the 4.6B model and extra decoders (a model folder measured about 27 GB) and
  SheetSage2 transcription (about 2 GB).
- **Internet on first run** to download Python packages and model weights from PyPI and Hugging
  Face. Generating songs afterwards needs no account or cloud service.
- **To build from source or make a DMG:** Xcode (Swift 5.9+ / macOS 14 SDK, `clang` and `actool`)
  and `uv` on the PATH. Python itself is downloaded by the installer. People using an
  already-built app do not need Xcode, `uv` or Python installed.

### Install

This fork does not publish its own prebuilt DMG. [Tony Weston's Releases
page](https://github.com/tonywestonuk/YuE-Studio/releases) hosts the official build of the
original YuE Studio — downloading it installs upstream without this fork's additions. To run
this fork instead:

- **Build the app locally:** with Xcode and `uv` installed, run `bash app/package.sh` from the
  repo root, open `dist/YuE Studio.app`, launch it and press Install. It is ad-hoc signed by
  default, so macOS may ask you to confirm it in Privacy & Security; set `SIGN_IDENTITY` and
  `NOTARY_PROFILE` for a signed, notarized build.
- **Or run from source:** follow [Run from source](#run-from-source) below.

The packaged app currently keeps upstream's bundle identifier (`com.tonyweston.yuestudio`) and
uses the `~/Library/Application Support/YuE Studio` support folder, so keep only one copy in
Applications: the fork and original would share settings and the installed runtime there.

## Under the hood

- **Pipelined worker** (`tools/yue2_worker.py`): tokens on the GPU, synthesis on the Neural
  Engine (or MLX for drafts), waveform rendering on the GPU, overlapping across queued songs.
  A song waiting for the Neural Engine can start on the GPU and move across mid-solve.
- **Neural Engine synthesis** (`src/yue2/ane/`): the flow-matching network compiled to the
  Neural Engine through a private in-memory route, one program per length bucket with the
  weights bound as inputs. About 2x the GPU on short songs. The bridge follows the approach
  of [maderix/ANE](https://github.com/maderix/ANE), which worked out how to drive that route.
  Programs are compiled by calling Apple's compiler library in-process (3x faster than the
  compiler service, with its options honoured) and kept on disk, so each song length compiles
  once per machine.
- **MLX synthesis** (`src/yue2/nar_mlx.py`), **batched token decoding** (`src/yue2/batched.py`)
  and a **lean loader** that keeps only the autoregressive path in PyTorch (`src/yue2/lean.py`).

Design notes and measurements: [docs/apple-silicon.md](docs/apple-silicon.md).
Dependency pins and their security rationale: [docs/dependencies.md](docs/dependencies.md).

## How this relates to YuE2

The `yue2` package here is the upstream inference code with these changes: engine selection,
a device lock and progress hooks in `nar.py`; lean loading and decode changes in `pipeline.py`;
an `[apple]` extra in `pyproject.toml`; and the new modules listed above inside the package,
because they need the model's internals. Everything else, including the model, the CLI, the
agent skill and the tests, is upstream's. The upstream repository is kept as a git remote so
their fixes can be merged. Upstream's own README follows below.

## Run from source

```bash
uv venv .venv --python 3.12 && source .venv/bin/activate
uv pip install -e '.[apple,test]'
(cd src/yue2/ane && clang -O2 -fobjc-arc -dynamiclib libyue2ane.m -o libyue2ane.dylib \
    -framework Foundation -framework IOSurface)     # Neural Engine bridge
yue2 generate --request examples/song.json --device mps --output outputs/first-song
cd app/YuEStudio && swift run                        # the app, using this checkout's worker
```

`bash app/package.sh` builds the app bundle and a DMG (ad hoc signed by default; set
`SIGN_IDENTITY` and `NOTARY_PROFILE` for a notarized build).

## Licence

Code: Apache-2.0 (`LICENSE`), the same as upstream. Model weights: upstream's `MODEL_LICENSE`.
Third-party notices are unchanged.

---

# Upstream YuE2 README

> Looking for the original YuE? Its code, documentation, and license are preserved on the **[YuE-v1 branch](https://github.com/multimodal-art-projection/YuE/tree/YuE-v1)**.

<p align="center">
  <img src="assets/logo.png" alt="YuE" width="150" />
</p>

<p align="center">
  <picture>
    <source media="(max-width: 600px)" srcset="assets/institutions-mobile.svg" />
    <img src="assets/institutions.svg" alt="HKUST, M·A·P, Tokenwave.AI, NYU, Stanford, MBZUAI, NOIZ, and ACE Studio" width="760" />
  </picture>
</p>

<h1 align="center">YuE2: Unifying Symbolic and Audio Music Generation at Frontier Quality</h1>

<p align="center"><strong>Compose in symbols. Create in sound.</strong></p>

<p align="center">
  <a href="https://map-yue2.github.io/">🎧 Demos</a> ·
  <a href="https://huggingface.co/m-a-p/YuE2-3B">🤗 YuE2</a> ·
  <a href="#quick-start">🚀 Quick start</a> ·
  <a href="#agent-skill">🤖 Agent skill</a> ·
  <a href="#benchmarks">📊 Benchmarks</a> ·
  <a href="https://huggingface.co/m-a-p/MERT-v2-FullSong">🤗 MERT2</a> ·
  <a href="https://huggingface.co/m-a-p/SheetSage2">🤗 SheetSage2</a> ·
  <a href="https://huggingface.co/datasets/m-a-p/WildSongBench">🤗 WSB</a> ·
  <a href="https://github.com/multimodal-art-projection/YuE/releases/tag/yue2-v0.1.6">📦 Release</a> ·
  <a href="https://discord.gg/ssAyWMnMzu"><img alt="Join us on Discord" src="https://img.shields.io/discord/842440537755353128?color=5865F2&amp;logo=discord&amp;logoColor=white&amp;label=Discord&amp;style=flat-square" height="20" /></a>
</p>

**YuE2 brings frontier song quality to music generation with an editable composition.** Give it lyrics and a style prompt: it writes a melody-and-chord plan, then realizes that plan as a complete song with vocals and accompaniment.

- **Frontier quality.** YuE2 is competitive with Suno v5/v6 on WildSongBench. YuE2 (best-of-8) achieves **6.9632 SongBench Avg**, the highest observed mean among all evaluated settings.
- **White-box music generation through symbolic planning.** Read, play, and change the composition before rendering it. Melody and chords become explicit controls that a person or an agent can inspect and edit.
- **Zero-shot covers and agentic editing.** Reimagine a transcribed song in a new style, or refine a song through a conversation about its score, arrangement, and lyrics—all with the same generation checkpoint.

[![YuE2 song quality and text alignment on WildSongBench](assets/frontier-teaser.png)](https://map-yue2.github.io/#model-overview)

*192 WildSongBench prompts. Both YuE2 settings use symbolic planning. Bo8 = best-of-8. The axes are normalized comparison indices; bubble area represents AudioBox production quality. [Scores and evaluation protocol](docs/benchmarks.md). [Vector PDF](assets/frontier-teaser.pdf) · [SVG](assets/frontier-teaser.svg).*

## Hear what you can make

| Create | Cover | Edit with an agent |
|---|---|---|
| Lyrics + style → score → full song | Source recording → melody score → a new interpretation | Musical feedback → score, style, or lyric revisions → a new recording |
| [Listen and inspect the score](https://map-yue2.github.io/#abc-cot-gen) | [Hear zero-shot covers](https://map-yue2.github.io/#cover) | [Follow an editing conversation](https://map-yue2.github.io/#agentic-music-editing) |

The agentic demo follows **The Last Train through 9 steps and 14 versions**, from Mandarin pop to English jazz with new harmony and a saxophone solo. Listen to each version and inspect its conversation, score, prompt, and lyrics.

## How it works

![YuE2 architecture: style and lyrics become an editable score, semantic music tokens, acoustic latents, and audio](assets/architecture.png)

One **AR–NAR Mixture-of-Transformers** backbone predicts the score and semantic tokens autoregressively, then generates acoustic latents with flow matching. A VAE decodes those latents into stereo audio. Creation, covering, and editing differ in where the score comes from: YuE2, a transcribed recording, or an edited composition.

The staged Python API exposes `plan()` → `generate_semantic()` → `synthesize()` → `decode()`. See the [generation guide](docs/generation.md) for exact-plan reuse and decoder selection.

## Quick start

**Linux · Python 3.12 · NVIDIA GPU with BF16 support and 24 GB VRAM.** YuE2 produces 48 kHz stereo audio without quantization. Model files download from Hugging Face on first use.

```bash
git clone https://github.com/multimodal-art-projection/YuE.git
cd YuE
python3.12 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install .
python examples/generate.py --output outputs/first-song
```

Open `outputs/first-song/audio.flac`. The output directory also retains the score, semantic tokens, acoustic latents, generation settings, and model identities.

The Python interface is equally short:

```python
import json
from pathlib import Path
from yue2 import YuE2Pipeline

request = json.loads(Path("examples/song.json").read_text(encoding="utf-8"))
with YuE2Pipeline.from_pretrained("m-a-p/YuE2-3B", device="cuda") as pipe:
    song = pipe(**request)
    song.save_artifacts("outputs/my-song")
    print(song.truncated)
```

| Setting | Behavior |
|---|---|
| `cot="full"` | Generate an editable melody-and-chord plan; the default for new songs |
| `cot="melody"` | Use a melody plan with free accompaniment; recommended for covers |
| `cot="off"` | Generate directly from lyrics and style |
| `abc=...` | Supply your own score in `full` or `melody` mode |

[Generation guide](docs/generation.md) · [Original example inputs](examples/README.md) · [v0.1.6 wheel archive](https://github.com/multimodal-art-projection/YuE/releases/download/yue2-v0.1.6/yue2_infer-0.1.6-py3-none-any.whl)

## Cover a song

Transcribe a source recording with **[🤗 SheetSage2](https://huggingface.co/m-a-p/SheetSage2)**, review its melody ABC, and provide new lyrics or a target style. For covers, use **`cot="melody"` and a score without chord symbols** so the accompaniment can adapt to the new style.

```python
from pathlib import Path
from yue2 import YuE2Pipeline

with YuE2Pipeline.from_pretrained("m-a-p/YuE2-3B", device="cuda") as pipe:
    cover = pipe(
        style="English, jazz-funk, warm lead vocal, Rhodes, bass and drums",
        lyrics=Path("cover-lyrics.txt").read_text(encoding="utf-8"),
        abc=Path("cover-score/score.abc").read_text(encoding="utf-8"),
        cot="melody",
        seed=42,
    )
    cover.save_artifacts("outputs/cover")
```

SheetSage2 runs in a separate environment and loads its MERT2 encoder automatically. The [cover guide](docs/covers.md) gives the complete transcription and generation commands. An included [original melody example](examples/melody.abc) also lets you try score-conditioned generation immediately.

## Edit a composition

Export a plan, revise the musical details, and render the edited score:

```python
import json
from pathlib import Path
from yue2 import YuE2Pipeline

request = json.loads(Path("examples/song.json").read_text(encoding="utf-8"))
with YuE2Pipeline.from_pretrained("m-a-p/YuE2-3B", device="cuda") as pipe:
    plan = pipe.plan(**request)
    plan.save("outputs/plan")
```

Copy `outputs/plan/score.abc` to `edited.abc`, then ask an agent to change its harmony, melody, tempo, or form. Supply the edited file as a new score:

```bash
python examples/generate.py --request examples/song.json \
  --abc-file edited.abc --cot full --output outputs/edited
```

The editable score is the white-box interface: you can inspect the intended composition and intervene on it. Editing generates a new complete recording; it does not preserve the original waveform outside an edit. [Editing guide and a reproducible harmony example](docs/editing.md).

## Agent skill

The **[yue2-music skill](skills/yue2-music/SKILL.md)** teaches an agent how to generate songs, transcribe and cover recordings, edit ABC scores, check musical invariants, and organize listening comparisons. It includes portable helpers and references to the released model interfaces.

Use **`skills/yue2-music/` from this repository** with an agent that supports `SKILL.md` packages. Install it using your agent's skill-directory or import mechanism; the Python runtime is installed separately with `pip install .`. The earlier [v0.1.6 skill ZIP](https://github.com/multimodal-art-projection/YuE/releases/download/yue2-v0.1.6/yue2-music.zip) remains available under its bundled license.

Try a concrete request:

> Use the yue2-music skill to create an English piano-pop song. Keep the original audio and score. Make a second version with jazz harmony, preserve the vocal melody and lyric order, and give me both versions to compare.

## Benchmarks

**WildSongBench: 192 prompts, automatic evaluation, September 12, 2026.**

| System / setting | SongBench Avg ↑ | AudioBox PQ ↑ | MuLan ↑ | PER ↓ |
|---|---:|---:|---:|---:|
| **YuE2 (best-of-8)** † | **6.9632** | 8.2714 | 0.5051 | 9.79% |
| Mureka 9 | 6.9377 | 8.0226 | 0.4394 | 11.69% |
| Suno v5 | 6.8721 | 8.1698 | **0.5428** | 8.10% |
| **YuE2** † | 6.7316 | 8.2598 | 0.5068 | 8.44% |
| Suno v5.5 | 6.7150 | 8.1955 | 0.5089 | 5.96% |
| Suno v4.5 | 6.6995 | 8.2541 | 0.5022 | **5.80%** |
| Suno v6 | 6.5562 | 8.1296 | 0.4916 | 7.58% |
| Suno v6 Wild | 6.4195 | 8.1785 | 0.4999 | 7.45% |
| LeVo 2 † | 6.3247 | **8.3966** | 0.3542 | 26.12% |
| MiniMax Music 2.6 | 6.3222 | 8.1711 | 0.4251 | 24.55% |
| MiniMax Music 3 † | 6.2830 | 8.2825 | 0.3928 | 6.27% |
| HeartMuLa † | 6.2483 | 8.2933 | 0.3823 | 10.71% |
| Muse † | 6.0349 | 8.0517 | 0.3937 | 33.42% |
| ACE-Step 1.5 † | 6.0118 | 8.0518 | 0.4372 | 7.46% |
| DiffRhythm 2 † | 5.2428 | 7.9782 | 0.3782 | 18.41% |
| YuE 1 † | 4.9165 | 7.8683 | 0.2623 | 36.38% |
| SongBloom † | 4.2350 | 8.1539 | 0.2697 | 19.19% |

† Publicly available model weights. All 17 evaluated settings are shown, sorted by SongBench Avg; bold values mark the best result in each column.

Both YuE2 settings use symbolic planning and the benchmark decoder, **YuE2-Vae-legacy**. Standard YuE2 selects from two candidates; best-of-8 selects from eight. Rankings vary by metric; the small gap between the highest means does not establish statistical significance. [Full results and selection protocols](docs/benchmarks.md).

**Zero-shot covers.** On 948 works, full-score YuE2 reaches **0.647 CLEWS mAP**, compared with **0.006 without a score**, while using the general generator without cover-specific fine-tuning. Source-identity preservation and target-style quality are measured separately; melody-only covers offer more freedom to change the arrangement. [Cover evaluation](docs/benchmarks.md#zero-shot-cover-generation).

### Reproduce the benchmarks

To reproduce the reported benchmark scores, follow the instructions on [🤗 WildSongBench (WSB)](https://huggingface.co/datasets/m-a-p/WildSongBench#reproduce-standard-yue2).

## MERT2

**State-of-the-art music understanding:** SOTA on **14 of 15 MARBLE metrics**, with **91.72% genre accuracy on GTZAN**.

[Demo and results](https://map-yue2.github.io/#mert2) · [🤗 MERT2-30s](https://huggingface.co/m-a-p/MERT-v2-30s) · [🤗 MERT2-FS](https://huggingface.co/m-a-p/MERT-v2-FullSong)

## SheetSage2

**State-of-the-art audio-to-score transcription:** SOTA on **10 of 13 benchmark metrics**, with **82.51% vocal melody pitch-class F1 on RWC-Pop**.

[Demo and results](https://map-yue2.github.io/#sheetsage2) · [🤗 Model and inference](https://huggingface.co/m-a-p/SheetSage2)

**Troubleshooting.** A transcription failing with `OSError: We couldn't connect to 'https://huggingface.co' … m-a-p/MERT-v2-FullSong is not the path to a directory containing a file named configuration_mert2.py` means the install has a newer MERT-v2 snapshot than the revision SheetSage2 pins (MERT's `main` moved on after SheetSage2 was published). YuE Studio 0.5.0 downloads the pinned backbone revision (`tools/download_models.py` follows SheetSage2's `config.json` to it) and the transcribe tool fetches it on first use when it is missing; on an older install, reinstall SheetSage2 from the app or run `python tools/download_models.py m-a-p/SheetSage2` with `HF_HOME` pointed at the models directory.

## Hum a melody

In YuE Studio, open "ABC score" in the form and press **Hum a melody…**: record 10 to 30 seconds
of tune into the mic (on its own, no backing), and SheetSage2 transcribes it into a melody
score. You then choose whether the song is **exactly your hum** or **continues from it**: in the
second case the score is left open after your last note and the planner writes the rest of the
song around your opening, with your lyrics and style. The same choice is available for any
score pasted into the form ("the score is an opening the planner continues").

From Python, pass the opening with `abc=` and `abc_open=True`:

```python
from yue2.hum import hum_opening
opening = hum_opening(Path("hum-score/score.abc").read_text())     # hummed line as the Vocal voice, ending on its last note
song = pipe(style="indie folk, warm", lyrics=lyrics, cot="melody", abc=opening, abc_open=True)
```

## iPhone as a second Neural Engine

`app/YuERemote` is a companion iOS app: with it running on an iPhone on the same network, YuE
Studio uses the phone's Neural Engine as a second synthesis engine, so two queued songs
synthesize at once (one on the Mac, one on the phone). It needs an Apple developer account to
install (open `app/YuERemote/YuERemote.xcodeproj` in Xcode, set your team, run on the phone).
The 2.8 GB of synthesis weights are sent to the phone once. See `docs/apple-silicon.md`.

## Models and resources

| Resource | Purpose |
|---|---|
| [🤗 YuE2-3B](https://huggingface.co/m-a-p/YuE2-3B) | Song generation, symbolic planning, covering, and editing |
| [🤗 YuE2-Vae](https://huggingface.co/m-a-p/YuE2-Vae) | Default generation and listening decoder |
| [🤗 YuE2-Vae-legacy](https://huggingface.co/m-a-p/YuE2-Vae-legacy) | Decoder for the reported benchmark protocol |
| [🤗 SheetSage2](https://huggingface.co/m-a-p/SheetSage2) | Audio-to-score transcription for covers and editing |
| [🤗 MERT-v2-FullSong](https://huggingface.co/m-a-p/MERT-v2-FullSong) | Full-song music representations; SheetSage2's encoder |
| [🤗 MERT-v2-30s](https://huggingface.co/m-a-p/MERT-v2-30s) | Music representations for short recordings |
| [🤗 WildSongBench](https://huggingface.co/datasets/m-a-p/WildSongBench) | Evaluation prompts and benchmark resources |

MERT2 feature extraction is optional for generation. YuE2's pipeline does not require a separate MERT2 model download. [Demos and interactive results](https://map-yue2.github.io/) · [Release downloads](https://github.com/multimodal-art-projection/YuE/releases/tag/yue2-v0.1.6).

## License

YuE2's first-party code, agent skill, and documentation are licensed under **[Apache 2.0](LICENSE)**. Copyright (c) 2026 the YuE2 authors.

Model weights are separately licensed under **[CC BY-NC 4.0](MODEL_LICENSE)**. Third-party components retain their [original licenses](THIRD_PARTY_NOTICES.md). The archived [YuE-v1 branch](https://github.com/multimodal-art-projection/YuE/tree/YuE-v1) retains its original license.

Apache 2.0 applies to the current repository source; the earlier `yue2-v0.1.6` download archives retain their bundled licenses.

## Citation

The YuE2 technical report is coming soon. For now, please cite **[MERT](https://arxiv.org/abs/2306.00107)** and **[YuE](https://arxiv.org/abs/2503.08638)**:

```bibtex
@article{li2023mert,
  title = {{MERT}: Acoustic Music Understanding Model with Large-Scale Self-supervised Training},
  author = {Li, Yizhi and Yuan, Ruibin and Zhang, Ge and Ma, Yinghao and Chen, Xingran and Yin, Hanzhi and Xiao, Chenghao and Lin, Chenghua and Ragni, Anton and Benetos, Emmanouil and Gyenge, Norbert and Dannenberg, Roger and Liu, Ruibo and Chen, Wenhu and Xia, Gus and Shi, Yemin and Huang, Wenhao and Wang, Zili and Guo, Yike and Fu, Jie},
  journal = {arXiv preprint arXiv:2306.00107},
  year = {2023},
  eprint = {2306.00107},
  archivePrefix = {arXiv},
  url = {https://arxiv.org/abs/2306.00107}
}

@article{yuan2025yue,
  title = {{YuE}: Scaling Open Foundation Models for Long-Form Music Generation},
  author = {Yuan, Ruibin and Lin, Hanfeng and Guo, Shuyue and Zhang, Ge and Pan, Jiahao and Zang, Yongyi and Liu, Haohe and Liang, Yiming and Ma, Wenye and Du, Xingjian and Du, Xinrun and Ye, Zhen and Zheng, Tianyu and Jiang, Zhengxuan and Ma, Yinghao and Liu, Minghao and Tian, Zeyue and Zhou, Ziya and Xue, Liumeng and Qu, Xingwei and Li, Yizhi and Wu, Shangda and Shen, Tianhao and Ma, Ziyang and Zhan, Jun and Wang, Chunhui and Wang, Yatian and Chi, Xiaowei and Zhang, Xinyue and Yang, Zhenzhu and Wang, Xiangzhou and Liu, Shansong and Mei, Lingrui and Li, Peng and Wang, Junjie and Yu, Jianwei and Pang, Guojian and Li, Xu and Wang, Zihao and Zhou, Xiaohuan and Yu, Lijun and Benetos, Emmanouil and Chen, Yong and Lin, Chenghua and Chen, Xie and Xia, Gus and Zhang, Zhaoxiang and Zhang, Chao and Chen, Wenhu and Zhou, Xinyu and Qiu, Xipeng and Dannenberg, Roger and Liu, Jiaheng and Yang, Jian and Huang, Wenhao and Xue, Wei and Tan, Xu and Guo, Yike},
  journal = {arXiv preprint arXiv:2503.08638},
  year = {2025},
  eprint = {2503.08638},
  archivePrefix = {arXiv},
  url = {https://arxiv.org/abs/2503.08638}
}
```

## Contact

For collaborations, licensing, and data partnerships, please contact [gezhang@umich.edu](mailto:gezhang@umich.edu).
