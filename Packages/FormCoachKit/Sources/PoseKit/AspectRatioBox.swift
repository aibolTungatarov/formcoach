import Synchronization

/// A thread-safe aspect ratio that providers update from their pipeline and expose synchronously.
final class AspectRatioBox: Sendable {
    private let storage = Mutex<Double?>(nil)

    var value: Double? {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}
