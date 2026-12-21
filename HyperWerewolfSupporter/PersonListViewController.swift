//
//  PersonListViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/06/30.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit

class PersonListViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    // 編集
    enum Mode {
        case addMode, editMode, normalMode
    }

    @IBOutlet var personTableView: UITableView!
    
    private var registry = PlayerRegistry()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.navigationItem.title = "参加者登録"
        
        // ナビゲーションバーの右側に編集ボタンを追加.
        self.editButtonItem.title = "追加・削除"
        self.navigationItem.rightBarButtonItem = self.editButtonItem
        
        
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(cellLongPressed(gesture:)))
        personTableView.addGestureRecognizer(longPressGesture)
        
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        registry = PlayerRegistry.load()
        personTableView.reloadData()
    }

    //MARK: - UITableView Delegate Method
    /*
     Cellが選択された際に呼び出される.
     */
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard registry.players.indices.contains(indexPath.row) else { return }
        // ダイアログを出して、名前を更新。
        // 編集モードで送信
        allocateMode(editType: .editMode, personName: registry.players[indexPath.row].name , currentRow: indexPath.row)
        
        // TableViewを再読み込み
        personTableView.reloadData()
    }
    
    /*
     Cellの総数を返す
     */
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return registry.players.count
    }
    
    /*
     Cellに値を設定する
     */
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "personCell", for: indexPath as IndexPath)
        guard registry.players.indices.contains(indexPath.row) else { return cell }
        // Cellに値を設定.
        cell.textLabel?.text = registry.players[indexPath.row].name
        if (registry.youPlayerId == registry.players[indexPath.row].id) {
            cell.detailTextLabel?.text = "あなた"
        } else {
            cell.detailTextLabel?.text = ""
        }
        
        return cell
    }
    
    /*
     編集ボタンが押された際に呼び出される
     */
    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)

        // TableViewを編集可能にする
        personTableView.setEditing(editing, animated: true)

        // 編集中のときのみaddButtonをナビゲーションバーの左に表示する
        if editing {
            print("編集中")
            self.editButtonItem.title = "完了"
            let addButton = UIBarButtonItem(barButtonSystemItem: UIBarButtonItem.SystemItem.add, target: self, action: #selector(self.addCell(sender:)))
            self.navigationItem.setLeftBarButton(addButton, animated: true)
        } else {
            print("通常モード")
            self.editButtonItem.title = "追加・削除"
            self.navigationItem.setLeftBarButton(nil, animated: true)
        }
    }
    
    /*
     addButtonが押された際呼び出される
     */
    @objc func addCell(sender: AnyObject) {
        allocateMode(editType: .addMode, personName: "" , currentRow: -1)
    }

    /*
     Cellを挿入または削除しようとした際に呼び出される
     */
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        // 削除のとき.
        if (editingStyle == UITableViewCell.EditingStyle.delete) {
            // 指定されたセルのオブジェクトをplayersから削除する.
            guard registry.players.indices.contains(indexPath.row) else { return }
            registry.remove(id: registry.players[indexPath.row].id)
            registry.save()
            
            // TableViewを再読み込み.
            personTableView.reloadData()
        }
    }
    
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
    }

    //MARK: - 参加者追加
    func allocateMode(editType: Mode, personName: String, currentRow: Int) {
        let alertTitle:String = String(format: "参加者の%@を行います。", (editType == .editMode) ? "編集" : "登録")
        let alertMsg:String = String(format: "%@したい参加者の名前を\n入力してください。", (editType == .editMode) ? "編集" : "登録")

        // アラートの初期設定
        let alert: UIAlertController = UIAlertController(title: alertTitle, message: alertMsg, preferredStyle:  UIAlertController.Style.alert)
        
        let editingID = registry.players.indices.contains(currentRow) ? registry.players[currentRow].id : nil
        let defaultAction = UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text else { return }
            let succeeded: Bool
            if editType == .editMode, let id = editingID {
                succeeded = self.registry.rename(id: id, name: name)
            } else if editType == .addMode {
                succeeded = self.registry.add(name: name)
            } else {
                return
            }

            guard succeeded else {
                let warning = UIAlertController(title: "登録できません", message: "空欄または同じ名前は登録できません。", preferredStyle: .alert)
                warning.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(warning, animated: true)
                return
            }
            self.registry.save()
            self.personTableView.reloadData()
        }

        // キャンセルボタン
        alert.addAction(UIAlertAction(title: "キャンセル", style: UIAlertAction.Style.cancel))
        alert.addAction(defaultAction)
        
        // テキストフィールドの設置
        alert.addTextField(configurationHandler: {(text:UITextField!) -> Void in
            text.placeholder = "入力してください"
            if (editType == .editMode) {
                if self.registry.players.indices.contains(currentRow) {
                    text.text = self.registry.players[currentRow].name
                } else {
                    text.text = ""
                }
            }
            let label:UILabel = UILabel(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            label.text = "参加者名"
            text.leftView = label
            text.leftViewMode = UITextField.ViewMode.always
        })
        
        present(alert, animated: true, completion: nil)
    }

    // 長押しした際に呼ばれるメソッド
    // 通常モードでは、「あなた」登録、編集モードではテーブルのソートを行う
    @objc func cellLongPressed(gesture: UILongPressGestureRecognizer) {
        if (gesture.state == UIGestureRecognizer.State.began) {
            let indexPath = personTableView.indexPathForRow(at: gesture.location(in: personTableView))
            if (indexPath != nil) {
                guard let indexPath = indexPath, registry.players.indices.contains(indexPath.row) else { return }
                registry.markYourself(id: registry.players[indexPath.row].id)
                registry.save()
                personTableView.reloadData()
            }
        }
    }
    
    
}
