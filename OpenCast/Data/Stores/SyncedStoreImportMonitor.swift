import CoreData
import Foundation
import Synchronization

/// Counts the CloudKit imports the synced store's mirror has finished. Unlike the store's
/// remote-change notification, this never fires for the app's own saves or their exports.
/// Counted on the posting thread, so an import is visible before the main actor next runs.
nonisolated final class SyncedStoreImportMonitor: NSObject, Sendable {
    private let finishedImports = Mutex(0)

    var finishedImportCount: Int {
        finishedImports.withLock { $0 }
    }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mirrorEventChanged(_:)),
            name: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil
        )
    }

    /// Internal so tests can stand in for the notification.
    func importFinished() {
        finishedImports.withLock { $0 += 1 }
    }

    /// A failed import counts too: it may have saved some records first.
    @objc private func mirrorEventChanged(_ notification: Notification) {
        guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
            as? NSPersistentCloudKitContainer.Event,
            event.type == .import,
            event.endDate != nil
        else {
            return
        }
        importFinished()
    }
}
