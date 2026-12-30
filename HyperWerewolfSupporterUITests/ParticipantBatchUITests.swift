import XCTest

/// 一括追加と初期配置の操作を、議論画面の長い対戦テストから独立して検証する。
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
        tap(app.buttons["regulation.next"])
        XCTAssertFalse(app.textFields["setup.input"].exists, "人数入力シートは使用しない")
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

    /// 名前チップの任意配置、席移動、交換、未配置への戻し、タップ代替と配役設定からの復帰を実画面で検証する。
    @MainActor
    func testSeatDragPlacementAndReturnFromRegulation() throws {
        let app = try launch(fixture: "markedRoster")
        tap(app.buttons["title.startGame"])
        tap(app.buttons["regulation.next"])
        let next = app.buttons["setup.next"]
        waitFor(NSPredicate(format: "enabled == false"), element: next)
        let bob = setupRow("UI Bob", in: app)
        let left = seat(1, in: app)
        let top = seat(2, in: app)
        let right = seat(3, in: app)

        drag(bob, to: right)
        waitSeat("UI Bob", at: right)
        waitSeat("未配置", at: left)
        drag(right, to: left)
        waitSeat("UI Bob", at: left)
        waitSeat("未配置", at: right)

        // 未配置の参加者による置換では、もとの人が候補に残る。
        drag(setupRow("UI Carol", in: app), to: left)
        waitSeat("UI Carol", at: left)
        drag(setupRow("UI Bob", in: app), to: top)
        waitSeat("UI Bob", at: top)
        drag(left, to: top)
        waitSeat("UI Bob", at: left)
        waitSeat("UI Carol", at: top)

        // 本人固定席への無効ドロップと一覧への解除は、それ以外の席を変えない。
        let fixed = seat(0, in: app)
        drag(top, to: fixed)
        waitSeat("UI Alice、あなた、固定席", at: fixed)
        waitSeat("UI Carol", at: top)
        let returnDrop = app.descendants(matching: .any).matching(identifier: "setup.returnDrop").firstMatch
        drag(top, to: returnDrop)
        waitSeat("未配置", at: top)
        waitSeat("UI Bob", at: left)

        // 名簿順とは異なる席順にして、復帰時の再自動配置でもテストが誤って成功しないようにする。
        tap(setupRow("UI Dave", in: app))
        waitSeat("UI Dave", at: top)
        tap(setupRow("UI Carol", in: app))
        waitSeat("UI Carol", at: right)
        waitFor(NSPredicate(format: "enabled == true"), element: next)

        let back = app.navigationBars["初期配置"].buttons.matching(NSPredicate(
            format: "identifier != %@", "setup.next"
        )).firstMatch
        tap(back)
        waitFor(NSPredicate(format: "exists == false"), element: next)
        tap(app.buttons["regulation.next"])
        // 復帰後の画面が操作可能になるまで待ち、pop前の座席要素ではなく新しい階層を検索する。
        waitFor(NSPredicate(format: "exists == true"), element: app.navigationBars["初期配置"])
        let restoredNext = app.buttons["setup.next"]
        waitSeat("UI Bob", at: seat(1, in: app))
        waitSeat("UI Dave", at: seat(2, in: app))
        waitSeat("UI Carol", at: seat(3, in: app))
        tap(restoredNext)

        // 4人卓の本人は下、席2は左、席3は上、席4は右。表示順ではなく席順で引き継がれる。
        let seated = ["UI Alice", "UI Bob", "UI Dave", "UI Carol"].map {
            row($0, prefix: "discussion.seat.", in: app)
        }
        for player in seated {
            waitFor(NSPredicate(format: "exists == true AND hittable == true"), element: player)
        }
        XCTAssertLessThan(seated[1].frame.midX, seated[0].frame.midX)
        XCTAssertLessThan(seated[2].frame.midY, seated[0].frame.midY)
        XCTAssertGreaterThan(seated[3].frame.midX, seated[0].frame.midX)
        tap(app.buttons["discussion.end"])
    }

    /// 候補チップがスクロール領域外の場合は、同じUUID付き行が操作可能になるまで探索する。
    @MainActor
    private func setupRow(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let element = row(name, prefix: "setup.row.", in: app)
        let list = app.descendants(matching: .any).matching(identifier: "setup.list").firstMatch
        waitFor(NSPredicate(format: "exists == true"), element: list)
        for _ in 0..<4 where !element.exists || !element.isHittable { list.swipeUp() }
        for _ in 0..<4 where !element.exists || !element.isHittable { list.swipeDown() }
        waitFor(NSPredicate(format: "exists == true AND hittable == true"), element: element)
        return element
    }

    /// 座席番号は固定のアクセシビリティ識別子で取得する。名前が変わっても検索対象は同じ座席とする。
    @MainActor
    private func seat(_ index: Int, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "setup.seat.\(index)").firstMatch
    }

    /// ドロップ処理の非同期なモデル更新を待ち、表示された参加者名で成功を判定する。
    @MainActor
    private func waitSeat(_ value: String, at seat: XCUIElement,
                          file: StaticString = #filePath, line: UInt = #line) {
        waitFor(NSPredicate(format: "exists == true AND value == %@", value), element: seat, file: file, line: line)
    }

    /// ネイティブのドラッグ認識を通し、実際のドロップ先の中心で指を離す。
    @MainActor
    private func drag(_ source: XCUIElement, to target: XCUIElement,
                      file: StaticString = #filePath, line: UInt = #line) {
        let ready = NSPredicate(format: "exists == true AND hittable == true")
        waitFor(ready, element: source, file: file, line: line)
        waitFor(ready, element: target, file: file, line: line)
        source.press(forDuration: 1, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.3)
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
        screenshot.name = "参加者・初期配置の画面待機失敗"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: XCUIApplication().debugDescription)
        hierarchy.name = "参加者・初期配置のアクセシビリティ階層"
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
