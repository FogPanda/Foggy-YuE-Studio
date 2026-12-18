import SwiftUI
import AppKit

/// Model, device, add-on engines and worker controls.
///
/// These live in Settings (Cmd-,) rather than in the writing form so the left pane
/// stays about the song instead of the runtime. Values are read by the worker from
/// UserDefaults when it launches, hence the single Restart button.
struct RuntimeSettingsView: View {
    @ObservedObject var backend: Backend

    @AppStorage("modelID") private var modelID = "m-a-p/YuE2-3B"
    @AppStorage("vaeID") private var vaeID = ""
    @AppStorage("workerDevice") private var workerDevice = "auto"
    @AppStorage(Paths.tokenEngineKey) private var tokenEngine = ""
    @AppStorage(Paths.vaeTileKey) private var vaeTileFrames = 0
    @AppStorage(Paths.idleUnloadKey) private var idleUnloadMinutes = 10

    var body: some View {
        Form {
            ModelSettingsSection(backend: backend, showsRestart: false)

            Section("Add-ons (optional engines)") {
                Picker("Token decoding", selection: $tokenEngine) {
                    Text("Auto").tag("")
                    Text("MLX 8-bit (faster)").tag("mlx")
                    Text("PyTorch (lowest memory)").tag("torch")
                }
                .help("How the song tokens are generated. MLX stores the weights as 8-bit and is about 1.8x faster; PyTorch uses the least memory.")
                Text(tokenEngineCaption).font(.caption).foregroundStyle(.secondary)
                    .help(tokenEngineCaption)

                Picker("VAE tile", selection: $vaeTileFrames) {
                    Text("Auto").tag(0)
                    Text("512 frames (lower peak)").tag(512)
                    Text("1024 frames (fewer tiles)").tag(1024)
                }
                .help("How many latent frames the decoder handles at once. Smaller tiles use less memory; larger tiles decode faster.")
                Text("Smaller tiles lower the decode peak; 512 is the safe choice on a 16 GB Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Smaller tiles use less memory while decoding; larger tiles decode faster but need more memory.")

                Picker("Unload model when idle", selection: $idleUnloadMinutes) {
                    Text("10 minutes").tag(10)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("Never").tag(0)
                }
                .help("The worker drops the model weights after this much idle time. The next run reloads in about a second; Never keeps them ready.")

                if let summary = workerSummary {
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                        .help("What the running worker actually chose, so Auto is never a mystery.")
                }
                HStack(spacing: 8) {
                    if restartRequired {
                        Label("Restart required", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption).fontWeight(.medium)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.orange)
                        Button("Restart now") { backend.restart() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .help("Restarts the worker so the changed model, decoder, device or add-on settings take effect.")
                    }
                    Spacer()
                    Button("Reset add-ons") {
                        tokenEngine = ""
                        vaeTileFrames = 0
                        idleUnloadMinutes = 10
                    }
                    .buttonStyle(.bordered)
                    .help("Return the optional engines to Auto and idle unload to 10 minutes.")
                }
                Text("Changes apply when the worker restarts; a song already running keeps the engine it started with.")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Token decoding, VAE tile and idle unload are read when the worker starts. Restarting stops the current queue.")
            }

            Section("Worker") {
                HStack(spacing: 10) {
                    Button("Restart worker") { backend.restart() }
                        .buttonStyle(.borderedProminent)
                        .help("Restarts the Python worker so model, decoder, device and add-on settings take effect. Stops the current queue.")
                    Text(backend.connected ? "Connected" : "Not connected")
                        .font(.callout)
                        .foregroundStyle(backend.connected ? Color.secondary : Color.red)
                        .help("Whether the app is talking to the Python worker that runs the models.")
                    if restartRequired {
                        Text("Restart required")
                            .font(.caption).fontWeight(.medium)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.orange)
                    }
                    Spacer()
                }
                Text("Model, decoder and device changes apply on the next worker start. Restarting stops the current queue.")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Settings are read when the worker launches. A song already running keeps the model and engine it started with.")

                HStack(spacing: 10) {
                    Button("Open models folder") { NSWorkspace.shared.open(Paths.models) }
                        .buttonStyle(.bordered)
                        .help("Show the folder that holds the model weights in Finder.")
                    Button("Open output folder") { NSWorkspace.shared.open(Paths.output) }
                        .buttonStyle(.bordered)
                        .help("Show the folder where finished songs are saved in Finder.")
                    Spacer()
                }
            }

            Section("LM Studio (MCP)") {
                HStack(spacing: 10) {
                    Button("Copy MCP config") {
                        let mcp = Paths.worker.deletingLastPathComponent().appendingPathComponent("yue_studio_mcp.py")
                        let snippet = """
                        {
                          "mcpServers": {
                            "yue-studio": {
                              "command": "\(Paths.python.path)",
                              "args": ["\(mcp.path)"],
                              "env": { "YUE2_OUTPUT_DIR": "\(Paths.output.path)" }
                            }
                          }
                        }
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippet, forType: .string)
                    }
                    .buttonStyle(.bordered)
                    .help("Copies a ready-to-paste ~/.lmstudio/mcp.json entry so LM Studio can call YuE Studio tools (generate, render, list, score, transcribe).")
                    Button("Open LM Studio config") {
                        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".lmstudio/mcp.json")
                        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
                        else { NSWorkspace.shared.open(url.deletingLastPathComponent()) }
                    }
                    .buttonStyle(.bordered)
                    .help("Open the LM Studio MCP configuration file, or its folder if the file does not exist yet.")
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 580, minHeight: 540)
    }

    /// True when the live settings differ from what the running worker reported at launch.
    private var restartRequired: Bool {
        guard let r = backend.runtime else { return false }
        if modelID != r.model { return true }
        if vaeID != r.vae { return true }
        if (workerDevice.isEmpty ? "auto" : workerDevice) != (r.device.isEmpty ? "auto" : r.device) { return true }
        if !tokenEngine.isEmpty && tokenEngine != r.engine { return true }
        if vaeTileFrames > 0 && vaeTileFrames != r.vaeTileFrames { return true }
        if idleUnloadMinutes * 60 != r.idleUnloadSeconds { return true }
        return false
    }

    /// What the worker resolved for this launch, so "Auto" is never a mystery.
    private var workerSummary: String? {
        guard let r = backend.runtime else { return nil }
        let engine = r.engine == "mlx" ? "MLX 8-bit" : "PyTorch"
        let idle = r.idleUnloadSeconds == 0 ? "keeps the model loaded"
            : "unloads after \(Int(r.idleUnloadSeconds / 60)) min"
        return "Running: \(engine) · \(r.vaeTileFrames)-frame VAE tiles · \(idle)"
            + (r.concurrent ? " · resources overlap" : " · resources take turns")
    }

    private var tokenEngineCaption: String {
        switch tokenEngine {
        case "mlx":
            return "8-bit MLX: about 1.8x faster, with a temporary 2.3 GB copy of the token weights. On a 16 GB Mac it can swap; close other apps first."
        case "torch":
            return "PyTorch: the lowest memory, slower per step. Auto uses MLX on 24 GB+ Macs and PyTorch below."
        default:
            return "Auto uses MLX 8-bit on 24 GB+ Macs and PyTorch on smaller ones."
        }
    }
}
