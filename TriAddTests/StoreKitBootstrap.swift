import Foundation
import StoreKitTest

/// The test bundle's principal class, made as the bundle loads: the local
/// TriAdd.storekit store is open before any test (or screen a test renders)
/// asks StoreKit for anything.
@objc(TriAddStoreKitBootstrap)
final class TriAddStoreKitBootstrap: NSObject {
    private var session: SKTestSession?

    override init() {
        super.init()
        let config = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TriAdd.storekit")
        session = try? SKTestSession(contentsOf: config)
        session?.disableDialogs = true
    }
}
