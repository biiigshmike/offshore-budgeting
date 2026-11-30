import Foundation

enum WorkspaceProgressPreferences {
    static func hiddenKey(workspaceID: UUID) -> String {
        "general_hideWorkspaceProgress_\(workspaceID.uuidString)"
    }

    static func savedChoice(for workspace: Workspace, defaults: UserDefaults = .standard) -> Bool? {
        workspace.hideWorkspaceProgress ?? localChoice(for: workspace, defaults: defaults)
    }

    static func isHidden(for workspace: Workspace, defaults: UserDefaults = .standard) -> Bool {
        savedChoice(for: workspace, defaults: defaults) == true
    }

    static func canChangeVisibility(for workspace: Workspace, defaults: UserDefaults = .standard) -> Bool {
        isHidden(for: workspace, defaults: defaults) || WorkspaceProgressService.canHideProgress(in: workspace)
    }

    static func restoreChoice(
        for workspace: Workspace,
        defaults: UserDefaults = .standard,
        save: () throws -> Void
    ) rethrows {
        let fallback = localChoice(for: workspace, defaults: defaults)
        if let savedChoice = workspace.hideWorkspaceProgress {
            // The workspace wins when a restored or synced value is available.
            if fallback != savedChoice {
                defaults.set(savedChoice, forKey: hiddenKey(workspaceID: workspace.id))
            }
        } else if let fallback {
            try saveChoice(fallback, for: workspace, defaults: defaults, save: save)
        }
    }

    static func saveChoice(
        _ isHidden: Bool,
        for workspace: Workspace,
        defaults: UserDefaults = .standard,
        save: () throws -> Void
    ) rethrows {
        let previousChoice = workspace.hideWorkspaceProgress
        workspace.hideWorkspaceProgress = isHidden
        do {
            try save()
        } catch {
            workspace.hideWorkspaceProgress = previousChoice
            throw error
        }
        defaults.set(isHidden, forKey: hiddenKey(workspaceID: workspace.id))
    }

    private static func localChoice(for workspace: Workspace, defaults: UserDefaults) -> Bool? {
        defaults.object(forKey: hiddenKey(workspaceID: workspace.id)) as? Bool
    }
}
