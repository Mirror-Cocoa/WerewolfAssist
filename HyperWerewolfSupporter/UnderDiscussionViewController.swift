//
//  UnderDiscussionViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/10/14.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit

class UnderDiscussionViewController: UIViewController, AlertPickerViewDelegate, AlertPickerViewDataSource {
    // 初期配置画面から渡される唯一の対戦データの参照。
    var session: GameSession!

    @IBOutlet weak var outerTable: UIView!
    @IBOutlet weak var adjustView: UIView!
    @IBOutlet weak var iconView: UIView!
    @IBOutlet weak var timeStartButton: UIButton!
    @IBOutlet weak var timeStopButton: UIButton!
    @IBOutlet weak var timerLabel: UILabel!
    @IBOutlet weak var timerStepper: UIStepper!
    @IBOutlet weak var endButton: UIBarButtonItem!
    @IBOutlet weak var calendar: UIImageView!
    @IBOutlet weak var calendarStepper: UIStepper!
    @IBOutlet weak var resultTable: UIScrollView!
    @IBOutlet weak var resultContentView: UIView!
    @IBOutlet weak var fortuneView: UIView!
    @IBOutlet weak var hunterView: UIView!
    @IBOutlet weak var sharerView: UIView!
    @IBOutlet weak var madmanView: UIView!
    @IBOutlet weak var werewolfView: UIView!
    @IBOutlet weak var spiritView: UIView!
    @IBOutlet weak var currentView: UIImageView!
    @IBOutlet weak var descriptionLabel: UILabel!

    private var innerTableList: [UIView] = []
    private var seatFrames: [CGRect] = []
    private var statusViews: [UUID: UIView] = [:]
    private var deathViews: [UUID: UIImageView] = [:]
    private var descSubLabelArray: [UILabel] = []

    private var timer: Timer?
    private var countdown = DiscussionCountdown()
    private enum DiscussionAction {
        case co, white, black, melt, none
    }
    private var currentRole: Role = .none
    private var currentAction: DiscussionAction = .none

    private var dragSource: UUID?
    private var draggingView: UIView?

    private enum PickerChoice {
        case placeholder, noDeath, player(UUID)
    }
    private var pickerView: AlertPickerView?
    private var pickerChoices: [PickerChoice] = []
    private var pickerSelection: [Int]?
    private var pendingHang: UUID?
    private var selectingKilled = false

    private let resultLen: CGFloat = 29
    private let fortuneRow = 1
    private let spiritRow = 5
    private let hangRow = 9
    private let killedRow = 10
    private var resultLabels: [Int: UILabel] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.hidesBackButton = true
        endButton.isEnabled = true
        timerStepper.maximumValue = Double(DiscussionCountdown.maximumSeconds)
        refreshTimer()
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidActivate(_:)),
                                               name: UIScene.didActivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidEnterBackground(_:)),
                                               name: UIScene.didEnterBackgroundNotification, object: nil)
        createResultTable()

        calendarStepper.maximumValue = Double(GameSession.maxDay)
        calendarStepper.wraps = false
        syncCalendar()

        let roleViews: [UIView?] = [fortuneView, hunterView, sharerView, madmanView, werewolfView, spiritView]
        for roleView in roleViews {
            roleView?.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        }
        descriptionLabel.isUserInteractionEnabled = true
        descriptionLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(descTapped(sender:))))
        descriptionLabel.adjustsFontSizeToFitWidth = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let session = session else { return }
        let outerRect = outerTable.convert(outerTable.bounds, to: view)
        let frames = TableDrawUtil.seatFrames(positionCount: session.state.players.count, outerRect: outerRect)
        guard frames != seatFrames else { return }
        seatFrames = frames
        resetDrag()
        innerTableList.forEach { $0.removeFromSuperview() }
        statusViews.values.forEach { $0.removeFromSuperview() }
        deathViews.values.forEach { $0.removeFromSuperview() }
        innerTableList.removeAll()
        statusViews.removeAll()
        deathViews.removeAll()

        for (player, frame) in zip(session.state.players, frames) {
            let table = UIView(frame: frame)
            table.backgroundColor = UIColor(red: 230/255, green: 1, blue: 230/255, alpha: 0.9)
            table.layer.borderColor = UIColor.black.cgColor
            table.layer.borderWidth = 1
            let label = makeLabel(text: PlayerNameDisplay.compact(player.name), frame: table.bounds)
            table.addSubview(label)
            table.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tableTapped(sender:))))
            table.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(gesture:))))
            view.addSubview(table)
            innerTableList.append(table)

            let status = UIView(frame: statusFrame(for: frame, outer: outerRect))
            status.isUserInteractionEnabled = false
            view.addSubview(status)
            statusViews[player.id] = status

            let death = UIImageView(frame: frame)
            death.contentMode = .scaleAspectFit
            death.alpha = 0.7
            death.isUserInteractionEnabled = false
            view.addSubview(death)
            deathViews[player.id] = death
        }
        refreshStatusViews()
    }

    private func statusFrame(for table: CGRect, outer: CGRect) -> CGRect {
        let size: CGFloat = 35
        var origin = CGPoint(x: table.midX - size / 2, y: table.maxY)
        if abs(table.maxY - outer.maxY) < 1 {
            origin.y = table.maxY
        } else if abs(table.minY - outer.minY) < 1 {
            origin.y = table.minY - size
        } else if abs(table.minX - outer.minX) < 1 {
            origin = CGPoint(x: table.minX - size, y: table.midY - size / 2)
        } else if abs(table.maxX - outer.maxX) < 1 {
            origin = CGPoint(x: table.maxX, y: table.midY - size / 2)
        }
        return CGRect(origin: origin, size: CGSize(width: size, height: size))
    }

    private func makeLabel(text: String, frame: CGRect) -> UILabel {
        let label = UILabel(frame: frame)
        label.text = text
        label.textAlignment = .center
        label.textColor = .black
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.3
        label.isUserInteractionEnabled = false
        return label
    }

    private func playerID(for table: UIView) -> UUID? {
        guard let session = session,
              let index = innerTableList.firstIndex(where: { $0 === table }),
              session.state.players.indices.contains(index) else { return nil }
        return session.state.players[index].id
    }

    // MARK: - タイマーと対戦終了
    // Timer はUI更新専用。OSにプロセスを一時停止されても、復帰時に経過時間を反映する。
    private func refreshTimer(at now: Date = Date()) {
        countdown.expireIfNeeded(at: now)
        let seconds = countdown.remainingSeconds(at: now)
        if timerStepper.value != Double(seconds) {
            timerStepper.value = Double(seconds)
        }
        let text = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        if timerLabel.text != text { timerLabel.text = text }

        if countdown.isRunning {
            guard timer == nil else { return }
            timeStartButton.setImage(UIImage(named: "time_pause"), for: .normal)
            let newTimer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                self?.refreshTimer()
            }
            timer = newTimer
            // スクロールやステッパー操作中もUI更新を継続する。
            RunLoop.main.add(newTimer, forMode: .common)
        } else {
            invalidateDisplayTimer()
            timeStartButton.setImage(UIImage(named: "time_start"), for: .normal)
        }
    }

    private func invalidateDisplayTimer() {
        timer?.invalidate()
        timer = nil
    }

    @IBAction func tapStart(_ sender: Any) {
        let now = Date()
        countdown.expireIfNeeded(at: now)
        if countdown.isRunning {
            countdown.pause(at: now)
        } else {
            countdown.start(at: now)
        }
        refreshTimer(at: now)
    }

    @IBAction func tapStop(_ sender: Any) {
        countdown.stop()
        refreshTimer()
    }

    @IBAction func onStepperChange(_ sender: Any) {
        let now = Date()
        countdown.setRemainingSeconds(Int(timerStepper.value), at: now)
        refreshTimer(at: now)
    }

    @objc private func sceneDidEnterBackground(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        // 終了予定時刻は保持したまま、非表示中の描画処理だけ止める。
        invalidateDisplayTimer()
    }

    @objc private func sceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        refreshTimer()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshTimer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        invalidateDisplayTimer()
        resetDrag()
    }

    deinit {
        timer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    @IBAction func endGame(_ sender: Any) {
        countdown.stop()
        invalidateDisplayTimer()
        pickerView?.delegate = nil
        pickerView?.dataSource = nil
        pickerView?.removeFromSuperview()
        pickerView = nil
        // 新しいホームを積み続けず、元のホームに戻る。
        navigationController?.popToRootViewController(animated: true)
    }

    // MARK: - 日付と吊り・噛み
    private func syncCalendar() {
        guard let session = session else { return }
        let day = session.state.currentDay
        calendarStepper.value = Double(day)
        calendar.image = UIImage(named: "days_" + String(day))
        calendarStepper.isEnabled = pickerView == nil
    }

    @IBAction func calendarChange(_ sender: Any) {
        guard let session = session, pickerView == nil else { return }
        let requestedDay = Int(calendarStepper.value)
        if session.selectDay(requestedDay) {
            syncCalendar()
        } else if requestedDay == session.latestDay + 1 && requestedDay <= GameSession.maxDay {
            pendingHang = nil
            selectingKilled = false
            createPicker()
        } else {
            syncCalendar()
        }
    }

    private func createPicker() {
        guard let session = session else { return }
        let players = session.state.players.filter { $0.isAlive && $0.id != pendingHang }
        pickerChoices = [.placeholder]
        if selectingKilled { pickerChoices.append(.noDeath) }
        pickerChoices.append(contentsOf: players.map { .player($0.id) })
        pickerSelection = nil

        let picker = AlertPickerView()
        picker.items = pickerChoices.map { choice in
            switch choice {
            case .placeholder:
                return selectingKilled ? "【噛まれた人を選択】" : "【吊られた人を選択】"
            case .noDeath: return "GJ"
            case .player(let id): return session.name(of: id)
            }
        }
        pickerView = picker
        view.addSubview(picker)
        picker.delegate = self
        picker.dataSource = self
        calendarStepper.isEnabled = false
        picker.showPicker()
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        return selectingKilled ? 2 : 1
    }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        return pickerChoices.count
    }

    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        guard let items = self.pickerView?.items, items.indices.contains(row) else { return nil }
        return items[row]
    }

    func pickerView(pickerView: UIPickerView, didSelect num: [Int]) {
        guard pickerView === self.pickerView?.pickerView else { return }
        pickerSelection = num
    }

    func pickerViewDidHide(pickerView: UIPickerView) {
        guard pickerView === self.pickerView?.pickerView else { return }
        let rows = pickerSelection
        self.pickerView?.removeFromSuperview()
        self.pickerView = nil
        pickerSelection = nil

        guard let session = session, let selection = rows,
              selection.allSatisfy({ pickerChoices.indices.contains($0) }),
              let first = selection.first else {
            cancelDayChange()
            return
        }

        if !selectingKilled {
            guard case .player(let id) = pickerChoices[first] else {
                cancelDayChange()
                return
            }
            pendingHang = id
            selectingKilled = true
            createPicker()
            return
        }

        guard let hanged = pendingHang, selection.count == 2 else {
            cancelDayChange()
            return
        }

        var killed: [UUID] = []
        switch pickerChoices[first] {
        case .placeholder:
            cancelDayChange()
            return
        case .noDeath:
            if case .player = pickerChoices[selection[1]] {
                cancelDayChange()
                return
            }
        case .player(let id):
            killed.append(id)
            if case .player(let second) = pickerChoices[selection[1]] {
                killed.append(second)
            }
        }

        if session.advanceDay(hanged: hanged, killed: killed) {
            refreshResultTable()
            refreshStatusViews()
        }
        cancelDayChange()
    }

    private func cancelDayChange() {
        pendingHang = nil
        selectingKilled = false
        pickerChoices.removeAll()
        syncCalendar()
    }

    // MARK: - 結果表（固定のセルを生成し、モデルからラベルだけ更新）
    private func createResultTable() {
        let titles = ["", "占", "", "", "", "霊", "", "", "", "吊", "噛"]
        for (row, title) in titles.enumerated() {
            makeResultCell(row: row, column: 0, width: resultLen, text: title)
            for day in 1...GameSession.maxDay {
                let column = (day * 2) - 1
                if row == 0 || row == hangRow {
                    makeResultCell(row: row, column: column, width: resultLen * 2,
                                   text: row == 0 ? "\(day)日目" : "")
                } else {
                    let header = row == fortuneRow || row == spiritRow
                    makeResultCell(row: row, column: column, width: resultLen, text: header ? "対象" : "")
                    makeResultCell(row: row, column: column + 1, width: resultLen, text: header ? "結果" : "")
                }
            }
        }
        refreshResultTable()
    }

    private func makeResultCell(row: Int, column: Int, width: CGFloat, text: String) {
        let frame = CGRect(x: CGFloat(column) * resultLen, y: CGFloat(row) * resultLen,
                           width: width, height: resultLen)
        let cell = UIView(frame: frame)
        cell.backgroundColor = .white
        cell.layer.borderColor = UIColor.gray.cgColor
        cell.layer.borderWidth = 0.5
        let label = makeLabel(text: text, frame: cell.bounds)
        cell.addSubview(label)
        resultContentView.addSubview(cell)
        resultLabels[row * 31 + column] = label
    }

    private func setResult(row: Int, column: Int, text: String) {
        resultLabels[row * 31 + column]?.text = text
    }

    private func refreshResultTable() {
        guard let session = session else { return }
        let state = session.state
        for row in [fortuneRow + 1, fortuneRow + 2, fortuneRow + 3,
                    spiritRow + 1, spiritRow + 2, spiritRow + 3, hangRow, killedRow] {
            for column in 0...30 {
                if column == 0 && (row == hangRow || row == killedRow) { continue }
                setResult(row: row, column: column, text: "")
            }
        }

        for (index, id) in session.claimants(for: .fortune).enumerated() {
            let row = fortuneRow + index + 1
            setResult(row: row, column: 0, text: PlayerNameDisplay.compact(session.name(of: id)))
            for result in state.fortuneResults.filter({ $0.from == id }) {
                let column = result.day * 2 - 1
                setResult(row: row, column: column, text: PlayerNameDisplay.compact(session.name(of: result.to)))
                setResult(row: row, column: column + 1, text: fortuneText(result.result))
            }
        }
        for (index, id) in session.claimants(for: .spirit).enumerated() {
            let row = spiritRow + index + 1
            setResult(row: row, column: 0, text: PlayerNameDisplay.compact(session.name(of: id)))
            for result in state.spiritResults.filter({ $0.from == id }) {
                let column = result.day * 2 - 1
                setResult(row: row, column: column, text: PlayerNameDisplay.compact(session.name(of: result.to)))
                setResult(row: row, column: column + 1, text: result.result == .white ? "白" : "黒")
            }
        }
        for player in state.players {
            if let death = player.death, death.cause == .hang {
                setResult(row: hangRow, column: death.day * 2 - 1, text: PlayerNameDisplay.compact(player.name))
            }
        }
        if session.latestDay > 1 {
            for day in 2...session.latestDay {
                let victims = state.players.filter { $0.death?.day == day && $0.death?.cause == .killed }
                let column = day * 2 - 3
                setResult(row: killedRow, column: column, text: victims.first.map { PlayerNameDisplay.compact($0.name) } ?? "-")
                setResult(row: killedRow, column: column + 1, text: victims.dropFirst().first.map { PlayerNameDisplay.compact($0.name) } ?? "-")
            }
        }
    }

    // MARK: - CO / 占い / 霊能
    private func roleIconView(for role: Role) -> UIView? {
        switch role {
        case .fortune: return fortuneView
        case .spirit: return spiritView
        case .hunter: return hunterView
        case .sharer: return sharerView
        case .madman: return madmanView
        case .werewolf: return werewolfView
        case .none: return nil
        }
    }

    private func image(for role: Role) -> UIImage? {
        guard let roleView = roleIconView(for: role), roleView.bounds.width > 0,
              roleView.bounds.height > 0 else { return nil }
        let renderer = UIGraphicsImageRenderer(size: roleView.bounds.size)
        return renderer.image { context in roleView.layer.render(in: context.cgContext) }
    }

    @objc func iconTapped(sender: UITapGestureRecognizer) {
        guard let tapped = sender.view, pickerView == nil else { return }
        let roles: [Role] = [.fortune, .spirit, .hunter, .sharer, .madman, .werewolf]
        guard let role = roles.first(where: { roleIconView(for: $0) === tapped }) else { return }
        resetDrag()
        currentRole = role
        currentAction = .co
        currentView.image = image(for: role)
        currentView.contentMode = .scaleAspectFit

        descSubLabelArray.forEach { $0.removeFromSuperview() }
        descSubLabelArray.removeAll()
        descriptionLabel.text = "CO"
        descriptionLabel.backgroundColor = .cyan
        descriptionLabel.textAlignment = .center
        descriptionLabel.sizeToFit()
        let actions = role == .fortune ? ["白", "黒", "溶"] : role == .spirit ? ["白", "黒"] : []
        var previous = descriptionLabel!
        for action in actions {
            let label = makeLabel(text: action, frame: .zero)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(descTapped(sender:))))
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: 30),
                label.topAnchor.constraint(equalTo: previous.topAnchor),
                label.widthAnchor.constraint(equalTo: previous.widthAnchor),
                label.heightAnchor.constraint(equalTo: previous.heightAnchor)
            ])
            descSubLabelArray.append(label)
            previous = label
        }
        refreshActionLabels()
    }

    private func refreshActionLabels() {
        guard let session = session else { return }
        let enabled = !session.claimants(for: currentRole).isEmpty
        descriptionLabel.backgroundColor = currentAction == .co ? .cyan : .white
        for label in descSubLabelArray {
            label.isUserInteractionEnabled = enabled
            let selected = (label.text == "白" && currentAction == .white)
                || (label.text == "黒" && currentAction == .black)
                || (label.text == "溶" && currentAction == .melt)
            label.backgroundColor = !enabled ? .gray : selected ? .cyan : .white
        }
    }

    @objc func descTapped(sender: UITapGestureRecognizer) {
        guard pickerView == nil, let label = sender.view as? UILabel else { return }
        switch label.text {
        case "CO": currentAction = .co
        case "白": currentAction = .white
        case "黒": currentAction = .black
        case "溶": currentAction = .melt
        default: return
        }
        resetDrag()
        refreshActionLabels()
    }

    @objc func tableTapped(sender: UITapGestureRecognizer) {
        guard pickerView == nil, let session = session,
              let table = sender.view, let id = playerID(for: table) else { return }

        if currentAction == .co {
            if session.recordCO(playerID: id, role: currentRole) {
                refreshActionLabels()
                refreshResultTable()
                refreshStatusViews()
            } else if (currentRole == .fortune || currentRole == .spirit),
                      session.claimants(for: currentRole).count >= GameSession.maxResultClaimants,
                      !session.claimants(for: currentRole).contains(id) {
                let warning = UIAlertController(title: "結果表の上限", message: "占い・霊能COはそれぞれ3人まで登録できます。", preferredStyle: .alert)
                warning.addAction(UIAlertAction(title: "OK", style: .default))
                present(warning, animated: true)
            }
        } else if currentRole == .spirit {
            let result: SpiritResultType
            switch currentAction {
            case .white: result = .white
            case .black: result = .black
            default: return
            }
            if session.recordSpirit(from: id, result: result) {
                refreshResultTable()
                refreshStatusViews()
            }
        }
    }

    // 占い師をドラッグして対象へドロップ。
    @objc func handlePan(gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            resetDrag()
            guard pickerView == nil, currentRole == .fortune,
                  currentAction == .white || currentAction == .black || currentAction == .melt,
                  let session = session, let source = gesture.view,
                  let id = playerID(for: source),
                  session.claimants(for: .fortune).contains(id),
                  let snapshot = source.snapshotView(afterScreenUpdates: false) else { return }
            dragSource = id
            draggingView = snapshot
            snapshot.center = gesture.location(in: view)
            view.addSubview(snapshot)
        case .changed:
            draggingView?.center = gesture.location(in: view)
        case .ended:
            defer { resetDrag() }
            guard let from = dragSource, let session = session,
                  let target = innerTableList.first(where: { $0.frame.contains(gesture.location(in: view)) }),
                  let to = playerID(for: target), to != from,
                  currentRole == .fortune else { return }
            let result: FortuneResultType
            switch currentAction {
            case .white: result = .white
            case .black: result = .black
            case .melt: result = .melt
            default: return
            }
            if session.recordFortune(from: from, to: to, result: result) {
                refreshResultTable()
                refreshStatusViews()
            }
        case .cancelled, .failed: resetDrag()
        default: break
        }
    }

    private func resetDrag() {
        draggingView?.removeFromSuperview()
        draggingView = nil
        dragSource = nil
    }

    private func fortuneText(_ result: FortuneResultType, symbol: Bool = false) -> String {
        switch result {
        case .white: return symbol ? "○" : "白"
        case .black: return symbol ? "●" : "黒"
        case .melt: return "溶"
        }
    }

    // 描画はモデルの全記録から再生成。別の占い師の結果を消さない。
    private func refreshStatusViews() {
        guard let session = session else { return }
        let state = session.state
        for player in state.players {
            guard let status = statusViews[player.id] else { continue }
            status.subviews.forEach { $0.removeFromSuperview() }
            let roles = state.roleCOs.filter { $0.playerId == player.id }.map { $0.role }
            let fortunes = state.fortuneResults.filter { $0.to == player.id }
                .sorted { $0.day < $1.day }
            let spirits = state.spiritResults.filter { $0.to == player.id }
                .sorted { $0.day < $1.day }
            let hasInfo = !roles.isEmpty || !fortunes.isEmpty || !spirits.isEmpty
            status.backgroundColor = hasInfo ? .white : .gray
            status.layer.borderWidth = hasInfo ? 1 : 0
            status.layer.borderColor = UIColor.black.cgColor
            let width = status.bounds.width
            let height = status.bounds.height
            let iconHeight = roles.isEmpty ? 0 : height / 2
            for (index, role) in roles.enumerated() {
                let icon = UIImageView(image: image(for: role))
                icon.frame = CGRect(x: CGFloat(index) * width / 2, y: 0, width: width / 2, height: iconHeight)
                icon.contentMode = .scaleAspectFit
                status.addSubview(icon)
            }
            // 座席の表示領域は小さいため、全日・全件の詳細は結果表で確認できる。
            let entries = fortunes.map {
                String(session.name(of: $0.from).prefix(1)) + fortuneText($0.result, symbol: true)
            } + spirits.map {
                String(session.name(of: $0.from).prefix(1)) + ($0.result == .white ? "○" : "●")
            }
            if !entries.isEmpty {
                let label = makeLabel(text: entries.joined(separator: "/"),
                                      frame: CGRect(x: 0, y: iconHeight, width: width, height: height - iconHeight))
                label.font = .systemFont(ofSize: 10)
                label.numberOfLines = 2
                status.addSubview(label)
            }
            if let death = player.death {
                deathViews[player.id]?.image = UIImage(named: death.cause == .hang ? "ghost" : "knife")
            } else {
                deathViews[player.id]?.image = nil
            }
        }
    }
}
