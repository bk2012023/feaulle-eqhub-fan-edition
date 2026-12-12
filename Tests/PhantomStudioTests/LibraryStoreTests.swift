import XCTest
@testable import PhantomStudio

final class LibraryStoreTests: XCTestCase {
    @MainActor func testSavingAndReopeningAChangedDraftKeepsSelectionAndValues() throws {
        let id = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: id)
        }
        let first = LibraryStore(directory: directory, defaults: defaults)
        var eq = EQSettings.flat
        eq.bands[2].gain = 1.5
        try first.saveDraft(id: nil, title: "人声试调", settings: eq, summary: "初版说明")
        let draftID = try XCTUnwrap(first.selectedDraft?.id)
        eq.bands[2].gain = -2.5
        try first.saveDraft(id: draftID, title: "修订后的调音", settings: eq, summary: "人声下移\n保留尾音")
        let restored = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(restored.section, .drafts)
        XCTAssertEqual(restored.drafts.count, 1)
        XCTAssertEqual(restored.selectedDraft?.title, "修订后的调音")
        XCTAssertEqual(restored.selectedDraft?.summary, "人声下移\n保留尾音")
        XCTAssertEqual(restored.selectedDraft?.settings, eq)
    }

    @MainActor func testFirstPreviewFrameUsesOnlyTheSelectedPresetsParameters() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: defaults)
        let official = try XCTUnwrap(model.cachedPresetSettings)
        model.switchSection(.community)
        let preset = try XCTUnwrap(model.visiblePresets.first { preset in
            guard let settings = PhantomCatalog.cachedSettings(for: preset) else { return false }
            return settings != official
        })
        model.selection = .online(preset.id)
        XCTAssertEqual(model.cachedPresetSettings, PhantomCatalog.cachedSettings(for: preset))
        model.selection = nil
        XCTAssertNil(model.cachedPresetSettings)
        model.switchSection(.official)
        XCTAssertEqual(model.cachedPresetSettings, official)
    }

    @MainActor func testSearchFiltersCardsAndPreservesDefaultOrChosenPreview() throws {
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let model = LibraryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(id), defaults: defaults)
        let initial = try XCTUnwrap(model.selectedPreset)
        let other = try XCTUnwrap(model.visiblePresets.first { $0.id != initial.id && !$0.title.isEmpty })
        model.query = other.title
        model.reconcileSelection()
        XCTAssertTrue(model.visiblePresets.contains { $0.id == other.id })
        XCTAssertEqual(model.selectedPreset?.id, initial.id)
        model.selection = .online(other.id)
        model.query = id
        model.reconcileSelection()
        XCTAssertTrue(model.visiblePresets.isEmpty)
        XCTAssertEqual(model.selectedPreset?.id, other.id)
        model.query = ""
        model.reconcileSelection()
        XCTAssertEqual(model.selectedPreset?.id, other.id)
        model.switchSection(.community)
        XCTAssertEqual(model.query, "")
        XCTAssertTrue(model.selectedPreset?.isOfficial == false)
    }
}

extension LibraryStoreTests {
    @MainActor func testModelFilterFollowsConnectionsUntilPinnedAndScopesPresets() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = LibraryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: defaults)
        model.switchSection(.community)
        model.connectionChanged(to: 5)
        XCTAssertTrue(model.followsConnectedProduct)
        XCTAssertEqual(model.activeProductID, 5)
        XCTAssertFalse(model.visiblePresets.isEmpty)
        XCTAssertTrue(model.visiblePresets.allSatisfy { $0.productID == 5 && !$0.isOfficial })
        model.selectProduct(8)
        model.connectionChanged(to: 6)
        XCTAssertEqual(model.activeProductID, 8)
        XCTAssertEqual(model.selectedPreset?.productID, 8)
        model.followConnectedProduct()
        XCTAssertEqual(model.activeProductID, 6)
        XCTAssertEqual(model.selectedPreset?.productID, 6)
    }

    @MainActor func testLegacyDraftAndNewRainbowDraftStayWithTheirOwnModels() throws {
        let suite = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let legacyID = UUID()
        let draft = SoundDraft(id: legacyID, title: "旧版调音", settings: .flat, updated: Date(), productID: 6)
        let data = try JSONEncoder().encode(draft)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj.removeValue(forKey: "productID")
        obj.removeValue(forKey: "summary")
        try JSONSerialization.data(withJSONObject: [obj]).write(to: directory.appendingPathComponent("drafts.json"))
        let model = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(model.drafts.map(\.id), [legacyID])
        XCTAssertEqual(model.drafts.first?.summary, "")
        model.selectProduct(5)
        XCTAssertTrue(model.drafts.isEmpty)
        let flat = try XCTUnwrap(model.activeProduct?.flatSettings)
        try model.saveDraft(id: nil, title: "虹的八段", settings: flat)
        XCTAssertEqual(model.selectedDraft?.settings.bands.count, 8)
        model.selectProduct(6)
        XCTAssertEqual(model.selectedDraft?.id, legacyID)
        model.followConnectedProduct()
        model.connectionChanged(to: 4)
        XCTAssertNil(model.activeProduct?.flatSettings)
        XCTAssertNil(model.selection)
    }

    @MainActor func testDeletingDraftKeepsOtherModelsAndRestoresVisibleSelection() throws {
        let suite = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let model = LibraryStore(directory: directory, defaults: defaults)
        model.selectProduct(5)
        try model.saveDraft(id: nil, title: "虹的调音", settings: try XCTUnwrap(model.activeProduct?.flatSettings))
        let rainbow = try XCTUnwrap(model.selectedDraft?.id)
        model.selectProduct(6)
        try model.saveDraft(id: nil, title: "影的第一套", settings: .flat)
        let first = try XCTUnwrap(model.selectedDraft?.id)
        try model.saveDraft(id: nil, title: "影的第二套", settings: .flat, summary: "试听记录")
        let second = try XCTUnwrap(model.selectedDraft?.id)
        XCTAssertThrowsError(try model.deleteDraft(id: second, productID: 5))
        XCTAssertEqual(model.selectedDraft?.id, second)
        try model.deleteDraft(id: second, productID: 6)
        XCTAssertEqual(model.selectedDraft?.id, first)
        XCTAssertThrowsError(try model.saveDraft(id: second, title: "过期编辑", settings: .flat))
        try model.deleteDraft(id: first, productID: 6)
        XCTAssertNil(model.selection)
        let reopened = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertTrue(reopened.drafts.isEmpty)
        XCTAssertNil(reopened.selection)
        reopened.selectProduct(5)
        XCTAssertEqual(reopened.selectedDraft?.id, rainbow)
    }
}

extension LibraryStoreTests {
    @MainActor func testMenuRestoresOnlyModelsWithWorksAndOpensMagicsPopulatedCategory() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        for product in ProductCatalog.all {
            defaults.set([5, 6, 7, 8].contains(product.id) ? 7 : 0, forKey: "catalogWorkCount.\(product.id)")
        }
        defaults.set(4, forKey: "pinnedProductID")
        let library = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(library.browsableProducts.map(\.id), [6, 5, 8, 7])
        XCTAssertEqual(library.activeProductID, 6)
        XCTAssertNil(defaults.object(forKey: "pinnedProductID"))
        library.selectProduct(4)
        XCTAssertEqual(library.activeProductID, 6)
        library.switchSection(.community)
        library.selectProduct(7)
        XCTAssertEqual(library.activeProductID, 7)
        XCTAssertEqual(library.section, .official)
        XCTAssertEqual(library.selectedPreset?.productID, 7)
        XCTAssertEqual(LibraryStore(directory: directory, defaults: defaults).activeProductID, 7)

        // One newly published model, one confirmed removal, and the rest unavailable during this refresh.
        library.recordPresetCounts([7: 0, 4: 1])
        XCTAssertTrue(library.browsableProducts.contains { $0.id == 4 })
        XCTAssertFalse(library.browsableProducts.contains { $0.id == 7 })
        XCTAssertEqual(library.activeProductID, 6)
        XCTAssertTrue(library.followsConnectedProduct)
        let reopened = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(reopened.browsableProducts.map(\.id), library.browsableProducts.map(\.id))
    }
}

extension LibraryStoreTests {
    @MainActor func testRetiredLibrarySectionOpensAnOfficialPreset() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("基础音色", forKey: "librarySection")
        defaults.set("37", forKey: "lastSelection")
        let model = LibraryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: defaults)
        XCTAssertEqual(model.section, .official)
        XCTAssertEqual(model.selectedPreset?.isOfficial, true)
    }

    @MainActor func testPersonalSyncReplacesOnlyTheSignedInAccountsSnapshot() async throws {
        let suite = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let library = LibraryStore(directory: directory, defaults: defaults)
        try library.saveDraft(id: nil, title: "同名调音", settings: .flat)
        let localID = try XCTUnwrap(library.selectedDraft?.id)
        let remote = PersonalConfiguration(id: UUID().uuidString, productID: 6, title: "同名调音", summary: "保存在官网", settings: .flat)
        let snapshot = PersonalConfigurationSnapshot(accountID: "A", configurations: [remote], skippedCount: 0)
        library.useAccount("A")
        await library.refreshPersonal(account: "A") { snapshot }
        await library.refreshPersonal(account: "A") { snapshot }
        XCTAssertEqual(library.visiblePersonal, [remote])
        XCTAssertEqual(library.drafts.map(\.id), [localID])
        library.selection = .personal(remote.id)
        library.remember()
        let reopened = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(reopened.visiblePersonal, [remote], "Offline restart restores only the last active profile")
        reopened.useAccount("A")
        XCTAssertEqual(reopened.selectedPersonal, remote)
        await reopened.refreshPersonal(account: "A") { throw URLError(.notConnectedToInternet) }
        XCTAssertNotNil(reopened.personalError)
        XCTAssertEqual(reopened.selectedPersonal, remote)
        reopened.selectProduct(5)
        XCTAssertTrue(reopened.visiblePersonal.isEmpty)
        reopened.selectProduct(6)
        await reopened.refreshPersonal(account: "A") {
            reopened.useAccount("B")
            return snapshot
        }
        XCTAssertTrue(reopened.visiblePersonal.isEmpty)
        reopened.useAccount("A")
        XCTAssertEqual(reopened.visiblePersonal, [remote])
        await reopened.refreshPersonal(account: "A") {
            PersonalConfigurationSnapshot(accountID: "A", configurations: [], skippedCount: 0)
        }
        XCTAssertTrue(reopened.visiblePersonal.isEmpty)
        XCTAssertEqual(reopened.selectedDraft?.id, localID)
    }
}

extension LibraryStoreTests {
    @MainActor private func withDeletionLibrary(_ run: (LibraryStore, URL, UserDefaults) async throws -> Void) async throws {
        let suite = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        try await run(LibraryStore(directory: directory, defaults: defaults), directory, defaults)
    }

    @MainActor func testConfirmedPersonalDeletionSurvivesOverlappingSyncAndOfflineRestart() async throws {
        try await withDeletionLibrary { store, directory, defaults in
            let original = PersonalConfiguration(id: "1", productID: 6, title: "人声", summary: "", settings: .flat)
            let added = PersonalConfiguration(id: "2", productID: 6, title: "另一套配置", summary: "", settings: .flat)
            try store.saveDraft(id: nil, title: original.title, settings: original.settings)
            let localID = try XCTUnwrap(store.selectedDraft?.id)
            store.useAccount("A")
            await store.refreshPersonal(account: "A") {
                PersonalConfigurationSnapshot(accountID: "A", configurations: [original], skippedCount: 0)
            }
            store.selection = .personal(original.id)
            await store.refreshPersonal(account: "A") {
                try await store.deletePersonalConfiguration(original, account: "A") {
                    XCTAssertEqual(store.selectedPersonal, original)
                    XCTAssertEqual(store.deletingPersonalID, original.id)
                    do {
                        try await store.deletePersonalConfiguration(original, account: "A") { XCTFail("Duplicate request") }
                        XCTFail("Duplicate deletion was accepted")
                    } catch { }
                }
                return PersonalConfigurationSnapshot(accountID: "A", configurations: [original, added], skippedCount: 1)
            }
            XCTAssertEqual(store.personalConfigurations, [added])
            XCTAssertEqual(store.selectedDraft?.id, localID)
            XCTAssertEqual(store.personalSkipped, 1)
            XCTAssertNil(store.deletingPersonalID)
            let reopened = LibraryStore(directory: directory, defaults: defaults)
            reopened.useAccount("A")
            XCTAssertEqual(reopened.personalConfigurations, [added])
            XCTAssertEqual(reopened.selectedDraft?.id, localID)
        }
    }

    @MainActor func testSearchPreservesDraftAndAccountPreviewAcrossPersonalSync() async throws {
        try await withDeletionLibrary { model, _, _ in
            try model.saveDraft(id: nil, title: "Local", settings: .flat)
            let draftID = try XCTUnwrap(model.selectedDraft?.id)
            let remote = PersonalConfiguration(id: "9", productID: 6, title: "Cloud", summary: "", settings: .flat)
            let snapshot = PersonalConfigurationSnapshot(accountID: "A", configurations: [remote], skippedCount: 0)
            model.useAccount("A")
            model.query = "Cloud"
            await model.refreshPersonal(account: "A") { snapshot }
            XCTAssertTrue(model.visibleDrafts.isEmpty)
            XCTAssertEqual(model.visiblePersonal, [remote])
            XCTAssertEqual(model.selection, .local(draftID))

            model.selection = .personal(remote.id)
            model.query = "no hits"
            await model.refreshPersonal(account: "A") { snapshot }
            XCTAssertTrue(model.visiblePersonal.isEmpty)
            XCTAssertEqual(model.selectedPersonal, remote)

            await model.refreshPersonal(account: "A") {
                PersonalConfigurationSnapshot(accountID: "A", configurations: [], skippedCount: 0)
            }
            XCTAssertEqual(model.selection, .local(draftID))
            XCTAssertTrue(model.visibleDrafts.isEmpty)
            XCTAssertTrue(model.hasMyTunings)
        }
    }

    @MainActor func testPersonalDeletionRejectsStaleConfirmationAndIsolatesAccountSwitch() async throws {
        try await withDeletionLibrary { store, _, _ in
            let a = PersonalConfiguration(id: "7", productID: 6, title: "A 的配置", summary: "", settings: .flat)
            let b = PersonalConfiguration(id: "7", productID: 6, title: "B 的配置", summary: "", settings: .flat)
            store.useAccount("A")
            await store.refreshPersonal(account: "A") {
                PersonalConfigurationSnapshot(accountID: "A", configurations: [a], skippedCount: 0)
            }
            do {
                try await store.deletePersonalConfiguration(b, account: "A") { XCTFail("Stale confirmation sent") }
                XCTFail("Stale configuration was accepted")
            } catch { }
            do {
                try await store.deletePersonalConfiguration(a, account: "B") { XCTFail("Wrong account request") }
                XCTFail("Wrong account was accepted")
            } catch { }
            do {
                try await store.deletePersonalConfiguration(a, account: "A") { throw URLError(.timedOut) }
                XCTFail("Transport failure was swallowed")
            } catch { XCTAssertEqual((error as NSError).code, URLError.timedOut.rawValue) }
            XCTAssertEqual(store.personalConfigurations, [a])
            XCTAssertNil(store.deletingPersonalID)
            try await store.deletePersonalConfiguration(a, account: "A") {
                store.useAccount("B")
                XCTAssertNil(store.deletingPersonalID)
                await store.refreshPersonal(account: "B") {
                    PersonalConfigurationSnapshot(accountID: "B", configurations: [b], skippedCount: 0)
                }
            }
            XCTAssertEqual(store.personalConfigurations, [b])
            store.useAccount("A")
            XCTAssertTrue(store.personalConfigurations.isEmpty)
            store.useAccount("B")
            XCTAssertEqual(store.personalConfigurations, [b])
        }
    }

    @MainActor func testConfirmedPersonalDeletionSurvivesCacheWriteFailure() async throws {
        try await withDeletionLibrary { store, directory, defaults in
            let first = PersonalConfiguration(id: "1", productID: 6, title: "删除项", summary: "", settings: .flat)
            let second = PersonalConfiguration(id: "2", productID: 6, title: "保留项", summary: "", settings: .flat)
            store.useAccount("A")
            await store.refreshPersonal(account: "A") {
                PersonalConfigurationSnapshot(accountID: "A", configurations: [first, second], skippedCount: 0)
            }
            let fm = FileManager.default
            let cache = try XCTUnwrap(fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.hasPrefix("personal-") })
            let backup = directory.appendingPathComponent("backup")
            try fm.moveItem(at: cache, to: backup)
            try fm.createDirectory(at: cache, withIntermediateDirectories: false)
            try await store.deletePersonalConfiguration(first, account: "A") {}
            XCTAssertEqual(store.personalConfigurations, [second])
            XCTAssertNotNil(store.personalError)
            try fm.removeItem(at: cache)
            try fm.moveItem(at: backup, to: cache)
            let reopened = LibraryStore(directory: directory, defaults: defaults)
            reopened.useAccount("A")
            XCTAssertEqual(reopened.personalConfigurations, [second])
        }
    }
}
