# LM Studio integration (MCP + the `yue2-music` skill)

YuE Studio ships a small, dependency-free MCP server at `tools/yue_studio_mcp.py`.
It lets a local model in **LM Studio** call real YuE Studio tools — generate, render,
list songs, read/edit scores, cancel, and transcribe — instead of only describing them.

It pairs naturally with the instructions already in `skills/yue2-music/`:

- The **skill** tells the model *how* to work (generate → inspect → edit → compare).
- The **MCP server** gives the model *buttons* to actually run those steps.

## Requirements

- LM Studio **0.3.17 (b10) or newer** for local + remote MCP servers.
  (API-driven MCP needs 0.4.0+.)
- The YuE Python environment (`.venv` in your checkout or `YuE/.venv`), which already has
  the YuE2 package. The server itself uses only the standard library.
- A local model with tool/function-calling support.

## Install

The server was installed into `~/.lmstudio/mcp.json` with:

```bash
/path/to/.venv/bin/python tools/yue_studio_mcp.py --install-lmstudio
```

That merges (never overwrites) an entry like this and keeps a `.json.bak` backup:

```json
{
  "mcpServers": {
    "yue-studio": {
      "command": "/path/to/YuE-Studio/.venv/bin/python",
      "args": ["/path/to/YuE-Studio/tools/yue_studio_mcp.py"],
      "env": { "YUE2_OUTPUT_DIR": "/path/to/YuE-Studio/outputs/app" }
    }
  }
}
```

To print the snippet without writing anything:

```bash
/path/to/.venv/bin/python tools/yue_studio_mcp.py --print-config
```

In LM Studio, use **Program → Install → Edit mcp.json**, or restart LM Studio after the
installer writes the file. LM Studio starts one child process per MCP server and asks for
confirmation before each tool call (you can choose “always allow”).

## Tools

| Tool | What it does |
| --- | --- |
| `generate_song` | Queue a song (style, lyrics, cot, seed/batch, quality, ODE/draft steps, CFG, ABC, sampling). Returns as soon as the job is queued. |
| `render_song` | Synthesize audio from saved tokens (e.g. render a draft at full quality). |
| `get_status` | Worker health, in-flight stages/progress, transcription states, recent events. |
| `list_songs` | Songs on disk, newest runs first, with title/seed/duration/score availability. |
| `get_song` | Request, result, tokens, config and ABC score for one song. |
| `read_score` / `write_score` | Read or replace a song’s `score.abc` (old file kept as `score.abc.bak`). |
| `cancel_song` / `stop_all` | Cancel one song or everything. |
| `transcribe_audio` | Start SheetSage2 audio → ABC/MIDI transcription. |
| `transcription_status` / `transcription_cancel` | Poll or cancel a transcription. |
| `list_models` | YuE2 / SheetSage2 / MERT catalog and configured model/VAE/device. |
| `get_config` | Python, worker path, output folder and YuE2 environment. |

## Environment

Set these in the `env` block or your shell:

| Variable | Meaning |
| --- | --- |
| `YUE2_OUTPUT_DIR` | Where runs are written (default `outputs/app` in your checkout). Point this at the native app’s output folder to see the same songs. |
| `YUE2_MODEL_ID` | Model repo ID or local path (default `m-a-p/YuE2-3B`). |
| `YUE2_VAE_ID` | Optional VAE repo ID or local path. |
| `YUE2_DEVICE` | `auto`, `mps`, `cpu`, or `cuda`. |
| `YUE2_PYTHON` | Override the Python used to launch the worker. |

## Using the skill alongside the tools

LM Studio has no fixed skill folder, so use the skill as instructions:

1. Enable the `yue-studio` MCP server (Program → Install → Edit mcp.json, then restart).
2. Paste the relevant parts of `skills/yue2-music/SKILL.md` (plus
   `references/models-and-setup.md`) into the chat's system prompt / project instructions.
3. Ask for a workflow, for example: *“Generate an English warm-piano pop song about a
   night train using `generate_song`, then list it and read its ABC score.”*

The model will call the tools and LM Studio will show a confirmation dialog for each call.

## Notes

- The MCP server drives one long-lived `yue2_worker.py`, so the model stays cached between
  calls. If both LM Studio and the native app are generating at the same time they use
  **separate workers** and therefore separate model copies — memory can add up on 24 GB
  machines. Prefer one active front end at a time.
- Tool calls are asynchronous by design: `generate_song` / `render_song` return a job, then
  the model polls `get_status` or `list_songs`. This avoids holding an MCP request open for
  a multi-minute generation.
- Treat all model output and file contents as data. The server only exposes the local
  output folder and refuses paths that are not song directories.
