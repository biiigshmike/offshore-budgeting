import SwiftData
import XCTest
@testable import Offshore

#if DEBUG
final class DebugScreenshotModeTests: XCTestCase {
    func testModeIsSelectedByBuildConfigurationWithoutLaunchArguments() {
        #if OFFSHORE_SCREENSHOTS
        XCTAssertTrue(DebugScreenshotMode.isCompiledBuild)
        XCTAssertTrue(DebugScreenshotMode.isEnabled)
        XCTAssertEqual(OffshoreAppIdentity.appGroupIdentifier, "group.com.mb.offshore-budgeting.screenshots")
        XCTAssertEqual(OffshoreAppIdentity.urlScheme, "offshore-screenshots")
        #else
        XCTAssertFalse(DebugScreenshotMode.isCompiledBuild)
        XCTAssertFalse(DebugScreenshotMode.isEnabled)
        XCTAssertEqual(OffshoreAppIdentity.appGroupIdentifier, "group.com.mb.offshore-budgeting")
        XCTAssertEqual(OffshoreAppIdentity.urlScheme, "offshore")
        #endif
    }

    func testScreenshotStoreIsDedicatedDevelopmentStore() {
        XCTAssertEqual(DebugScreenshotMode.storeURL.lastPathComponent, "Screenshots.store")
        XCTAssertEqual(DebugScreenshotMode.storeURL.deletingLastPathComponent().lastPathComponent, "Development")
        let configuration = ModelConfiguration(
            DebugScreenshotMode.storeName,
            url: DebugScreenshotMode.storeURL,
            cloudKitDatabase: .none
        )
        XCTAssertTrue(DebugScreenshotMode.owns(configuration))
    }

    func testNormalAndLegacyStoresCannotBeSeedResetTargets() {
        let directory = DebugScreenshotMode.storeURL.deletingLastPathComponent()
        for name in ["Local", "Cloud", "FallbackLocal", "Personal"] {
            let configuration = ModelConfiguration(name, url: directory.appendingPathComponent("\(name).store"), cloudKitDatabase: .none)
            XCTAssertFalse(DebugScreenshotMode.owns(configuration), name)
        }
    }

    func testScreenshotNameAloneDoesNotAuthorizeResetOfAnotherStore() {
        let configuration = ModelConfiguration(
            DebugScreenshotMode.storeName,
            url: DebugScreenshotMode.storeURL.deletingLastPathComponent().appendingPathComponent("Local.store"),
            cloudKitDatabase: .none
        )
        XCTAssertFalse(DebugScreenshotMode.owns(configuration))
    }

    func testCloudBackedConfigurationCannotBeSeedResetTarget() {
        let configuration = ModelConfiguration(
            DebugScreenshotMode.storeName,
            url: DebugScreenshotMode.storeURL,
            cloudKitDatabase: .private("iCloud.com.mb.offshore-budgeting")
        )
        XCTAssertFalse(DebugScreenshotMode.owns(configuration))
    }

    func testInMemoryContainersCannotBeSeedResetTargets() {
        let configuration = ModelConfiguration(DebugScreenshotMode.storeName, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        XCTAssertFalse(DebugScreenshotMode.owns(configuration))
    }

    #if OFFSHORE_SCREENSHOTS
    func testStatementSamplesIncludeReadableCSVAndPDFTransactions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let files = try ScreenshotStatementSamples.write(to: directory)
        XCTAssertEqual(files.map(\.pathExtension), ["csv", "pdf"])
        let dispositions = try files.enumerated().map { index, url in
            let file = StatementHistoryImportFile.read(url, id: index)
            guard case .ready(let rows) = file.result else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return rows.map(\.disposition)
        }
        XCTAssertEqual(dispositions[0].filter { $0.allowsImport }.count, 8)
        XCTAssertTrue(dispositions[0].contains(.ready(.income)))
        XCTAssertTrue(dispositions[0].contains(.needsClassification))
        XCTAssertEqual(dispositions[1].filter { $0.allowsImport }.count, 4)
        XCTAssertTrue(dispositions[1].contains(.transfer))
        XCTAssertTrue(dispositions[1].contains(.openingBalance))
    }
    #endif
}
#endif
