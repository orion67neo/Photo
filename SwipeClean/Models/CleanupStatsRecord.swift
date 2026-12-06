import Foundation
import SwiftData

/// Persists each completed batch deletion event to compute lifetime storage savings.
@Model
final class CleanupSessionRecord {
    var sessionID: UUID
    var deletedAt: Date
    var deletedCount: Int
    var freedBytes: Int64
    var categoryTitle: String

    init(
        sessionID: UUID = UUID(),
        deletedAt: Date = Date(),
        deletedCount: Int,
        freedBytes: Int64,
        categoryTitle: String = "Dọn dẹp thư viện"
    ) {
        self.sessionID = sessionID
        self.deletedAt = deletedAt
        self.deletedCount = deletedCount
        self.freedBytes = freedBytes
        self.categoryTitle = categoryTitle
    }
}
