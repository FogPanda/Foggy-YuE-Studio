# Foggy YuE Studio — feature to-do list

A working list of ideas for this personal fork, after non-destructive song trimming.
Nothing here changes model or decoder defaults; new features should stay local, keep the
original song folders intact, and use temporary files in tests.

## Recently finished

- [x] **Non-destructive song trimming** — waveform editor, start/end handles, audition
  preview, `trim.json` sidecar, trim-aware playback/setlists, trimmed FLAC/WAV/package
  export, reset to full song, help topic and tests.
- [x] **Movable, resizable Foggy** — drag the mascot around the main window, reveal the
  corner handle on hover (or pinch) to resize, remember his position and size, and reset
  him from his right-click menu.
- [x] **Workbench tab** — a dedicated song-editing view with a searchable song list, song
  details, play/synthesize/render controls and labelled buttons for every action in the
  row's ⋯ menu. The ⋯ menu stays in the song list.
- [x] **Resizable waveform seek bar** — drag the handle above the transport waveform up or
  down to change its height (remembered between launches), with hover cursor, tooltip,
  VoiceOver adjustable control and tests.
- [x] **Accurate playback and stopping** — playback uses `AVAudioPlayer` so seeks land at the
  requested time, the transport total is the audio file's real length, and playback stops at
  the real end (or trim end) instead of running past the displayed clock.
- [x] **Slicer trimmer window** — the trimmer opens in its own resizable window with a DAW-style
  full-song slicer (time ruler, grid, dimmed outside selection, draggable IN/OUT markers and
  playhead), a zoomed trimmed-result strip shown before saving, click-anywhere-in-selection
  preview, and Start/End sliders and tests.

## Next up (playback and trimming)

- [ ] **Fade in / fade out handles.** Add optional fades to `trim.json`, draw them on the
  waveform, honour them in trim preview, playback and trimmed exports. Useful for hiding
  abrupt starts and model tails without changing the original audio.
- [ ] **A–B loop and practice playback.** Set loop points inside the trim range to listen
  to a chorus or check a transition repeatedly; optional playback speed (for example
  0.75×/1×/1.25×) with pitch preserved.
- [ ] **Finer trim controls.** Zoom the waveform, keyboard-nudge the start/end handles
  (for example 10 ms / 100 ms steps), type exact times, and snap to detected silence or
  quiet valleys. Keep sliders and handles accessible to VoiceOver.
- [ ] **Suggest trimmed edges.** One button that proposes where leading/trailing silence
  ends, with the handles moved for review. Never saved until the user presses Save trim.
- [ ] **Setlist runtime and transitions.** Show a setlist's planned duration using each
  song's trim and trim length. Optional crossfade or fixed gap between setlist songs,
  both in playback and in an exported setlist mixdown.
- [ ] **Setlist sharing and playback extras.** Export a setlist as M3U or CUE with trims
  and metadata, print/share a plain-text running order, and optionally shuffle or repeat.

## Export and listening

- [ ] **M4A export choices.** Save a compressed AAC version or Apple Lossless (ALAC) for
  phones, cars and sharing, using macOS's built-in audio tools. Keep FLAC as the lossless
  archive choice.
- [ ] **Tags and cover art in exports.** When possible, write title, style/comment, lyrics
  and a generated or chosen cover image into formats that support metadata, while keeping
  the package's `details.txt` as the portable fallback.
- [ ] **Export loudness tools.** Show integrated loudness and true peak before export,
  optionally normalise on export, and warn about clipping or long silent edges. The
  original audio stays untouched; settings are remembered per export preset.
- [ ] **Batch export and package.** Select several songs and export FLAC/WAV/package to
  one folder with clear progress, per-song errors and no overwriting of existing files.

## Library and workflow

- [ ] **Batch actions for multiple songs.** Multi-select rows to mark favourites, assign a
  project, add to a setlist, render drafts to full quality, synthesize waiting songs,
  export or move to the Trash with one confirmation. Never batch-delete without showing
  the exact list first.
- [ ] **Richer search and filters.** Search style, lyrics, saved title, model and run
  metadata in addition to title/run/seed, plus filters for draft/full, truncated, trimmed
  and date. Keep the existing search field and favourites/project filters.
- [ ] **Notes, tags and display titles.** Optional per-song notes, free-form tags and a
  display title stored in a metadata sidecar rather than rewriting the request or audio.
  Tags can feed search and smart filters without moving files.
- [ ] **Backup and restore fork metadata.** Export and merge favourites, projects,
  setlists, prompts, theme, lyric offsets, trim sidecars and notes as one portable JSON
  archive. Import previews what will change and never touches audio.
- [ ] **Storage overview.** Show disk used by songs, takes and caches, flag missing audio
  files and offer Reveal in Finder or confirmed Trash for selected entries. Keep model
  weights management under Settings.
- [ ] **Duplicate and variation finder.** Find songs sharing a seed/request, show drafts
  and re-renders beside each other, and let the user mark a preferred take without
  deleting the others.

## Lyrics and songwriting

- [ ] **Timed lyrics editor.** Tap or press a key at the start of each line while the song
  plays to save per-line timings, with nudge controls. Follow lyrics uses those timings
  when present and keeps the existing length-based estimate as the fallback; timings
  respect the song's trim.
- [ ] **LRC export.** Save timed lyrics as `.lrc` when line timings exist, or as plain
  text otherwise, alongside the existing lyrics export.
- [ ] **Prompt library upgrades.** Search and tag saved prompts, edit in place, import/export
  the library, and show which finished songs used a prompt.
- [ ] **Seed and variation browser.** Queue a small set of seeds for the same style and
  lyrics, then listen to the versions side by side and keep favourites. Still respects
  the current queue and model settings.

## Reliability and polish

- [ ] **Clearer failure recovery.** One-click retry for failed synthesis/decode stages
  where saved tokens exist, copyable error details, and a short "what to try" hint for
  common failures such as missing weights or low memory.
- [ ] **Diagnostics bundle.** A button in Help/Settings that gathers recent app and worker
  logs, version, model/decoder selections and disk check results into a text file the
  user can inspect before sharing. Never include song lyrics or audio automatically.
- [ ] **Keyboard shortcuts and command menu.** Add shortcuts for skip/previous/next
  setlist song, favourite, search, showing the trim editor and starting/pausing the
  queue, and list them in Help.
- [ ] **Menu-bar extras.** Show trim-aware remaining time for the current song and expose
  pause/resume of the render queue without bringing the main window forward.
- [ ] **Optional Foggy reactions.** A rare blink or wave that respects Reduce Motion and
  Hide Foggy, and only if it stays subtle; artwork remains SwiftUI-drawn with no bitmap
  mascot or external image service.

## Larger idea to evaluate later

- [ ] **Import finished audio.** Let the user bring in an existing WAV/FLAC recording into
  a separate "Imported" section for playback, trimming, setlists and export, without
  pretending it was generated by YuE. This needs its own storage model and clear
  separation from generated song folders.
