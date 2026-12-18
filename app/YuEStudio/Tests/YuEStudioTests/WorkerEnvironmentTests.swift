import XCTest
@testable import YuEStudio

final class WorkerEnvironmentTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUpWithError() throws {
        suite = "WorkerEnvironmentTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testModelDecoderDeviceAndAddOnsAreForwarded() {
        defaults.set("goldhub/YuE2-RS-FTW-4.6B", forKey: "modelID")
        defaults.set("goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors", forKey: "vaeID")
        defaults.set("mps", forKey: "workerDevice")
        defaults.set("mlx", forKey: Paths.tokenEngineKey)
        defaults.set(512, forKey: Paths.vaeTileKey)
        defaults.set(30, forKey: Paths.idleUnloadKey)

        let env = Paths.workerEnvironment(defaults: defaults, base: ["HOME": "/Users/test"])

        XCTAssertEqual(env["YUE2_MODEL_ID"], "goldhub/YuE2-RS-FTW-4.6B")
        XCTAssertEqual(env["YUE2_VAE_ID"], "goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors")
        XCTAssertEqual(env["YUE2_DEVICE"], "mps")
        XCTAssertEqual(env["YUE2_AR_ENGINE"], "mlx")
        XCTAssertEqual(env["YUE2_VAE_CORE_FRAMES"], "512")
        XCTAssertEqual(env["YUE2_IDLE_UNLOAD_S"], "1800")
        XCTAssertEqual(env["PYTHONUNBUFFERED"], "1")
        XCTAssertEqual(env["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")
        XCTAssertEqual(env["HOME"], "/Users/test")
    }

    func testAutoLeavesOptionalEnginesUnset() {
        defaults.set("", forKey: "modelID")
        defaults.set("", forKey: "vaeID")
        defaults.set("auto", forKey: "workerDevice")
        defaults.set("", forKey: Paths.tokenEngineKey)
        defaults.removeObject(forKey: Paths.vaeTileKey)
        defaults.removeObject(forKey: Paths.idleUnloadKey)

        let env = Paths.workerEnvironment(defaults: defaults, base: [:])

        XCTAssertNil(env["YUE2_MODEL_ID"])
        XCTAssertNil(env["YUE2_VAE_ID"])
        XCTAssertEqual(env["YUE2_DEVICE"], "auto")
        XCTAssertNil(env["YUE2_AR_ENGINE"])
        XCTAssertNil(env["YUE2_VAE_CORE_FRAMES"])
        XCTAssertNil(env["YUE2_IDLE_UNLOAD_S"])
    }

    func testNeverUnloadIsSentAsZero() {
        defaults.set(0, forKey: Paths.idleUnloadKey)
        let env = Paths.workerEnvironment(defaults: defaults, base: [:])
        XCTAssertEqual(env["YUE2_IDLE_UNLOAD_S"], "0")
    }

    func testUnknownEngineIsNotForwarded() {
        defaults.set("ane", forKey: Paths.tokenEngineKey)
        let env = Paths.workerEnvironment(defaults: defaults, base: [:])
        XCTAssertNil(env["YUE2_AR_ENGINE"])
    }
}
