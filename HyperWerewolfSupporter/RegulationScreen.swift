import SwiftUI

@MainActor
struct RegulationScreen: View {
    @Binding var draft: RegulationDraft
    let onNext: () -> Void

    /// 人数と配役済みの差を画面上部に固定し、役職・ルールが増えても残り人数を確認できるようにする。
    var body: some View {
        VStack(spacing: 0) {
            summary
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))
            Divider()
            Form {
                Section("配役") {
                    ForEach(VillageRoleID.allCases) { role in
                        countRow(title: role.title, emoji: role.emoji, value: draft.count(of: role),
                                 identifier: "regulation.role.\(role.id)",
                                 canDecrease: draft.count(of: role) > 0,
                                 canIncrease: draft.difference > 0,
                                 onDecrease: { draft.setCount(draft.count(of: role) - 1, for: role) },
                                 onIncrease: { draft.setCount(draft.count(of: role) + 1, for: role) })
                    }
                }
                Section {
                    Toggle("連続ガード", isOn: $draft.allowsConsecutiveGuard)
                        .accessibilityIdentifier("regulation.consecutiveGuard")
                    Toggle("初日占い", isOn: $draft.hasInitialFortune)
                        .accessibilityIdentifier("regulation.initialFortune")
                } header: {
                    Text("村ルール")
                } footer: {
                    Text("ルールを記録します。CO・判定の入力制限にはまだ使用しません。")
                }
            }
        }
        .navigationTitle("レギュレーション設定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("次へ", action: onNext)
                    .disabled(draft.configuration == nil)
                    .accessibilityIdentifier("regulation.next")
            }
        }
    }

    /// スクロールに関係なく人数の増減、現在の配役モード、不一致の解消を操作できる。
    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            countRow(title: "卓の合計人数", value: draft.totalCount,
                     identifier: "regulation.total",
                     canDecrease: draft.totalCount > VillageRegulation.supportedCounts.lowerBound,
                     canIncrease: draft.totalCount < VillageRegulation.supportedCounts.upperBound,
                     onDecrease: { draft.setTotalCount(draft.totalCount - 1) },
                     onIncrease: { draft.setTotalCount(draft.totalCount + 1) })
            Text("配役済み \(draft.assignedCount) / \(draft.totalCount)人")
                .font(.subheadline.monospacedDigit())
                .accessibilityIdentifier("regulation.assigned")
            if draft.difference != 0 {
                Text(draft.difference > 0 ? "空き\(draft.difference)人" : "過剰\(-draft.difference)人")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.red)
                    .accessibilityIdentifier("regulation.difference")
            }
            HStack {
                Text(draft.isCustom ? "カスタム配役" : "おすすめ配役")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("regulation.mode")
                Spacer()
                if draft.isCustom {
                    Button("おすすめに戻す") { draft.resetRecommendation() }
                        .font(.subheadline)
                        .accessibilityIdentifier("regulation.resetRecommendation")
                }
            }
        }
    }

    /// 卓人数と役職人数の共通Stepper。フォーム内で二つのボタンが同時に発火しないよう個別に操作を定義する。
    private func countRow(title: String, emoji: String? = nil, value: Int, identifier: String, canDecrease: Bool,
                          canIncrease: Bool, onDecrease: @escaping () -> Void,
                          onIncrease: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            if let emoji = emoji {
                Text(emoji)
                    .accessibilityHidden(true)
            }
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: onDecrease) {
                Image(systemName: "minus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!canDecrease)
            .accessibilityLabel("\(title)を減らす")
            .accessibilityIdentifier(identifier + ".minus")

            Text("\(value)人")
                .monospacedDigit()
                .frame(minWidth: 40)
                .accessibilityIdentifier(identifier + ".count")

            Button(action: onIncrease) {
                Image(systemName: "plus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!canIncrease)
            .accessibilityLabel("\(title)を増やす")
            .accessibilityIdentifier(identifier + ".plus")
        }
    }
}
