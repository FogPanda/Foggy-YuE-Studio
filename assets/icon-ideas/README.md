# Foggy icon concepts and renderer

Foggy is not a bitmap asset and is not produced by an image-generation service. He is a SwiftUI
view built from shapes, gradients and SF Symbols in
[`app/YuEStudio/Sources/YuEStudio/Mascot.swift`](../../app/YuEStudio/Sources/YuEStudio/Mascot.swift).
The PNGs in this folder are 1024 × 1024 previews of that same live mascot inside three icon
compositions. The **Midnight** preview (`foggy-icon-a-midnight.png`) is the chosen app icon and
is installed as `app/YuEStudio/Sources/YuEStudio/Resources/AppIcon.icon/Assets/Image.png`.

## Files

| File | Purpose |
| --- | --- |
| `RenderFoggyIcons.swift` | SwiftUI `ImageRenderer` program that draws the three 1024 × 1024 concepts and writes PNGs. |
| `render.sh` | Reproducible one-command wrapper: compiles the mascot and renderer in a temporary directory, runs it, cleans up. |
| `foggy-icon-a-midnight.png` | **Midnight** — navy/royal-blue night, moonlit halo, sparkles and notes; adopted as the app icon. |
| `foggy-icon-b-sunrise.png` | Sunrise — peach/coral/violet close-up portrait. |
| `foggy-icon-c-fogbank.png` | Fog bank — teal fog with Foggy peeking over clouds. |
| `README.md` | This document: full source, geometry, palette, pipeline and regeneration notes. |

There are no model weights, network requests, image APIs, Python packages or external fonts involved.
The only requirements are macOS 14+, `swiftc`, SwiftUI and AppKit (Xcode or the Command Line Tools).

## How the image is generated

### 1. Live mascot source: `Mascot.swift`

`MascotView` is a 200 × 200 design canvas of pure SwiftUI shapes. It is used live in the app
(floating in the main window through `MovableFoggyOverlay`, plus the Help sidebar, Settings
preview and first-run setup) and, with `animated: false`, as the subject of every icon preview.
Coordinates below are in the 200 × 200 canvas; SwiftUI `.position` places each shape's centre
relative to the top-left of that canvas.

#### Layers, back to front

1. **Fog layer** (`fog`, offset ±2 pt while floating)
   - Blue halo circle `158 × 158`, `blue.opacity(0.09)`, at `(100, 98)`.
   - Ground/cloud ellipses in `Color.primary`: `136 × 30` at `(100, 183)` opacity `0.07`;
     `74 × 20` at `(45, 172)` and `68 × 18` at `(159, 170)` opacity `0.05`.
2. **Character** (`character`, offset `-4` or `+3` pt; `floating` state)
   - **Arm/sleeve:** capsule `13 × 31`, vertical blue gradient `opacity 0.95 → 0.72` with
     `ink.opacity(0.25)` 2 pt outline, rotated `59.4°`, at `(145.5, 146)`. Drawn before the
     body/head in the ZStack so it emerges from behind the blue hoodie's right shoulder.
   - **Hoodie body:** rounded rectangle `78 × 62`, continuous corner radius `28`, gradient
     `blue.opacity(0.95) → blue.opacity(0.72)` top-to-bottom, stroke `ink.opacity(0.25)` 2 pt,
     at `(100, 158)`.
   - **Pocket:** white capsule `34 × 8` at `opacity 0.22`, at `(100, 172)`.
   - **Ears:** two circles `38 × 38` in `ink` with `white.opacity(0.14)` 2 pt rim and a
     `15 × 15` inner circle in `blue.opacity(0.6)`, at `(56, 49)` and `(144, 49)`.
   - **Head:** ellipse `124 × 108` at `(100, 96)` filled with `fur` (`rgb 0.99, 0.985, 0.97`)
     fading to `rgb 0.945, 0.94, 0.92`, rim `ink.opacity(0.35)` 2.5 pt.
   - **Hair/fringe:** three `ink` capsules, all width `6`: left `height 19`, rotation `-28°`,
     at `(91, 47)`; centre `height 23`, rotation `4°`, at `(100, 44)`; right `height 19`,
     rotation `30°`, at `(110, 47)`.
   - **Eye patches:** two `ink` ellipses `36 × 42` rotated `+15°` at `(73, 99)` and `-15°` at
     `(127, 99)`.
   - **Eyes:** at `(74, 99)` and `(126, 99)`: ellipse `21 × 25` with a vertical gradient
     `rgb 0.67, 0.52, 1.0 → rgb 0.42, 0.27, 0.86 → ink`, white `0.92` 1.5 pt rim, white catchlight
     `8 × 8` offset `(-4, -6)`, secondary white `0.9` `4 × 4` offset `(4, 6)`, and a
     `6 × 6` `black.opacity(0.75)` pupil offset `(0, 1)`.
   - **Blush:** two `pink.opacity(0.5)` ellipses `20 × 10` at `(52, 123)` and `(148, 123)`.
   - **Nose:** `ink` ellipse `10 × 7` at `(100, 116)`.
   - **Mouth:** `MascotSmile` shape, `ink` stroke 2.4 pt round caps/joins, frame `20 × 9` centred at
     `(100, 126)`; two quadratic curves form the small "w" smile.
   - **Microphone handle:** `ink` capsule `7.5 × 34`, rotated `34.8°`, at `(165, 129.5)`.
   - **Microphone head:** circle `22 × 22` at `(173, 118)`, gradient `white 0.90 → 0.52`
     top-leading to bottom-trailing, `white.opacity(0.55)` 1.5 pt stroke, plus a
     `7 × 7` `white.opacity(0.35)` highlight offset `(-4, -4)`.
   - **Paw:** circle `17 × 17` in `fur` at `(157, 141)`, rim `ink.opacity(0.3)` 1.8 pt, with a
     `7 × 1.5` `ink.opacity(0.22)` crease capsule rotated `55°`. Drawn after the mic handle so the
     handle passes into the paw; the visible handle segment between paw and mic head is about
     8.5 canvas units.
3. **Notes layer** (`notes`)
   - `music.note` 23 pt semibold `blue.opacity(0.85)` at `(174, 55)`, bobbing ±6/5 pt.
   - Mirrored `music.note` 17 pt semibold `blue.opacity(0.55)` rotated `-12°` at `(29, 78)`,
     bobbing the opposite way.
   - `sparkle` 12 pt bold `yellow.opacity(0.9)` at `(44, 38)`, fading between `0.45` and `1`.

#### Sizing, colour and motion

- The view lays out in a `200 × 200` frame, then scales by `size / 200` inside a `size × size`
  frame. `size` defaults to `180`; the main window starts at `96` and can be resized from `44`
  to `320`, the Help sidebar uses `96`, the Settings preview `72` and first-run setup `104`;
  icons pass `790`, `1080` or `760` (see below).
- `ink` is `rgb 0.16, 0.16, 0.21`; `fur` is `rgb 0.99, 0.985, 0.97`; `blue` is `rgb 0, 0.478, 1`
  (`#007AFF`). The halo, hoodie, sleeve, ear centres and note accents all use the fixed `blue`,
  so Foggy looks the same in every theme accent and matches the Midnight app icon.
- `MovableFoggyOverlay` floats Foggy over the main window. Drag the panda to move him; point at
  him to reveal the round corner resize handle, then drag it or pinch to resize. Position and size
  are stored as `foggyCenterX`,
  `foggyCenterY` and `foggySize` in `@AppStorage`, and are clamped so he stays inside the window.
  Right-click offers Small, Medium, Large, Reset position and size, and Hide Foggy. All in-app
  appearances read `showFoggy` (default `true`), so the Settings ▸ Appearance toggle and Hide
  Foggy remove him everywhere at once.
- With `animated: true` (the app default), `.onAppear` starts a 2.2 s `easeInOut` autoreversing
  repeat of the `floating` state, moving fog/character/notes slightly. With
  `animated: false` (icons) or `accessibilityReduceMotion`, Foggy stays still.
- Accessibility: one element labelled “Foggy the panda mascot”.

### 2. Icon compositions: `RenderFoggyIcons.swift`

Every concept is wrapped in `IconCanvas`:

- Transparent `1024 × 1024` canvas.
- Content is an `860 × 860` square clipped to a continuous rounded rectangle with corner radius
  `195`, with a top-leading-to-bottom-trailing border gradient `white 0.55 → 0.06` at 5 pt and a
  black `0.30` drop shadow (radius 20, y 14).
- `ImageRenderer(content:)` runs at `scale = 1` (1024 × 1024 pixels, sRGB), converting its
  `CGImage` through `NSBitmapImageRep` to PNG.

#### A — Midnight (adopted app icon)

- Background: linear gradient top-leading → bottom-trailing through
  `rgb(0.05, 0.07, 0.22)`, `rgb(0.08, 0.16, 0.45)`, `rgb(0.10, 0.33, 0.78)`.
- Halo: `800 × 800` radial gradient `rgb(0.45, 0.72, 1.0)` at `0.75` to clear (inner radius 10,
  outer 400), offset `y -20`.
- Rings: white `0.10` 10 pt circle `640 × 640` and white `0.07` 4 pt circle `730 × 730`, both
  offset `y -20`.
- Stars (`sparkle`, bold white): size 26 @ 0.85 `(-290, -260)`; 16 @ 0.65 `(285, -180)`;
  20 @ 0.75 `(300, 130)`; 14 @ 0.55 `(-305, 75)`.
- Notes: `music.note` 78 pt white `0.16` rotated `-12°` at `(-270, 160)`; `music.note` 60 pt
  white `0.14` rotated `14°` at `(265, -225)`.
- Mascot: `MascotView(size: 790, animated: false).offset(y: 10)`.

#### B — Sunrise

- Background: linear gradient `rgb(1.0, 0.77, 0.38)`, `rgb(1.0, 0.48, 0.46)`,
  `rgb(0.58, 0.30, 0.74)`.
- Halo: `820 × 820` radial white `0.55 → clear`, offset `y -60`.
- Ring: white `0.15`, 9 pt, `720 × 720`, offset `y -50`.
- Decorations: `music.note` 120 pt white `0.30` rotated `-15°` at `(-295, -250)`;
  `music.quarternote.3` 92 pt white `0.25` at `(285, 215)`; stars 28 @ 0.85 `(275, -210)` and
  16 @ 0.7 `(-300, 70)`.
- Mascot: `MascotView(size: 1080, animated: false).offset(x: -35, y: -60)` inside an `860 × 860`
  clipped frame, keeping the raised mic inside the edge.

#### C — Fog bank

- Background: linear gradient `rgb(0.03, 0.20, 0.27)`, `rgb(0.04, 0.40, 0.46)`,
  `rgb(0.13, 0.63, 0.66)`.
- Glow: `820 × 820` radial `rgb(0.55, 0.95, 0.95)` at `0.50 → clear`, offset `y -70`.
- Decorations: stars 22 @ 0.8 `(-285, -245)`, 16 @ 0.6 `(280, -180)`, 18 @ 0.65 `(305, 35)`;
  `music.note` 90 pt white `0.20` rotated `14°` at `(255, -260)`; mirrored `music.note` 70 pt
  white `0.18` at `(-275, -80)`.
- Mascot: `MascotView(size: 760, animated: false).offset(y: 18)`.
- Foreground cloud bank, drawn after Foggy and offset `y 300`: ellipse `760 × 230`
  `rgb(0.88, 0.97, 0.99)` at `(-40, 58)`; circles `310` `rgb(0.94, 0.99, 1.0)` at `(-210, -10)`,
  `270` `rgb(0.91, 0.98, 1.0)` at `(95, -4)`, `230` `rgb(0.85, 0.96, 0.98)` at `(275, 40)`;
  highlight ellipse `520 × 80` white `0.65` at `(-10, -45)`.

### 3. Output and reproducibility

`RenderFoggyIcons.main` reads the output directory from its first argument (default:
`./assets/icon-ideas`), creates it if needed, renders each view in order and overwrites:

- `foggy-icon-a-midnight.png`
- `foggy-icon-b-sunrise.png`
- `foggy-icon-c-fogbank.png`

Each file is a 1024 × 1024 RGBA PNG. All geometry, colours and offsets
are constants in `Mascot.swift` and `RenderFoggyIcons.swift`; there is no randomness, time, network
or user data in the pipeline. Antialiasing and SF Symbols glyph rasterisation can vary by a pixel
across macOS/Xcode versions, but layout and colours stay the same.

## How to regenerate

From anywhere in the repository:

```bash
bash assets/icon-ideas/render.sh
```

The script:

1. Resolves the repo root from its own location (no hard-coded paths).
2. Uses `DEVELOPER_DIR` if already set; otherwise prefers
   `/Applications/Xcode.app/Contents/Developer` when that Xcode exists so SwiftUI's macOS SDK is
   found even when `xcode-select` points at Command Line Tools.
3. Compiles `Mascot.swift` + `RenderFoggyIcons.swift` into a fresh `mktemp -d` directory with
   `swiftc -parse-as-library`.
4. Runs the renderer with the output directory and deletes the temporary build directory.

To write somewhere else (leaving the checked-in previews untouched):

```bash
bash assets/icon-ideas/render.sh /tmp/foggy-icons
```

To force a specific toolchain:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash assets/icon-ideas/render.sh
```

Verify the files:

```bash
sips -g pixelWidth -g pixelHeight assets/icon-ideas/foggy-icon-*.png
# expect pixelWidth: 1024, pixelHeight: 1024 for each
```

## Making changes

- **Change Foggy himself** (pose, face, arm, mic, hair, colours): edit `MascotView` in
  `app/YuEStudio/Sources/YuEStudio/Mascot.swift`, then run `bash assets/icon-ideas/render.sh`.
  Both the app's live mascot and all icon previews update from the same source.
- **Change an icon background or framing**: edit `MidnightIcon`, `SunriseIcon` or
  `FoggyCloudIcon` in `assets/icon-ideas/RenderFoggyIcons.swift`, then rerun the script.
- **Update the app icon after regenerating Midnight**:

  ```bash
  cp assets/icon-ideas/foggy-icon-a-midnight.png \
     app/YuEStudio/Sources/YuEStudio/Resources/AppIcon.icon/Assets/Image.png
  ```

  Then rebuild the app (`bash app/package.sh` for the packaged build, or build the Swift package /
  Xcode project as usual). `package.sh` compiles `AppIcon.icon` with `xcrun actool`. The bundle's
  `icon.json` sets a matching dark-navy fill (`rgb 0.05, 0.07, 0.22`) and turns off Icon Composer's
  extra glass/translucency layer, so the compiled icon keeps the Midnight artwork without a
  bright secondary frame.
- **Preview the mascot live**: the same `MascotView` appears floating over the main window,
  in the Help guide, in Settings ▸ Appearance and during first-run setup; build the app to see
  it in its fixed blue and the current light/dark appearance. Drag Foggy around the main window;
  point at him to reveal the corner resize handle and drag it, or pinch, to resize. Right-click
  for size presets, Reset position and size, or Hide Foggy.
