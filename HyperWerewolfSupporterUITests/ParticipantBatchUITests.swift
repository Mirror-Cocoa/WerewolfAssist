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
        input.typeText("Bulk Alice\nBulk Bob")
        tap(app.buttons["batch.save"])
        waitFor(NSPredicate(format: "exists == false"), element: app.buttons["batch.save"])
        XCTAssertTrue(row("Bulk Alice", prefix: "participants.row.", in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(row("Bulk Bob", prefix: "participants.row.", in: app).waitForExistence(timeout: timeout))

        tap(app.buttons["participants.bulkAdd"])
        tap(app.buttons["仮名を生成"])
        tap(app.buttons["キャンセル"])
        waitFor(NSPredicate(format: "exists == false"), element: app.buttons["batch.save"])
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

    /// 固定時間の待機はせず、画面の操作可否・消失を条件で待つ。
    @MainActor
    private func waitFor(_ predicate: NSPredicate, element: XCUIElement,
                         file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "UI状態を確認: \(element)", file: file, line: line)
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
