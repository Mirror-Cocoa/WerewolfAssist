//
//  InitialisePlayerPositionViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/06/30.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit

class InitialisePlayerPositionViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    
    private var personNum = 10
    @IBOutlet weak var outerTable: UIView!
    @IBOutlet weak var memberList: UITableView!
    @IBOutlet weak var nextButton: UIBarButtonItem!

    private var memberLabelList: [UILabel] = []
    private var innerTableList: [UIView] = []
    private var innerTableRectList: [CGRect] = []

    private var registry = PlayerRegistry()
    // 選択順がそのまま座席順。0番目は常に「あなた」。
    private var selectedPlayerIDs: [UUID] = []
    private var session: GameSession?
    private var didShowSetup = false
    private var didChooseCount = false

    override func viewDidLoad() {
        super.viewDidLoad()
        registry = PlayerRegistry.load()
        if let you = registry.youPlayerId { selectedPlayerIDs = [you] }
        memberList.dataSource = self
        memberList.delegate = self
        memberList.reloadData()
        nextButton.isEnabled = false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if didChooseCount {
            squareTablePositionSet()
            for (index, label) in memberLabelList.enumerated() {
                label.text = selectedPlayerIDs.indices.contains(index)
                    ? registry.player(id: selectedPlayerIDs[index]).map { PlayerNameDisplay.compact($0.name) } : ""
            }
            nextButton.isEnabled = session == nil && selectedPlayerIDs.count == personNum
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didShowSetup else { return }
        didShowSetup = true

        if registry.players.isEmpty {
            showSetupWarning(title: "参加者が未登録です", message: "「参加者を管理」から参加者を登録してください")
        } else if registry.youPlayerId == nil {
            showSetupWarning(title: "「あなた」が未登録です", message: "自分の名前を長押しし本人登録を行ってください")
        } else {
            initSetAlert()
        }
    }

    private func showSetupWarning(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "確認", style: .default) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }

    func initSetAlert() {
        let alert = UIAlertController(title: "人数を入力してください", message: "4〜16までの数値", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        alert.addTextField { text in
            text.keyboardType = .numberPad
            text.placeholder = "4〜16"
        }
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            guard let text = alert?.textFields?.first?.text, let count = Int(text),
                  (4...16).contains(count) else {
                self.showSetupWarning(title: "人数を確認してください", message: "人数は4人〜16人の間で入力してください")
                return
            }
            self.personNum = count
            self.didChooseCount = true
            self.squareTablePositionSet()
            self.refreshSelection()
        })
        present(alert, animated: true)
    }

    private func refreshSelection() {
        for (index, label) in memberLabelList.enumerated() {
            label.text = selectedPlayerIDs.indices.contains(index)
                ? registry.player(id: selectedPlayerIDs[index]).map { PlayerNameDisplay.compact($0.name) } : ""
        }
        nextButton.isEnabled = session == nil && didChooseCount && selectedPlayerIDs.count == personNum
        memberList.reloadData()
    }

    /**
     * 机を描画する
     */
    func squareTablePositionSet() {
        
        let frames = TableDrawUtil.seatFrames(positionCount: personNum, outerRect: outerTable.convert(outerTable.bounds, to: view))
        guard frames.count == personNum, frames != innerTableRectList else { return }
        innerTableList.forEach { $0.removeFromSuperview() }
        innerTableList.removeAll()
        innerTableRectList = frames
        
        var cnt = 0
        
        self.memberLabelList = [UILabel](repeating: UILabel(frame:.zero), count: personNum)
        
        
        for innerTableRect in innerTableRectList {
            let innerTable = UIView.init(frame: innerTableRect)
            innerTable.backgroundColor = UIColor.init(red: 230/255, green: 255/255, blue: 230/255, alpha: 90/100)
            
            //上下左右のCALayerを作成
            let rectArray = [
                CGRect(x: 0, y: 0, width: innerTable.frame.width, height: 1.0),
                CGRect(x: 0, y: 0, width: 1.0, height:innerTable.frame.height),
                CGRect(x: 0, y: innerTable.frame.height, width: innerTable.frame.width, height:-1.0),
                CGRect(x: innerTable.frame.width, y: 0, width: -1.0, height:innerTable.frame.height)
            ]
            
            for idx in 0..<rectArray.count {
                let border = CALayer()
                border.frame = rectArray[idx]
                border.backgroundColor = UIColor.black.cgColor
                innerTable.layer.addSublayer(border)
            }

            // 小テーブルの追加
            self.view.addSubview(innerTable)
            
            // 小テーブルにラベルの追加
            self.memberLabelList[cnt] = UILabel(frame:CGRect(x:0,y:0,width:innerTableRect.width,height:innerTableRect.height))
            
            self.innerTableList.append(innerTable)
            
            if cnt == 0 {
                memberLabelList[cnt].text = selectedPlayerIDs.first.flatMap { registry.player(id: $0) }.map { PlayerNameDisplay.compact($0.name) } ?? ""
            } else {
                memberLabelList[cnt].text = ""
            }
            self.memberLabelList[cnt].textColor = UIColor.black
            self.memberLabelList[cnt].textAlignment = NSTextAlignment.center
            self.memberLabelList[cnt].adjustsFontSizeToFitWidth = true
            self.memberLabelList[cnt].isUserInteractionEnabled = false
            
            innerTable.addSubview(self.memberLabelList[cnt])
            
            cnt += 1
        }
        
    }
    
    // MARK: - TableView
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return registry.players.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "memberCell", for: indexPath)
        guard registry.players.indices.contains(indexPath.row) else { return cell }
        let player = registry.players[indexPath.row]
        cell.textLabel?.text = player.name
        cell.accessoryType = selectedPlayerIDs.contains(player.id) ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        defer { tableView.deselectRow(at: indexPath, animated: true) }
        guard didChooseCount, registry.players.indices.contains(indexPath.row) else { return }
        let id = registry.players[indexPath.row].id
        guard id != registry.youPlayerId else { return }
        if let index = selectedPlayerIDs.firstIndex(of: id) {
            selectedPlayerIDs.remove(at: index)
        } else if selectedPlayerIDs.count < personNum {
            selectedPlayerIDs.append(id)
        }
        refreshSelection()
    }

    // MARK: - 参加者登録
    @IBAction func memberAdd(_ sender: Any) {
        let alert = UIAlertController(title: "参加者の登録を行います。", message: "登録したい参加者の名前を入力してください。", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "参加者名" }
        alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text else { return }
            guard self.registry.add(name: name) else {
                let warning = UIAlertController(title: "登録できません", message: "空欄または同じ名前は登録できません。", preferredStyle: .alert)
                warning.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(warning, animated: true)
                return
            }
            self.registry.save()
            self.refreshSelection()
        })
        present(alert, animated: true)
    }

    // MARK: - 対戦開始
    @IBAction func onClickNextButton(_ sender: Any) {
        // Storyboard ではボタンに Action のみを接続し、Segue はこの処理から1回だけ実行する。
        guard session == nil else { return }
        guard didChooseCount,
              let newSession = GameSession(registry: registry, seatIDs: selectedPlayerIDs, seatCount: personNum) else {
            let alert = UIAlertController(title: "参加者を確認してください",
                                          message: "本人を含めて指定した人数を選択してください。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        session = newSession
        nextButton.isEnabled = false
        performSegue(withIdentifier: "underDiscussion", sender: nil)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        guard segue.identifier == "underDiscussion",
              let under = segue.destination as? UnderDiscussionViewController,
              let session = session else { return }
        // データのコピーや UILabel の移動ではなく、対戦セッションの参照のみ渡す。
        under.session = session
    }
}
