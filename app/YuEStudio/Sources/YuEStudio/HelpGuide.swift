import Foundation

/// One named setting or action in the guide.
struct HelpEntry: Identifiable {
    let name: String
    let text: String
    var id: String { name }
}

/// One page of the guide.
struct HelpTopic: Identifiable {
    let id: String
    let title: String
    let icon: String
    let intro: String
    let entries: [HelpEntry]
}

/// Plain-language explanations for every knob and setting in the app.
///
/// `SamplingTips` is shared with the sliders' tooltips so the guide and the tooltips
/// can never disagree.
enum HelpGuide {
    static let topics: [HelpTopic] = [
        HelpTopic(
            id: "writing",
            title: "Writing a song",
            icon: "pencil.and.outline",
            intro: "The left pane is where you tell the app what kind of song to make. The style and lyrics are the main things the model follows.",
            entries: [
                HelpEntry(name: "Title",
                          text: "Used for the run name and for the song list. Leave it empty and the app asks the Mac's on-device language model to choose a title from your lyrics."),
                HelpEntry(name: "Style",
                          text: "Describe the genre, mood, instruments, production and vocal character in plain words. Commas or separate lines both work. This is the main steering wheel for how the song sounds."),
                HelpEntry(name: "Lyrics",
                          text: "Type or paste lyrics with section markers such as [Verse], [Chorus] and [Bridge]. The model follows the sections and words. Short or empty lyrics give it less to work with."),
                HelpEntry(name: "Lyrics helper",
                          text: "The small line under the lyrics editor counts lines, sections, words and an approximate syllable total. It is writing feedback only; it does not change what the model receives."),
                HelpEntry(name: "Insert section",
                          text: "Append a section marker such as [Chorus] or [Bridge] to the end of the lyrics, so you can type that section underneath."),
                HelpEntry(name: "Write lyrics",
                          text: "Asks the Mac's on-device language model to draft lyrics from your style, title and optional 'about' note. It uses the same GPU as song generation, so it waits until the queue is empty."),
                HelpEntry(name: "What should the song be about?",
                          text: "A theme, story, feeling or place for the written lyrics. The style and title are used too. If you already have lyrics, they will be replaced."),
                HelpEntry(name: "Instrumental (no vocals)",
                          text: "Generates the song without singing. It adds no-vocal tags, keeps only the section markers from the lyrics and silences the vocal voice in the planned score. Planning is used even if set to off, and a supplied ABC score has its vocal voice silenced too."),
                HelpEntry(name: "Presets",
                          text: "Save and load the writing settings (style, lyrics, sampling, quality) and runtime choices under a name. Presets are stored locally in Application Support."),
                HelpEntry(name: "Prompt library",
                          text: "Save descriptions and lyrics you like as named prompts, then load one again or pick one at random. A prompt keeps the description, lyrics, planning choice and instrumental setting; model, decoder and sampling settings stay with Presets."),
                HelpEntry(name: "Save prompt…",
                          text: "Open a sheet to name and review the current description, lyrics, planning and instrumental setting before saving them as a reusable prompt. Saving under an existing name replaces that prompt."),
                HelpEntry(name: "Browse library…",
                          text: "Open the prompt library to search saved prompts by name, description or lyrics, load one into the form, or remove prompts you no longer need."),
                HelpEntry(name: "Random prompt",
                          text: "Load one of your saved prompts at random into the writing form. Useful for trying a different set of words with the same model, decoder or quality setting."),
                HelpEntry(name: "Remix prompts…",
                          text: "Mix the description from one source with the lyrics from another, including the writing form as it is now. Choose planning and instrumental options, preview the result, then apply it to the form. Applying does not save it; use Save prompt… if you want to keep the remix in the library."),
                HelpEntry(name: "Prompt name",
                          text: "A short name you will recognise in the prompt library. Saving with an existing name replaces that prompt."),
                HelpEntry(name: "Instrumental",
                          text: "Save the instrumental (no vocals) choice with the prompt and restore it when the prompt is loaded.")
            ]
        ),
        HelpTopic(
            id: "run",
            title: "Run & timing",
            icon: "slider.horizontal.3",
            intro: "These choices decide how long a song takes and how polished the result is. Draft versus full quality and 3B versus 4.6B make the biggest difference.",
            entries: [
                HelpEntry(name: "Songs per run",
                          text: "How many songs to generate in one run. Each song gets its own seed. The run finishes all of them in order; the action bar shows how many are waiting."),
                HelpEntry(name: "Planning · full",
                          text: "Plans a score with chords and melody before writing the song. Most structured and the default."),
                HelpEntry(name: "Planning · melody",
                          text: "Plans a melody-only score before writing the song. Lighter than full, useful when you bring your own melody."),
                HelpEntry(name: "Planning · off",
                          text: "Skips score planning and asks the model to generate the song directly from style and lyrics. Fastest, but less structured. Cannot be combined with a supplied ABC score."),
                HelpEntry(name: "Quality · Draft (GPU)",
                          text: "A quick 8-step preview on the GPU. The same song can be rendered at full quality later from its row."),
                HelpEntry(name: "Quality · Draft (GPU + Neural Engine)",
                          text: "8 steps, with songs the Neural Engine can compile handled there and the rest on the GPU. A new song length needs a few seconds to compile the first time, then it is cached."),
                HelpEntry(name: "Quality · Full (GPU)",
                          text: "The chosen ODE steps on the GPU only. Uses the least memory because the Neural Engine's weights are never loaded. The safest choice on a 16 GB Mac."),
                HelpEntry(name: "Quality · Full (GPU + Neural Engine)",
                          text: "The chosen ODE steps, with the GPU and Neural Engine working on queued songs together. Can be faster for several songs; long songs can take an hour or more. See the Neural Engine entry below."),
                HelpEntry(name: "Neural Engine",
                          text: "A separate low-power block in Apple Silicon for neural-network math. In this app it runs the synthesis solver that turns song tokens into the acoustic latent. The GPU can start a song and hand it to the Neural Engine mid-render when the engine is free. The engine needs a compiled program for each song length and shape: the first run at a new length compiles it, then the compiled program is cached. It is not extra memory, does not replace the GPU, and is not always faster for one song. Its advantage is overlapping work across queued songs. If artifacts appear only with GPU + Neural Engine, render the same song with Full (GPU) to rule the engine path out."),
                HelpEntry(name: "ODE steps",
                          text: "Solver steps for a full render. More steps take longer and can add detail; 32 is the default. 12–16 steps are nearly indistinguishable in a blind comparison and take about half the time."),
                HelpEntry(name: "Quick steps · 12",
                          text: "12 steps: nearly the same latent as 32 steps and roughly half the synthesis time. A good fast full-quality setting."),
                HelpEntry(name: "Quick steps · 16",
                          text: "16 steps: a middle ground between the 12-step fast setting and the 32-step default."),
                HelpEntry(name: "Quick steps · 32",
                          text: "32 steps: the model's default full-quality setting."),
                HelpEntry(name: "Draft steps",
                          text: "Solver steps for a draft preview. Fewer steps are faster and rougher; 8 is the default."),
                HelpEntry(name: "Use an iPhone's Neural Engine (YuE Remote app)",
                          text: "Lets a paired iPhone running the YuE Remote app help synthesize songs when one is available. The same song is made; the work is just shared with the phone."),
                HelpEntry(name: "Max length",
                          text: "Upper bound on song length in seconds. The model may finish earlier; it is not a target. Time grows with the actual length of the song."),
                HelpEntry(name: "Base seed",
                          text: "Starting number for the song. The same seed and settings give the same result, so keep a seed you like to explore small changes around it."),
                HelpEntry(name: "Random",
                          text: "When on, each run picks a fresh seed instead of using the base seed."),
                HelpEntry(name: "Override CFG scale",
                          text: "Use a custom guidance strength instead of the model default. Higher follows the style and lyrics more strictly, but can sound strained."),
                HelpEntry(name: "CFG scale",
                          text: "How strictly the song follows the prompt. Higher values follow style and lyrics more closely; lower values are looser. 1.0 is neutral.")
            ]
        ),
        HelpTopic(
            id: "sampling",
            title: "Advanced sampling",
            icon: "dial.medium",
            intro: "Sampling controls how the model chooses each token. The defaults are tuned for each stage; you rarely need to change them. The two groups are independent: ABC / planning shapes the score, and semantic / song tokens shapes the musical content.",
            entries: [
                HelpEntry(name: "Temperature", text: SamplingTips.temperature),
                HelpEntry(name: "Top-p", text: SamplingTips.topP),
                HelpEntry(name: "Top-k", text: SamplingTips.topK),
                HelpEntry(name: "Repetition penalty", text: SamplingTips.repetitionPenalty),
                HelpEntry(name: "Penalty window", text: SamplingTips.penaltyWindow),
                HelpEntry(name: "Min tokens", text: SamplingTips.minTokens),
                HelpEntry(name: "Max tokens", text: SamplingTips.maxTokens),
                HelpEntry(name: "Advanced sampling (ABC / planning)",
                          text: "These controls shape how the model writes the score. The defaults are selected for planning; changing them changes structure and melody."),
                HelpEntry(name: "Advanced sampling (semantic / song tokens)",
                          text: "These controls shape how the model writes the song tokens, which become the actual music. The defaults are selected for songs.")
            ]
        ),
        HelpTopic(
            id: "score",
            title: "Scores & melody",
            icon: "music.note.list",
            intro: "YuE2 can follow an ABC score (a text notation for melody, chords and structure). It uses scores for conditioning and covers; it does not repaint an audio waveform.",
            entries: [
                HelpEntry(name: "ABC score",
                          text: "Optional ABC music notation that fixes melody, chords or structure. Paste it, load a file, type it by hand, or create one from a recording or hum."),
                HelpEntry(name: "Load ABC…",
                          text: "Open an ABC score file from disk into the editor."),
                HelpEntry(name: "Save ABC…",
                          text: "Save the ABC score in the editor to a file."),
                HelpEntry(name: "Insert template",
                          text: "Insert a small empty ABC score template you can edit by hand."),
                HelpEntry(name: "Clear",
                          text: "Clear the ABC score and turn off 'opening' mode."),
                HelpEntry(name: "The score is · the whole song",
                          text: "Use this exact ABC score for the whole song."),
                HelpEntry(name: "The score is · an opening the planner continues",
                          text: "Treat this ABC as the opening melody and let the planner write the rest around it. Used for a hummed melody."),
                HelpEntry(name: "Transcribe recording…",
                          text: "Turn an audio recording into an ABC melody score using SheetSage2, which is installed the first time you use it. You can review and edit the notes before using them."),
                HelpEntry(name: "Hum a melody…",
                          text: "Record up to 30 seconds of humming or singing and transcribe it into a melody score. You can keep it as the whole song or let the planner continue from it."),
                HelpEntry(name: "Melody · Full melody / Vocal only",
                          text: "Full melody transcribes all instruments together. Vocal only focuses on the sung line."),
                HelpEntry(name: "Use melody",
                          text: "Put the edited melody into the form's ABC score and switch Planning to melody.")
            ]
        ),
        HelpTopic(
            id: "model",
            title: "Model & decoder",
            icon: "brain",
            intro: "The model writes the song; the decoder turns its saved musical sketch into the audio file you hear. Changing the decoder changes the finish, not the songwriting.",
            entries: [
                HelpEntry(name: "Model ID / path",
                          text: "A Hugging Face repository ID or a folder on disk for the YuE2 model. Applied when the worker starts or restarts."),
                HelpEntry(name: "Catalog · YuE2-3B",
                          text: "The smallest and fastest model. Fits a 16 GB Mac and is the best choice for trying ideas."),
                HelpEntry(name: "Catalog · YuE2-RS-FTW-4.6B v2",
                          text: "The latest 4.6B fine-tune. About the same speed as v1, with deeper arrangements; needs much more memory than 3B."),
                HelpEntry(name: "Catalog · YuE2-RS-FTW-4.6B v1",
                          text: "The first 4.6B fine-tune, kept for side-by-side comparisons."),
                HelpEntry(name: "Catalog · Local models/YuE2-3B",
                          text: "Use a model copy already inside the app's models folder instead of downloading one."),
                HelpEntry(name: "VAE ID / path (optional)",
                          text: "Optional decoder repository ID or local path. Leave it blank to use whichever decoder the model ships with."),
                HelpEntry(name: "Decoder · Default (model)",
                          text: "Use whichever decoder the selected model ships with."),
                HelpEntry(name: "Decoder · YuE2-Vae (listening)",
                          text: "The original decoder: warm, with slightly soft highs."),
                HelpEntry(name: "Decoder · YuE2-Vae-legacy (benchmark)",
                          text: "The older decoder, kept for side-by-side comparisons."),
                HelpEntry(name: "Decoder · YuE2-VAE-RS x3 (cleaner highs)",
                          text: "Restored decoder: cleaner highs and a stronger low end. It runs in float32, so decoding takes longer than the stock decoder."),
                HelpEntry(name: "Decoder · YuE2-VAE-RS 256 chain",
                          text: "The author's cleanest decoder: least frame hum and the cleanest highs. It uses two extra models (about 850 MB) and works only with PyTorch. In our CPU test it was about as fast as the stock decoder."),
                HelpEntry(name: "Device override",
                          text: "Forces the model to run on the Apple GPU (MPS), CPU or CUDA instead of choosing automatically. Leave it on Auto unless troubleshooting."),
                HelpEntry(name: "Restart to apply / Restart worker",
                          text: "Model, decoder and device settings are read when the worker starts. Restart the worker to apply changes; restarting stops the current queue."),
                HelpEntry(name: "Compare decoders…",
                          text: "From a finished song's menu: decode the song's saved musical sketch through each available decoder, match the takes to the same loudness, and let you listen side by side. Nothing is regenerated and the original is untouched."),
                HelpEntry(name: "Re-render with another model…",
                          text: "From a finished song's menu: generate the song again with the same style, lyrics, seed and settings using a different model. The new song is saved in a new folder beside the original; the original is kept.")
            ]
        ),
        HelpTopic(
            id: "runtime",
            title: "Add-ons & storage",
            icon: "gearshape.2",
            intro: "Extra engines and folder choices live in Settings (Cmd-,). Changes apply when the worker restarts; a song already running keeps the engine it started with.",
            entries: [
                HelpEntry(name: "Token decoding · Auto",
                          text: "Chooses MLX 8-bit on Macs with 24 GB or more memory and PyTorch on smaller ones."),
                HelpEntry(name: "Token decoding · MLX 8-bit",
                          text: "How the song tokens are generated. MLX stores the weights as 8-bit and is about 1.8x faster, but needs a temporary 2.3 GB copy of the token weights. On a 16 GB Mac it can swap; close other apps first."),
                HelpEntry(name: "Token decoding · PyTorch",
                          text: "Uses the least memory and is slower per step. The safe choice on a 16 GB Mac."),
                HelpEntry(name: "VAE tile",
                          text: "How many latent frames the decoder handles at once. Smaller tiles use less memory; larger tiles decode faster. 512 is the safe choice on a 16 GB Mac."),
                HelpEntry(name: "Unload model when idle",
                          text: "The worker drops the model weights after this much idle time. The next run reloads them; Never keeps them ready and uses more memory while idle."),
                HelpEntry(name: "Reset add-ons",
                          text: "Return token decoding and VAE tile to Auto and idle unload to 10 minutes."),
                HelpEntry(name: "Restart worker",
                          text: "Restarts the Python worker so model, decoder, device and add-on settings take effect. Stops the current queue."),
                HelpEntry(name: "Models folder",
                          text: "Where the model weights are stored, by default under Application Support. You can move them to an external drive. Takes effect after the app is relaunched."),
                HelpEntry(name: "Move existing models here",
                          text: "Move the downloaded models from the previous folder into the new one so they do not need to be downloaded again."),
                HelpEntry(name: "Songs folder",
                          text: "Where finished songs are saved, by default under Music. Existing songs stay where they are; new songs go to the chosen folder after the worker restarts."),
                HelpEntry(name: "LM Studio (MCP)",
                          text: "Lets LM Studio call YuE Studio's tools (generate, render, list, score, transcribe) through its MCP configuration. Copy the ready-made entry into LM Studio's config.")
            ]
        ),
        HelpTopic(
            id: "songs",
            title: "Songs list & playback",
            icon: "list.bullet",
            intro: "Finished and in-progress songs appear in the right pane. The transport bar and log panel sit underneath. The Workbench tab at the top of the window gives songs a larger dedicated editing view.",
            entries: [
                HelpEntry(name: "Play / Pause",
                          text: "Play a finished song in the app. Pressing the same song again pauses it."),
                HelpEntry(name: "Cancel",
                          text: "Stop this song and remove it from the queue."),
                HelpEntry(name: "Render full",
                          text: "Render a draft at full quality using the current ODE steps and decoder. The saved song tokens are reused, so the songwriting does not change."),
                HelpEntry(name: "Synthesize draft / Synthesize full",
                          text: "Finish a song whose tokens were saved but whose audio was never made (for example, after an interruption). Uses the saved tokens and the current quality and decoder settings."),
                HelpEntry(name: "Draft tag",
                          text: "This song was rendered with fewer steps as a quick preview. Use Render full to make a full-quality version."),
                HelpEntry(name: "Truncated tag",
                          text: "The song reached its maximum length before the model finished."),
                HelpEntry(name: "Trimmed tag",
                          text: "This song has a saved trim range. Playback and exports use only that part of the audio until you reset the trim."),
                HelpEntry(name: "More actions (⋯)",
                          text: "Reuse settings puts this song's style, lyrics, seed and score back in the form. Save to prompt library saves its description and lyrics as a reusable prompt. Show score opens its ABC score. Add to favorites marks it for the favorites filter. Compare decoders and Re-render with another model are explained under Model & decoder. Trim song chooses where playback and exports start and end. Export saves the audio or score to another folder. Reveal in Finder shows the audio file; Copy path copies its full path; Delete song moves the song's folder to the Trash. Every one of these actions is also available as a labelled button in the Workbench tab."),
                HelpEntry(name: "Workbench",
                          text: "The Workspace switcher at the top of the window has Studio and Workbench tabs. Studio is where you write and generate songs; Workbench is a dedicated song-editing view. Pick a song in the Workbench list to see its details and clearly labelled buttons for everything in the row's ⋯ menu: play, synthesize or render full, cancel, trim, reuse settings, save to the prompt library, show score, re-render with another model, compare decoders, favorites, projects, setlists, audio/score/lyrics/package exports, Reveal in Finder, Copy path and Move song to Trash. The transport bar stays at the bottom of the Workbench. The ⋯ menu remains in the song list for quick access."),
                HelpEntry(name: "Save to prompt library…",
                          text: "From a song's menu: save the description, lyrics, planning choice and instrumental setting that made this song as a named prompt you can reuse or tweak with another model or decoder."),
                HelpEntry(name: "Add to favorites / Remove from favorites",
                          text: "From a song's menu: mark a song with a star so it appears when the favorites filter is on. Favorites are stored locally and survive rescans and restarts."),
                HelpEntry(name: "Favorites filter",
                          text: "The star button beside Search songs shows only favorite songs. Click it again to show every song. Songs being generated still appear so you can watch their progress."),
                HelpEntry(name: "Trim song…",
                          text: "From a song's menu: opens the slicer trimmer in its own resizable window (enlarge it or take it full-screen for finer work). The full song is shown with a time ruler and waveform; drag the IN and OUT slice markers or use the Start and End sliders to choose where playback and exports start and end. A Trimmed result strip shows the kept section before you save. Press Preview or click anywhere inside the selected range to hear from that point up to the trim end; press Pause preview to pause. Then Save trim. Trimming is non-destructive: the original audio is never changed and a small trim.json is saved beside it. Reset to full song or remove the trim file to restore the whole song."),
                HelpEntry(name: "Export audio (FLAC)…",
                          text: "From a song's menu: save a lossless copy of the song's audio to a folder you choose, such as the Desktop or a memory card. If the song is trimmed, only the saved trim range is exported."),
                HelpEntry(name: "Export audio (WAV)…",
                          text: "From a song's menu: save the song's audio as a 16-bit WAV file, converted with macOS's built-in converter. WAV files are larger than FLAC. If the song is trimmed, only the saved trim range is exported."),
                HelpEntry(name: "Export score (ABC)…",
                          text: "From a song's menu: save the ABC score file so you can open, edit or share it in another music program."),
                HelpEntry(name: "Copy lyrics",
                          text: "From a song's menu: copy the saved lyrics to the clipboard so you can paste them into a note, email or lyrics editor."),
                HelpEntry(name: "Export lyrics (TXT)…",
                          text: "From a song's menu: save the saved lyrics as a plain text file."),
                HelpEntry(name: "Export song package…",
                          text: "From a song's menu: create a folder holding the audio, the saved lyrics when present, the ABC score when present and a small details file. If the song is trimmed, the package contains the trimmed audio and records the range in details.txt. An existing folder is never overwritten; a numbered name is used instead."),
                HelpEntry(name: "Setlists",
                          text: "Named, ordered lists of finished songs for listening. The setlists button in the songs toolbar plays a setlist or opens the manager; a finished song's ⋯ menu has a Setlists submenu to add or remove it. Setlists are labels stored locally and never copy, move or delete music."),
                HelpEntry(name: "Manage setlists…",
                          text: "Create, rename or delete setlists, move songs earlier or later, and remove songs from a setlist. Play setlist plays the finished songs in order and moves on to the next automatically. Songs that are missing or not finished are skipped, and deleting a setlist leaves every song in your library."),
                HelpEntry(name: "Delete song…",
                          text: "From a song's menu: move the song's whole folder to the Trash, including its audio, lyrics, score, saved tokens and sketch, and remove it from the list. You can restore it from the Trash in Finder. Cancel a song that is still generating before deleting it."),
                HelpEntry(name: "Search songs",
                          text: "Filter the list by title, run name or seed."),
                HelpEntry(name: "Action bar",
                          text: "Shows what is working now, how many songs are in the queue, roughly how long is left and the progress of the current stage. The pause button holds the queue; the queue button opens the render queue. Stop all cancels the current song and clears the queue. Generate adds a new run; if the worker is busy it waits its turn."),
                HelpEntry(name: "Transport bar",
                          text: "Back to start, back 10 seconds, play/pause, forward 10 seconds and a waveform scrubber for the loaded song: click or drag across the waveform to seek. Drag the slim handle above the waveform up or down to make it taller or shorter; the height is remembered. If the song is trimmed, the waveform shows just the trimmed range, playback and the scrubber stay inside it and stop at its end. Otherwise playback stops at the song's real audio length, which is the total shown on the right. While a setlist is playing, previous and next buttons appear and the next song starts automatically when one finishes. Follow lyrics opens the large lyric view for a loaded song with saved lyrics."),
                HelpEntry(name: "Render queue",
                          text: "Open it from the action bar's list button. It lists every queued and running song with its stage, progress and rough time left. Cancelling a row removes just that song. Songs that are waiting can be moved earlier or later with the arrows; the song already running keeps its place."),
                HelpEntry(name: "Pause queue / Resume queue",
                          text: "Pause queue holds the running song at the next safe boundary (the next token, solver step or decoder tile) and stops new stages from starting. Resume queue continues where it stopped. Paused songs keep whatever progress they already made."),
                HelpEntry(name: "Time left estimate",
                          text: "The 'about … left' figure comes from the median timings of finished songs this Mac has already rendered, combined with the current stage's progress. It is a rough one-song-at-a-time estimate; overlapping GPU and Neural Engine work can finish sooner, and the first run before any history uses general defaults."),
                HelpEntry(name: "Follow lyrics",
                          text: "With a finished song loaded in the transport bar, press Follow lyrics to see its saved lyrics in large lines. Timing is estimated by the playback clock and line length, not by analysing the audio, so glitches or chopped vocals cannot throw it off. Use the offset slider if the highlight leads or lags the singing, click any line to jump there, or pause near the start of a line and press Sync from here to anchor it. The offset is remembered for that song until you reset it."),
                HelpEntry(name: "Log panel",
                          text: "The worker's own messages. Copy all copies the log for troubleshooting; Clear only empties the panel.")
            ]
        ),
        HelpTopic(
            id: "speed",
            title: "Why is my song taking so long?",
            icon: "hourglass",
            intro: "A finished song is a multi-minute job on a laptop chip. If a song feels stuck, check these in order. Most of the time it is simply working through one of the slower settings below.",
            entries: [
                HelpEntry(name: "Draft vs Full",
                          text: "Draft uses 8 solver steps and is a quick preview. Full uses 32 steps by default, which is roughly three times the synthesis time (the part that turns the tokens into sound). Setting full quality to 12 or 16 steps cuts that back a lot."),
                HelpEntry(name: "3B vs 4.6B",
                          text: "In our measurements a 4-minute draft took about 5 minutes on 3B and about 7.5 minutes on 4.6B. 4.6B makes a richer arrangement, but 3B draft is much faster for trying ideas. Only the writing model changes; the decoder does not affect this."),
                HelpEntry(name: "Song length",
                          text: "Time grows with the length of the song. A 6-minute song takes far longer than a 3-minute one. Max length is an upper bound, not a target; lowering it can save time."),
                HelpEntry(name: "Songs per run",
                          text: "A run with 4 songs renders them one after another in the same batch. The action bar shows the working song and '4 songs' when others are waiting. It is not stuck, just working through the batch."),
                HelpEntry(name: "Queue stacking",
                          text: "Pressing Generate while a batch is running adds another full run, not another worker. Two 4-song runs are eight songs, and the second waits behind the first. The action bar shows how many songs are waiting. Stop all cancels the current song and clears the queue; finished songs stay in the list."),
                HelpEntry(name: "Render size and memory",
                          text: "The 4.6B model is roughly 9 GB of weights by itself, and the model folder is about 27 GB on disk across checkpoints and decoders. The worker is allowed a large unified-memory budget (about 24 GB in the current settings). On a 64 GB Mac this can fit without swap, but it is still a heavy load. On a 16 GB Mac choose Full (GPU), the 3B model and shorter songs; GPU + Neural Engine maps extra weights and can push the machine into memory pressure."),
                HelpEntry(name: "Planning",
                          text: "Planning (full or melody) is an extra step before the song tokens are written. Setting Planning to off skips it and is faster, at the cost of planned structure."),
                HelpEntry(name: "First use / downloads",
                          text: "The first time a model or decoder is chosen, the worker downloads its weights. A new song length can also need a short one-time Neural Engine compile. That delay happens before progress moves and does not repeat for the same model or length."),
                HelpEntry(name: "GPU + Neural Engine",
                          text: "For several songs, letting the Neural Engine help can finish the batch sooner. For one song it may not be faster, and a new length needs a one-time compile. Full (GPU) uses the least memory on a 16 GB Mac and is the first thing to try if GPU + Neural Engine produces artifacts."),
                HelpEntry(name: "Heat and power",
                          text: "Full quality on GPU + Neural Engine is a sustained maximum-load job. The GPU and Neural Engine share the chip's power and thermal budget, and a long song can keep them busy for 15–20 minutes. Fans ramp up and macOS may throttle. If the Mac gets hot or the fans are distracting, choose Full (GPU), lower ODE steps to 12–16, shorten Max length, and render one song at a time. The Neural Engine is efficient per operation, but using it together with the GPU still adds heat."),
                HelpEntry(name: "Decoder choice",
                          text: "The decoder is a small part of total time compared with model, length and full quality. Changing decoders will not make a slow song dramatically faster."),
                HelpEntry(name: "Audio artifacts",
                          text: "Artifacts can come from a draft's low step count, an over-long song, a decoder, or the GPU + Neural Engine path. Render the same seed and lyrics with Full (GPU) and with Full (GPU + Neural Engine) to compare. If GPU-only is clean, the Neural Engine path or the handoff is the likely cause. Also try a shorter Max length, 24–32 ODE steps, and one song at a time. Compare decoders… can isolate the decoder."),
                HelpEntry(name: "Where to look",
                          text: "The action bar at the bottom of the form shows the current stage and a progress bar; each row shows its own stage track. A row saying 'Tokens saved · not synthesized yet' is not running; press Synthesize to finish it later."),
                HelpEntry(name: "If it still feels stuck",
                          text: "Check that the worker is connected (green dot) and look at the Log panel for messages. Pressing Generate again adds another run to the queue rather than speeding up the current one. Stop all cancels the queue; Restart worker reloads settings and also stops the queue.")
            ]
        ),
        HelpTopic(
            id: "studio",
            title: "Themes, projects & extras",
            icon: "paintpalette",
            intro: "Ways to make the studio feel like yours and keep an eye on songs without changing how generation works.",
            entries: [
                HelpEntry(name: "Appearance themes",
                          text: "Open Settings (Cmd-,) and choose Appearance. Theme presets set an accent colour and a light, dark or system look. Themes are only visual; songs and renders are unchanged."),
                HelpEntry(name: "Accent colour",
                          text: "Pick a custom accent colour for buttons, sliders and highlights. It is remembered locally with your theme."),
                HelpEntry(name: "Appearance",
                          text: "Follow System matches the Mac's light/dark setting. Light or Dark keeps this studio in that appearance even when the Mac changes."),
                HelpEntry(name: "Project folders",
                          text: "Projects are lightweight labels for grouping songs in the list. They never move, copy or delete song folders on disk, and deleting a project leaves every song intact."),
                HelpEntry(name: "Move to project",
                          text: "From a song's ⋯ menu, choose Move to project to put it in a project folder or remove it from every project. Cancelling or deleting a song keeps project labels tidy."),
                HelpEntry(name: "Manage projects…",
                          text: "Create, rename or delete project folders. A song belongs to one project at a time; you can filter the list by project from the folder menu beside Songs."),
                HelpEntry(name: "Menu-bar player",
                          text: "The music-note icon in the macOS menu bar shows the current song and lets you play or pause, skip ten seconds or rewind while the app window is out of the way."),
                HelpEntry(name: "When the queue finishes",
                          text: "The Dock icon shows a badge with the number of active songs and bounces when the last song finishes. Packaged app builds also show a notification; switch this off in Settings ▸ Appearance."),
                HelpEntry(name: "Foggy the panda",
                          text: "Foggy is the studio's little chibi panda mascot. In the main window, drag him anywhere to move him. Point at him to reveal the corner resize handle, then drag it, or pinch to resize him. His position and size are remembered. Right-click him for Small, Medium and Large sizes, Reset position and size, or Hide Foggy. He also watches the first setup and sits at the bottom of this guide. He is decoration only, always wears his blue hoodie and follows appearance, and stops bobbing if Reduce Motion is on. To hide him everywhere, right-click and choose Hide Foggy, or switch off Show Foggy the panda in Settings ▸ Appearance.")
            ]
        )
    ]

    static func topic(id: String) -> HelpTopic? {
        topics.first { $0.id == id }
    }
}

enum SamplingTips {
    static let temperature = "How strongly the model favors its most likely next token. Lower = more predictable; higher = more variation and risk. 1.0 is the neutral starting point."
    static let topP = "Keeps the smallest set of likely tokens whose combined probability reaches this threshold. Lower = narrower, safer choices; higher = broader choices. For example, 0.9 keeps roughly the most likely 90% of probability mass."
    static let topK = "Limits choices to the k most likely tokens. Lower = fewer possible continuations; higher = more variety. Unlike top-p, it uses a fixed count."
    static let repetitionPenalty = "Reduces the chance of reusing tokens that have already appeared. 1.0 usually means no penalty; higher values discourage repeats more strongly. Too much can work against repeated choruses or motifs."
    static let penaltyWindow = "How many recent tokens are checked for repetition. Smaller = only very recent repeats are penalized; larger = a longer stretch of generated material is considered."
    static let minTokens = "Minimum number of tokens to generate before the model is allowed to stop. Higher can prevent premature endings, but may force the song to continue. It is not a direct duration control."
    static let maxTokens = "Hard upper limit on generated tokens. Higher allows longer output, but does not guarantee it; the model may stop earlier. Too low can cut a generation off."
}
