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

    private let boardRenderer = DiscussionBoardRenderer()
    private let resultRenderer = DiscussionResultRenderer()
    private let timerController = DiscussionTimerController()
    private var roleInput = DiscussionRoleInput()
    private var dayInput = DiscussionDayInput()

    private var descSubLabelArray: [UILabel] = []
    private var dragSource: UUID?
    private var draggingView: UIView?
    private var pickerView: AlertPickerView?
    private var pickerSelection: [Int]?
    private var displayedTimerRunning: Bool?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.hidesBackButton = true
        endButton.isEnabled = true

        timerStepper.maximumValue = Double(DiscussionCountdown.maximumSeconds)
        timerController.onUpdate = { [weak self] seconds, running in
            self?.renderTimer(seconds: seconds, running: running)
        }
        timerController.refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidActivate(_:)),
                                               name: UIScene.didActivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidEnterBackground(_:)),
                                               name: UIScene.didEnterBackgroundNotification, object: nil)

        resultRenderer.build(in: resultContentView)
        refreshDiscussion()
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
        let presentation = DiscussionPresentation(session: session)
        let outerRect = outerTable.convert(outerTable.bounds, to: view)
        boardRenderer.layout(seats: presentation.seats, outerRect: outerRect, in: view,
                             willRebuild: { self.resetDrag() },
                             configureGestures: { table in
            table.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(UnderDiscussionViewController.tableTapped(sender:))))
            table.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(UnderDiscussionViewController.handlePan(gesture:))))
        }, roleImage: { self.image(for: $0) })
    }

    private func refreshDiscussion() {
        guard let session = session else { return }
        let presentation = DiscussionPresentation(session: session)
        resultRenderer.render(cells: presentation.resultCells)
        boardRenderer.render(seats: presentation.seats, roleImage: { self.image(for: $0) })
    }

    // MARK: - タイマー（表示とライフサイクルの橋渡し）
    private func renderTimer(seconds: Int, running: Bool) {
        if timerStepper.value != Double(seconds) {
            timerStepper.value = Double(seconds)
        }
        let text = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        if timerLabel.text != text { timerLabel.text = text }
        if displayedTimerRunning != running {
            timeStartButton.setImage(UIImage(named: running ? "time_pause" : "time_start"), for: .normal)
            displayedTimerRunning = running
        }
    }

    @IBAction func tapStart(_ sender: Any) {
        timerController.toggle()
    }

    @IBAction func tapStop(_ sender: Any) {
        timerController.stop()
    }

    @IBAction func onStepperChange(_ sender: Any) {
        timerController.setRemainingSeconds(Int(timerStepper.value))
    }

    @objc private func sceneDidEnterBackground(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        timerController.suspendDisplayUpdates()
    }

    @objc private func sceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        timerController.resumeDisplayUpdates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        timerController.resumeDisplayUpdates()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timerController.suspendDisplayUpdates()
        resetDrag()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @IBAction func endGame(_ sender: Any) {
        timerController.stop()
        timerController.suspendDisplayUpdates()
        dayInput.cancel()
        pickerView?.delegate = nil
        pickerView?.dataSource = nil
        pickerView?.removeFromSuperview()
        pickerView = nil
        navigationController?.popToRootViewController(animated: true)
    }

    // MARK: - 日付と吊り・噛み（ピッカーと入力状態の橋渡し）
    private func syncCalendar() {
        guard let session = session else { return }
        let day = session.state.currentDay
        calendarStepper.value = Double(day)
        calendar.image = UIImage(named: "days_" + String(day))
        calendarStepper.isEnabled = pickerView == nil
    }

    @IBAction func calendarChange(_ sender: Any) {
        guard let session = session, pickerView == nil else { return }
        switch dayInput.request(day: Int(calendarStepper.value), in: session) {
        case .showPicker: createPicker()
        case .selected, .ignored: syncCalendar()
        }
    }

    private func createPicker() {
        guard let session = session else { return }
        pickerSelection = nil

        let picker = AlertPickerView()
        picker.items = dayInput.choices.map { dayInput.title(for: $0, in: session) }
        pickerView = picker
        view.addSubview(picker)
        picker.delegate = self
        picker.dataSource = self
        calendarStepper.isEnabled = false
        picker.showPicker()
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        return dayInput.componentCount
    }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        return dayInput.choices.count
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

        guard let session = session else {
            dayInput.cancel()
            syncCalendar()
            return
        }
        switch dayInput.finish(selection: rows, in: session) {
        case .showKilledPicker:
            createPicker()
        case .advanced:
            refreshDiscussion()
            syncCalendar()
        case .cancelled:
            syncCalendar()
        }
    }

    // MARK: - 役職・操作モード（UIKit のタップと入力状態の橋渡し）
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
        roleInput.selectRole(role)
        currentView.image = image(for: role)
        currentView.contentMode = .scaleAspectFit

        descSubLabelArray.forEach { $0.removeFromSuperview() }
        descSubLabelArray.removeAll()
        descriptionLabel.text = DiscussionAction.co.rawValue
        descriptionLabel.backgroundColor = .cyan
        descriptionLabel.textAlignment = .center
        descriptionLabel.sizeToFit()
        var previous = descriptionLabel!
        for action in roleInput.resultActions {
            let label = makeDiscussionLabel(text: action.rawValue, frame: .zero)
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
        let enabled = roleInput.resultsEnabled(in: session)
        descriptionLabel.backgroundColor = roleInput.action == .co ? .cyan : .white
        for label in descSubLabelArray {
            label.isUserInteractionEnabled = enabled
            let selected = label.text == roleInput.action.rawValue
            label.backgroundColor = !enabled ? .gray : selected ? .cyan : .white
        }
    }

    @objc func descTapped(sender: UITapGestureRecognizer) {
        guard pickerView == nil, let label = sender.view as? UILabel,
              let text = label.text, let action = DiscussionAction(rawValue: text),
              action != .none else { return }
        roleInput.selectAction(action)
        resetDrag()
        refreshActionLabels()
    }

    @objc func tableTapped(sender: UITapGestureRecognizer) {
        guard pickerView == nil, let session = session,
              let table = sender.view, let id = boardRenderer.playerID(for: table) else { return }

        switch roleInput.tap(playerID: id, in: session) {
        case .updated:
            refreshActionLabels()
            refreshDiscussion()
        case .resultLimit:
            let warning = UIAlertController(title: "結果表の上限", message: "占い・霊能COはそれぞれ3人まで登録できます。", preferredStyle: .alert)
            warning.addAction(UIAlertAction(title: "OK", style: .default))
            present(warning, animated: true)
        case .ignored:
            break
        }
    }

    // ジェスチャーは UIKit に残し、実際の占い登録は入力側に委譲する。
    @objc func handlePan(gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            resetDrag()
            guard pickerView == nil, let session = session, let source = gesture.view,
                  let id = boardRenderer.playerID(for: source),
                  roleInput.canStartFortune(from: id, in: session),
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
                  let to = boardRenderer.playerID(at: gesture.location(in: view)) else { return }
            if roleInput.recordFortune(from: from, to: to, in: session) {
                refreshDiscussion()
            }
        case .cancelled, .failed:
            resetDrag()
        default:
            break
        }
    }

    private func resetDrag() {
        draggingView?.removeFromSuperview()
        draggingView = nil
        dragSource = nil
    }
}
