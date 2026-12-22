import Foundation

nonisolated struct LocalLibraryCacheStoreError: LocalizedError, Sendable {
    let operation: String
    let message: String
    /// The primary SQLite result code, when SQLite reported the failure.
    var resultCode: Int32?

    var errorDescription: String? {
        "Local library cache \(operation) failed: \(message)"
    }
}
