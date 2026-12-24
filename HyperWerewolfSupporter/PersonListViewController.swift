//
//  PersonListViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/06/30.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit
import SwiftUI

// Storyboard と既存の UINavigationController を SwiftUI につなぐだけの画面。
final class PersonListViewController: UIViewController {
    private let viewModel = ParticipantRegistrationViewModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "参加者登録"
        navigationItem.rightBarButtonItem = editButtonItem
        editButtonItem.title = "追加・削除"

        let hosting = UIHostingController(rootView: ParticipantRegistrationView(viewModel: viewModel))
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.reload()
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        viewModel.setEditing(editing)
        editButtonItem.title = editing ? "完了" : "追加・削除"
        let addButton = editing
            ? UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addParticipant))
            : nil
        addButton?.accessibilityLabel = "参加者を追加"
        navigationItem.setLeftBarButton(addButton, animated: animated)
    }

    @objc private func addParticipant() {
        viewModel.beginAdding()
    }
}
