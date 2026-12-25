import XCTest

/// 実際のアプリを別プロセスとして起動し、主要な画面遷移と操作を検証する。
final class GameFlowUITests: XCTestCase {
    /// 名簿が空の状態で対戦を始めると警告が出て、確認後はタイトルへ戻ることを検証する。
    @MainActor
    func testCannotStartWithoutParticipants() throws {
        let app = try launchIsolatedApp()
        tap(app.buttons["title.startGame"])

        let alert = app.alerts["参加者が未登録です"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        tap(alert.buttons["確認"])
        assertHittable(app.buttons["title.startGame"])
        XCTAssertFalse(app.buttons["discussion.end"].exists)
    }

    /// 参加者登録から本人指定、初期配置、議論タイマー、終了までを実際の画面操作で確認する。
    /// 対戦終了後も同じ起動中の名簿が維持されることを検証する。
    @MainActor
    func testRegisterParticipantsAndCompleteGame() throws {
        let app = try launchIsolatedApp()
        let names = ["UI Alice", "UI Bob", "UI Carol", "UI Dave"]

        tap(app.buttons["title.manageParticipants"])
        tap(app.buttons["participants.editToggle"])
        for name in names {
            register(name, in: app)
        }
        tap(app.buttons["participants.editToggle"])

        let yourRow = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        yourRow.press(forDuration: 0.8)
        waitForValue("あなた", of: yourRow)
        XCTAssertFalse(app.textFields["participants.nameInput"].exists, "長押しで名前編集が開かないこと")

        // 標準のナビゲーションバーの戻るボタンを使う。文言はOSや言語で異なるため依存しない。
        let navBar = app.navigationBars["参加者登録"]
        let back = navBar.buttons.matching(NSPredicate(
            format: "identifier != %@ AND identifier != %@", "participants.editToggle", "participants.add"
        )).firstMatch
        tap(back)
        tap(app.buttons["title.startGame"])

        let countField = app.textFields["setup.input"]
        tap(countField)
        countField.typeText("4")
        tap(app.buttons["setup.confirmInput"])

        let next = app.buttons["setup.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertFalse(next.isEnabled, "本人だけでは対戦を開始できないこと")

        for name in names.dropFirst() {
            let participant = row(named: name, prefix: "setup.row.", listID: "setup.list", in: app)
            tap(participant)
            waitForValue("選択済み", of: participant)
        }

        XCTAssertTrue(next.isEnabled, "必要人数を選んだら対戦を開始できること")
        tap(next)
        let end = app.buttons["discussion.end"]
        assertHittable(end)

        // 長押しとタップの役割分担、撤回・再CO・削除確認の主要導線を検証する。
        try exerciseCOManagement(in: app, playerName: names[0], targetName: names[1])

        // タイマーは秒数の厳密な計算ではなく、開始・一時停止・停止のUI操作を確認する。
        let toggle = app.buttons["discussion.timer.toggle"]
        waitForLabel("開始", of: toggle)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)
        tap(toggle)
        waitForLabel("開始", of: toggle)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)
        tap(app.buttons["discussion.timer.stop"])
        waitForLabel("開始", of: toggle)

        tap(end)
        assertHittable(app.buttons["title.startGame"])
        XCTAssertFalse(end.exists, "終了した対戦の画面が残っていないこと")

        // 名簿は対戦セッションとは別に保持されているため、再度開いても本人指定が残る。
        tap(app.buttons["title.manageParticipants"])
        let saved = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        waitForValue("あなた", of: saved)
    }

    /// 通常タップでCOし、長押しから撤回・再CO・誤登録削除を操作する。
    /// 占いのドラッグ・確認ダイアログのキャンセル・撤回による判定の保持も実画面から検証する。
    @MainActor
    private func exerciseCOManagement(in app: XCUIApplication, playerName: String, targetName: String) throws {
        let seat = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "discussion.seat.", playerName
        )).firstMatch
        assertHittable(seat)
        tap(app.buttons["discussion.role.fortune"])
        tap(seat)
        waitForValue("占い師 CO", of: seat)
        // CO登録後の短いタップで管理ペインを開かないことを確認する。
        tap(seat)
        XCTAssertFalse(app.buttons["co.done"].exists)
        waitForValue("占い師 CO", of: seat)

        // 実際の座席間ドラッグで判定を入力し、長押しと競合しないことを確認する。
        let target = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "discussion.seat.", targetName
        )).firstMatch
        assertHittable(target)
        tap(app.buttons["discussion.action.白"])
        // 短時間だけ静止して指を離しても、期限前に長押しが成立しないこと。
        seat.press(forDuration: 0.2)
        XCTAssertFalse(app.buttons["co.done"].exists, "0.5秒未満ではペインを開かないこと")
        // 長押しのしきい値に達する前に移動して、ペインを開かず占い結果を登録する。
        seat.press(forDuration: 0.15, thenDragTo: target)
        waitForValue("U○", of: target)
        XCTAssertFalse(app.buttons["co.done"].exists)

        // 黒の入力モードのままCOを撤回でき、長押し後に移動しても既存の白結果を上書きしない。
        tap(app.buttons["discussion.action.黒"])
        let seatFrame = seat.frame
        seat.press(forDuration: 0.9, thenDragTo: target)
        let pane = app.descendants(matching: .any).matching(identifier: "co.pane").firstMatch
        XCTAssertTrue(pane.waitForExistence(timeout: 10), "右側のCO管理ペインが開くこと")
        let done = app.buttons["co.done"]
        assertHittable(done)
        waitForLabel("完了", of: done)
        assertCOElementWithinScreen(done, in: app)
        // AXコンテナの幅は実際の描画幅と一致しない場合があるため、固定値ではなく操作領域を確認する。
        XCTAssertGreaterThan(done.frame.midX, app.frame.midX, "完了ボタンは画面の右側に表示する")
        XCTAssertFalse(app.buttons["discussion.end"].isEnabled, "ペイン表示中は対戦終了を無効にする")
        let note = app.staticTexts["co.note.fortune"]
        revealCOElement(note, in: app)
        waitForLabel("撤回しても過去の結果は保持されます。", of: note)
        saveCOScreenshot(in: app, name: "CO管理・撤回前の説明文")
        let withdraw = app.buttons["co.withdraw.fortune"]
        revealCOElement(withdraw, in: app)
        waitForLabel("COを撤回する", of: withdraw)
        tap(withdraw)
        let reactivate = app.buttons["co.reactivate.fortune"]
        revealCOElement(reactivate, in: app)
        waitForLabel("再COする", of: reactivate)
        revealCOElement(note, in: app)
        waitForLabel("撤回済みの結果を確認できます。再COすると結果入力ができます。", of: note)
        saveCOScreenshot(in: app, name: "CO管理・撤回後の説明文")
        tap(done)
        waitForValue("占い師 撤回済み", of: seat)
        XCTAssertFalse(pane.exists, "完了でペインが閉じること")
        XCTAssertEqual(seat.frame.minX, seatFrame.minX, accuracy: 1)
        XCTAssertEqual(seat.frame.minY, seatFrame.minY, accuracy: 1)
        XCTAssertEqual(seat.frame.width, seatFrame.width, accuracy: 1)
        XCTAssertEqual(seat.frame.height, seatFrame.height, accuracy: 1)
        XCTAssertTrue(app.buttons["discussion.end"].isEnabled, "閉じると対戦操作に戻れること")
        waitForValue("U○(撤)", of: target)

        seat.press(forDuration: 0.9)
        tapCOAction(app.buttons["co.reactivate.fortune"], in: app)
        let delete = app.buttons["co.delete.fortune"]
        revealCOElement(delete, in: app)
        waitForLabel("誤登録として削除する", of: delete)
        tapCOAction(delete, in: app)
        let confirmation = app.alerts["誤登録を削除しますか？"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        tap(confirmation.buttons["キャンセル"])
        revealCOElement(app.buttons["co.withdraw.fortune"], in: app)
        tapCOAction(delete, in: app)
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        tap(confirmation.buttons["削除"])
        XCTAssertTrue(app.staticTexts["登録されたCOはありません。"].waitForExistence(timeout: 10))
        tap(app.buttons["co.done"])
        // 役職が消えた状態では同じ役職を改めて登録できることを確認する。
        tap(seat)
        waitForValue("占い師 CO", of: seat)
    }

    /// ペイン内のボタンをスクロールで表示し、操作できる状態を確認してからタップする。
    @MainActor
    private func tapCOAction(_ button: XCUIElement, in app: XCUIApplication) {
        revealCOElement(button, in: app)
        tap(button)
    }

    /// 端末の幅に依存せず、ボタンや説明文の領域がスクロール領域と画面内に収まるまで探索する。
    @MainActor
    private func revealCOElement(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews["co.content"]
        for _ in 0..<4 where !isCOElementVisible(element, in: scroll, app: app) {
            if scroll.exists { scroll.swipeUp() }
        }
        for _ in 0..<4 where !isCOElementVisible(element, in: scroll, app: app) {
            if scroll.exists { scroll.swipeDown() }
        }
        XCTAssertTrue(isCOElementVisible(element, in: scroll, app: app),
                      "スクロールで要素全体を確認できること: \(element)")
        assertCOElementWithinScreen(element, in: app)
    }

    /// スクロール領域の境界と要素の位置を比較し、画面外や固定ヘッダーの裏に隠れていないかを調べる。
    @MainActor
    private func isCOElementVisible(_ element: XCUIElement, in scroll: XCUIElement, app: XCUIApplication) -> Bool {
        guard element.exists, scroll.exists else { return false }
        let frame = element.frame
        let viewport = scroll.frame.intersection(app.frame).insetBy(dx: -1, dy: -1)
        return !frame.isEmpty && viewport.contains(frame)
    }

    /// コンテナの設計幅ではなく、個々の要素のアクセシビリティ領域が画面内にあることを検証する。
    @MainActor
    private func assertCOElementWithinScreen(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.exists)
        let frame = element.frame
        XCTAssertFalse(frame.isEmpty, "要素の表示領域があること")
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(frame),
                      "ボタンや説明文が画面外にはみ出さないこと: \(element)")
    }

    /// AX領域の検証だけでは文字の欠けを厳密に検出できないため、目視確認用の画面を結果に保存する。
    @MainActor
    private func saveCOScreenshot(in app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Debug のテスト起動フラグを渡して空の専用名簿で開始する。Release 構成では実データ保護のため実行しない。
    @MainActor
    private func launchIsolatedApp() throws -> XCUIApplication {
        continueAfterFailure = false
        #if DEBUG
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        assertHittable(app.buttons["title.startGame"])
        return app
        #else
        throw XCTSkip("UIテストは専用名簿を利用できる Debug で実行してください")
        #endif
    }

    /// 参加者追加シートに入力し、保存によってシートが閉じるまで待つ。
    @MainActor
    private func register(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["participants.add"])
        let field = app.textFields["participants.nameInput"]
        tap(field)
        field.typeText(name)
        tap(app.buttons["participants.saveName"])
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed, "名前入力シートが閉じること")
    }

    /// UUID を含む行識別子と入力した名前を組み合わせて行を探す。小さい画面では一覧をスクロールする。
    @MainActor
    private func row(named name: String, prefix: String, listID: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", prefix, name
        )).firstMatch
        let list = app.descendants(matching: .any).matching(identifier: listID).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), "参加者一覧が表示されること")
        // 一覧の現在のスクロール位置は決め打ちせず、上下をそれぞれ最大4回探索する。
        for _ in 0..<4 where !element.exists || !element.isHittable {
            list.swipeDown()
        }
        for _ in 0..<4 where !element.exists || !element.isHittable {
            list.swipeUp()
        }
        assertHittable(element)
        return element
    }

    /// 画面遷移・シート表示の完了を待ち、操作可能な要素だけをタップする。
    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        assertHittable(element, file: file, line: line)
        element.tap()
    }

    /// 要素が存在し、操作できる状態になるまで待つ。固定時間の sleep に依存しない。
    @MainActor
    private func assertHittable(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                       "画面上で操作可能になること: \(element)", file: file, line: line)
    }

    /// ボタンのアクセシビリティラベルが期待する状態名になるまで待つ。
    @MainActor
    private func waitForLabel(_ label: String, of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                       "ラベルが \(label) になること", file: file, line: line)
    }

    /// 参加者の本人指定や選択状態がアクセシビリティ値に反映されるまで待つ。
    @MainActor
    private func waitForValue(_ value: String, of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed,
                       "値が \(value) になること", file: file, line: line)
    }
}
