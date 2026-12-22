import Foundation

struct ForegroundMaintenanceGate {
    /// Backstops a missed remote-change signal.
    static let stalenessCeiling: TimeInterval = 30 * 60

    private var hasObservedRemoteChangeSinceLastPass = false
    private var lastCompletedPassAt: Date?

    mutating func recordRemoteChange() {
        hasObservedRemoteChangeSinceLastPass = true
    }

    mutating func recordCompletedPass(at date: Date = .now) {
        lastCompletedPassAt = date
        hasObservedRemoteChangeSinceLastPass = false
    }

    /// Launch setup's own load and repair count as the first pass, unless a
    /// remote change arrived while they ran: it can have missed them.
    mutating func recordInitialSetup(at date: Date = .now) {
        guard !hasObservedRemoteChangeSinceLastPass else {
            return
        }
        recordCompletedPass(at: date)
    }

    func shouldRunMaintenancePass(now: Date = .now) -> Bool {
        guard let lastCompletedPassAt else {
            return true
        }
        if hasObservedRemoteChangeSinceLastPass {
            return true
        }
        return now.timeIntervalSince(lastCompletedPassAt) >= Self.stalenessCeiling
    }
}
