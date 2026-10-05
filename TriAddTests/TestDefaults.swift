import XCTest

extension XCTestCase {
    /// A throwaway, isolated `UserDefaults` domain that is wiped after the test,
    /// so persistence tests never read or clobber the host app's real data.
    func makeIsolatedDefaults(file: StaticString = #filePath, line: UInt = #line) -> UserDefaults {
        let name = "triadd.tests.\(UUID().uuidString)"
        guard let d = UserDefaults(suiteName: name) else {
            XCTFail("could not create suite \(name)", file: file, line: line)
            return .standard
        }
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        }
        return d
    }
}
