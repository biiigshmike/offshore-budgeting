import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct WorkspaceTransferServiceTests {
    private func makeContext() throws -> ModelContext {
        let schema = OffshoreBudgetingApp.modelSchema

        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        return ModelContext(container)
    }

    private func fetchAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    @Test(arguments: [true, false])
    func savingsReviewSettingsAndCloseAudit_roundTrip(requiresReview: Bool) throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let account = try #require(try fetchAll(SavingsAccount.self, in: context).first)
        let entry = try #require(try fetchAll(SavingsLedgerEntry.self, in: context).first)
        account.requiresPeriodReview = requiresReview
        let reviewChoiceDate = date(2026, 7, 3)
        account.requiresPeriodReviewChangedAt = reviewChoiceDate
        account.automaticPostingStartsAt = date(2026, 7, 1)
        entry.reviewedAt = date(2026, 7, 2)
        entry.reviewedCalculatedAmount = 125
        entry.reviewedInputFingerprint = "review-inputs-v1"
        entry.correctedCloseAmount = 0
        entry.correctionExplanation = "Confirmed the actual balance was zero."
        try context.save()

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: [.savings],
            modelContext: context
        )
        var decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        #expect(decoded.savingsAccounts.first?.requiresPeriodReview == requiresReview)
        #expect(decoded.savingsAccounts.first?.requiresPeriodReviewChangedAt == reviewChoiceDate)
        #expect(decoded.savingsLedgerEntries.first?.reviewedInputFingerprint == "review-inputs-v1")
        var orphanedEntry = try #require(decoded.savingsLedgerEntries.first)
        orphanedEntry.id = UUID()
        orphanedEntry.accountID = UUID()
        decoded.savingsLedgerEntries.append(orphanedEntry)
        let preview = try WorkspaceImportService().preview(for: decoded)
        #expect(preview.counts.savingsLedgerEntries == archive.savingsLedgerEntries.count + 1)
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        #expect(source.workspace.importRecords?.isEmpty ?? true)
        let receipt = try #require(imported.importRecords?.first)
        guard case .workspaceFile(let counts)? = receipt.details else {
            Issue.record("Expected a saved workspace file import receipt")
            return
        }
        #expect(counts == WorkspaceArchivePayloadCounts(archive: archive))
        let importedAccount = try #require(try fetchAll(SavingsAccount.self, in: context)
            .first { $0.workspace?.id == imported.id })
        let importedEntry = try #require(try fetchAll(SavingsLedgerEntry.self, in: context)
            .first { $0.workspace?.id == imported.id })
        #expect(importedAccount.requiresPeriodReview == requiresReview)
        #expect(importedAccount.requiresPeriodReviewChangedAt == reviewChoiceDate)
        #expect(importedAccount.automaticPostingStartsAt == date(2026, 7, 1))
        #expect(importedEntry.reviewedAt == date(2026, 7, 2))
        #expect(importedEntry.reviewedCalculatedAmount == 125)
        #expect(importedEntry.reviewedInputFingerprint == "review-inputs-v1")
        #expect(importedEntry.correctedCloseAmount == 0)
        #expect(importedEntry.correctionExplanation == "Confirmed the actual balance was zero.")
    }

    @Test func legacySavingsArchive_defaultsToReviewWithoutRewritingHistory() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: [.savings],
            modelContext: context
        )
        let data = try WorkspaceArchiveCoding.encode(archive)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var accounts = try #require(json["savingsAccounts"] as? [[String: Any]])
        for index in accounts.indices {
            accounts[index].removeValue(forKey: "requiresPeriodReview")
            accounts[index].removeValue(forKey: "requiresPeriodReviewChangedAt")
            accounts[index].removeValue(forKey: "automaticPostingStartsAt")
        }
        json["savingsAccounts"] = accounts
        var entries = try #require(json["savingsLedgerEntries"] as? [[String: Any]])
        for index in entries.indices {
            for key in ["reviewedAt", "reviewedCalculatedAmount", "reviewedInputFingerprint",
                        "correctedCloseAmount", "correctionExplanation"] {
                entries[index].removeValue(forKey: key)
            }
        }
        json["savingsLedgerEntries"] = entries
        let decoded = try WorkspaceArchiveCoding.decode(JSONSerialization.data(withJSONObject: json))
        #expect(decoded.savingsAccounts.first?.requiresPeriodReview == true)
        #expect(decoded.savingsAccounts.first?.requiresPeriodReviewChangedAt == nil)
        #expect(decoded.savingsAccounts.first?.automaticPostingStartsAt == nil)
        #expect(decoded.savingsLedgerEntries.first?.reviewedAt == nil)
        #expect(decoded.savingsLedgerEntries.first?.correctedCloseAmount == nil)
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        let importedAccount = try #require(try fetchAll(SavingsAccount.self, in: context)
            .first { $0.workspace?.id == imported.id })
        let importedEntry = try #require(try fetchAll(SavingsLedgerEntry.self, in: context)
            .first { $0.workspace?.id == imported.id })
        #expect(importedAccount.requiresPeriodReview)
        #expect(importedAccount.requiresPeriodReviewChangedAt == nil)
        #expect(importedAccount.automaticPostingStartsAt == nil)
        #expect(importedEntry.amount == -12)
        #expect(importedEntry.reviewedAt == nil)
        #expect(importedEntry.correctedCloseAmount == nil)
    }

    @Test func fullArchiveRoundTrip_createsCopiedWorkspaceWithRemappedRelationships() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let sourceWorkspace = source.workspace
        source.plannedExpense.recordedImportPayee = "Apartment LLC"
        let legacyExpenseKey = "monarch:v1:expense-test-id"
        let legacyIncomeKey = "monarch:v1:income-test-id"
        source.variableExpense.importSourceKey = legacyExpenseKey
        let plan = try #require(sourceWorkspace.incomes?.first)
        let receipt = Income(source: "Bank deposit", amount: 1_930, date: date(2026, 6, 14),
                             isPlanned: false, workspace: sourceWorkspace, sourcePlannedIncomeID: plan.id)
        receipt.importSourceKey = legacyIncomeKey
        context.insert(receipt)

        let archive = try WorkspaceExportService().exportArchive(
            for: sourceWorkspace,
            sections: Set(WorkspaceTransferSection.allCases),
            modelContext: context,
            now: date(2026, 6, 3)
        )

        #expect(archive.workspace.name == "Personal")
        #expect(archive.cards.map(\.name) == ["Visa"])
        #expect(archive.categories.map(\.name) == ["Groceries"])
        #expect(archive.budgets.count == 1)
        #expect(archive.budgetCardLinks.count == 1)
        #expect(archive.budgetPresetLinks.count == 1)
        #expect(archive.budgetCategoryLimits.count == 1)
        #expect(archive.plannedExpenses.count == 1)
        #expect(archive.variableExpenses.count == 1)
        #expect(archive.allocationAccounts.count == 1)
        #expect(archive.expenseAllocations.count == 1)
        #expect(archive.allocationSettlements.count == 1)
        #expect(archive.savingsAccounts.count == 1)
        #expect(archive.savingsLedgerEntries.count == 1)
        #expect(archive.importMerchantRules.count == 1)
        #expect(archive.assistantAliasRules.isEmpty)
        #expect(!archive.selectedSections.contains(.marinaAliases))
        #expect(archive.incomeSeries.count == 1)
        #expect(archive.incomes.count == 2)

        let data = try WorkspaceArchiveCoding.encode(archive)
        let decoded = try WorkspaceArchiveCoding.decode(data)
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )

        #expect(imported.id != sourceWorkspace.id)
        #expect(imported.name == "Personal (Imported)")

        let importedCards = try fetchAll(Card.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedCard = try #require(importedCards.first)
        #expect(importedCard.id != source.card.id)
        #expect(importedCard.name == "Visa")

        let importedCategories = try fetchAll(Offshore.Category.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedCategory = try #require(importedCategories.first)
        #expect(importedCategory.id != source.category.id)
        #expect(importedCategory.isArchived == false)

        let importedBudgets = try fetchAll(Budget.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedBudget = try #require(importedBudgets.first)
        #expect(importedBudget.id != source.budget.id)

        let importedPresets = try fetchAll(Preset.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedPreset = try #require(importedPresets.first)
        #expect(importedPreset.id != source.preset.id)
        #expect(importedPreset.defaultCard?.id == importedCard.id)
        #expect(importedPreset.defaultCategory?.id == importedCategory.id)

        let importedCardLinks = try fetchAll(BudgetCardLink.self, in: context).filter { $0.budget?.workspace?.id == imported.id }
        #expect(importedCardLinks.count == 1)
        #expect(importedCardLinks.first?.budget?.id == importedBudget.id)
        #expect(importedCardLinks.first?.card?.id == importedCard.id)

        let importedPresetLinks = try fetchAll(BudgetPresetLink.self, in: context).filter { $0.budget?.workspace?.id == imported.id }
        #expect(importedPresetLinks.count == 1)
        #expect(importedPresetLinks.first?.preset?.id == importedPreset.id)

        let importedLimits = try fetchAll(BudgetCategoryLimit.self, in: context).filter { $0.budget?.workspace?.id == imported.id }
        #expect(importedLimits.count == 1)
        #expect(importedLimits.first?.category?.id == importedCategory.id)

        let importedPlannedExpenses = try fetchAll(PlannedExpense.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedPlanned = try #require(importedPlannedExpenses.first)
        #expect(importedPlanned.id != source.plannedExpense.id)
        #expect(importedPlanned.card?.id == importedCard.id)
        #expect(importedPlanned.category?.id == importedCategory.id)
        #expect(importedPlanned.sourcePresetID == importedPreset.id)
        #expect(importedPlanned.sourceBudgetID == importedBudget.id)
        #expect(importedPlanned.recordedImportPayee == "Apartment LLC")

        let importedVariableExpenses = try fetchAll(VariableExpense.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedVariable = try #require(importedVariableExpenses.first)
        #expect(importedVariable.id != source.variableExpense.id)
        #expect(importedVariable.card?.id == importedCard.id)
        #expect(importedVariable.category?.id == importedCategory.id)
        #expect(importedVariable.importSourceKey == legacyExpenseKey)

        let importedAccounts = try fetchAll(AllocationAccount.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedAccount = try #require(importedAccounts.first)
        let importedAllocations = try fetchAll(ExpenseAllocation.self, in: context).filter { $0.workspace?.id == imported.id }
        #expect(importedAllocations.count == 1)
        #expect(importedAllocations.first?.account?.id == importedAccount.id)
        #expect(importedAllocations.first?.expense?.id == importedVariable.id)

        let importedSettlements = try fetchAll(AllocationSettlement.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedSettlement = try #require(importedSettlements.first)
        #expect(importedSettlement.account?.id == importedAccount.id)
        #expect(importedSettlement.plannedExpense?.id == importedPlanned.id)

        let importedSavingsAccounts = try fetchAll(SavingsAccount.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedSavingsAccount = try #require(importedSavingsAccounts.first)
        let importedSavingsEntries = try fetchAll(SavingsLedgerEntry.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedSavingsEntry = try #require(importedSavingsEntries.first)
        #expect(importedSavingsEntry.account?.id == importedSavingsAccount.id)
        #expect(importedSavingsEntry.variableExpense?.id == importedVariable.id)
        #expect(importedSavingsEntry.linkedAllocationSettlementID == importedSettlement.id)
        #expect(importedSavingsAccount.total == -12)

        let importedRules = try fetchAll(ImportMerchantRule.self, in: context).filter { $0.workspace?.id == imported.id }
        #expect(importedRules.first?.preferredCategory?.id == importedCategory.id)

        let importedAliases = try fetchAll(AssistantAliasRule.self, in: context).filter { $0.workspace?.id == imported.id }
        #expect(importedAliases.isEmpty)

        let importedIncomeSeries = try fetchAll(IncomeSeries.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedSeries = try #require(importedIncomeSeries.first)
        let importedIncomes = try fetchAll(Income.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedPlan = try #require(importedIncomes.first { $0.isPlanned })
        let importedReceipt = try #require(importedIncomes.first { !$0.isPlanned })
        #expect(importedPlan.series?.id == importedSeries.id)
        #expect(importedPlan.card?.id == importedCard.id)
        #expect(importedPlan.id != plan.id)
        #expect(importedReceipt.sourcePlannedIncomeID == importedPlan.id)
        #expect(importedReceipt.importSourceKey == legacyIncomeKey)
    }

    @Test func savingsSetAsideFlagSurvivesArchiveRoundTrip() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let account = try #require(source.workspace.savingsAccounts?.first)
        let entry = SavingsLedgerEntry(
            date: date(2026, 6, 8), amount: -50, note: "Emergency fund",
            kindRaw: SavingsLedgerEntryKind.manualAdjustment.rawValue, setAsideAsSavings: true,
            workspace: source.workspace, account: account
        )
        context.insert(entry)
        try context.save()

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace, sections: Set(WorkspaceTransferSection.allCases), modelContext: context
        )
        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        let imported = try WorkspaceImportService().importArchive(
            decoded, existingWorkspaces: [source.workspace], modelContext: context
        )
        let entries = try fetchAll(SavingsLedgerEntry.self, in: context).filter { $0.workspace?.id == imported.id }
        let setAside = try #require(entries.first { $0.note == "Emergency fund" })
        #expect(setAside.setAsideAsSavings == true)
        #expect(setAside.isSetAsideAsSavings)
        #expect(setAside.amount == -50)
        #expect(entries.first { $0.note == "Coffee offset" }?.setAsideAsSavings == nil)
    }

    @Test(arguments: [true, false, nil] as [Bool?])
    func partialArchiveRoundTrip_preservesOptionalWorkspaceProgressChoice(choice: Bool?) throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        source.workspace.hideWorkspaceProgress = choice
        for step in WorkspaceProgressStep.allCases {
            WorkspaceProgressService.markCompleted(step, in: source.workspace)
        }

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: [.cards],
            modelContext: context
        )
        let data = try WorkspaceArchiveCoding.encode(archive)
        let decoded = try WorkspaceArchiveCoding.decode(data)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.workspace.hideWorkspaceProgress == choice)

        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: [source.workspace],
            modelContext: context
        )
        #expect(imported.id != source.workspace.id)
        #expect(imported.hideWorkspaceProgress == choice)
        #expect(!WorkspaceProgressService.canHideProgress(in: imported))
        #expect(WorkspaceProgressPreferences.isHidden(for: imported) == (choice == true))
        #expect(WorkspaceProgressPreferences.canChangeVisibility(for: imported) == (choice == true))
    }

    @Test func legacyVersionOneArchive_ignoresAliasesAndPreservesFinancialRecords() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        var legacyArchive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: Set(WorkspaceTransferSection.allCases),
            modelContext: context
        )
        let expectedRecordCount = WorkspaceArchivePayloadCounts(archive: legacyArchive).totalRecords
        legacyArchive.selectedSections.append(.marinaAliases)
        legacyArchive.assistantAliasRules = [
            AssistantAliasRulePayload(
                id: UUID(),
                aliasKey: "main card",
                targetValue: "Visa",
                entityTypeRaw: "card",
                createdAt: date(2026, 6, 1),
                updatedAt: date(2026, 6, 2)
            )
        ]

        let data = try WorkspaceArchiveCoding.encode(legacyArchive)
        let decoded = try WorkspaceArchiveCoding.decode(data)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.selectedSections.contains(.marinaAliases))
        #expect(decoded.assistantAliasRules.count == 1)
        #expect(decoded.plannedExpenses.first?.recordedImportPayee == nil)

        let importer = WorkspaceImportService()
        let preview = try importer.preview(for: decoded)
        #expect(!preview.selectedSections.contains(.marinaAliases))
        #expect(preview.counts.totalRecords == expectedRecordCount)
        #expect(preview.counts.userVisibleTotalRecords == expectedRecordCount)

        let imported = try importer.importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        let importedAliases = try fetchAll(AssistantAliasRule.self, in: context)
            .filter { $0.workspace?.id == imported.id }
        #expect(importedAliases.isEmpty)
        #expect(try fetchAll(AssistantAliasRule.self, in: context).count == 1)

        let reexported = try WorkspaceExportService().exportArchive(
            for: imported,
            sections: Set(WorkspaceTransferSection.allCases),
            modelContext: context
        )
        #expect(reexported.assistantAliasRules.isEmpty)
        #expect(!reexported.selectedSections.contains(.marinaAliases))
        #expect(WorkspaceArchivePayloadCounts(archive: reexported).totalRecords == expectedRecordCount)
        #expect(reexported.plannedExpenses.first?.plannedAmount == 1200)
        #expect(reexported.plannedExpenses.first?.actualAmount == 1195)
        #expect(reexported.variableExpenses.first?.amount == 12)
        #expect(reexported.expenseAllocations.first?.allocatedAmount == 4)
        #expect(reexported.allocationSettlements.first?.amount == 600)
        #expect(reexported.savingsLedgerEntries.first?.amount == -12)
        #expect(reexported.savingsAccounts.first?.total == -12)
        #expect(reexported.incomes.first?.amount == 2000)
        #expect(reexported.importMerchantRules.first?.preferredName == "Coffee Shop")

        let exportedData = try WorkspaceArchiveCoding.encode(reexported)
        let exportedJSON = try #require(JSONSerialization.jsonObject(with: exportedData) as? [String: Any])
        #expect((exportedJSON["assistantAliasRules"] as? [Any])?.isEmpty == true)
    }

    @Test func deletedCoreRecordMilestoneSurvivesArchiveRoundTrip() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        let card = Card(name: "Former card", workspace: workspace)
        context.insert(workspace)
        context.insert(card)
        try WorkspaceProgressService.saveCompleting([.card], in: workspace) {
            try context.save()
        }
        context.delete(card)
        try context.save()

        let archive = try WorkspaceExportService().exportArchive(
            for: workspace,
            sections: Set(WorkspaceTransferSection.userVisibleCases),
            modelContext: context
        )
        #expect(archive.cards.isEmpty)
        #expect(archive.workspace.completedSetupSteps == [.card])

        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        #expect(WorkspaceProgressService.completedSteps(in: imported) == [.card])
        #expect(try fetchAll(Card.self, in: context).isEmpty)
    }

    @Test func partialExportIncludesOnlySelectedCoreMilestones() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        try WorkspaceProgressService.backfill(in: source.workspace, modelContext: context)
        #expect(WorkspaceProgressService.percentage(in: source.workspace) == 100)

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: [.budgets, .categories],
            modelContext: context
        )
        #expect(Set(archive.workspace.completedSetupSteps ?? []) == [.category, .budget])
        #expect(archive.cards.isEmpty)
        #expect(archive.presets.isEmpty)
        #expect(archive.incomes.isEmpty)

        let imported = try WorkspaceImportService().importArchive(
            archive,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        #expect(WorkspaceProgressService.completedSteps(in: imported) == [.category, .budget])
        #expect(WorkspaceProgressService.percentage(in: source.workspace) == 100)
    }

    @Test func legacyArchiveWithoutSetupMetadataInfersProgressFromImportedRecords() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: Set(WorkspaceTransferSection.userVisibleCases),
            modelContext: context
        )
        let data = try WorkspaceArchiveCoding.encode(archive)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var workspaceJSON = try #require(json["workspace"] as? [String: Any])
        workspaceJSON.removeValue(forKey: "completedSetupSteps")
        json["workspace"] = workspaceJSON
        let legacyData = try JSONSerialization.data(withJSONObject: json)

        let decoded = try WorkspaceArchiveCoding.decode(legacyData)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.workspace.completedSetupSteps == nil)
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )
        #expect(WorkspaceProgressService.percentage(in: imported) == 100)
        #expect(imported.cards?.count == 1)
        #expect(imported.incomes?.first?.amount == 2000)
    }

    @Test func importingHistoryWithoutRecordsRetainsOnlySelectedSectionMilestones() throws {
        let context = try makeContext()
        var archive = emptyArchive()
        archive.selectedSections = [.cards, .incomes]
        archive.workspace.completedSetupSteps = [.card, .income, .budget]

        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: [],
            modelContext: context
        )

        #expect(WorkspaceProgressService.completedSteps(in: imported) == [.card, .income])
        #expect(imported.cards?.isEmpty ?? true)
        #expect(imported.incomes?.isEmpty ?? true)
        #expect(imported.budgets?.isEmpty ?? true)
    }

    @Test func export_skipsOtherWorkspaceRecords() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: Set(WorkspaceTransferSection.allCases),
            modelContext: context
        )

        #expect(!archive.cards.contains { $0.name == "Other Visa" })
        #expect(!archive.categories.contains { $0.name == "Other Category" })
        #expect(!archive.budgets.contains { $0.name == "Other Budget" })
    }

    @Test func import_makesDuplicateWorkspaceNameUnique() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let existingImported = Workspace(name: "Personal (Imported)", hexColor: "#10B981")
        context.insert(existingImported)
        try context.save()

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: Set(WorkspaceTransferSection.allCases),
            modelContext: context
        )

        let imported = try WorkspaceImportService().importArchive(
            archive,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )

        #expect(imported.name == "Personal (Imported 2)")
    }

    @Test func partialBudgetArchive_skipsLinksWhenTargetsAreOmitted() throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: [.budgets],
            modelContext: context
        )

        #expect(archive.budgets.count == 1)
        #expect(archive.cards.isEmpty)
        #expect(archive.categories.isEmpty)
        #expect(archive.presets.isEmpty)
        #expect(archive.budgetCardLinks.count == 1)
        #expect(archive.budgetPresetLinks.count == 1)
        #expect(archive.budgetCategoryLimits.count == 1)

        let imported = try WorkspaceImportService().importArchive(
            archive,
            existingWorkspaces: try fetchAll(Workspace.self, in: context),
            modelContext: context
        )

        let importedBudgets = try fetchAll(Budget.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedCards = try fetchAll(Card.self, in: context).filter { $0.workspace?.id == imported.id }
        let importedCardLinks = try fetchAll(BudgetCardLink.self, in: context).filter { $0.budget?.workspace?.id == imported.id }
        let importedPresetLinks = try fetchAll(BudgetPresetLink.self, in: context).filter { $0.budget?.workspace?.id == imported.id }
        let importedLimits = try fetchAll(BudgetCategoryLimit.self, in: context).filter { $0.budget?.workspace?.id == imported.id }

        #expect(importedBudgets.count == 1)
        #expect(importedCards.isEmpty)
        #expect(importedCardLinks.isEmpty)
        #expect(importedPresetLinks.isEmpty)
        #expect(importedLimits.isEmpty)
    }

    @Test(arguments: [true, false])
    func budgetAutoConfigurationRoundTrip_remapsIncludedCategories(includesCategories: Bool) throws {
        let context = try makeContext()
        let source = try seedTransferWorkspace(in: context)
        let omittedCategoryID = UUID()
        var sourceDrafts = BudgetCategoryGoalStore.drafts(for: source.budget)
        var sourceConfiguration = CategoryGoalAutoConfigurationDraft()
        sourceConfiguration.apply(
            to: &sourceDrafts,
            categoryIDs: [source.category.id, omittedCategoryID],
            plannedContributions: [source.category.id: 75, omittedCategoryID: 125],
            suggestions: [:]
        )
        let sourceLimit = try #require(source.budget.categoryLimits?.first)
        sourceLimit.minAmount = sourceDrafts[source.category.id]?.minimum
        source.budget.categoryGoalAutoConfigurationData = try JSONEncoder().encode(
            sourceConfiguration.normalizedForStorage()
        )
        try context.save()

        let archive = try WorkspaceExportService().exportArchive(
            for: source.workspace,
            sections: includesCategories ? [.budgets, .categories] : [.budgets],
            modelContext: context
        )
        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        let exportedConfiguration = try #require(decoded.budgets.first?.categoryGoalAutoConfiguration)
        #expect(exportedConfiguration.isEnabled)
        #expect(exportedConfiguration.hasGeneratedValues == includesCategories)
        #expect(!exportedConfiguration.remappingCategories([omittedCategoryID: omittedCategoryID]).hasGeneratedValues)

        let imported = try WorkspaceImportService().importArchive(
            decoded,
            existingWorkspaces: [source.workspace],
            modelContext: context
        )
        let importedBudget = try #require(imported.budgets?.first)
        var importedConfiguration = BudgetCategoryGoalStore.autoConfiguration(for: importedBudget)
        #expect(importedConfiguration.isEnabled)
        #expect(importedConfiguration.hasGeneratedValues == includesCategories)
        #expect(!importedConfiguration.remappingCategories([source.category.id: source.category.id]).hasGeneratedValues)

        if includesCategories {
            let importedCategory = try #require(imported.categories?.first)
            var importedDrafts = BudgetCategoryGoalStore.drafts(for: importedBudget)
            #expect(importedCategory.id != source.category.id)
            #expect(importedDrafts[importedCategory.id]?.minimum == 75)
            importedConfiguration.restore(in: &importedDrafts)
            #expect(importedDrafts[importedCategory.id]?.minimum == 25)
            #expect(importedDrafts[importedCategory.id]?.maximum == 500)
        }
    }

    @Test func legacyBudgetArchiveWithoutAutoConfigurationStillImports() throws {
        let context = try makeContext()
        let sourceWorkspaceID = UUID()
        let archive = WorkspaceArchive(
            exportedAt: date(2026, 6, 30),
            sourceWorkspaceID: sourceWorkspaceID,
            selectedSections: [.budgets],
            workspace: WorkspacePayload(id: sourceWorkspaceID, name: "Legacy", hexColor: "#3B82F6"),
            budgets: [BudgetPayload(id: UUID(), name: "June", startDate: date(2026, 6, 1), endDate: date(2026, 6, 30))]
        )
        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.budgets.first?.categoryGoalAutoConfiguration == nil)

        let imported = try WorkspaceImportService().importArchive(decoded, existingWorkspaces: [], modelContext: context)
        let budget = try #require(imported.budgets?.first)
        #expect(budget.categoryGoalAutoConfigurationData == nil)
        #expect(!BudgetCategoryGoalStore.autoConfiguration(for: budget).isEnabled)
    }

    @Test func invalidArchivesFailWithoutInsertingWorkspace() throws {
        let context = try makeContext()
        let existing = Workspace(name: "Existing", hexColor: "#3B82F6")
        context.insert(existing)
        try context.save()

        do {
            _ = try WorkspaceArchiveCoding.decode(Data("not json".utf8))
            Issue.record("Expected malformed JSON to fail decoding.")
        } catch {
            #expect(try fetchAll(Workspace.self, in: context).count == 1)
        }

        var unsupported = emptyArchive()
        unsupported.schemaVersion = 999
        do {
            _ = try WorkspaceImportService().importArchive(
                unsupported,
                existingWorkspaces: try fetchAll(Workspace.self, in: context),
                modelContext: context
            )
            Issue.record("Expected unsupported schema to fail.")
        } catch let error as WorkspaceImportService.ImportError {
            #expect(error == .unsupportedSchemaVersion(999))
            #expect(try fetchAll(Workspace.self, in: context).count == 1)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        var invalidMarker = emptyArchive()
        invalidMarker.marker = "not-offshore"
        do {
            _ = try WorkspaceImportService().importArchive(
                invalidMarker,
                existingWorkspaces: try fetchAll(Workspace.self, in: context),
                modelContext: context
            )
            Issue.record("Expected invalid marker to fail.")
        } catch let error as WorkspaceImportService.ImportError {
            #expect(error == .invalidArchive)
            #expect(try fetchAll(Workspace.self, in: context).count == 1)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    private func seedTransferWorkspace(in context: ModelContext) throws -> TransferSeed {
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        let otherWorkspace = Workspace(name: "Other", hexColor: "#14B8A6")

        let category = Offshore.Category(name: "Groceries", hexColor: "#22C55E", workspace: workspace)
        let card = Card(name: "Visa", theme: "ruby", effect: "plastic", workspace: workspace)
        let budget = Budget(
            name: "June",
            startDate: date(2026, 6, 1),
            endDate: date(2026, 6, 30),
            workspace: workspace
        )
        let preset = Preset(
            title: "Rent",
            plannedAmount: 1200,
            frequencyRaw: RecurrenceFrequency.monthly.rawValue,
            interval: 1,
            monthlyDayOfMonth: 5,
            workspace: workspace,
            defaultCard: card,
            defaultCategory: category
        )
        let budgetCardLink = BudgetCardLink(budget: budget, card: card)
        let budgetPresetLink = BudgetPresetLink(budget: budget, preset: preset)
        let categoryLimit = BudgetCategoryLimit(
            minAmount: 25,
            maxAmount: 500,
            budget: budget,
            category: category
        )
        let plannedExpense = PlannedExpense(
            title: "Rent",
            plannedAmount: 1200,
            actualAmount: 1195,
            expenseDate: date(2026, 6, 5),
            workspace: workspace,
            card: card,
            category: category,
            sourcePresetID: preset.id,
            sourceBudgetID: budget.id
        )
        let variableExpense = VariableExpense(
            descriptionText: "Coffee",
            amount: 12,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: date(2026, 6, 7),
            workspace: workspace,
            card: card,
            category: category
        )
        let allocationAccount = AllocationAccount(
            name: "Roommate",
            hexColor: "#F97316",
            workspace: workspace
        )
        let allocation = ExpenseAllocation(
            allocatedAmount: 4,
            preservesGrossAmount: true,
            createdAt: date(2026, 6, 7),
            updatedAt: date(2026, 6, 8),
            workspace: workspace,
            account: allocationAccount,
            expense: variableExpense
        )
        variableExpense.allocation = allocation

        let settlement = AllocationSettlement(
            date: date(2026, 6, 9),
            note: "Rent share",
            amount: 600,
            workspace: workspace,
            account: allocationAccount,
            plannedExpense: plannedExpense
        )
        plannedExpense.offsetSettlement = settlement

        let savingsAccount = SavingsAccount(
            name: "Primary Savings",
            total: 999,
            didBackfillHistory: true,
            autoCaptureThroughDate: date(2026, 5, 31),
            createdAt: date(2026, 1, 1),
            updatedAt: date(2026, 6, 1),
            workspace: workspace
        )
        let savingsEntry = SavingsLedgerEntry(
            date: date(2026, 6, 7),
            amount: -12,
            note: "Coffee offset",
            kindRaw: SavingsLedgerEntryKind.expenseOffset.rawValue,
            linkedAllocationSettlementID: settlement.id,
            periodStartDate: date(2026, 6, 1),
            periodEndDate: date(2026, 6, 30),
            createdAt: date(2026, 6, 7),
            updatedAt: date(2026, 6, 7),
            workspace: workspace,
            account: savingsAccount,
            variableExpense: variableExpense
        )
        variableExpense.savingsLedgerEntry = savingsEntry

        let series = IncomeSeries(
            source: "Paycheck",
            amount: 2000,
            isPlanned: true,
            frequencyRaw: RecurrenceFrequency.monthly.rawValue,
            interval: 1,
            weeklyWeekday: 6,
            monthlyDayOfMonth: 15,
            monthlyIsLastDay: false,
            yearlyMonth: 1,
            yearlyDayOfMonth: 15,
            startDate: date(2026, 1, 1),
            endDate: date(2026, 12, 31),
            workspace: workspace
        )
        let income = Income(
            source: "Paycheck",
            amount: 2000,
            date: date(2026, 6, 15),
            isPlanned: true,
            isException: true,
            workspace: workspace,
            series: series,
            card: card
        )
        let importRule = ImportMerchantRule(
            merchantKey: "coffee",
            preferredName: "Coffee Shop",
            preferredCategory: category,
            workspace: workspace,
            createdAt: date(2026, 6, 1),
            updatedAt: date(2026, 6, 2)
        )
        let alias = AssistantAliasRule(
            aliasKey: "main card",
            targetValue: "Visa",
            entityType: .card,
            workspace: workspace,
            createdAt: date(2026, 6, 1),
            updatedAt: date(2026, 6, 2)
        )

        let otherCard = Card(name: "Other Visa", workspace: otherWorkspace)
        let otherCategory = Offshore.Category(name: "Other Category", hexColor: "#111111", workspace: otherWorkspace)
        let otherBudget = Budget(
            name: "Other Budget",
            startDate: date(2026, 6, 1),
            endDate: date(2026, 6, 30),
            workspace: otherWorkspace
        )

        context.insert(workspace)
        context.insert(otherWorkspace)
        context.insert(category)
        context.insert(card)
        context.insert(budget)
        context.insert(preset)
        context.insert(budgetCardLink)
        context.insert(budgetPresetLink)
        context.insert(categoryLimit)
        context.insert(plannedExpense)
        context.insert(variableExpense)
        context.insert(allocationAccount)
        context.insert(allocation)
        context.insert(settlement)
        context.insert(savingsAccount)
        context.insert(savingsEntry)
        context.insert(series)
        context.insert(income)
        context.insert(importRule)
        context.insert(alias)
        context.insert(otherCard)
        context.insert(otherCategory)
        context.insert(otherBudget)
        try context.save()

        return TransferSeed(
            workspace: workspace,
            card: card,
            category: category,
            budget: budget,
            preset: preset,
            plannedExpense: plannedExpense,
            variableExpense: variableExpense
        )
    }

    private func emptyArchive() -> WorkspaceArchive {
        WorkspaceArchive(
            exportedAt: date(2026, 6, 3),
            sourceWorkspaceID: UUID(),
            selectedSections: [],
            workspace: WorkspacePayload(
                id: UUID(),
                name: "Empty",
                hexColor: "#3B82F6"
            )
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))!
    }
}

private struct TransferSeed {
    let workspace: Workspace
    let card: Card
    let category: Offshore.Category
    let budget: Budget
    let preset: Preset
    let plannedExpense: PlannedExpense
    let variableExpense: VariableExpense
}
