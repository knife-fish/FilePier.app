import XCTest

final class FilePierUITests: XCTestCase {
    private var fixtureRootURL: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixtureRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try prepareFixtureTree(at: fixtureRootURL)
    }

    override func tearDownWithError() throws {
        if let fixtureRootURL {
            try? FileManager.default.removeItem(at: fixtureRootURL)
        }
        fixtureRootURL = nil
    }

    @MainActor
    func testWorkspaceAppearsOnLaunch() throws {
        let app = makeFixtureApplication()
        app.launch()
        app.activate()

        XCTAssertTrue(app.windows.element(boundBy: 0).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Readme.md"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Logs"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTabShortcutsSelectByPositionAndCloseTheActiveTab() {
        let app = launchTabWorkspace()
        let first = app.buttons["workspace-tab-1"]
        let second = app.buttons["workspace-tab-2"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let toolbar = app.toolbars.firstMatch
        XCTAssertTrue(toolbar.buttons["workspace-tab-1"].exists)
        let inspector = toolbar.buttons["sidebar.right"]
        XCTAssertTrue(inspector.exists)
        if #available(macOS 26.0, *) {
            XCTAssertLessThan(toolbar.frame.maxX - inspector.frame.maxX, 100)
        }

        app.typeKey("t", modifierFlags: .command)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        assertSelected(second)
        app.typeKey("1", modifierFlags: .command)
        assertSelected(first)
        app.typeKey("9", modifierFlags: .command)
        assertSelected(first)
        app.typeKey("2", modifierFlags: .command)
        assertSelected(second)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(second.waitForNonExistence(timeout: 5))
        assertSelected(first)
        XCTAssertTrue(app.windows.firstMatch.exists)
    }

    @MainActor
    func testTitleBarSupportsInlineRenamingAndTabContextMenu() {
        let app = launchTabWorkspace()

        let first = app.buttons["workspace-tab-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.label, "FilePier")
        first.doubleClick()
        let name = app.textFields["workspace-inline-tab-name"]
        XCTAssertFalse(name.exists)
        app.buttons["workspace-add-tab"].click()
        XCTAssertTrue(app.buttons["workspace-tab-2"].waitForExistence(timeout: 5))
        app.typeKey("1", modifierFlags: .command)
        assertSelected(first)

        first.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).rightClick()
        let menu = app.menus.firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let closeOtherTabs = app.menuItems.matching(NSPredicate(
            format: "label IN %@ OR title IN %@",
            ["Close Other Tabs", "关闭其他标签页"], ["Close Other Tabs", "关闭其他标签页"]
        )).firstMatch
        XCTAssertTrue(closeOtherTabs.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])

        first.doubleClick()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        app.typeKey("a", modifierFlags: .command)
        name.typeText("Incoming")
        XCTAssertEqual(name.value as? String, "Incoming")
        app.typeKey(.return, modifierFlags: [])
        let incoming = app.buttons.matching(identifier: "workspace-tab-1")
            .matching(NSPredicate(format: "label == %@", "Incoming")).firstMatch
        XCTAssertTrue(incoming.waitForExistence(timeout: 5))

        incoming.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).rightClick()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        closeOtherTabs.click()
        XCTAssertTrue(app.buttons["workspace-tab-2"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(first.label, "FilePier")
    }

    @MainActor
    private func launchTabWorkspace() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-testing-fixture", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 3) {
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func assertSelected(_ tab: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: tab)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, file: file, line: line)
    }

    @MainActor
    func testCommandClickKeepsMultipleFilesSelectedInBothPanes() throws {
        try assertAdditiveSelection(using: .command)
    }

    @MainActor
    func testControlClickKeepsMultipleFilesSelectedInBothPanes() throws {
        try assertAdditiveSelection(using: .control)
    }

    @MainActor
    private func assertAdditiveSelection(using modifier: XCUIElement.KeyModifierFlags) throws {
        let app = makeFixtureApplication()
        app.launch()
        app.activate()

        for (pane, names) in [
            ("local-browser-list", ["Readme.md", "Second.txt", "Third.txt"]),
            ("remote-browser-list", ["First.log", "Second.log", "Third.log"])
        ] {
            let list = app.descendants(matching: .any).matching(identifier: pane).firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 5))
            let first = list.outlineRows.containing(.staticText, identifier: names[0]).firstMatch
            let second = list.outlineRows.containing(.staticText, identifier: names[1]).firstMatch
            let third = list.outlineRows.containing(.staticText, identifier: names[2]).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 5))
            list.staticTexts[names[0]].click()
            XCUIElement.perform(withKeyModifiers: modifier) { list.staticTexts[names[1]].click() }
            XCTAssertTrue(first.isSelected, "The first file must remain selected in \(pane).")
            XCTAssertTrue(second.isSelected, "The added file must stay selected after mouse-up in \(pane).")

            XCUIElement.perform(withKeyModifiers: modifier) { list.staticTexts[names[2]].click() }
            XCTAssertTrue(first.isSelected && second.isSelected && third.isSelected)
            XCUIElement.perform(withKeyModifiers: modifier) { list.staticTexts[names[1]].click() }
            XCTAssertTrue(first.isSelected && third.isSelected)
            XCTAssertFalse(second.isSelected, "A modifier-click on a selected file must deselect it.")

            list.staticTexts[names[1]].click()
            XCTAssertTrue(second.isSelected)
            XCTAssertFalse(first.isSelected || third.isSelected, "A plain click must return to single selection.")
        }
    }

    @MainActor
    func testShiftClickSelectsRangeAndRightClickPreservesSelection() throws {
        let app = makeFixtureApplication()
        app.launch()
        app.activate()

        for (pane, names) in [
            ("local-browser-list", ["Readme.md", "Second.txt", "Third.txt"]),
            ("remote-browser-list", ["First.log", "Second.log", "Third.log"])
        ] {
            let list = app.descendants(matching: .any).matching(identifier: pane).firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 5))
            list.staticTexts[names[0]].click()
            XCUIElement.perform(withKeyModifiers: .shift) { list.staticTexts[names[2]].click() }
            for name in names {
                XCTAssertTrue(list.outlineRows.containing(.staticText, identifier: name).firstMatch.isSelected)
            }

            list.staticTexts[names[0]].rightClick()
            XCTAssertTrue(app.menus.firstMatch.waitForExistence(timeout: 3))
            app.typeKey(.escape, modifierFlags: [])
            for name in names {
                XCTAssertTrue(list.outlineRows.containing(.staticText, identifier: name).firstMatch.isSelected,
                    "Opening a context menu must retain the selection in \(pane).")
            }
        }
    }

    @MainActor
    func testDoubleClickStillOpensFolder() throws {
        let app = makeFixtureApplication()
        app.launch()
        app.activate()
        let list = app.descendants(matching: .any).matching(identifier: "remote-browser-list").firstMatch
        XCTAssertTrue(list.staticTexts["Logs"].waitForExistence(timeout: 5))
        list.staticTexts["Logs"].doubleClick()
        XCTAssertTrue(list.staticTexts["latest.log"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testContextRefreshKeepsMultiSelectionInBothPanes() throws {
        let app = makeFixtureApplication()
        app.launchArguments += ["-AppleLanguages", "(en)"]
        app.launch()
        app.activate()
        for (pane, names) in [
            ("local-browser-list", ["Readme.md", "Second.txt"]),
            ("remote-browser-list", ["First.log", "Second.log"])
        ] {
            let list = app.descendants(matching: .any).matching(identifier: pane).firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 5))
            list.staticTexts[names[0]].click()
            XCUIElement.perform(withKeyModifiers: .command) { list.staticTexts[names[1]].click() }
            list.staticTexts[names[1]].rightClick()
            let refresh = app.menuItems["Refresh"]
            XCTAssertTrue(refresh.waitForExistence(timeout: 3))
            refresh.click()
            for name in names {
                XCTAssertTrue(list.outlineRows.containing(.staticText, identifier: name).firstMatch.isSelected,
                    "Refreshing must retain multiple selected files in \(pane).")
            }
        }
    }

    @MainActor
    func testLaunchPerformance() throws {
        throw XCTSkip("Launch performance measurement is flaky in macOS UI automation because the app does not terminate reliably between iterations.")
    }

    private func makeFixtureApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-testing-fixture"]
        app.launchEnvironment["FILEPIER_UI_LOCAL_ROOT"] = fixtureRootURL
            .appendingPathComponent("Local", isDirectory: true)
            .path(percentEncoded: false)
        app.launchEnvironment["FILEPIER_UI_REMOTE_ROOT"] = fixtureRootURL
            .appendingPathComponent("Remote", isDirectory: true)
            .path(percentEncoded: false)
        app.launchEnvironment["FILEPIER_UI_STATE_ROOT"] = fixtureRootURL
            .appendingPathComponent("State", isDirectory: true)
            .path(percentEncoded: false)
        return app
    }

    private func prepareFixtureTree(at rootURL: URL) throws {
        let fileManager = FileManager.default
        let localURL = rootURL.appendingPathComponent("Local", isDirectory: true)
        let remoteURL = rootURL.appendingPathComponent("Remote", isDirectory: true)
        let stateURL = rootURL.appendingPathComponent("State", isDirectory: true)

        try fileManager.createDirectory(at: localURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: remoteURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: stateURL, withIntermediateDirectories: true)

        try "fixture".write(
            to: localURL.appendingPathComponent("Readme.md", isDirectory: false),
            atomically: true,
            encoding: .utf8
        )
        for name in ["Second.txt", "Third.txt"] {
            try "fixture".write(to: localURL.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        for name in ["First.log", "Second.log", "Third.log"] {
            try "remote fixture".write(to: remoteURL.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }

        let logsURL = remoteURL.appendingPathComponent("Logs", isDirectory: true)
        try fileManager.createDirectory(at: logsURL, withIntermediateDirectories: true)
        try "remote fixture".write(
            to: logsURL.appendingPathComponent("latest.log", isDirectory: false),
            atomically: true,
            encoding: .utf8
        )
    }
}
