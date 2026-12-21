//
//  UnderDiscussionViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/10/14.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit

class UnderDiscussionViewController: UIViewController, AlertPickerViewDelegate, UIPickerViewDelegate, UIPickerViewDataSource {
    
    var personNum:Int?
    let userDefaults = UserDefaults.standard
    var personList: Array<[String:String]> = []
    var memberLabelList: [UILabel] = []
    var memberStatesViewList: [UIView] = []
    var memberArray: [String] = [];
    
    var innerTableList: [UIView] = []
    var innerTableRectList: [CGRect] = []
    
    var draggingView: UIView? // 途中のView
    var canDrop: Bool = false // ドラッグ＆ドロップ時、そこにドロップできるかどうか
    
    var dragIdx = 0
    var dropIdx = 0
    
    @IBOutlet weak var outerTable: UIView!
    @IBOutlet weak var adjustView: UIView!
    
    @IBOutlet weak var iconView: UIView!
    
    @IBOutlet weak var timeStartButton: UIButton!
    @IBOutlet weak var timeStopButton: UIButton!
    @IBOutlet weak var timerLabel: UILabel!
    @IBOutlet weak var timerStepper: UIStepper!
    
    @IBOutlet weak var endButton: UIBarButtonItem!
    var isFirstTime: [Bool] = []
    
    var timer = Timer()
    var timerDisplay : Int = 0
    var timerGoing = false
    var startTime: TimeInterval = 0     // Startボタンを押した時刻
    var elapsedTime: Double = 0.0       // Stopボタンを押した時点で経過していた時間
    var time : Double = 0.0             // ラベルに表示する時間
    
    // pickerのviewをセット
    var pickerView: AlertPickerView!
    
    enum DiscussionAction {
        case co, white, black, melt, lw, none
    }
    
    var currentRole: Role = .none
    var currentDead: DeathCause = .none
    var currentAction: DiscussionAction = .none
    
    let resultLen = 29
    let resultLenX2 = 58
    
    let fortuneRow = 1
    let spiritRow = 5
    let hangRow = 9
    let killedRow = 10
    
    var hasMemberIcon: [Int] = []
    
    let fortuneArray = ["CO", "白", "黒", "溶"]
    let spiritArray = ["CO", "白", "黒"]
    let hunterArray = ["CO"]
    let sharerArray = ["CO"]
    let werewolfArray = ["CO"]
    let madmanArray = ["CO"]
    
    // 占いCOした人、霊能COした人、共有COした人、狩人COした人
    var fortunePersonArray: [String] = []
    var spiritPersonArray: [String] = []
    var sharerPersonArray: [String] = []
    var hunterPersonArray: [String] = []
    
    // 占われた人、霊能力使われた人 配列は日付[占い元:[占い先:結果]]
    var fortunePersonList: [String:Array<[String:String]>] = [:]
    var spiritPersonList: [String:Array<[String:String]>] = [:]
    
    var hangArray: [String] = []
    var tempHang : String = "";
    
    var isFirst = true
    var isPickerDone = false
    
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
    var descSubLabelArray: [UILabel] = []
    
    var gameState = GameState()
    var seatPlayers: [Player] = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.navigationItem.hidesBackButton = true
        self.squareTablePositionSet()
        
        // 暫定用に何か時間を
        self.timerInitSetting()
        self.createResultTable()
        
        // 15日目までのフラグを生成
        self.isFirstTime = [Bool](repeating: false, count: 15)
        self.isFirstTime[0] = true
        
        self.fortuneView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        self.hunterView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        self.sharerView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        self.madmanView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        self.werewolfView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        self.spiritView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(iconTapped(sender:))))
        
        self.descriptionLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(descTapped(sender:))))
        descriptionLabel.adjustsFontSizeToFitWidth = true
        
        // 参加者の配列を用意
        for val in self.memberLabelList { self.memberArray.append(val.text!) }
    }
    
    // MARK: 机の位置をセット
    func squareTablePositionSet() {
        var targetPerson = 0
        
        for _ in 0..<personList.count {
            if (self.personList[targetPerson]["yourself"] != nil) {
                break
            }
            targetPerson += 1
        }
        
        self.personList.insert(self.personList[targetPerson], at:0)
        self.personList.remove(at: targetPerson + 1)
        
        var cnt = 0
        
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
//            
            innerTable.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tableTapped(sender:))))

            innerTable.addGestureRecognizer(
                UIPanGestureRecognizer(
                    target: self,
                    action: #selector(handlePan(gesture:))
                )
            )
            
            self.innerTableList.append(innerTable)
            
            
            
            self.memberLabelList[cnt].isUserInteractionEnabled = true
            
            innerTable.addSubview(self.memberLabelList[cnt])
            
            cnt += 1
        }
        
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        view.layoutIfNeeded()

        updateStatusViews()
    }
    
    func updateStatusViews() {
        for (idx, innerTable) in innerTableList.enumerated() {
            let frame = calcStatusViewFrame(tableV: innerTable)

            if idx < memberStatesViewList.count {
                memberStatesViewList[idx].frame = frame
            } else {
                let statusView = UIView(frame: frame)
                statusView.backgroundColor = UIColor.gray

                memberStatesViewList.append(statusView)
                view.addSubview(statusView)
            }
        }
    }
    
    func calcStatusViewFrame(tableV: UIView) -> CGRect {
        var pntX: CGFloat = 0
        var pntY: CGFloat = 0

        let insets: UIEdgeInsets
        if #available(iOS 11, *) {
            insets = view.safeAreaInsets
        } else {
            insets = .zero
        }

        let top = round(value: Double(insets.top))
        let left = round(value: Double(insets.left))

        let inUnder = round(value: Double(tableV.frame.maxY)) - top
        let outUnder = round(value: Double(outerTable.frame.maxY))

        let inLeft = round(value: Double(tableV.frame.minX))
        let outLeft = round(value: Double(outerTable.frame.minX)) + left

        let inOver = round(value: Double(tableV.frame.minY)) - top
        let outOver = round(value: Double(outerTable.frame.minY))

        let inRight = round(value: Double(tableV.frame.maxX))
        let outRight = round(value: Double(outerTable.frame.maxX)) + left

        let rectX: CGFloat = 35
        let rectY: CGFloat = 35

        let diffX = (tableV.frame.width - rectX) / 2
        let diffY = (tableV.frame.height - rectY) / 2

        if inUnder == outUnder {
            pntX = tableV.frame.minX + diffX
            pntY = tableV.frame.maxY

        } else if inLeft == outLeft {
            if inOver != outOver {
                pntX = tableV.frame.minX - rectX
                pntY = tableV.frame.minY + diffY
            } else {
                pntX = tableV.frame.minX + diffX
                pntY = tableV.frame.minY - rectY
            }

        } else if inOver == outOver {
            pntX = tableV.frame.minX + diffX
            pntY = tableV.frame.minY - rectY

        } else if inRight == outRight {
            pntX = tableV.frame.maxX
            pntY = tableV.frame.minY + diffY
        }

        return CGRect(
            x: pntX,
            y: pntY,
            width: rectX,
            height: rectY
        )
    }
    
    func statusViewSet(tableV: UIView) {
        
        var rect:CGRect = CGRect.zero
        var pntX:CGFloat = 0
        var pntY:CGFloat = 0
        
        // iOS11以降かどうかで分岐する
        let insets: UIEdgeInsets
        if #available(iOS 11, *) {
            insets = view.safeAreaInsets
        } else {
            insets = .zero
        }
        
        let top:Int = round(value: Double(insets.top))
        let left:Int = round(value: Double(insets.left))
        
        let inUnder = round(value: Double(tableV.frame.maxY)) - top
        let OutUnder = round(value: Double(outerTable.frame.maxY))
        
        let inLeft = round(value: Double(tableV.frame.minX))
        let OutLeft = round(value: Double(outerTable.frame.minX)) + left
        
        let inOver = round(value: Double(tableV.frame.minY)) - top
        let OutOver = round(value: Double(outerTable.frame.minY))
        
        let inRight = round(value: Double(tableV.frame.maxX))
        let OutRight = round(value: Double(outerTable.frame.maxX)) + left
        
        let rectX:CGFloat = 35
        let rectY:CGFloat = 35
        
        let diffX = (tableV.frame.width - rectX) / 2
        let diffY = (tableV.frame.height - rectY) / 2
        
        if (inUnder == OutUnder) {
            pntX = tableV.frame.minX + diffX
            pntY = tableV.frame.maxY
        } else if (inLeft == OutLeft) {
            if (inOver != OutOver) {
                pntX = tableV.frame.minX - rectX
                pntY = tableV.frame.minY + diffY
            } else {
                pntX = tableV.frame.minX + diffX
                pntY = tableV.frame.minY - rectY
            }
        } else if (inOver == OutOver) {
            pntX = tableV.frame.minX + diffX
            pntY = tableV.frame.minY - rectY
        } else if (inRight == OutRight) {
            pntX = tableV.frame.maxX
            pntY = tableV.frame.minY + diffY
        }

        rect = CGRect(x:pntX, y:pntY, width:rectX, height:rectY)
        let statusView = UIView.init(frame: rect)
        
//        statusView.layer.shouldRasterize = true;
        statusView.backgroundColor = UIColor.gray
//            .withAlphaComponent(1.0)
//        statusView.alpha = 1.0
//        statusView.layer.opacity = 1.0
        
        let rectArray = [
            CGRect(x: 0, y: 0, width: statusView.frame.width, height: 1.0),
            CGRect(x: 0, y: 0, width: 1.0, height:statusView.frame.height),
            CGRect(x: 0, y: statusView.frame.height, width: statusView.frame.width, height:-1.0),
            CGRect(x: statusView.frame.width, y: 0, width: -1.0, height:statusView.frame.height)
        ]
        
        for idx in 0..<rectArray.count {
            let border = CALayer()
            border.frame = rectArray[idx]
            border.backgroundColor = UIColor.black.cgColor
            statusView.layer.addSublayer(border)
        }
        
        if (rect != CGRect.zero) {
            self.memberStatesViewList.append(statusView)
            self.view.addSubview(statusView)
        }
                
    }
    
    /**
     * 情報落ち対処
     */
    func round(value: Double) -> Int {
        let number = value as NSNumber
        let before = NSDecimalNumber(string: number.stringValue)
        let handler = NSDecimalNumberHandler(roundingMode: .down, scale: 0, raiseOnExactness:false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)
        let after = before.rounding(accordingToBehavior: handler)
        return after.intValue
    }
    
    /**
     * タイマーの初期設定
     */
    func timerInitSetting() {
        // 暫定04:00にする。(0埋めはしておこう。)
        // 後で人数に合わせよう。
        timerStepper.value = 240
        self.timeDisplay()
    }
    
    
    /**
     * タイマーの表示
     */
    func timeDisplay() {
        timerLabel.text = NSString(format: "%02d:%02d",
                                   Int(self.timerStepper.value)/60,
                                   Int(self.timerStepper.value)%60) as String
    }
    
    /**
     * スタートボタン or 一時停止ボタンが押された時
     */
    @IBAction func tapStart(_ sender: Any) {
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        // 0秒なら返す
        if(self.timerStepper.value == 0) { return }
//         状態切り替え
        self.timerGoing = !self.timerGoing
        let timerButton = (sender as! UIButton)
        
        if self.timerGoing {
            // 画像切り替え
            timerButton.setImage(UIImage(named: "time_pause"), for: .normal)
            startTime = Date().timeIntervalSince1970
            // 1秒おきに関数「update」を呼び出す
            self.timer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(self.update), userInfo: nil, repeats: true)
        } else {
            timerButton.setImage(UIImage(named: "time_start"), for: .normal)
            timer.invalidate()
        }
        
    }
    // 1秒ごとに呼び出される処理
    @objc func update() {
        self.timerStepper.value -= 1
        // 「ss:mm」形式でラベルに表示する
        self.timeDisplay()
        
        // ステッパーの管理条件はまた今度。。。
//        if(Int(self.timerStepper.value) % 30 == 0) {
//            self.timerStepper.stepValue += Double(Int(self.timerStepper.value) % 30);
//        } else {
//            self.timerStepper.stepValue = 30
//        }
        // 0秒になったら全て止める。
        if(self.timerStepper.value == 0) {
            self.timerStop()
        }
    }
    
    
    
    @IBAction func tapStop(_ sender: Any) {
        self.timerStop()
        self.timeDisplay()
    }
    
    @IBAction func onStepperChange(_ sender: Any) {
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        if self.timerStepper.stepValue == 0 {
            self.timerStop()
        }
        self.timeDisplay()
//        self.timerStepper.stepValue = 30
    }
    
    func timerStop () {
        if self.timerGoing {
            self.timeStartButton.setImage(UIImage(named: "time_start"), for: .normal)
        }
        self.timerGoing = false
        timer.invalidate()
        self.timerStepper.value = 0
    }
    
    
    /*
     * カレンダーの時間が変わったら
     */
    @IBAction func calendarChange(_ sender: Any) {
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        self.calendar.image = UIImage(named: "days_" + String(Int(self.calendarStepper.value)))
        if (!(self.isFirstTime[Int(self.calendarStepper.value) - 1])) {
            self.currentDead = .hang
            self.createPicker()
            self.isFirstTime[Int(self.calendarStepper.value) - 1] = true
            
        }
    }
    
    /*
     * ピッカーがキャンセル、若しくは何も選択されていなかった場合
     */
    func calendarReset () {
        self.isFirstTime[Int(self.calendarStepper.value) - 1] = false
        self.calendarStepper.value -= 1
        self.calendar.image = UIImage(named: "days_" + String(Int(self.calendarStepper.value)))
        self.tempHang = "";
    }
    
    /*
     * ピッカーの作成
     * 処刑の場合は1つ、噛みの場合は2つ作成する
     */
    func createPicker() {
        self.pickerView = AlertPickerView()
        self.view.addSubview(pickerView)
        
        self.pickerView.items = self.memberArray
        
        // 吊り/噛みによって文言を変更
        if (currentDead == .hang) {
            self.pickerView.items.insert("【吊られた人を選択】", at: 0)
        } else if (currentDead == .killed) {
            self.pickerView.items.insert("【噛まれた人を選択】", at: 0)
            self.pickerView.items.insert("GJ", at: 1)
            self.pickerView.items.remove(value: self.tempHang)
        }
        
        self.pickerView.delegate = self
        self.pickerView.dataSource = self as? AlertPickerViewDataSource
        
        self.pickerView.showPicker()
    
    }
    
    
    
    
    /*
     * ピッカーのデリゲートメソッド
     */
    // MARK: - ピッカーのデリゲートメソッド
    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        return (self.currentDead == .killed) ? 2 : 1
    }
    func pickerView(_ namePickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        return self.pickerView.items.count
    }
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        return self.pickerView.items[row]
    }
    // pickerViewがタップされた時の処理
    func pickerView(pickerView: UIPickerView, didSelect num: [Int]) {
        self.isPickerDone = true
        let num0 = num[0]
        
        // 未選択の場合return
        if (num0 == 0) {
            calendarReset()
            return
        }

        if (self.currentDead == .hang) {
            // 吊られた場合の処理
            self.tempHang = self.pickerView.items[num0];
            self.currentDead = .killed
            self.createPicker()
        } else if (self.currentDead == .killed) {
            
            let num1 = num[1]
            // 同一の場合return
            if (!(num0 == 1 && num1 == 1)){
                if (num0 == num1 || (num0 == 1 && num1 > 1)) {
                    calendarReset()
                    return
                }
            }
            
            // 噛まれた場合の処理
            deadImage(name: self.tempHang, isHang: true)
            createResult(row: self.hangRow, column: Int(self.calendarStepper.value) - 2, name: self.tempHang)
            self.hangArray.append(self.tempHang)
            self.memberArray.remove(value: self.tempHang)
            
            var human1 = self.pickerView.items[num0]
            var human2 = self.pickerView.items[num1]
            
            if (num0 == 1) {
                human1 = "-"
            } else {
                // GJの場合は消さない
                self.memberArray.remove(value: self.pickerView.items[num0])
                deadImage(name: self.pickerView.items[num0], isHang: false)
            }
            
            if (num1 == 0 || num1 == 1) {
                human2 = "-"
            } else {
                // GJの場合は消さない
                self.memberArray.remove(value: self.pickerView.items[num1])
                deadImage(name: self.pickerView.items[num1], isHang: false)
            }

            createFortuneResult(row: self.killedRow, column: (Int(self.calendarStepper.value) * 2) - 3, name: "", target: human1, result: human2, isInit: false)
            
        }
    }
    
    func pickerViewDidSHow(pickerView: UIPickerView) {
        self.calendarStepper.isEnabled = false
    }
    
    func pickerViewDidHide(pickerView: UIPickerView) {
        if (!self.isPickerDone) {
            calendarReset()
        }
        self.calendarStepper.isEnabled = true
        self.isPickerDone = false
    }
    
    func deadImage (name: String, isHang: Bool) {
        // UIImageView 初期化
        let imageView = (isHang) ? UIImageView(image:UIImage(named:"ghost")!) : UIImageView(image:UIImage(named:"knife")!)

        // 死亡者のテーブルの大きさを取得
        for idx in 0..<self.memberLabelList.count {
            if (self.memberLabelList[idx].text == name) {
                // その人のテーブルビューを取得する
                // 画像の中心を内部テーブルの中心に設定
                imageView.frame = self.innerTableList[idx].frame
                break
            }
        }
        
        imageView.alpha = 0.7
        self.view.addSubview(imageView)
    }
    
    
    // MARK: - 結果テーブルの生成
    func createResultTable() {
        let labelTextList = ["", "占", "", "", "", "霊", "", "", "", "吊", "噛"]
        // short = true, long = false
        let labelTypeList = [false, true, true, true, true, true, true, true, true, false, true]
        
        for row in 0..<labelTextList.count {
            if (!labelTypeList[row]) {
                createInitResult(row: row, title: labelTextList[row])
            } else {
                createFortuneResultTable(row: row, title: labelTextList[row])
            }
        }
    }
    // MARK: - 結果テーブルの初回生成
    func createInitResult(row: Int, title: String) {
        // タイトル部分
        let titleTableFrame = UIView.init(frame: CGRect.init(x: 0, y: 0, width: self.resultLen, height: self.resultLen))
        self.resultTable.addSubview(createBorder(v: titleTableFrame))
        // 制約を制定
        constraintsInit(v: titleTableFrame)
        titleTableFrame.leadingAnchor.constraint(equalTo: self.resultTable.leadingAnchor).isActive = true
        titleTableFrame.topAnchor.constraint(equalTo: self.resultTable.topAnchor, constant: CGFloat(row * self.resultLen)).isActive = true
        
        // 結果テーブルにラベルの追加
        titleTableFrame.addSubview(createLabel(txt: title, v: titleTableFrame))
        
        for column in 0..<15 {
            // ヘッダーラベルの制定
            createResult(row: row, column: column, name: (row == 0) ? String(column + 1) + "日目" : "")
        }
    }
    // MARK: - 結果テーブルの生成
    func createResult(row: Int, column: Int, name: String) {
        let longTableFrame = UIView.init(frame: CGRect.init(x: 0, y: 0, width: self.resultLenX2, height: self.resultLen))
        self.resultTable.addSubview(createBorder(v: longTableFrame))
        
        // 制約を制定
        constraintsInit(v: longTableFrame)
        longTableFrame.leadingAnchor.constraint(equalTo: self.resultTable.leadingAnchor, constant: CGFloat(column * self.resultLenX2 + self.resultLen)).isActive = true
        longTableFrame.topAnchor.constraint(equalTo: self.resultTable.topAnchor, constant: CGFloat(row * self.resultLen)).isActive = true
        
        // ヘッダーラベルの制定
        longTableFrame.addSubview(createLabel(txt: name, v: longTableFrame))
    }
    // MARK: - 占い結果の生成（霊媒も）
    func createFortuneResultTable(row: Int, title: String) {
        for column in 0..<31 {
            createFortuneResult(
                row: row, column: column,
                name: (column == 0) ? title : "",
                target: (title == "占" || title == "霊") ? "対象" : "",
                result: (title == "占" || title == "霊") ? "結果" : "",
                isInit: true
            )
        }
    }
    
    func createFortuneResult(row: Int, column: Int, name: String, target: String, result: String, isInit: Bool) {
        let tableFrame = UIView.init(frame: CGRect.init(x: 0, y: 0, width: self.resultLen, height: self.resultLen))
        if (isInit) {
            self.resultTable.addSubview(createBorder(v: tableFrame))
        } else {
            self.resultTable.addSubview(tableFrame)
        }
        
        // 制約を制定
        constraintsInit(v: tableFrame)
        tableFrame.leadingAnchor.constraint(equalTo: self.resultTable.leadingAnchor, constant: CGFloat(column * self.resultLen)).isActive = true
        tableFrame.topAnchor.constraint(equalTo: self.resultTable.topAnchor, constant: CGFloat(row * self.resultLen)).isActive = true
        self.resultContentView.frame.size.height += CGFloat(row * self.resultLen + self.resultLen)
        
        // ラベルの追加
        if (isInit) {
            tableFrame.addSubview(createLabel(txt: (column == 0) ? name : (column % 2 != 0) ? target : result, v: tableFrame))
        } else {
            tableFrame.addSubview(createLabelWithTag(txt: target, v: tableFrame, row: row, column: column))
            
            // 結果分の作成
            let resultTableFrame = UIView.init(frame: CGRect.init(x: 0, y: 0, width: self.resultLen, height: self.resultLen))
            self.resultTable.addSubview(resultTableFrame)
            constraintsInit(v: resultTableFrame)
            resultTableFrame.leadingAnchor.constraint(equalTo: self.resultTable.leadingAnchor, constant: CGFloat(column * self.resultLen + self.resultLen)).isActive = true
            resultTableFrame.topAnchor.constraint(equalTo: self.resultTable.topAnchor, constant: CGFloat(row * self.resultLen)).isActive = true
            self.resultContentView.frame.size.height += CGFloat(row * self.resultLen + self.resultLen)
            
            resultTableFrame.addSubview(createLabelWithTag(txt: result, v: resultTableFrame, row: -row, column: -column))
        }
    }
    
    
    
    func createBorder(v: UIView) -> UIView {
        //上下左のCALayerを作成
        let rectArray = [
//            CGRect(x: 0, y: 0, width: v.frame.width, height: 1.0),
            CGRect(x: 0, y: 0, width: 1.0, height:v.frame.height),
            CGRect(x: 0, y: v.frame.height, width: v.frame.width, height:-1.0),
//            CGRect(x: v.frame.width, y: 0, width: -1.0, height:v.frame.height)
        ]
        
        for idx in 0..<rectArray.count {
            let border = CALayer()
            border.frame = rectArray[idx]
            border.backgroundColor = UIColor.black.cgColor
            v.layer.addSublayer(border)
        }
        return v
    }
    
    func createBorder4(v: UIView) -> UIView {
        //上下左のCALayerを作成
        let rectArray = [
            CGRect(x: 0, y: 0, width: v.frame.width, height: 1.0),
            CGRect(x: 0, y: 0, width: 1.0, height:v.frame.height),
            CGRect(x: 0, y: v.frame.height, width: v.frame.width, height:-1.0),
            CGRect(x: v.frame.width, y: 0, width: -1.0, height:v.frame.height)
        ]
        
        for idx in 0..<rectArray.count {
            let border = CALayer()
            border.frame = rectArray[idx]
            border.backgroundColor = UIColor.black.cgColor
            v.layer.addSublayer(border)
        }
        return v
    }
    
    func constraintsInit(v: UIView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalTo: self.resultTable.widthAnchor, constant: v.frame.size.width).isActive = true
        v.heightAnchor.constraint(equalTo: self.resultTable.heightAnchor, constant: v.frame.size.height).isActive = true
    }
    
    func createLabel(txt: String, v: UIView) -> UILabel {
        let resultLabel = UILabel(frame:CGRect(x:0,y:0,width:v.frame.size.width,height:v.frame.size.height))
        resultLabel.text = txt
        resultLabel.textColor = UIColor.black
        resultLabel.textAlignment = NSTextAlignment.center
        resultLabel.adjustsFontSizeToFitWidth = true
        resultLabel.isUserInteractionEnabled = true
        return resultLabel
    }
    
    func createLabelWithTag(txt: String, v: UIView, row: Int, column: Int) -> UILabel {
        let resultLabel = UILabel(frame:CGRect(x:0,y:0,width:v.frame.size.width,height:v.frame.size.height))
        resultLabel.text = txt
        resultLabel.textColor = UIColor.black
        resultLabel.textAlignment = NSTextAlignment.center
        resultLabel.adjustsFontSizeToFitWidth = true
        resultLabel.isUserInteractionEnabled = true
        resultLabel.tag = row * 31 + column
        return resultLabel
    }
    
    /*
     * アイコンが押されたら
     */
    // MARK: - アイコン（[占]など）タップ時
    @objc func iconTapped(sender: UITapGestureRecognizer) {
        print(sender.view!)
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        if let currentV = sender.view {
            // 画像のコピー
            // ビットマップ画像のcontextを作成.
            UIGraphicsBeginImageContextWithOptions(currentV.bounds.size, false, 0.0)
            // 対象のview内の描画をcontextに複写する.
            currentV.layer.render(in: UIGraphicsGetCurrentContext()!)
            // 現在のcontextのビットマップをUIImageとして取得.
            self.currentView.image = UIGraphicsGetImageFromCurrentImageContext()!
            // contextを閉じる.
            UIGraphicsEndImageContext()
            // 縦横比率を保ちつつ画像をUIImageViewの大きさに合わせる.
            self.currentView.contentMode = UIView.ContentMode.scaleAspectFit
            
            // 元々のsubviewは消す
            self.view.subviews.forEach {
                if $0.tag == 1000{
                    $0.removeFromSuperview()
                }
            }
        
            // ラベルの設定
            if currentV.frame.minY == self.iconView.frame.minY {
                self.currentRole = .fortune
                self.currentAction = .co
                descriptionDisplay(labels: self.fortuneArray)
                
            }
            
            if currentV.frame.maxY == self.iconView.frame.maxY {
                let viewWidth = CGFloat(39)
                let calcWidth = CGFloat(currentV.frame.origin.x / viewWidth)
                switch calcWidth {
                case 0:
                    self.currentRole = .spirit
                    self.currentAction = .co
                    descriptionDisplay(labels: self.spiritArray)
                    break
                case 1:
                    self.currentRole = .hunter
                    self.currentAction = .co
                    descriptionDisplay(labels: self.hunterArray)
                    break
                case 2:
                    self.currentRole = .sharer
                    self.currentAction = .co
                    descriptionDisplay(labels: self.sharerArray)
                    break
                case 3:
                    self.currentRole = .madman
                    self.currentAction = .co
                    descriptionDisplay(labels: self.madmanArray)
                    break
                case 4:
                    self.currentRole = .werewolf
                    self.currentAction = .co
                    descriptionDisplay(labels: self.werewolfArray)
                    break
                default:
                    self.currentRole = .none
                    break
                }
            }
            self.descriptionLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(descTapped(sender:))))
        }
    }
    // MARK: - CO 白などの配置
    func descriptionDisplay (labels: [String]) {
        self.descriptionLabel.text = labels[0]
        self.descriptionLabel.backgroundColor = UIColor.cyan
        self.descriptionLabel.textAlignment = NSTextAlignment.center
        self.descriptionLabel.sizeToFit()
        var prevLabel = self.descriptionLabel
        
        for idx in 0..<labels.count - 1 {
            self.descSubLabelArray.append(UILabel.init(frame: .zero))
            
            if (self.currentRole == .fortune && self.fortunePersonArray.count == 0 ||
                self.currentRole == .spirit && self.spiritPersonArray.count == 0) {
                self.descSubLabelArray[idx].backgroundColor = UIColor.gray
            } else {
                self.descSubLabelArray[idx].backgroundColor = UIColor.white
            }
            
            self.descSubLabelArray[idx].text = labels[idx + 1]
            self.descSubLabelArray[idx].tag = 1000
            self.descSubLabelArray[idx].sizeToFit()
            self.descSubLabelArray[idx].textAlignment = NSTextAlignment.center
            self.view.addSubview(self.descSubLabelArray[idx])

            // ラベルの制約を制定
            self.descSubLabelArray[idx].translatesAutoresizingMaskIntoConstraints = false
            self.descSubLabelArray[idx].leadingAnchor.constraint(equalTo: (prevLabel?.trailingAnchor)!, constant: CGFloat(30)).isActive = true
            self.descSubLabelArray[idx].topAnchor.constraint(equalTo: (prevLabel?.topAnchor)!).isActive = true
            
            self.descSubLabelArray[idx].widthAnchor.constraint(equalTo: (prevLabel?.widthAnchor)!).isActive = true
            self.descSubLabelArray[idx].heightAnchor.constraint(equalTo: (prevLabel?.heightAnchor)!).isActive = true
            
            if (self.currentRole == .fortune && self.fortunePersonArray.count != 0 ||
                self.currentRole == .spirit && self.spiritPersonArray.count != 0) {
                self.descSubLabelArray[idx].isUserInteractionEnabled = true
            }
            
            self.descSubLabelArray[idx].addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(descTapped(sender:))))
            prevLabel = self.descSubLabelArray[idx]
        }
    }
    

    
    /*
     * 説明ラベルが押されたら
     */
    // MARK: - CO 白などがタップされたら
    @objc func descTapped(sender: UITapGestureRecognizer) {
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        print(self.currentRole)
        if let label = sender.view as? UILabel {
            
            // 背景色を修正
            self.descriptionLabel.backgroundColor = (self.descriptionLabel.text != label.text) ? UIColor.white : UIColor.cyan
            for idx in 0..<self.descSubLabelArray.count {
                if (self.currentRole == .fortune && self.fortunePersonArray.count != 0 ||
                    self.currentRole == .spirit && self.spiritPersonArray.count != 0) {
                    self.descSubLabelArray[idx].backgroundColor = (self.descSubLabelArray[idx].text != label.text) ? UIColor.white : UIColor.cyan
                }
            }
            
            switch label.text {
                case "CO" :
                    self.currentAction = .co
                    break
                case "白" :
                    self.currentAction = .white
                    break
                case "黒" :
                    self.currentAction = .black
                    break
                case "溶" :
                    self.currentAction = .melt
                    break
                case "疑惑" : break
                case "LWCO" : break
                case .none: break
                default: break
            }
            
        }
    }
    
    /*
     * テーブルの人間がタップされたら
     */
    // MARK: - 参加者タップ時
    @objc func tableTapped(sender: UITapGestureRecognizer) {
        if !self.endButton.isEnabled {
            self.endButton.isEnabled = true
        }

        guard currentRole != .none else { return }

        guard
            let tableV = sender.view,
            let playerInfo = getPlayerInfo2(from: tableV)
        else {
            return
        }
        
        // COの場合はCOに移行
//        if currentAction == .co { applyCO(to: player) }
//        func applyCO(to player: Player, role: Role) {
        if currentAction == .co { applyCO(to: playerInfo.player, role: currentRole) }
        
        // 霊能の場合は霊能処理に移行
        if currentRole == .spirit {
            applySpiritResult(
                row: spiritPersonArray.count + spiritRow,
                name: playerInfo.player.name
            )
        }
    }
    
    /*
     * CO処理：参加者がCOした場合、右下のテーブルに人名を書き込む
     */
    // MARK: - CO処理
    func applyCO(
        to player: (name: String, statusView: UIView)
    ) {
        let name = player.name
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }

        print("呼び出し")
        print(name)
        
        
            
        switch currentRole {
        case .fortune:
            guard !fortunePersonArray.contains(name) else { return }
            self.fortunePersonArray.append(name)
            writeCOPersonName(
                row: fortunePersonArray.count + fortuneRow,
                name: name
            )
            break

        case .spirit:
            guard !spiritPersonArray.contains(name) else { return }
            self.spiritPersonArray.append(name)
            writeCOPersonName(
                row: spiritPersonArray.count + spiritRow,
                name: name
            )
            break
            
        default: break
        }
        
        if let label = memberLabelList.first(where: { $0.text == name }) {
            label.isUserInteractionEnabled = true
        }
        
        for idx in 0..<self.descSubLabelArray.count {
            self.descSubLabelArray[idx].backgroundColor = UIColor.white
            self.descSubLabelArray[idx].isUserInteractionEnabled = true
        }
        
        player.statusView.backgroundColor = UIColor.white
        drawStatusView(
            targetStatusView: createBorder4(v: player.statusView),
            changeIcon1: true
        )
    }
    
    /*
     * COした人名書き込み処理
     */
    func writeCOPersonName(row: Int, name: String) {
        let tableFrame = UIView(
            frame: CGRect(
                x: 0,
                y: 0,
                width: resultLen,
                height: resultLen
            )
        )

        resultTable.addSubview(tableFrame)
        constraintsInit(v: tableFrame)

        tableFrame.leadingAnchor
            .constraint(equalTo: resultTable.leadingAnchor)
            .isActive = true

        tableFrame.topAnchor
            .constraint(
                equalTo: resultTable.topAnchor,
                constant: CGFloat(row * resultLen)
            )
            .isActive = true

        tableFrame.addSubview(
            createLabel(txt: name, v: tableFrame)
        )
    }
    
    // MARK: - CO処理2
    func applyCO(to player: Player, role: Role) {

        let playerCOs = gameState.roleCOs.filter {
            $0.playerId == player.id
        }

        guard !playerCOs.contains(where: {
            $0.role == role
        }) else {
            return
        }

        guard playerCOs.count < 2 else {
            return
        }

        gameState.roleCOs.append(
            RoleCO(
                playerId: player.id,
                role: role
            )
        )

        saveGameState()
        refreshStatusView(for: player.id)

        if role == .fortune {
            setupFortuneCO(for: player)
        }
    }
    
    func setupFortuneCO(for player: Player) {
        // TODO
    }
    
    func refreshStatusView(for playerId: UUID) {
        for co in gameState.roleCOs {
            let name = gameState.players.first {
                $0.id == co.playerId
            }?.name ?? "unknown"

            NSLog(
                "CO: %@ / %@",
                name,
                String(describing: co.role)
            )
        }
        
//        今の UnderDiscussionViewController では、CO時の表示更新を tableTapped の中で直接やっています。
//        具体的にはこの流れです。
//
//        @objc func tableTapped(sender: UITapGestureRecognizer) {
//            ...
//        }
//        その中で、
//        var targetStatusView = UIView()
//
//        for idx in 0..<self.memberLabelList.count {
//            if self.memberLabelList[idx].text == target.text! {
//                targetStatusView = self.memberStatesViewList[idx]
//                break
//            }
//        }
//        で対象のステータスViewを探して、
//        targetStatusView.backgroundColor = UIColor.white
//        したり、
//        targetStatusView.addSubview(imageView)
//        してCOアイコンを描いています。
        
        // playerIdから座席indexを取得
        // statusViewを取得
        // roleCOsを取得
        // 一度COアイコンを消す
        // roleCOsを元に描き直す
    }


    
    /*
     * 霊能結果の反映
     */
    // MARK: - 霊能結果反映
    func applySpiritResult(row: Int, name: String) {

        if (Int(self.calendarStepper.value) == 0 || self.hangArray.count == 0 || !self.spiritPersonArray.contains(name)) { return }
        var spiritResultStr = ""
        // ステータスビューの反映用(前日吊られた人のを反映する)
        var spiritStatusView = UIView()
        for idx in 0..<self.memberLabelList.count {
            if (self.memberLabelList[idx].text == self.hangArray[Int(self.calendarStepper.value) - 2]) {
                // その人のステータスビューを取得する
                spiritStatusView = self.memberStatesViewList[idx]
                break
            }
        }
        let row = self.spiritPersonArray.index(of: name)! + self.spiritRow + 1
        let column = (Int(self.calendarStepper.value) * 2) - 1
        
        
        // テーブルを一旦削除 (もっといい方法がありそう。。)
        for childView in self.resultTable.subviews {
            if type(of: (childView as NSObject)).isEqual(UIView.self) {
                for grandChildView in childView.subviews {
                    if type(of: (grandChildView as NSObject)).isEqual(UILabel.self) {
                        if grandChildView.tag == row * 31 + column || grandChildView.tag == -row * 31 - column{
                            grandChildView.removeFromSuperview()
                            break
                        }
                    }
                }
            }
        }
        
        // TODO: 黒の場合、占い文字列を黒くする。白の場合、枠線を引く
        switch self.currentAction {
        case .black :
            spiritResultStr = "黒";
            spiritStatusView.backgroundColor = UIColor.black
            break
        case .white :
            spiritResultStr = "白";
            spiritStatusView.backgroundColor = UIColor.white
            spiritStatusView = createBorder4(v: spiritStatusView)
            break
        default : break
        }
        
        self.createFortuneResult(row: row,
                                 column: column,
                                 name: "",
                                 target: self.hangArray[Int(self.calendarStepper.value) - 2],
                                 result: spiritResultStr,
                                 isInit: false
        )
        
    }
    
    
    /*
     * テーブルの人間がドラッグ＆ドロップされたら
     */
    // MARK: - ドラッグ & ドロップ
    @objc func handlePan(gesture: UIPanGestureRecognizer) {
        if (!self.endButton.isEnabled) { self.endButton.isEnabled = true }
        if currentRole == .none { return }
        if let tableV = gesture.view,
            let player = getPlayerInfo(from: tableV) {
                
                let name = player.name
                let targetStatusView = player.statusView
            
            switch gesture.state {
                
            case .began: // ドラッグ開始
                
                
                
                switch self.currentRole {
                case .fortune:
                    // 占い師ドラッグ処理
                    guard currentAction == .white ||
                          currentAction == .black ||
                          currentAction == .melt
                    else { return }

                    guard fortunePersonArray.contains(name) else { return }

                    guard let sourceView = gesture.view else { return }

                    guard let idx = innerTableList.firstIndex(
                        where: { $0 === sourceView }) else {
                        return
                    }

                    dragIdx = idx
                    draggingView = sourceView.snapshotView(afterScreenUpdates: false)

                    if let draggingView {
                        draggingView.center = gesture.location(in: view)
                        view.addSubview(draggingView)
                    }

                case .hunter: break
                case .sharer: break
                case .madman: break
                case .werewolf: break
                case .spirit: break
                case .none: break
                }
                break
            case .changed:// 指を動かしている途中
                
                switch self.currentRole {
                case .fortune:
                    switch self.currentAction {
                    case .white, .black, .melt:
                        let point = gesture.location(in: view)

                        dropIdx = -1
                        canDrop = false

                        for idx in 0..<innerTableList.count {
                            guard innerTableList[idx].frame.contains(point) else {
                                continue
                            }

                            dropIdx = idx
                            canDrop = dragIdx != dropIdx
                            break
                        }

                        draggingView?.center = point
                        
                    default: break
                    }
                default: break
                }
                
                            
                
            
            case .ended:
                defer {
                    draggingView?.removeFromSuperview()
                    draggingView = nil
                    canDrop = false
                    dropIdx = -1
                }

                guard canDrop else { return }
                guard dropIdx >= 0 else { return }

                let fromPerson = name
                let toPerson = memberLabelList[dropIdx].text ?? ""
                
//                guard let fromId = gameState.players.first(where: {
//                    $0.name == fromPerson
//                })?.id else {
//                    return
//                }
//                
//                guard let toId = gameState.players.first(where: {
//                    $0.name == toPerson
//                })?.id else {
//                    return
//                }

                guard !toPerson.isEmpty else { return }
                
                
                
//                applyFortuneResult(fromId: UUID, toId: UUID)

                applyFortuneResult(
                    fromPerson: fromPerson,
                    toPerson: toPerson
                )

            case .cancelled, .failed:
                draggingView?.removeFromSuperview()
                draggingView = nil
                canDrop = false
                dropIdx = -1
                            
                
            
            default: break
                
            }
            
        }
        
    }
    
    /*
     タップ / ドラッグ & ドロップ時の共通処理
     参加者名とstatusViewを取得
     */
    // MARK: - タップ / ドラッグ & ドロップ時の共通処理
    func getPlayerInfo(from tableView: UIView) -> (name: String, statusView: UIView)? {
        guard let idx = innerTableList.firstIndex(where: { $0 === tableView }) else {
            return nil
        }

        guard let name = memberLabelList[idx].text else {
            return nil
        }

        return (
            name: name,
            statusView: memberStatesViewList[idx]
        )
    }
    
    func getPlayerInfo2(
        from tableView: UIView
    ) -> (player: Player, statusView: UIView)? {

        guard let idx = innerTableList.firstIndex(where: {
            $0 === tableView
        }) else {
            return nil
        }

        guard seatPlayers.indices.contains(idx),
              memberStatesViewList.indices.contains(idx) else {
            return nil
        }

        return (
            player: seatPlayers[idx],
            statusView: memberStatesViewList[idx]
        )
    }
    
    /*
     targetStatusViewの共通描画処理
     */
    // MARK: - targetStatusViewの共通描画処理
    func drawStatusView(
        targetStatusView: UIView,
        changeIcon1: Bool
    ) {
        // currentViewを画像化
        UIGraphicsBeginImageContextWithOptions(
            CGSize(
                width: self.currentView.bounds.size.width,
                height: self.currentView.bounds.size.height
            ),
            false,
            0.0
        )

        self.currentView.layer.render(
            in: UIGraphicsGetCurrentContext()!
        )

        guard let image = UIGraphicsGetImageFromCurrentImageContext() else {
            UIGraphicsEndImageContext()
            return
        }

        UIGraphicsEndImageContext()

        let dispSize = targetStatusView.bounds.size

        let imageView = UIImageView(image: image)

        imageView.frame = CGRect(
            x: changeIcon1 ? 0 : dispSize.width / 2,
            y: 0,
            width: dispSize.width / 2,
            height: dispSize.height / 2
        )

        imageView.contentMode = .scaleAspectFit
        targetStatusView.addSubview(imageView)
        
        for idx in 0..<memberLabelList.count {
            print(
                idx,
                memberLabelList[idx].text ?? "nil",
                memberStatesViewList[idx],
                memberStatesViewList[idx].superview as Any
            )
        }
    }
    
    
    /*
     占い結果の反映
     */
    // MARK: - 占い結果反映
    func applyFortuneResult(fromPerson: String, toPerson: String) {
        guard let fortuneIndex = fortunePersonArray.firstIndex(of: fromPerson) else {
            return
        }

        let row = fortuneIndex + fortuneRow + 1
        let column = (Int(calendarStepper.value) * 2) - 1

        guard let targetIndex = memberLabelList.firstIndex(
            where: { $0.text == toPerson }
        ) else {
            return
        }

        let targetStatusView = memberStatesViewList[targetIndex]

        let startStr = addResultLabel(
            fromName: fromPerson,
            toName: toPerson
        )

        let fortuneResultStr = getCurrentResultLabel(isLabel: false)

        let resultLabel = createLabel(
            txt: startStr,
            v: targetStatusView
        )

        let dispSize = targetStatusView.frame.size

        let addDict = [
            toPerson: fortuneResultStr
        ]
        
        
        
//        1. 既存の name → Player.id を引けるようにする
//        2. fortuneResults へ保存する
//        3. 旧 fortunePersonList をまだ消さず並行稼働
//        4. statusViewを fortuneResults から再描画
//        5. #23再現テスト
//        6. 問題なければ旧fortunePersonList依存を減らす
        
//        fromPerson
        
//        gameState.fortuneResults.removeAll {
//            $0.from == fromId &&
//            $0.day == gameState.currentDay
//        }
        
//        switch self.currentAction {
//        case .black : return (isLabel) ? "●" : "黒"
//        case .white : return (isLabel) ? "○" : "白"
//        case .melt : return "溶"
//        default : return ""
//        }
        
//        gameState.fortuneResults.append(
//            FortuneResult(
//                from: fromId,
//                to: toId,
//                day: gameState.currentDay,
//                result: .white
//            )
//        )
        
        // 占われた人、 [占い元:[日付] => [占い先:結果]]
        if let prevFromInfo = self.fortunePersonList[fromPerson] {
            // 占い元がいる場合、配列の情報を更新。同一条件なら何もしない
            if (prevFromInfo.contains(addDict)) { return }
            
            // 修正前のバックグラウンドを修正(prevDictのtoが、誰かの占い先、霊媒先、占いCO、霊媒CO、共有COでないことを確認してからgrayにする)
            var isWhiteCO = false
            var isEvenOnce = false
            var correnctTarget = ""
            for (key, _) in prevFromInfo[Int(self.calendarStepper.value) - 1] {
                correnctTarget = key
                
                self.fortunePersonList[fromPerson]![Int(self.calendarStepper.value) - 1] = addDict
                
                isWhiteCO = self.fortunePersonArray.contains(key) || self.spiritPersonArray.contains(key) || self.sharerPersonArray.contains(key) || self.hunterPersonArray.contains(key)
                isEvenOnce = self.existCheck(name: key, targetList: self.fortunePersonList) || self.existCheck(name: key, targetList: self.spiritPersonList)

            }
            
            // テーブルを一旦削除 (もっといい方法がありそう。。)
            for childView in self.resultTable.subviews {
                if type(of: (childView as NSObject)).isEqual(UIView.self) {
                    for grandChildView in childView.subviews {
                        if type(of: (grandChildView as NSObject)).isEqual(UILabel.self) {
                            if grandChildView.tag == row * 31 + column || grandChildView.tag == -row * 31 - column{
                                grandChildView.removeFromSuperview()
                                break
                            }
                        }
                    }
                }
            }
            
            
            var correctStatusView = UIView()
            for idx in 0..<self.memberLabelList.count {
                if (self.memberLabelList[idx].text == correnctTarget) {
                    // その人のステータスビューを取得する
                    correctStatusView = self.memberStatesViewList[idx]
                    break
                }
            }
            correctStatusView.subviews.forEach {
                if $0.tag == row * 31 + column{
                    $0.removeFromSuperview()
                }
            }
            // ステータスビューの修正
            if (!isWhiteCO && !isEvenOnce){
                correctStatusView.backgroundColor = UIColor.gray
            }
            self.fortunePersonList[fromPerson]![Int(self.calendarStepper.value) - 1] = addDict
            
        } else {
            // 占い元がいない場合、新規追加
            self.fortunePersonList[fromPerson] = Array<[String:String]>(repeating: ["":""], count: 15)
            self.fortunePersonList[fromPerson]![Int(self.calendarStepper.value) - 1] = addDict
        }
        
        
        // 元々のsubviewは消す
        targetStatusView.subviews.forEach {
            if type(of: ($0 as NSObject)).isEqual(UILabel.self) {
                $0.removeFromSuperview()
            }
        }
        targetStatusView.backgroundColor = UIColor.white
        
        
        resultLabel.frame = CGRect(x:0, y:dispSize.height / 2, width:dispSize.width, height:dispSize.height / 2)
        resultLabel.tag = row * 31 + column
        
        targetStatusView.addSubview(resultLabel)
        
        self.createFortuneResult(
            row: row,
            column: column,
            name: "",
            target: toPerson,
            result: fortuneResultStr,
            isInit: false
        )
        
        
    }

    func existCheck(name: String, targetList: [String:Array<[String:String]>]) -> Bool {
        for (_, val) in targetList {
            for idx in 0..<val.count {
                for (key, _) in val[idx] {
                    if (name == key) {
                        return true
                    }
                }
            }
        }
        return false
    }
    
    func addResultLabel(fromName: String, toName: String) -> String {
        var resultLabel = ""
        for (key, val) in self.fortunePersonList {
            for idx in 0..<val.count {
                for (key2, val2) in val[idx] {
                    if (toName == key2) {
                        if (fromName != key) {
                            resultLabel += String(key[key.startIndex]) + self.resultLabel(result: val2) + "/"
                        }
                    }
                }
            }
        }
        resultLabel += String(fromName[fromName.startIndex]) + self.getCurrentResultLabel(isLabel: true)
        return resultLabel
    }
    
    func resultLabel (result: String) -> String {
        switch result {
        case "黒" : return "●"
        case "白" : return "○"
        case "溶" : return "溶"
        default : return ""
        }
    }
    
    func getCurrentResultLabel(isLabel: Bool) -> String{
        switch self.currentAction {
        case .black : return (isLabel) ? "●" : "黒"
        case .white : return (isLabel) ? "○" : "白"
        case .melt : return "溶"
        default : return ""
        }
    }
    
    func addIcon(idx: Int) {
        switch self.currentRole {
        case .fortune:
            iconAddDel(idx: idx, icon: "F")
            break
        case .hunter:
            iconAddDel(idx: idx, icon: "H")
            break
        case .sharer:
            iconAddDel(idx: idx, icon: "SH")
            break
        case .madman:
            iconAddDel(idx: idx, icon: "M")
            break
        case .werewolf:
            iconAddDel(idx: idx, icon: "W")
            break
        case .spirit:
            iconAddDel(idx: idx, icon: "SP")
            break
        case .none: break
        }
    }
    
    
    
    
    func iconChoice(idx: Int) {
        switch self.currentRole {
        case .fortune:
            iconAddDel(idx: idx, icon: "F")
            break
        case .hunter:
            iconAddDel(idx: idx, icon: "H")
            break
        case .sharer:
            iconAddDel(idx: idx, icon: "SH")
            break
        case .madman:
            iconAddDel(idx: idx, icon: "M")
            break
        case .werewolf:
            iconAddDel(idx: idx, icon: "W")
            break
        case .spirit:
            iconAddDel(idx: idx, icon: "SP")
            break
        case .none: break
        }
    }
    
    func iconAddDel(idx: Int, icon: String) {
        if (self.personList[idx]["icon1"] == icon) {
            // icon1が同一の場合、icon1を消す
            self.personList[idx]["icon1"] = ""
            // icon2がある場合、icon1に移動し、icon2は消す
            if (self.personList[idx]["icon2"] != nil) {
                self.personList[idx]["icon1"] = self.personList[idx]["icon2"]
                self.personList[idx]["icon2"] = ""
            }
        } else if (self.personList[idx]["icon1"] == "" || self.personList[idx]["icon1"] == nil) {
            // icon1がない場合、icon1をiconにする
            self.personList[idx]["icon1"] = icon
        } else {
            // icon1がその他の場合
            // icon2が同一の場合、icon2を消す
            if (self.personList[idx]["icon2"] == icon) {
                self.personList[idx]["icon2"] = ""
            } else if (self.personList[idx]["icon1"] == "" || self.personList[idx]["icon1"] == nil) {
                // icon2がない場合、icon2をiconにする
                self.personList[idx]["icon2"] = icon
            } else {
                // icon2がその他の場合、何もしない
            }
        }
    }
    
    func isIcon(str: String) -> Bool {
        switch self.currentRole {
        case .fortune: return (str == "F")
        case .hunter: return (str == "H")
        case .sharer: return (str == "SH")
        case .madman: return (str == "M")
        case .werewolf: return (str == "W")
        case .spirit: return (str == "SP")
        case .none: break
        }
        return false
    }
 
    
    func addIcon() -> String {
        switch self.currentRole {
        case .fortune: return "F"
        case .hunter: return "H"
        case .sharer: return "SH"
        case .madman: return "M"
        case .werewolf: return "W"
        case .spirit: return "SP"
        case .none: return ""
        }
    }
    
    func selectedRole() -> Role? {
        switch currentRole {
        case .fortune: return .fortune
        case .hunter: return .hunter
        case .sharer: return .sharer
        case .madman: return .madman
        case .werewolf: return .werewolf
        case .spirit: return .spirit
        default: return nil
        }
    }
    
    // MARK: - UserDefaultの保存 / 読込
    func saveGameState() {
        let encoder = JSONEncoder()

        guard let data = try? encoder.encode(gameState) else {
            return
        }

        UserDefaults.standard.set(data, forKey: "gameState")
    }


    func loadGameState() -> GameState? {
        guard let data = UserDefaults.standard.data(forKey: "gameState") else {
            return nil
        }

        let decoder = JSONDecoder()
        return try? decoder.decode(GameState.self, from: data)
    }

}







extension Array where Element: Equatable {
    mutating func remove(value: Element) {
        if let i = self.index(of: value) {
            self.remove(at: i)
        }
    }
}

extension Array {
    func canAccess(index: Int) -> Bool {
        return self.count-1 >= index
    }
}
