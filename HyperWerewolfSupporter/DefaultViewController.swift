//
//  DefaultViewController.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/06/26.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit
import SwiftUI

// 既存の Navigation Controller と Storyboard を SwiftUI のタイトル画面につなぐ。
final class DefaultViewController: UIViewController {
    private var isNavigating = false

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.hidesBackButton = true

        let hosting = UIHostingController(rootView: TitleView { [weak self] route in
            self?.navigate(to: route)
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
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 戻る・対戦終了などでタイトル画面に復帰したら再度遷移できる。
        isNavigating = false
    }

    private func navigate(to route: TitleRoute) {
        // 連打や遷移中の操作で同じ画面を二重に push しない。
        guard !isNavigating, navigationController?.topViewController === self else { return }
        isNavigating = true
        performSegue(withIdentifier: route.segueIdentifier, sender: nil)
    }
}
