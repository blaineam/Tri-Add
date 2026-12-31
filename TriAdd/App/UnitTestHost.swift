import Foundation

/// The app is also what the unit tests run inside. StoreKit must not be touched
/// before a test has opened its local store: on a simulator that has never run
/// the tests, an earlier request ties the whole process to Apple's sandbox, and
/// `Product.purchase()` then never returns.
enum UnitTestHost {
    #if DEBUG
    static let isActive = NSClassFromString("XCTestCase") != nil
    #else
    static let isActive = false
    #endif
}
