import Foundation
import SQLite3

/// Where the workout store lives: in the App Group container, so that widgets can read it, or in
/// the app's private folder when the build has no App Group entitlement.
public struct StoreLocation: Sendable {
    public static let appGroup = "group.dev.aibol.formcoach"

    /// The store of app versions without widgets, at SwiftData's default location.
    let privateURL: URL
    /// `nil` without the App Group entitlement.
    let groupContainer: URL?

    init(privateURL: URL, groupContainer: URL?) {
        self.privateURL = privateURL
        self.groupContainer = groupContainer
    }

    public static var current: StoreLocation {
        StoreLocation(
            privateURL: .applicationSupportDirectory.appending(path: "default.store"),
            groupContainer: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        )
    }

    private var sharedDirectory: URL? {
        groupContainer?.appending(path: "Library/Application Support/Workouts", directoryHint: .isDirectory)
    }

    /// `nil` without the App Group entitlement.
    var sharedURL: URL? { sharedDirectory?.appending(path: "workouts.store") }

    /// The store that exists now, if any. Changes nothing, so it is safe in widgets and intents.
    var existingURL: URL? {
        [sharedURL, privateURL].compactMap(\.self).first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The store the app should open. Copies an existing private store to the shared container
    /// first; the original is kept. If copying fails, the private store stays in use and the
    /// next launch tries again.
    ///
    /// Call it only from the app, before any container is open.
    func prepareForApp() -> URL {
        let files = FileManager.default
        try? files.createDirectory(at: privateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let sharedDirectory, let sharedURL else { return privateURL }
        if files.fileExists(atPath: sharedURL.path) { return sharedURL }
        do {
            if files.fileExists(atPath: privateURL.path) {
                try copyPrivateStore(to: sharedDirectory)
            } else {
                try files.createDirectory(at: sharedDirectory, withIntermediateDirectories: true)
            }
            return sharedURL
        } catch {
            return privateURL
        }
    }

    /// The store appears at its final place in one step, complete and checked, or not at all.
    private func copyPrivateStore(to directory: URL) throws {
        let files = FileManager.default
        let parent = directory.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let draft = parent.appending(path: "Workouts-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: draft, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: draft) }

        let copy = draft.appending(path: "workouts.store")
        // Recent changes may exist only in the write-ahead log.
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(filePath: privateURL.path + suffix)
            guard files.fileExists(atPath: source.path) else { continue }
            try files.copyItem(at: source, to: URL(filePath: copy.path + suffix))
        }
        try Self.checkReadable(copy)

        // An empty folder can be left by a launch that was interrupted before the store was created.
        if files.fileExists(atPath: directory.path), try files.contentsOfDirectory(atPath: directory.path).isEmpty {
            try files.removeItem(at: directory)
        }
        try files.moveItem(at: draft, to: directory)
    }

    /// Merges the write-ahead log into the file and checks the result. Plain SQLite, because a
    /// SwiftData container closes its files at an unknown later time, and these are about to move.
    private static func checkReadable(_ url: URL) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        var result: String?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              sqlite3_exec(database, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil) == SQLITE_OK
        else { throw CocoaError(.fileReadCorruptFile) }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        if sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &statement, nil) == SQLITE_OK,
           sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) {
            result = String(cString: text)
        }
        guard result == "ok" else { throw CocoaError(.fileReadCorruptFile) }
    }
}
