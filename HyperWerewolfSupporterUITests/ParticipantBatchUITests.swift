import XCTest

/// 一括追加だけを既存の対戦テストと独立して検証する。
final class ParticipantBatchUITests: XCTestCase {
    private let timeout: TimeInterval = 30

    /// 複数名の確定と仮名追加のキャンセルを名簿画面から検証する。
    @MainActor
    func testBulkNamesAndPlaceholderCancellation() throws {
        let app = try launch(fixture: "empty")
        tap(app.buttons["title.manageParticipants"])
        tap(app.buttons["participants.editToggle"])
        tap(app.buttons["participants.bulkAdd"])
        let input = app.textViews["batch.namesInput"]
        tap(input)
        let names = "Bulk Alice\nBulk Bob"
        input.typeText(names)
        waitFor(NSPredicate(format: "value == %@", names), element: input)
        tap(app.buttons["batch.save"])
        waitForBatchClosed(in: app)
        // List の編集モードでは削除操作が行のアクセシビリティ表現を変える場合がある。
        // 通常表示に戻し、既存の名簿フローと同じ UUID 付き行を検証する。
        tap(app.buttons["participants.editToggle"])
        waitFor(NSPredicate(format: "exists == false"), element: app.buttons["participants.bulkAdd"])
        for name in ["Bulk Alice", "Bulk Bob"] {
            waitFor(NSPredicate(format: "exists == true"), element: row(name, prefix: "participants.row.", in: app))
        }

        tap(app.buttons["participants.editToggle"])
        tap(app.buttons["participants.bulkAdd"])
        tap(app.buttons["仮名を生成"])
        tap(app.buttons["キャンセル"])
        waitForBatchClosed(in: app)
        tap(app.buttons["participants.editToggle"])
        waitFor(NSPredicate(format: "exists == false"), element: app.buttons["participants.bulkAdd"])
        for name in ["Bulk Alice", "Bulk Bob"] {
            waitFor(NSPredicate(format: "exists == true"), element: row(name, prefix: "participants.row.", in: app))
        }
        XCTAssertFalse(row("仮1", prefix: "participants.row.", in: app).exists)
    }

    /// 空席を仮名で補充して対戦を始め、対戦終了後に今回限定の名前が名簿に残らないことを確認する。
    @MainActor
    func testFillEmptySeatsWithTemporaryPlayers() throws {
        let app = try launch(fixture: "markedRoster")
        tap(app.buttons["title.startGame"])
        let input = app.textFields["setup.input"]
        tap(input)
        input.typeText("4")
        tap(app.buttons["setup.confirmInput"])
        waitFor(NSPredicate(format: "exists == false"), element: input)
        tap(app.buttons["setup.bulkAdd"])
        tap(app.buttons["batch.fillSeats"])
        tap(app.buttons["batch.save"])
        waitFor(NSPredicate(format: "exists == false"), element: app.buttons["batch.save"])
        tap(app.buttons["setup.next"])
        tap(app.buttons["discussion.end"])
        tap(app.buttons["title.manageParticipants"])
        XCTAssertTrue(row("UI Alice", prefix: "participants.row.", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(row("仮1", prefix: "participants.row.", in: app).exists)
    }

    /// テスト専用の名簿で独立して起動し、Releaseでは実際の名簿を変更しない。
    @MainActor
    private func launch(fixture: String) throws -> XCUIApplication {
        continueAfterFailure = false
        #if DEBUG
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--ui-testing", "--ui-fixture=\(fixture)"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: timeout))
        let portrait = NSPredicate { _, _ in
            !app.frame.isEmpty && app.frame.height > app.frame.width
        }
        waitFor(portrait, element: app)
        return app
        #else
        throw XCTSkip("UIテストは専用名簿を利用できる Debug で実行してください")
        #endif
    }

    /// シートとソフトウェアキーボードが消えた後にだけ名簿へ操作を戻す。
    @MainActor
    private func waitForBatchClosed(in app: XCUIApplication) {
        waitFor(NSPredicate { _, _ in
            !app.buttons["batch.save"].exists && !app.keyboards.firstMatch.exists
        }, element: app)
    }

    /// 固定時間の待機はせず、画面の操作可否・消失を条件で待つ。
    /// 失敗時は実画面と階層を保持し、保存失敗と行検索失敗を切り分ける。
    @MainActor
    private func waitFor(_ predicate: NSPredicate, element: XCUIElement,
                         file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        guard result != .completed else { return }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "一括登録の画面待機失敗"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: XCUIApplication().debugDescription)
        hierarchy.name = "一括登録のアクセシビリティ階層"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTAssertEqual(result, .completed, "UI状態を確認: \(element)", file: file, line: line)
    }

    /// 表示直後の遷移やキーボード待ちに対応し、実際に操作可能な要素だけをタップする。
    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(NSPredicate(format: "exists == true AND hittable == true AND enabled == true"),
                element: element, file: file, line: line)
        element.tap()
    }

    /// UUIDを含む識別子とラベルを併用し、プレビュー等の同名表示と混同しないようにする。
    @MainActor
    private func row(_ name: String, prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", prefix, name
        )).firstMatch
    }
}
