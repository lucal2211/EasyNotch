import UIKit

/// EasyNotch Home: a small Mac Catalyst add-on without a window. Apple only offers the HomeKit
/// framework to iPhone, iPad and Catalyst apps, so this helper reads your Home and passes it to
/// EasyNotch over a local connection (127.0.0.1, protected by a random token).
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    private var bridge: HomeBridge?
    private var server: BridgeServer?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let bridge = HomeBridge()
        let server = BridgeServer(bridge: bridge)
        bridge.onChange = { [weak server] in server?.broadcastSnapshot() }
        bridge.onEvent = { [weak server] event in server?.broadcast(event) }
        server.start()
        self.bridge = bridge
        self.server = server
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        server?.stop()
    }
}
