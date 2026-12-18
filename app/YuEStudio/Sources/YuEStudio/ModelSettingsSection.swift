import SwiftUI

/// Model, decoder and device choices, shared by the writing form and Settings.
///
/// Kept in one view so the catalog, help text and the "restart to apply" check cannot
/// drift between the two places. Values are read by the worker from UserDefaults when it
/// launches, hence the restart affordance.
struct ModelSettingsSection: View {
    @ObservedObject var backend: Backend
    var title = "Model"
    var showsSettingsLink = false
    var showsRestart = true

    @AppStorage("modelID") private var modelID = "m-a-p/YuE2-3B"
    @AppStorage("vaeID") private var vaeID = ""
    @AppStorage("workerDevice") private var workerDevice = "auto"

    var body: some View {
        Section(title) {
            TextField("Model ID / path", text: $modelID)
                .textFieldStyle(.roundedBorder)
                .help("Hugging Face repo ID or local path for the YuE2 model. Applied when the worker starts or restarts.")
            HStack {
                Text("Catalog").font(.caption).foregroundStyle(.secondary)
                    .help("Presets for known YuE2 models. Choosing one fills in the Model ID field below.")
                Menu("Choose…") {
                    Button("YuE2-3B (generation)") { modelID = "m-a-p/YuE2-3B" }
                        .help("The default 3B model: fastest, and the one that fits a 16 GB Mac.")
                    Button("YuE2-RS-FTW-4.6B v2 (latest)") { modelID = "goldhub/YuE2-RS-FTW-4.6B_v2" }
                        .help("The current 4.6B fine-tune: deeper than 3B, chosen by ear. Needs much more memory and time.")
                    Button("YuE2-RS-FTW-4.6B v1 (comparison)") { modelID = "goldhub/YuE2-RS-FTW-4.6B" }
                        .help("The first 4.6B fine-tune, kept for side-by-side comparisons.")
                    Button("Local models/YuE2-3B") { modelID = Paths.models.appendingPathComponent("YuE2-3B").path }
                        .help("Use a copy inside the app's models folder instead of downloading one.")
                }
                .help("Pick a known YuE2 checkpoint or point at a local model folder.")
                Spacer()
            }
            TextField("VAE ID / path (optional)", text: $vaeID)
                .textFieldStyle(.roundedBorder)
                .help("Optional VAE repo ID or local path. Leave blank to use the model default.")
            HStack {
                Text("Decoder").font(.caption).foregroundStyle(.secondary)
                    .help("The decoder turns the song's saved musical sketch into audio. It changes the finish, not the songwriting.")
                Menu("Choose…") {
                    Button("Default (model)") { vaeID = "" }
                        .help("Use whichever decoder the selected model ships with.")
                    Button("YuE2-Vae (listening)") { vaeID = "m-a-p/YuE2-Vae" }
                        .help("The original decoder: warm, with slightly soft highs.")
                    Button("YuE2-Vae-legacy (benchmark)") { vaeID = "m-a-p/YuE2-Vae-legacy" }
                        .help("The older decoder, kept for side-by-side comparisons.")
                    Button("YuE2-VAE-RS x3 (cleaner highs, 60-frame tiles)") {
                        vaeID = "goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors"
                    }
                    .help("Restored decoder: cleaner highs and stronger low end. Float32, so decoding takes longer than the stock decoder.")
                    Button("YuE2-VAE-RS 256 chain (cleanest, U1 + D256)") {
                        vaeID = "goldhub/YuE2-VAE-RS-x3/VAE-RS"
                    }
                    .help("The author's cleanest decoder: least frame hum and the cleanest highs. Uses about 850 MB of extra weights and works only with PyTorch.")
                }
                .help("Choose the listening decoder, the benchmark decoder, the grown VAE-RS x3 decoder, the 256 chain, or a local VAE.")
                Spacer()
            }
            Picker("Device override", selection: $workerDevice) {
                Text("Auto").tag("auto")
                Text("MPS (Apple GPU)").tag("mps")
                Text("CPU").tag("cpu")
                Text("CUDA").tag("cuda")
            }
            .help("Forces the model to run on the Apple GPU (MPS), CPU or CUDA instead of choosing automatically. Leave on Auto unless troubleshooting.")

            if showsRestart && restartRequired {
                HStack(spacing: 8) {
                    Label("Restart to apply", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption).fontWeight(.medium)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.orange)
                    Button("Restart worker") { backend.restart() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(backend.busy)
                        .help("Restarts the worker so the changed model, decoder or device takes effect. Stops the current queue.")
                    Spacer()
                }
            }
            Text("Changes apply when the worker restarts; a song already running keeps the model it started with.")
                .font(.caption).foregroundStyle(.secondary)
                .help("Model, decoder and device choices are read when the worker starts. Restarting stops the current queue; a song already running is not changed mid-song.")

            if showsSettingsLink {
                SettingsLink {
                    Text("Add-on engines, worker and storage…").font(.caption)
                }
                .buttonStyle(.link)
                .help("Opens Settings for MLX/PyTorch token decoding, VAE tiles, idle unload, the worker and folders.")
            }
        }
    }

    /// True when the chosen model, decoder or device differs from what the running worker reported.
    private var restartRequired: Bool {
        guard let r = backend.runtime else { return false }
        if modelID != r.model { return true }
        if vaeID != r.vae { return true }
        if (workerDevice.isEmpty ? "auto" : workerDevice) != (r.device.isEmpty ? "auto" : r.device) { return true }
        return false
    }
}
