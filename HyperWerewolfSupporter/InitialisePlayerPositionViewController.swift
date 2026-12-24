//
//  InitialisePlayerPositionViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/06/30.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit
import SwiftUI
import Combine

// Storyboard / UINavigationController と SwiftUI の初期配置画面をつなぐ。
final class InitialisePlayerPositionViewController: UIViewController {
    @IBOutlet private weak var nextButton: UIBarButtonItem!

    private let viewModel = PlayerSetupViewModel()
    private var stateSubscription: AnyCancellable?
    private var didShowSetup = false

    override func viewDidLoad() {
        super.viewDidLoad()

        let hosting = UIHostingController(rootView: PlayerSetupView(viewModel: viewModel) { [weak self] in
            self?.showAddParticipantAlert()
        })
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        hosting.didMove(toParent: self)

        // Combine の通知で、UIKit のナビゲーションボタンも新しい状態に同期する。
        // @Published は変更前に通知するため、viewModel.state ではなく受け取った値を使用。
        stateSubscription = viewModel.$state.sink { [weak self] state in
            self?.nextButton.isEnabled = state.canStart
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didShowSetup else { return }
        didShowSetup = true

        switch viewModel.state.requirement {
        case .missingParticipants:
            showSetupWarning(title: "参加者が未登録です", message: "「参加者を管理」から参加者を登録してください")
        case .missingSelf:
            showSetupWarning(title: "「あなた」が未登録です", message: "自分の名前を長押しし本人登録を行ってください")
        case .chooseCount:
            showSeatCountAlert()
        case .ready:
            break
        }
    }

    private func showSetupWarning(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "確認", style: .default) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }

    // iOS 15 互換と既存の入力・キャンセル動作を維持するため、入力ダイアログはUIKitのまま。
    private func showSeatCountAlert() {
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
                  self.viewModel.chooseSeatCount(count) else {
                self.showSetupWarning(title: "人数を確認してください", message: "人数は4人〜16人の間で入力してください")
                return
            }
        })
        present(alert, animated: true)
    }

    private func showAddParticipantAlert() {
        guard viewModel.state.canAddParticipant, presentedViewController == nil else { return }
        let alert = UIAlertController(title: "参加者の登録を行います。", message: "登録したい参加者の名前を入力してください。", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "参加者名" }
        alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text else { return }
            guard self.viewModel.addParticipant(name: name) else {
                let warning = UIAlertController(title: "登録できません", message: "名前が空欄・重複しているか、保存できませんでした。", preferredStyle: .alert)
                warning.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(warning, animated: true)
                return
            }
        })
        present(alert, animated: true)
    }

    // Storyboard の「次へ」Action から一度だけ segue を実行する。
    @IBAction private func onClickNextButton(_ sender: Any) {
        guard !viewModel.state.hasStarted else { return }
        guard let session = viewModel.startSession() else {
            let alert = UIAlertController(title: "参加者を確認してください",
                                          message: "本人を含めて指定した人数を選択してください。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        performSegue(withIdentifier: "underDiscussion", sender: session)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        guard segue.identifier == "underDiscussion",
              let under = segue.destination as? UnderDiscussionViewController,
              let session = sender as? GameSession else { return }
        // GameSession は複製せず、生成したインスタンスを議論画面へ渡す。
        under.session = session
    }
}
