import XCTest

/// 実際のアプリを別プロセスとして起動し、主要な画面遷移と操作を検証する。
final class GameFlowUITests: XCTestCase {
    /// CIと実機に共通のUI状態待機上限。条件成立時は直ちに次の操作へ進む。
    private let uiWaitTimeout: TimeInterval = 30

    /// アプリの Debug 起動引数と対応する、各テストの初期状態。
    private enum Fixture: String {
        case empty, roster, markedRoster, readySetup, resultTable
    }

    private let names = ["UI Alice", "UI Bob", "UI Carol", "UI Dave"]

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

    /// 空の名簿から実際の入力・保存を4回行い、画面を開き直しても全員が保持されることを検証する。
    @MainActor
    func testRegisterParticipants() throws {
        let app = try launchIsolatedApp()
        tap(app.buttons["title.manageParticipants"])
        let edit = app.buttons["participants.editToggle"]
        tap(edit)
        waitForLabel("完了", of: edit)
        for name in names {
            register(name, in: app)
        }
        tap(edit)
        waitForLabel("追加・削除", of: edit)
        returnToTitleFromParticipants(in: app)
        tap(app.buttons["title.manageParticipants"])
        for name in names {
            let saved = row(named: name, prefix: "participants.row.", listID: "participants.list", in: app)
            waitForValue("未指定", of: saved)
        }
    }

    /// 登録済み・本人未指定の名簿で、長押しだけで本人指定でき、再表示後も保持されることを検証する。
    @MainActor
    func testMarkYourself() throws {
        let app = try launchIsolatedApp(fixture: .roster)
        tap(app.buttons["title.manageParticipants"])
        let yourRow = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        waitForValue("未指定", of: yourRow)
        yourRow.press(forDuration: 0.8)
        waitForValue("あなた", of: yourRow)
        XCTAssertFalse(app.textFields["participants.nameInput"].exists, "長押しで名前編集が開かないこと")
        returnToTitleFromParticipants(in: app)
        tap(app.buttons["title.manageParticipants"])
        let saved = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        waitForValue("あなた", of: saved)
    }

    /// 本人指定済みの名簿から、レギュレーション設定・座席選択・対戦開始・終了・名簿保持の主要遷移を実画面で検証する。
    @MainActor
    func testSelectParticipantsAndCompleteGame() throws {
        let app = try launchIsolatedApp(fixture: .markedRoster)
        tap(app.buttons["title.startGame"])
        let count = app.staticTexts["regulation.total.count"]
        waitForLabel("4人", of: count)
        tap(app.buttons["regulation.next"])
        XCTAssertFalse(app.textFields["setup.input"].exists, "初期配置では人数ダイアログを廃止する")

        let next = app.buttons["setup.next"]
        waitForEnabled(false, of: next)
        for name in names.dropFirst() {
            let participant = row(named: name, prefix: "setup.row.", listID: "setup.list", in: app)
            tap(participant)
            waitForValue("選択済み", of: participant)
        }
        waitForEnabled(true, of: next)
        tap(next)
        let end = app.buttons["discussion.end"]
        assertHittable(end)
        assertHittable(discussionSeat(named: names[0], in: app))
        tap(end)
        assertHittable(app.buttons["title.startGame"])
        XCTAssertFalse(end.exists, "終了した対戦の画面が残っていないこと")

        // 名簿は対戦セッションとは別に保持されている。
        tap(app.buttons["title.manageParticipants"])
        let saved = row(named: names[0], prefix: "participants.row.", listID: "participants.list", in: app)
        waitForValue("あなた", of: saved)
    }

    /// 卓人数と配役人数の不一致をUIで通知・制限し、配置から戻ってもカスタム設定を保持する。
    @MainActor
    func testRegulationCustomRosterAndBack() throws {
        let app = try launchIsolatedApp(fixture: .markedRoster)
        tap(app.buttons["title.startGame"])
        let next = app.buttons["regulation.next"]
        let total = app.staticTexts["regulation.total.count"]
        let villager = app.staticTexts["regulation.role.villager.count"]
        let difference = app.staticTexts["regulation.difference"]
        let roleMinus = app.buttons["regulation.role.villager.minus"]
        let rolePlus = app.buttons["regulation.role.villager.plus"]
        let mode = app.staticTexts["regulation.mode"]
        waitForLabel("4人", of: total)
        waitForEnabled(false, of: rolePlus)
        tap(app.buttons["regulation.total.plus"])
        waitForLabel("5人", of: total)
        waitForLabel("おすすめ配役", of: mode)
        waitForLabel("3人", of: villager)

        tap(roleMinus)
        waitForLabel("カスタム配役", of: mode)
        waitForLabel("空き1人", of: difference)
        waitForEnabled(false, of: next)
        tap(app.buttons["regulation.total.minus"])
        waitForLabel("4人", of: total)
        waitForLabel("2人", of: villager)
        waitForEnabled(true, of: next)
        tap(roleMinus)
        tap(app.buttons["regulation.total.plus"])
        waitForLabel("空き2人", of: difference)
        tap(rolePlus)
        tap(rolePlus)
        waitForEnabled(true, of: next)
        tap(app.buttons["regulation.total.minus"])
        waitForLabel("過剰1人", of: difference)
        waitForEnabled(false, of: rolePlus)
        waitForEnabled(false, of: next)
        tap(roleMinus)
        tap(next)
        let setupNext = app.buttons["setup.next"]
        waitForEnabled(false, of: setupNext)
        let back = app.navigationBars["初期配置"].buttons.matching(NSPredicate(
            format: "identifier != %@", "setup.next"
        )).firstMatch
        tap(back)
        waitForLabel("4人", of: total)
        waitForLabel("カスタム配役", of: mode)
        tap(app.buttons["regulation.resetRecommendation"])
        waitForLabel("おすすめ配役", of: mode)
        waitForEnabled(true, of: next)
    }

    /// 初期配置済みの独立した対戦で、縦画面の役職フッター・結果表・盤面の固定配置を検証する。
    @MainActor
    func testPortraitDashboard() throws {
        let app = try launchPreparedDiscussion()
        let seat = discussionSeat(named: names[0], in: app)
        assertHittable(seat)
        verifyPortraitDashboard(in: app, seat: seat)
    }

    /// ヘルプと初日表示、ピンチによる倍率変更と次の対戦への保存を実画面で確認する。
    @MainActor
    func testResultTableDisplaySettings() throws {
        let app = try launchPreparedDiscussion()
        let seat = discussionSeat(named: names[0], in: app)
        assertHittable(seat)
        let seatFrame = seat.frame
        tap(app.buttons["discussion.role.fortune"])
        tap(seat)
        waitForValue("占い師 CO", of: seat)

        let prefix = "discussion.results"
        let results = app.scrollViews[prefix]
        let help = app.buttons[prefix + ".help"]
        assertHittable(help)
        waitForValue("100パーセント", of: help)
        let firstDay = app.descendants(matching: .any).matching(identifier: prefix + ".day.1").firstMatch
        XCTAssertTrue(firstDay.waitForExistence(timeout: uiWaitTimeout))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: prefix + ".day.2").firstMatch.exists)
        XCTAssertFalse(app.buttons[prefix + ".zoomIn"].exists)

        tap(help)
        let alert = app.alerts["結果表の操作方法"]
        XCTAssertTrue(alert.waitForExistence(timeout: uiWaitTimeout))
        tap(alert.buttons["閉じる"])
        assertHittable(help)

        XCTAssertTrue(results.waitForExistence(timeout: uiWaitTimeout))
        results.pinch(withScale: 1.3, velocity: 1)
        let enlarged = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = help.value as? String,
                  let percent = Int(value.replacingOccurrences(of: "パーセント", with: "")) else { return false }
            return percent > 100
        }, object: help)
        assertWaitCompleted(enlarged, message: "結果表のピンチアウトで倍率が増えること")
        let savedZoom = try XCTUnwrap(help.value as? String)
        assertSameFrame(seat.frame, seatFrame)
        waitForValue("占い師 CO", of: seat)
        tap(app.buttons["discussion.end"])
        assertHittable(app.buttons["title.startGame"])
        tap(app.buttons["title.startGame"])
        tap(app.buttons["regulation.next"])
        tap(app.buttons["setup.next"])
        assertHittable(app.buttons["discussion.end"])
        waitForValue(savedZoom, of: help)
    }

    /// 2方向に実際にスクロールし、固定セルと移動するセルを別々に検証する。
    @MainActor
    func testResultTableFrozenHeaders() throws {
        let app = try launchIsolatedApp(fixture: .resultTable)
        tap(app.buttons["title.startGame"])
        tap(app.buttons["regulation.next"])
        tap(app.buttons["setup.next"])
        assertHittable(app.buttons["discussion.end"])

        let prefix = "discussion.results"
        let results = app.scrollViews[prefix]
        XCTAssertTrue(results.waitForExistence(timeout: uiWaitTimeout))
        let help = app.buttons[prefix + ".help"]
        let day = app.descendants(matching: .any).matching(identifier: prefix + ".day.3").firstMatch
        let fortune = app.descendants(matching: .any).matching(identifier: prefix + ".role.占").firstMatch
        let spirit = app.descendants(matching: .any).matching(identifier: prefix + ".role.霊").firstMatch
        let title = app.descendants(matching: .any).matching(identifier: prefix + ".title.1").firstMatch
        let bodyCell = app.descendants(matching: .any).matching(identifier: prefix + ".body.1.5").firstMatch
        for element in [help, day, fortune, title, bodyCell] {
            XCTAssertTrue(element.waitForExistence(timeout: uiWaitTimeout))
        }
        let helpFrame = help.frame
        let dateFrame = day.frame
        let fortuneFrame = fortune.frame
        let titleFrame = title.frame
        let bodyFrame = bodyCell.frame
        XCTAssertFalse(bodyFrame.isEmpty)
        XCTAssertFalse(dateFrame.isEmpty)
        XCTAssertFalse(titleFrame.isEmpty)
        XCTAssertFalse(fortuneFrame.isEmpty)

        // 3日目の日付が横に移動し、左端の役職・判定者と左上のヘルプは位置を維持する。
        // 実際に描画された結果セルの中央からドラッグする。空白行や固定レイヤーから開始しない。
        let start = bodyCell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -100, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        // 日付だけの変化では、そもそもドラッグが成立したか区別できない。
        // 実際の結果セルが移動してから、日付が同じ量動いたことを別に検証する。
        let bodyMovedX = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            bodyCell.exists && bodyCell.frame.minX < bodyFrame.minX - 5
        }, object: bodyCell)
        assertWaitCompleted(bodyMovedX, message: "結果セルが横スクロールすること（スクロール領域: \(results.frame)、移動前: \(bodyFrame)、移動後: \(bodyCell.frame)）")
        let movedX = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            day.exists && day.frame.minX < dateFrame.minX - 5
                && abs((day.frame.minX - dateFrame.minX) - (bodyCell.frame.minX - bodyFrame.minX)) <= 2
        }, object: day)
        assertWaitCompleted(movedX, message: "日付が結果セルと同じ量だけ横スクロールすること（移動前: \(dateFrame)、移動後: \(day.frame)）")
        assertSameFrame(help.frame, helpFrame)
        assertSameFrame(fortune.frame, fortuneFrame)
        assertSameFrame(title.frame, titleFrame)
        let scrolledDateFrame = day.frame
        saveScreenshot(in: app, name: "結果表・横スクロール左列固定")

        // 小さな縦ドラッグで占いの判定者だけが移動する。日付行と占いヘッダーは固定。
        let verticalStart = results.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.85))
        let verticalEnd = verticalStart.withOffset(CGVector(dx: 0, dy: -35))
        verticalStart.press(forDuration: 0.05, thenDragTo: verticalEnd, withVelocity: .slow, thenHoldForDuration: 0.25)
        let movedY = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !title.exists || title.frame.minY < titleFrame.minY - 5
        }, object: results)
        assertWaitCompleted(movedY, message: "判定者行が縦スクロールすること")
        assertSameFrame(day.frame, scrolledDateFrame)
        assertSameFrame(fortune.frame, fortuneFrame)
        assertSameFrame(help.frame, helpFrame)
        saveScreenshot(in: app, name: "結果表・占い固定")

        // 霊能の行までスクロールして、占いから霊能に固定行が切り替わること。
        for _ in 0..<10 {
            if spirit.exists && abs(spirit.frame.minY - fortuneFrame.minY) <= 2 { break }
            results.swipeUp(velocity: .slow)
        }
        let switched = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            spirit.exists && abs(spirit.frame.minY - fortuneFrame.minY) <= 2
        }, object: results)
        assertWaitCompleted(switched, message: "霊能見出しが日付直下に固定されること")
        assertSameFrame(day.frame, scrolledDateFrame)
        assertSameFrame(help.frame, helpFrame)
        saveScreenshot(in: app, name: "結果表・霊能固定")

        // 逆方向でも占いへ戻り、固定が解除されたままにならない。
        for _ in 0..<10 {
            if fortune.exists && abs(fortune.frame.minY - fortuneFrame.minY) <= 2 { break }
            results.swipeDown(velocity: .slow)
        }
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            fortune.exists && abs(fortune.frame.minY - fortuneFrame.minY) <= 2
        }, object: results)
        assertWaitCompleted(restored, message: "逆スクロールで占い見出しに戻ること")
        assertSameFrame(day.frame, scrolledDateFrame)
    }

    /// 名簿登録やレイアウト確認の成否から独立して、長押し・ドラッグ・撤回・再CO・誤登録削除を検証する。
    @MainActor
    func testCOManagement() throws {
        let app = try launchPreparedDiscussion()
        try exerciseCOManagement(in: app, playerName: names[0], targetName: names[1])
    }

    /// 狩人日記の入口・対象選択・保存・撤回後の閲覧を実際の画面で確認する。
    @MainActor
    func testHunterDiaryFromCOManagement() throws {
        let app = try launchPreparedDiscussion()
        let reporter = discussionSeat(named: names[0], in: app)
        let target = discussionSeat(named: names[1], in: app)
        tap(app.buttons["discussion.role.hunter"])
        tap(reporter)
        waitForValue("狩人 CO", of: reporter)
        reporter.press(forDuration: 0.9)
        let open = app.buttons["co.hunterDiary"]
        let withdraw = app.buttons["co.withdraw.hunter"]
        assertHittable(open)
        XCTAssertLessThan(open.frame.minY, withdraw.frame.minY)
        tap(open)
        let candidate = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "hunter.target.", names[1]
        )).firstMatch
        // 警告のある自己護衛も右上の保存から確認し、キャンセル時には確定しない。
        let selfCandidate = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "hunter.target.", names[0]
        )).firstMatch
        let save = app.buttons["hunter.save"]
        tap(selfCandidate)
        tap(save)
        let warning = app.alerts["警告のある報告を保存しますか？"]
        XCTAssertTrue(warning.waitForExistence(timeout: uiWaitTimeout))
        tap(warning.buttons["キャンセル"])
        tap(save)
        XCTAssertTrue(warning.waitForExistence(timeout: uiWaitTimeout))
        tap(warning.buttons["警告を承知して保存"])
        waitForEnabled(false, of: save)
        tap(app.buttons["hunter.close"])
        assertHittable(open)
        tap(open)
        let saved = app.buttons["hunter.day.1"]
        let persisted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            saved.exists && saved.label.contains(self.names[0])
        }, object: saved)
        assertWaitCompleted(persisted, message: "警告付きの自己護衛が保存され、再表示できること")
        // 正常な護衛先へ訂正して警告を消せることも確認する。
        tap(candidate)
        tap(save)
        waitForEnabled(false, of: save)
        tap(app.buttons["hunter.close"])
        assertHittable(open)
        tap(withdraw)
        tap(open)
        XCTAssertTrue(app.staticTexts["\(names[0])（撤回済み・閲覧専用）"].waitForExistence(timeout: uiWaitTimeout))
        XCTAssertFalse(app.buttons["hunter.save"].exists)
        tap(app.buttons["hunter.close"])
        tap(app.buttons["co.done"])
        waitForValue("1日狩(撤)", of: target)
    }

    /// 吊りを先に保存し、翌朝の死亡なしを追記してから日付を進める。進行設定は再対戦にも引き継ぐ。
    @MainActor
    func testDayDeathRecordingAndAdvancePreference() throws {
        let app = try launchPreparedDiscussion()
        let day = app.buttons["discussion.day"]
        let save = app.buttons["dayDeaths.save"]
        let cancel = app.buttons["dayDeaths.cancel"]
        let advance = app.switches["dayDeaths.advance"]
        let hang = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "dayDeaths.hang.", "\(names[1]) を吊り"
        )).firstMatch

        waitForLabel("Day 1", of: day)
        tap(app.buttons["discussion.day.plus"])
        waitForValue("0", of: advance)
        waitForEnabled(false, of: save)
        tap(hang)
        waitForValue("選択済み", of: hang)
        tap(save)
        assertHittable(day)
        waitForLabel("Day 1", of: day)

        tap(day)
        waitForValue("選択済み", of: hang)
        tap(app.buttons["dayDeaths.night.none"])
        tap(advance)
        waitForValue("1", of: advance)
        tap(save)
        assertHittable(day)
        waitForLabel("Day 2", of: day)

        tap(app.buttons["discussion.day.minus"])
        waitForLabel("Day 1", of: day)
        tap(day)
        waitForValue("選択済み", of: hang)
        waitForValue("選択済み", of: app.buttons["dayDeaths.night.none"])
        XCTAssertFalse(advance.exists, "過去日の記録は翌日に進めないこと")
        tap(cancel)
        assertHittable(day)
        tap(app.buttons["discussion.day.plus"])
        waitForLabel("Day 2", of: day)

        tap(day)
        waitForValue("1", of: advance)
        tap(advance)
        tap(cancel)
        assertHittable(day)
        tap(day)
        waitForValue("1", of: advance)
        tap(cancel)
        assertHittable(app.buttons["discussion.end"])
        tap(app.buttons["discussion.end"])
        startPreparedDiscussion(in: app)
        tap(day)
        waitForValue("1", of: advance)
        tap(cancel)
    }

    /// CO済みの対戦を実操作で用意し、タイマーの操作と縦横回転による対戦状態の保持を検証する。
    @MainActor
    func testTimerAndLandscapeDashboard() throws {
        let app = try launchPreparedDiscussion()
        let end = app.buttons["discussion.end"]
        let seat = discussionSeat(named: names[0], in: app)
        assertHittable(seat)
        tap(app.buttons["discussion.role.fortune"])
        tap(seat)
        waitForValue("占い師 CO", of: seat)
        defer { XCUIDevice.shared.orientation = .portrait }

        // タイマーは秒数の厳密な計算ではなく、開始・一時停止・停止のUI操作を確認する。
        let toggle = app.buttons["discussion.timer.toggle"]
        let mode = app.buttons["discussion.timer.mode"]
        waitForLabel("経過時間", of: mode)
        waitForValue("0秒", of: mode)
        waitForLabel("開始", of: toggle)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)
        // 稼働中も表示形式だけを切り替え、計測を停止しない。
        tap(mode)
        waitForLabel("残り時間", of: mode)
        waitForLabel("一時停止", of: toggle)
        tap(mode)
        waitForLabel("経過時間", of: mode)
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
        waitForValue("0秒", of: mode)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(in: app, landscape: false), "縦向きに戻れること")
        assertHittable(end)
        assertHittable(seat)
        waitForValue("占い師 CO", of: seat)

        // 次の対戦へモード設定だけを引き継ぎ、計測値は新たに初期化する。
        tap(mode)
        waitForLabel("残り時間", of: mode)
        waitForValue("240秒", of: mode)
        tap(toggle)
        waitForLabel("一時停止", of: toggle)
        tap(app.buttons["discussion.timer.stop"])
        waitForValue("0秒", of: mode)
        tap(end)
        assertHittable(app.buttons["title.startGame"])
        startPreparedDiscussion(in: app)
        waitForLabel("残り時間", of: mode)
        waitForValue("240秒", of: mode)
        waitForLabel("開始", of: toggle)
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
        waitForCOClosed(in: app)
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
        waitForValue("UI A○", of: target)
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
        // 文字から離れた右側の余白でも、1回のタップで撤回できることを確認する。
        tapCOAction(withdraw, in: app, horizontalOffset: 0.85)
        let reactivate = app.buttons["co.reactivate.fortune"]
        waitForFortuneCOState(active: false, in: app)
        revealCOElement(reactivate, in: app)
        waitForLabel("再COする", of: reactivate)
        revealCOElement(note, in: app)
        waitForLabel("撤回済みの結果を確認できます。再COすると結果入力ができます。", of: note)
        saveScreenshot(in: app, name: "CO管理・撤回後の説明文")
        tap(done)
        waitForCOClosed(in: app)
        waitForValue("占い師 撤回済み", of: seat)
        assertHittable(seat)
        XCTAssertFalse(pane.exists, "完了でペインが閉じること")
        assertSameFrame(seat.frame, seatFrame)
        XCTAssertTrue(app.buttons["discussion.end"].isEnabled, "閉じると対戦操作に戻れること")
        waitForValue("UI A○(撤)", of: target)

        seat.press(forDuration: 0.9)
        tapCOAction(reactivate, in: app)
        waitForFortuneCOState(active: true, in: app)
        // 左寄せの文字部分も右側の余白と同じように操作できることを確認する。
        tapCOAction(withdraw, in: app, horizontalOffset: 0.15)
        waitForFortuneCOState(active: false, in: app)
        tapCOAction(reactivate, in: app)
        waitForFortuneCOState(active: true, in: app)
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
        waitForCOClosed(in: app)
        // 役職が消えた状態では同じ役職を改めて登録できることを確認する。
        tap(seat)
        waitForValue("占い師 CO", of: seat)
    }

    /// ボタンの切替だけでなく、CO状態の見出しが更新されることも検証する。
    @MainActor
    private func waitForFortuneCOState(active: Bool, in app: XCUIApplication) {
        let expected = app.buttons[active ? "co.withdraw.fortune" : "co.reactivate.fortune"]
        let previous = app.buttons[active ? "co.reactivate.fortune" : "co.withdraw.fortune"]
        let status = app.staticTexts["co.status.fortune"]
        let label = active ? "占い師・CO中" : "占い師・撤回済み"
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            expected.exists && !previous.exists && status.exists && status.label == label
        }, object: expected)
        assertWaitCompleted(changed, message: "CO状態が「\(label)」に更新され、操作ボタンが切り替わること")
    }

    /// ペイン内のボタンを表示し、スクロール停止後に指定位置を一度だけタップする。
    /// AXの推定activation pointに依存せず、失敗時の調査用に実座標とタップ前の画像を残す。
    @MainActor
    private func tapCOAction(_ button: XCUIElement, in app: XCUIApplication, horizontalOffset: CGFloat = 0.5) {
        revealCOElement(button, in: app)
        let scroll = app.scrollViews["co.content"]
        var previousFrame: CGRect?
        let stable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard self.isCOElementVisible(button, in: scroll, app: app),
                  button.isHittable, button.isEnabled else {
                previousFrame = nil
                return false
            }
            let frame = button.frame
            defer { previousFrame = frame }
            guard let previous = previousFrame else { return false }
            return abs(frame.minX - previous.minX) < 1 && abs(frame.minY - previous.minY) < 1
                && abs(frame.width - previous.width) < 1 && abs(frame.height - previous.height) < 1
        }, object: button)
        assertWaitCompleted(stable, message: "CO操作の表示位置が安定し、タップ可能になること: \(button)")
        saveScreenshot(in: app, name: "CO操作・タップ直前・\(button.identifier)・\(horizontalOffset)")
        let frame = button.frame
        let point = CGPoint(x: frame.minX + frame.width * horizontalOffset, y: frame.midY)
        let attachment = XCTAttachment(string: "identifier=\(button.identifier) frame=\(frame) point=\(point) viewport=\(scroll.frame)")
        attachment.name = "CO操作・タップ座標"
        attachment.lifetime = .keepAlways
        add(attachment)
        button.coordinate(withNormalizedOffset: CGVector(dx: horizontalOffset, dy: 0.5)).tap()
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

    /// Debug のテスト起動引数を渡し、指定の専用名簿で毎回独立して開始する。Release 構成では実データ保護のため実行しない。
    @MainActor
    private func launchIsolatedApp(fixture: Fixture = .empty) throws -> XCUIApplication {
        continueAfterFailure = false
        #if DEBUG
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-fixture=\(fixture.rawValue)"]
        app.launch()
        // 起動前に回転を要求するとシミュレータの準備中に確認がタイムアウトすることがある。
        // フォアグラウンドで有効な縦向き領域が得られれば不要な回転をせず、横向きの場合のみ戻す。
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: uiWaitTimeout), "アプリがフォアグラウンドで起動すること")
        if !waitForOrientation(in: app, landscape: false) {
            XCUIDevice.shared.orientation = .portrait
        }
        XCTAssertTrue(waitForOrientation(in: app, landscape: false, timeout: uiWaitTimeout), "縦持ちで起動できること")
        assertHittable(app.buttons["title.startGame"])
        return app
        #else
        throw XCTSkip("UIテストは専用名簿を利用できる Debug で実行してください")
        #endif
    }

    /// 初期配置済みの名簿を用意するが、実画面のタイトルと「次へ」から通常の対戦開始処理を通す。
    @MainActor
    private func launchPreparedDiscussion() throws -> XCUIApplication {
        let app = try launchIsolatedApp(fixture: .readySetup)
        startPreparedDiscussion(in: app)
        return app
    }

    /// 初回・再対戦で共通の通常画面遷移を通す。再対戦時はアプリを再起動せず個人設定を維持する。
    @MainActor
    private func startPreparedDiscussion(in app: XCUIApplication) {
        tap(app.buttons["title.startGame"])
        tap(app.buttons["regulation.next"])
        let next = app.buttons["setup.next"]
        waitForEnabled(true, of: next)
        XCTAssertFalse(app.textFields["setup.input"].exists, "準備済みの初期配置で人数入力を出さないこと")
        tap(next)
        assertHittable(app.buttons["discussion.end"])
    }

    /// 表示名とUUID付きの識別子を組み合わせて、対戦中の対象座席を特定する。
    @MainActor
    private func discussionSeat(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "discussion.seat.", name
        )).firstMatch
    }

    /// 編集モードを終了した参加者画面から、OS・言語に依存しない標準の戻るボタンでタイトルに戻る。
    @MainActor
    private func returnToTitleFromParticipants(in app: XCUIApplication) {
        let navBar = app.navigationBars["参加者登録"]
        let back = navBar.buttons.matching(NSPredicate(
            format: "identifier != %@ AND identifier != %@", "participants.editToggle", "participants.add"
        )).firstMatch
        tap(back)
        assertHittable(app.buttons["title.startGame"])
    }

    /// 入力シートの要素とキーボードが消えるまで待つ。閉じるアニメーション中に次のタップを行わない。
    @MainActor
    private func waitForInputClosed(_ field: XCUIElement, in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate { _, _ in
            !field.exists && !app.keyboards.firstMatch.exists
        }
        let closed = XCTNSPredicateExpectation(predicate: predicate, object: app)
        assertWaitCompleted(closed, message: "入力シートとキーボードが閉じること", file: file, line: line)
    }

    /// 完了後の閉じるアニメーションとAX階層の更新を待つ。閉じなければ既存の上限で失敗し、画面を記録する。
    @MainActor
    private func waitForCOClosed(in app: XCUIApplication,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let pane = app.descendants(matching: .any).matching(identifier: "co.pane").firstMatch
        let done = app.buttons["co.done"]
        let predicate = NSPredicate { _, _ in
            !pane.exists && !done.exists
        }
        let closed = XCTNSPredicateExpectation(predicate: predicate, object: app)
        assertWaitCompleted(closed, message: "完了でCO管理ペインと完了ボタンが閉じること", file: file, line: line)
        waitForEnabled(true, of: app.buttons["discussion.end"], file: file, line: line)
    }

    /// 指定のボタンの存在と有効・無効状態を待ち、初期配置の開始可否を検証する。
    @MainActor
    private func waitForEnabled(_ enabled: Bool, of element: XCUIElement,
                                file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate { _, _ in
            element.exists && element.isEnabled == enabled
        }
        let ready = XCTNSPredicateExpectation(predicate: predicate, object: element)
        assertWaitCompleted(ready, message: "操作の有効状態が \(enabled) になること", file: file, line: line)
    }

    /// 参加者追加シートに入力し、名前の反映・保存・シート終了を待つ。保存後の一覧は独立した登録テストで確認する。
    @MainActor
    private func register(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["participants.add"])
        let field = app.textFields["participants.nameInput"]
        tap(field)
        field.typeText(name)
        // CIで入力イベントの反映が遅れる場合も、期待する氏名が表示されるまで保存操作に進まない。
        waitForValue(name, of: field)
        tap(app.buttons["participants.saveName"])
        waitForInputClosed(field, in: app)
        assertHittable(app.buttons["participants.add"])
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

    /// 操作要素や静的表示のアクセシビリティラベルが期待する内容になるまで待つ。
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

    /// CIや実機の処理遅延を考慮して共通の上限まで待つ。未達なら画面とアクセシビリティ階層を記録して必ず失敗とする。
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
        let hierarchy = XCTAttachment(string: XCUIApplication().debugDescription)
        hierarchy.name = "画面のアクセシビリティ階層"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTAssertEqual(result, .completed, message(), file: file, line: line)
    }
}
