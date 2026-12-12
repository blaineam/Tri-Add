import Foundation

enum PackCopy {
    /// The optional-support note every paywall carries (owner rule). The English
    /// text is `SuiteCopy.supportNote` word for word, translated in the catalog.
    static var supportNote: String {
        String(localized: "Paid features are completely optional. This is one of more than 24 apps maintained by one person in his spare time, and they don't earn enough to live on. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way.")
    }
}
