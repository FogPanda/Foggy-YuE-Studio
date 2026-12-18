import Foundation

/// Where things live. Packaged app: payload in the bundle, runtime under Application Support.
/// Development (swift run from the repo): the repo's .venv and tools/ are used directly.
struct Paths {
    static let support: URL = {
        if let o = ProcessInfo.processInfo.environment["YUE_STUDIO_SUPPORT"] { return URL(fileURLWithPath: o) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("YuE Studio")
    }()
    static let payload: URL? = {
        guard let r = Bundle.main.resourceURL?.appendingPathComponent("payload"),
              FileManager.default.fileExists(atPath: r.appendingPathComponent("uv").path) else { return nil }
        return r
    }()
    static var packaged: Bool { payload != nil }
    static let repoRoot: URL = { var u = URL(fileURLWithPath: #filePath); for _ in 0..<5 { u.deleteLastPathComponent() }; return u }()
    static var python: URL { packaged ? support.appendingPathComponent("env/bin/python") : repoRoot.appendingPathComponent(".venv/bin/python") }
    static var worker: URL {
        if let o = ProcessInfo.processInfo.environment["YUE_STUDIO_WORKER"] { return URL(fileURLWithPath: o) }   // tests
        return packaged ? support.appendingPathComponent("src/tools/yue2_worker.py") : repoRoot.appendingPathComponent("tools/yue2_worker.py")
    }
    static var src: URL { support.appendingPathComponent("src") }
    /// Model weights (an HF_HOME): the environment override, then the folder the user chose (an external
    /// SSD, say; a path string in UserDefaults), then the default under Application Support.
    static let modelsFolderKey = "modelsFolder"
    static var defaultModels: URL { support.appendingPathComponent("models") }
    static var chosenModels: URL? {
        guard let path = UserDefaults.standard.string(forKey: modelsFolderKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }
    static var models: URL {
        if let o = ProcessInfo.processInfo.environment["YUE_STUDIO_HF_HOME"] { return URL(fileURLWithPath: o) }
        return chosenModels ?? defaultModels
    }
    /// Whether a folder holds downloaded weights (a Hub cache).
    static func holdsModels(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent("hub").path) }
    static var aneCache: URL { support.appendingPathComponent("ane-cache") }
    /// Where finished songs live (issue #12: an external drive, say). The worker reads
    /// YUE2_OUTPUT_DIR at launch, so changing it takes effect when the worker restarts.
    static let songsFolderKey = "songsFolder"
    /// Optional engine/memory add-ons. `tokenEngine` is "", "mlx" or "torch"; `vaeTileFrames`
    /// is 0 (auto), 512 or 1024; `idleUnloadMinutes` is 0 (never) or a positive minute count.
    static let tokenEngineKey = "tokenEngine"
    static let vaeTileKey = "vaeTileFrames"
    static let idleUnloadKey = "idleUnloadMinutes"
    static var defaultOutput: URL {
        packaged ? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("YuE Studio")
                 : repoRoot.appendingPathComponent("outputs/app")
    }
    static var chosenSongs: URL? {
        guard let path = UserDefaults.standard.string(forKey: songsFolderKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }
    static var output: URL {
        if let o = ProcessInfo.processInfo.environment["YUE2_OUTPUT_DIR"] { return URL(fileURLWithPath: o) }
        return chosenSongs ?? defaultOutput
    }
    static var installedMarker: URL { support.appendingPathComponent("installed.json") }
    static var bundledVersion: String { (try? String(contentsOf: payload!.appendingPathComponent("version.txt"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "dev" }
    // SheetSage2 transcription lives in a second environment (its pins conflict with YuE's).
    static var sheetsageEnv: URL { support.appendingPathComponent("sheetsage-env") }
    static var sheetsagePython: URL { packaged ? sheetsageEnv.appendingPathComponent("bin/python") : repoRoot.appendingPathComponent(".venv-sheetsage2/bin/python") }
    static var sheetsageMarker: URL { support.appendingPathComponent("sheetsage-installed.json") }
    static var workerEnvironment: [String: String] { workerEnvironment() }

    /// The environment handed to the worker. `defaults` is injectable so tests can check the
    /// mapping without touching the real user domain.
    static func workerEnvironment(defaults d: UserDefaults = .standard,
                                  base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        env["PYTHONUNBUFFERED"] = "1"; env["TQDM_DISABLE"] = "1"
        env["YUE2_OUTPUT_DIR"] = output.path; env["YUE2_ANE_CACHE"] = aneCache.path
        env["YUE2_SHEETSAGE_PYTHON"] = sheetsagePython.path   // worker cwd differs between modes
        if packaged || chosenModels != nil { env["HF_HOME"] = models.path; env["HF_HUB_DISABLE_TELEMETRY"] = "1" }
        let modelID = d.string(forKey: "modelID")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let vaeID = d.string(forKey: "vaeID")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let device = d.string(forKey: "workerDevice")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !modelID.isEmpty { env["YUE2_MODEL_ID"] = modelID }
        if !vaeID.isEmpty { env["YUE2_VAE_ID"] = vaeID }
        if !device.isEmpty { env["YUE2_DEVICE"] = device }
        // Optional add-ons. The worker falls back to its own defaults when these are absent.
        let tokenEngine = d.string(forKey: tokenEngineKey) ?? ""
        if tokenEngine == "mlx" || tokenEngine == "torch" { env["YUE2_AR_ENGINE"] = tokenEngine }
        let vaeTile = d.integer(forKey: vaeTileKey)
        if vaeTile > 0 { env["YUE2_VAE_CORE_FRAMES"] = String(vaeTile) }
        if d.object(forKey: idleUnloadKey) != nil {
            env["YUE2_IDLE_UNLOAD_S"] = String(max(0, d.integer(forKey: idleUnloadKey)) * 60)
        }
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        return env
    }
}
