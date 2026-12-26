import XCTest

/// 実際のアプリを別プロセスとして起動し、主要な画面遷移と操作を検証する。
final class GameFlowUITests: XCTestCase {
    /// CIと実機に共通のUI状態待機上限。条件成立時は直ちに次の操作へ進む。
    private let uiWaitTimeout: TimeInterval = 30

    /// 名簿が空の状態で対戦を始めると警告が出て、確認後はタイトルへ戻ることを検証する。
    @MainActor
    func testCannotStartWithoutParticipants() throws {
        let app = try launchIsolatedApp()
        tap(app.buttons["title.startGame"])

        let alert = app.alerts["参加者が未登録です"]
        XCTAssertTrue(alert.waitForExistence(timeout: uiWaitTimeout))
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
        XCTAssertTrue(next.waitForExistence(timeout: uiWaitTimeout))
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
        let seat = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "discussion.seat.", names[0]
        )).firstMatch
        assertHittable(seat)

        // 縦持ちの固定フッターと結果表を操作しても座席位置が変わらないことを検証する。
        verifyPortraitDashboard(in: app, seat: seat)

        // 長押しとタップの役割分担、撤回・再CO・削除確認の主要導線を検証する。
        try exerciseCOManagement(in: app, playerName: names[0], targetName: names[1])

        // タイマーは秒数の厳密な計算ではなく、開始・一時停止・停止のUI操作を確認する。
        let toggle = app.buttons["discussion.timer.toggle"]
        waitForLabel("開始", of: toggle)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)

        // 稼働中に横向きへ回転しても対戦とタイマーを維持し、広い領域では盤面と結果表を左右に並べる。
        verifyLandscapeDashboard(in: app, seat: seat)
        waitForValue("占い師 CO", of: seat)
        waitForLabel("一時停止", of: toggle)
        tap(toggle)
        waitForLabel("開始", of: toggle)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)
        tap(app.buttons["discussion.timer.stop"])
        waitForLabel("開始", of: toggle)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(in: app, landscape: false), "縦向きに戻れること")
        assertHittable(end)
        assertHittable(seat)
        waitForValue("占い師 CO", of: seat)
        tap(end)
        assertHittable(app.buttons["title.startGame"])
        XCTAssertFalse(end.exists, "終了した対戦の画面が残っていないこと")

        // 名簿は対戦セッションとは別に保持されているため、再度開いても本人指定が残る。
        tap(app.buttons["title.manageParticipants"])
        let saved = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        waitForValue("あなた", of: saved)
    }

    /// 縦画面で机・結果表・役職フッターが共存し、役職変更や結果表スクロールで盤面を再配置しないこと。
    @MainActor
    private func verifyPortraitDashboard(in app: XCUIApplication, seat: XCUIElement) {
        XCTAssertGreaterThan(app.frame.height, app.frame.width, "縦向きに対応すること")
        let fortune = app.buttons["discussion.role.fortune"]
        let spirit = app.buttons["discussion.role.spirit"]
        let hunter = app.buttons["discussion.role.hunter"]
        let initialFrame = seat.frame
        // アイコンを絵文字に変更しても、読み上げ用の役職名と操作用の識別子を維持する。
        for (button, roleName) in [(fortune, "占い師"), (spirit, "霊能者"), (hunter, "狩人")] {
            assertHittable(button)
            waitForLabel(roleName, of: button)
            assertElementWithinScreen(button, in: app)
            XCTAssertGreaterThan(button.frame.minY, initialFrame.maxY, "役職フッターが盤面より下にあること")
        }

        // CO登録を伴わないモード変更と結果表の横スクロールを行う。
        tap(spirit)
        assertSameFrame(seat.frame, initialFrame)

        // 画面幅が小さい場合でも最後の役職へ横スクロールでアクセスできること。
        let toolbar = app.scrollViews["discussion.roleToolbar"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: uiWaitTimeout))
        let wolf = app.buttons["discussion.role.werewolf"]
        if !wolf.isHittable || !app.frame.contains(wolf.frame) { toolbar.swipeLeft() }
        assertHittable(wolf)
        tap(wolf)
        assertSameFrame(seat.frame, initialFrame)
        if !fortune.isHittable || !app.frame.contains(fortune.frame) { toolbar.swipeRight() }
        assertHittable(fortune)
        tap(fortune)
        assertSameFrame(seat.frame, initialFrame)
        let results = app.scrollViews["discussion.results"]
        XCTAssertTrue(results.waitForExistence(timeout: uiWaitTimeout), "結果表が独立したスクロール領域にあること")
        let footerFrame = fortune.frame
        results.swipeLeft()
        assertSameFrame(seat.frame, initialFrame)
        assertHittable(fortune)
        assertSameFrame(fortune.frame, footerFrame)
        results.swipeRight()
        saveScreenshot(in: app, name: "議論画面・縦向き")
    }

    /// 横長の利用可能領域でも盤面・役職フッター・結果表が使え、対戦自体は同じまま維持されること。
    @MainActor
    private func verifyLandscapeDashboard(in app: XCUIApplication, seat: XCUIElement) {
        XCUIDevice.shared.orientation = .landscapeRight
        // iPhoneは片側の横向きを維持するため、端末回転方向と画面方向の違いに応じて反対側も試す。
        if !waitForOrientation(in: app, landscape: true) {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        XCTAssertTrue(waitForOrientation(in: app, landscape: true), "従来の横向きにも対応すること")
        assertHittable(seat)
        let fortune = app.buttons["discussion.role.fortune"]
        assertHittable(fortune)
        assertElementWithinScreen(fortune, in: app)
        XCTAssertLessThan(seat.frame.midX, app.frame.midX, "横向きでは盤面を左側に配置")
        let results = app.scrollViews["discussion.results"]
        XCTAssertTrue(results.waitForExistence(timeout: uiWaitTimeout))
        saveScreenshot(in: app, name: "議論画面・横向き")

        // 横長画面では同じCO管理が右側に開き、開閉後も座席とタイマーの状態が維持される。
        let seatFrame = seat.frame
        seat.press(forDuration: 0.9)
        let done = app.buttons["co.done"]
        assertHittable(done)
        assertElementWithinScreen(done, in: app)
        XCTAssertGreaterThan(done.frame.midX, app.frame.midX, "横長では右側のCO管理を維持する")
        XCTAssertFalse(app.buttons["discussion.end"].isEnabled)
        saveScreenshot(in: app, name: "CO管理・横向き右ペイン")
        tap(done)
        assertHittable(seat)
        assertSameFrame(seat.frame, seatFrame)
        XCTAssertTrue(app.buttons["discussion.end"].isEnabled)
    }

    /// 回転アニメーションの完了を固定待ち時間ではなくアプリの表示領域の変化で判定する。
    @MainActor
    private func waitForOrientation(in app: XCUIApplication, landscape: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate { _, _ in
            let frame = app.frame
            guard !frame.isEmpty, !frame.isInfinite,
                  frame.origin.x.isFinite, frame.origin.y.isFinite,
                  frame.width.isFinite, frame.height.isFinite else { return false }
            return landscape ? frame.width > frame.height : frame.height > frame.width
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: app)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// 浮動小数の丸めを許容し、座席やフッターの位置と大きさが変わらないことを検証する。
    @MainActor
    private func assertSameFrame(_ actual: CGRect, _ expected: CGRect,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1, file: file, line: line)
    }

    /// 通常タップでCOし、長押しから撤回・再CO・誤登録削除を操作する。
    /// 占いのドラッグ・確認ダイアログのキャンセル・撤回による判定の保持も実画面から検証する。
    @MainActor
    private func exerciseCOManagement(in app: XCUIApplication, playerName: String, targetName: String) throws {
        let seat = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "discussion.seat.", playerName
        )).firstMatch
        assertHittable(seat)
        let beforeCO = seat.frame
        tap(app.buttons["discussion.role.fortune"])
        tap(seat)
        waitForValue("占い師 CO", of: seat)
        assertSameFrame(seat.frame, beforeCO)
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
        XCTAssertTrue(pane.waitForExistence(timeout: uiWaitTimeout), "下端のCO管理ペインが開くこと")
        let done = app.buttons["co.done"]
        assertHittable(done)
        waitForLabel("完了", of: done)
        assertElementWithinScreen(done, in: app)
        // AXコンテナのframeは実際の描画領域と一致しない場合があるので、固定高ではなく操作領域を検証する。
        // 本人は一番下の座席。完了・撤回ボタンなど、実際に操作する要素がその下にあることを確認する。
        XCTAssertGreaterThanOrEqual(done.frame.minY, seatFrame.maxY - 1, "縦持ちではCO管理を机より下に表示する")
        let scroll = app.scrollViews["co.content"]
        XCTAssertTrue(scroll.waitForExistence(timeout: uiWaitTimeout))
        saveScreenshot(in: app, name: "CO管理・縦向きボトムシート")
        XCTAssertFalse(app.buttons["discussion.end"].isEnabled, "ペイン表示中は対戦終了を無効にする")
        XCTAssertFalse(app.buttons["discussion.role.fortune"].isHittable, "背後の役職入力を無効にする")
        let note = app.staticTexts["co.note.fortune"]
        revealCOElement(note, in: app)
        waitForLabel("撤回しても過去の結果は保持されます。", of: note)
        saveScreenshot(in: app, name: "CO管理・撤回前の説明文")
        let withdraw = app.buttons["co.withdraw.fortune"]
        revealCOElement(withdraw, in: app)
        XCTAssertGreaterThanOrEqual(withdraw.frame.minY, seatFrame.maxY - 1)
        waitForLabel("COを撤回する", of: withdraw)
        tap(withdraw)
        let reactivate = app.buttons["co.reactivate.fortune"]
        revealCOElement(reactivate, in: app)
        waitForLabel("再COする", of: reactivate)
        revealCOElement(note, in: app)
        waitForLabel("撤回済みの結果を確認できます。再COすると結果入力ができます。", of: note)
        saveScreenshot(in: app, name: "CO管理・撤回後の説明文")
        tap(done)
        waitForValue("占い師 撤回済み", of: seat)
        XCTAssertFalse(pane.exists, "完了でペインが閉じること")
        assertSameFrame(seat.frame, seatFrame)
        XCTAssertTrue(app.buttons["discussion.end"].isEnabled, "閉じると対戦操作に戻れること")
        waitForValue("U○(撤)", of: target)

        seat.press(forDuration: 0.9)
        tapCOAction(app.buttons["co.reactivate.fortune"], in: app)
        let delete = app.buttons["co.delete.fortune"]
        revealCOElement(delete, in: app)
        waitForLabel("誤登録として削除する", of: delete)
        tapCOAction(delete, in: app)
        let confirmation = app.alerts["誤登録を削除しますか？"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: uiWaitTimeout))
        tap(confirmation.buttons["キャンセル"])
        revealCOElement(app.buttons["co.withdraw.fortune"], in: app)
        tapCOAction(delete, in: app)
        XCTAssertTrue(confirmation.waitForExistence(timeout: uiWaitTimeout))
        tap(confirmation.buttons["削除"])
        XCTAssertTrue(app.staticTexts["登録されたCOはありません。"].waitForExistence(timeout: uiWaitTimeout))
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
        assertElementWithinScreen(element, in: app)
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
    private func assertElementWithinScreen(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.exists)
        let frame = element.frame
        XCTAssertFalse(frame.isEmpty, "要素の表示領域があること")
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(frame),
                      "ボタンや説明文が画面外にはみ出さないこと: \(element)")
    }

    /// AX領域の検証だけでは文字の欠けを厳密に検出できないため、画面構成とCOペインの目視確認用画像を残す。
    @MainActor
    private func saveScreenshot(in app: XCUIApplication, name: String) {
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
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--ui-testing"]
        app.launch()
        // 実機では起動直後にアクセシビリティ要素が見つかっても座標が未確定の場合がある。
        // フォアグラウンドと縦向きの表示領域が確定してからボタンの操作可否を確認する。
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: uiWaitTimeout), "アプリがフォアグラウンドで起動すること")
        XCTAssertTrue(waitForOrientation(in: app, landscape: false, timeout: uiWaitTimeout), "縦持ちで起動できること")
        assertHittable(app.buttons["title.startGame"])
        return app
        #else
        throw XCTSkip("UIテストは専用名簿を利用できる Debug で実行してください")
        #endif
    }

    /// 参加者追加シートに入力し、文字列が反映されてから保存する。シートが閉じることも検証する。
    @MainActor
    private func register(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["participants.add"])
        let field = app.textFields["participants.nameInput"]
        tap(field)
        field.typeText(name)
        // CIで入力イベントの反映が遅れる場合も、期待する氏名が表示されるまで保存操作に進まない。
        waitForValue(name, of: field)
        tap(app.buttons["participants.saveName"])
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)
        assertWaitCompleted(closed, message: "名前入力シートが閉じること")
    }

    /// UUID を含む行識別子と入力した名前を組み合わせて行を探す。既に見える行には不要なAX探索やスクロールをしない。
    @MainActor
    private func row(named name: String, prefix: String, listID: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", prefix, name
        )).firstMatch
        let list = app.descendants(matching: .any).matching(identifier: listID).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: uiWaitTimeout), "参加者一覧が表示されること")
        let ready = interactionPredicate(for: element)
        if ready.evaluate(with: element) { return element }

        // 一覧の現在のスクロール位置は決め打ちせず、上下をそれぞれ最大4回探索する。
        for _ in 0..<4 {
            list.swipeDown()
            if ready.evaluate(with: element) { return element }
        }
        for _ in 0..<4 {
            list.swipeUp()
            if ready.evaluate(with: element) { return element }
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

    /// 座標が未確定の要素には操作可否を問い合わせず、存在・表示領域・操作可能性の順に判定する条件を作る。
    @MainActor
    private func interactionPredicate(for element: XCUIElement) -> NSPredicate {
        NSPredicate { _, _ in
            guard element.exists else { return false }
            let frame = element.frame
            // 座標が未確定の要素に isHittable を問い合わせると、XCUITest 自体がエラーになることがある。
            guard !frame.isEmpty, !frame.isInfinite,
                  frame.origin.x.isFinite, frame.origin.y.isFinite,
                  frame.width.isFinite, frame.height.isFinite else { return false }
            return element.isHittable
        }
    }

    /// 要素が画面上で操作可能になるまで待つ。操作できない状態のままなら失敗とする。
    @MainActor
    private func assertHittable(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: interactionPredicate(for: element), object: element)
        assertWaitCompleted(ready, message: "画面上で操作可能になること: \(element)", file: file, line: line)
    }

    /// ボタンのアクセシビリティラベルが期待する状態名になるまで待つ。
    @MainActor
    private func waitForLabel(_ label: String, of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        assertWaitCompleted(ready, message: "ラベルが \(label) になること", file: file, line: line)
    }

    /// 文字入力や参加者の選択状態が期待するアクセシビリティ値になるまで待つ。
    @MainActor
    private func waitForValue(_ value: String, of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        assertWaitCompleted(ready, message: "値が \(value) になること", file: file, line: line)
    }

    /// CIや実機の処理遅延を考慮して共通の上限まで待つ。未達なら画面を記録して必ず失敗とする。
    /// 条件が成立した時点で終了するため、正常な実行に固定の待ち時間を追加しない。
    @MainActor
    private func assertWaitCompleted(_ expectation: XCTestExpectation, message: @autoclosure () -> String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let result = XCTWaiter().wait(for: [expectation], timeout: uiWaitTimeout)
        guard result != .completed else { return }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "画面待機失敗"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(result, .completed, message(), file: file, line: line)
    }
}
