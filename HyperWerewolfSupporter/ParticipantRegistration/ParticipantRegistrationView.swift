import SwiftUI
import Foundation

@MainActor
struct ParticipantRegistrationView: View {
    // インスタンスの所有者は UIKit 側。View は変更を監視する。
    @ObservedObject var viewModel: ParticipantRegistrationViewModel
    @State private var showSaveError = false

    var body: some View {
        List {
            Section {
                if viewModel.registry.players.isEmpty {
                    Text("「追加・削除」から＋を押して参加者を登録してください。")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(viewModel.registry.players, id: \.id) { player in
                        participantRow(player)
                    }
                    .onDelete(perform: deleteParticipants)
                }
            } header: {
                if !viewModel.registry.players.isEmpty {
                    Text("タップで名前を編集、長押しで「あなた」を指定")
                        .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(viewModel.isEditing ? .active : .inactive))
        .sheet(item: $viewModel.editor) { request in
            ParticipantNameEditor(request: request) { name in
                viewModel.saveName(name, for: request)
            }
        }
        .alert("保存できません", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("名簿を変更できませんでした。もう一度お試しください。")
        }
    }

    private func participantRow(_ player: Player) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.name)
                    .foregroundColor(.primary)
                if viewModel.registry.youPlayerId == player.id {
                    Label("あなた", systemImage: "person.crop.circle.fill")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        // 1回の長押しで本人登録と名前編集の両方を起こさない。
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .exclusively(before: TapGesture())
                .onEnded { action in
                    switch action {
                    case .first:
                        markYourself(id: player.id)
                    case .second:
                        viewModel.beginRenaming(id: player.id)
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { viewModel.beginRenaming(id: player.id) }
        .accessibilityAction(named: Text("あなたに設定")) { markYourself(id: player.id) }
    }

    private func markYourself(id: UUID) {
        if !viewModel.markYourself(id: id) {
            showSaveError = true
        }
    }

    private func deleteParticipants(at offsets: IndexSet) {
        let players = viewModel.registry.players
        let ids = offsets.compactMap { players.indices.contains($0) ? players[$0].id : nil }
        guard ids.count == offsets.count else { return }
        if !viewModel.remove(ids: ids) {
            showSaveError = true
        }
    }
}

// iOS 15 の SwiftUI alert では入力欄が使えないため、名前入力にはシートを使う。
// 編集途中の文字列は @State に保持し、OK のときだけ ViewModel に渡す。
@MainActor
private struct ParticipantNameEditor: View {
    let request: ParticipantNameRequest
    let onSave: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var showValidationError = false

    init(request: ParticipantNameRequest, onSave: @escaping (String) -> Bool) {
        self.request = request
        self.onSave = onSave
        _name = State(initialValue: request.initialName)
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("参加者名", text: $name)
                        .submitLabel(.done)
                        .onSubmit(save)
                    if showValidationError {
                        Text("空欄・同じ名前は登録できません。名前を確認してください。")
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", action: save)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        if !onSave(name) {
            showValidationError = true
        }
    }
}
