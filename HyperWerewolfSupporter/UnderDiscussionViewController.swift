//
//  UnderDiscussionViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/10/14.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit
import SwiftUI

// Storyboard の遷移と Scene のライフサイクルだけを橋渡しする。
class UnderDiscussionViewController: UIViewController {
    var session: GameSession!
    @IBOutlet weak var endButton: UIBarButtonItem!
    private var viewModel: DiscussionViewModel?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.hidesBackButton = true
        endButton.isEnabled = true
        guard let session = session else {
            let label = UILabel()
            label.text = "対戦データがありません。終了してやり直してください。"
            label.numberOfLines = 0
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
                label.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
            ])
            return
        }

        let model = DiscussionViewModel(session: session)
        viewModel = model
        let host = UIHostingController(rootView: DiscussionView(viewModel: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        host.didMove(toParent: self)

        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidActivate(_:)),
                                               name: UIScene.didActivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidEnterBackground(_:)),
                                               name: UIScene.didEnterBackgroundNotification, object: nil)
    }

    @objc private func sceneDidEnterBackground(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        viewModel?.suspendDisplayUpdates()
    }

    @objc private func sceneDidActivate(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene,
              viewIfLoaded?.window?.windowScene === scene else { return }
        viewModel?.resumeDisplayUpdates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel?.resumeDisplayUpdates()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel?.suspendDisplayUpdates()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @IBAction func endGame(_ sender: Any) {
        viewModel?.endGame()
        navigationController?.popToRootViewController(animated: true)
    }
}
