import Foundation
import SwiftData

@Model
final class WorkspaceImportRecord {
    enum Details: Codable {
        case workspaceFile(WorkspaceArchivePayloadCounts)
        case transactions(HistoryImportSource, HistoryImportReceipt)
    }

    var importedAt: Date = Date.now
    private var detailsData: Data? = nil

    @Relationship(inverse: \Workspace.importRecords)
    var workspace: Workspace? = nil

    var details: Details? {
        guard let detailsData else { return nil }
        return try? JSONDecoder().decode(Details.self, from: detailsData)
    }

    init(details: Details, workspace: Workspace) throws {
        self.detailsData = try JSONEncoder().encode(details)
        self.workspace = workspace
    }
}
