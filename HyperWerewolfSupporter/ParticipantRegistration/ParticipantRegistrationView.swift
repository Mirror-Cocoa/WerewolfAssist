import SwiftUI
import Foundation

@MainActor
struct ParticipantRegistrationView: View {
    // インスタンスの所有者は画面単位の StateObject。View は変更を監視する。
    @ObservedObject var viewModel: ParticipantRegistrationViewModel
    @State private var showSaveError = false
    @State private var showBatchEditor = false

    /// 保存済み名簿の一覧と編集モード、名前入力シートを描画し、操作を ViewModel に通知する。
    var body: some View {
        List {
            if viewModel.isEditing {
                Section {
                    Button {
                        showBatchEditor = true
                    } label: {
                        Label("複数名・仮名を追加", systemImage: "person.2.badge.plus")
                    }
                    .accessibilityIdentifier("participants.bulkAdd")
                    .sheet(isPresented: $showBatchEditor) {
                        ParticipantBatchEditor(registry: viewModel.registry) { names, _, _ in
                            viewModel.addParticipants(names: names)
                        }
                    }
                }
            }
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
        .accessibilityIdentifier("participants.list")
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

    /// 参加者一人分の行を構築し、本人マークとタップ・長押しの操作を提供する。
    /// - Parameter player: 行に表示する参加者。操作対象は UUID で識別する。
    /// - Returns: アクセシビリティ操作にも対応した参加者の行。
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
        // 名前は読み上げラベル、本人指定は値、行の識別には変更されない UUID を使用する。
        .accessibilityLabel(Text(player.name))
        .accessibilityValue(Text(viewModel.registry.youPlayerId == player.id ? "あなた" : "未指定"))
        .accessibilityIdentifier("participants.row.\(player.id.uuidString)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { viewModel.beginRenaming(id: player.id) }
        .accessibilityAction(named: Text("あなたに設定")) { markYourself(id: player.id) }
    }

    /// 指定された UUID の参加者を本人に設定する。保存に失敗した場合は警告を表示する。
    private func markYourself(id: UUID) {
        if !viewModel.markYourself(id: id) {
            showSaveError = true
        }
    }

    /// 一覧の削除対象を UUID に変換して ViewModel に渡す。行の位置ではなく識別子を使って誤削除を防ぐ。
    /// - Parameter offsets: List が通知した削除対象のインデックス。
    private func deleteParticipants(at offsets: IndexSet) {
        let players = viewModel.registry.players
        let ids = offsets.compactMap { players.indices.contains($0) ? players[$0].id : nil }
        guard ids.count == offsets.count else { return }
        if !viewModel.remove(ids: ids) {
            showSaveError = true
        }
    }
}

// 名前入力には既存のシートを使用し、検証エラー時はその場で訂正できる。
// 編集途中の文字列は @State に保持し、OK のときだけ ViewModel に渡す。
@MainActor
private struct ParticipantNameEditor: View {
    let request: ParticipantNameRequest
    let onSave: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var showValidationError = false

    /// 追加または名前編集の内容を受け取って入力シートを初期化する。
    /// - Parameters:
    ///   - request: 追加・編集の種別と初期入力値。
    ///   - onSave: 確定した名前を保存し、成功可否を返す処理。
    init(request: ParticipantNameRequest, onSave: @escaping (String) -> Bool) {
        self.request = request
        self.onSave = onSave
        _name = State(initialValue: request.initialName)
    }

    /// 名前入力欄と確定・キャンセルボタンを表示する。検証に失敗した場合は入力内容を保持する。
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("参加者名", text: $name)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("participants.nameInput")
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
                        .accessibilityIdentifier("participants.saveName")
                }
            }
        }
    }

    /// 入力値を保存処理へ渡す。保存できなかった場合は検証エラーを表示する。成功時のシート終了は ViewModel の編集リクエストに連動する。
    private func save() {
        if !onSave(name) {
            showValidationError = true
        }
    }
}


// 名簿と初期配置の共通入力画面。保存先・座席への反映は呼び出し側に委ねる。
@MainActor
struct ParticipantBatchEditor: View {
    private enum Mode: String, CaseIterable {
        case names = "名前を入力"
        case placeholders = "仮名を生成"
    }

    let registry: PlayerRegistry
    let availableSeats: Int?
    let onSave: ([String], Bool, Bool) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.names
    @State private var namesText = ""
    @State private var placeholderCount = 1
    @State private var saveToRegistry: Bool
    @State private var selectForSeats = false
    @State private var showSaveError = false
    @State private var isClosing = false

    /// 設定先に応じて初期値を決める。初期配置では今回のみを基本とし、名簿は常に永続化する。
    init(registry: PlayerRegistry, availableSeats: Int? = nil,
         onSave: @escaping ([String], Bool, Bool) -> Bool) {
        self.registry = registry
        self.availableSeats = availableSeats
        self.onSave = onSave
        _saveToRegistry = State(initialValue: availableSeats == nil)
    }

    /// 入力変更に追従して全件の検証とプレビューをやり直す。確定までは名簿を変更しない。
    private var preview: ParticipantBatchPreview {
        switch mode {
        case .names: return registry.previewPastedNames(namesText)
        case .placeholders: return registry.previewPlaceholderNames(count: placeholderCount)
        }
    }

    /// 選択済み席を保護するため、自動配置を選んだ時のみ空席数を検証する。
    private var exceedsAvailableSeats: Bool {
        selectForSeats && preview.names.count > (availableSeats ?? 0)
    }

    /// 名前の入力方法、追加予定名と件数、保存先を確認してから一括確定できる画面。
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("追加方法", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("batch.mode")
                    if mode == .names {
                        TextEditor(text: $namesText)
                            .frame(minHeight: 104)
                            .accessibilityLabel("複数名を入力")
                            .accessibilityIdentifier("batch.namesInput")
                    } else {
                        Stepper("\(placeholderCount)人", value: $placeholderCount, in: 1...16)
                            .accessibilityIdentifier("batch.count")
                    }
                    if let seats = availableSeats, seats > 0 {
                        Button("空席\(seats)人分の仮名を生成") {
                            mode = .placeholders
                            placeholderCount = seats
                            selectForSeats = true
                        }
                        .accessibilityIdentifier("batch.fillSeats")
                    }
                } footer: {
                    Text(mode == .names ? "1行に1人、まとめて貼り付けることもできます。" : "すでに登録済みの仮名は飛ばして生成します。")
                }

                if availableSeats != nil {
                    Section {
                        Toggle("名簿に保存", isOn: $saveToRegistry)
                            .accessibilityIdentifier("batch.persist")
                        Toggle("空席に順番に配置", isOn: $selectForSeats)
                            .accessibilityIdentifier("batch.autoSelect")
                    } footer: {
                        Text(saveToRegistry ? "追加した名前は次の対戦でも使えます。" : "追加した名前は今回の対戦だけで使います。")
                    }
                }

                Section("追加予定：\(preview.names.count)人") {
                    ForEach(Array(preview.names.enumerated()), id: \.offset) { entry in
                        Text(entry.element)
                    }
                    ForEach(preview.errors, id: \.self) { error in
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                    if exceedsAvailableSeats {
                        Text("空席数を超えています。人数を減らすか、自動配置を解除してください。")
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                    if showSaveError {
                        Text("登録できませんでした。入力内容を確認してください。")
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("参加者の一括追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("追加", action: save)
                        .disabled(!preview.canSave || exceedsAvailableSeats || isClosing)
                        .accessibilityIdentifier("batch.save")
                }
            }
        }
    }

    /// 全件を一回だけ確定させる。失敗時は入力を残し、成功時にだけ画面を閉じる。
    private func save() {
        guard !isClosing, preview.canSave, !exceedsAvailableSeats else { return }
        if onSave(preview.names, saveToRegistry, selectForSeats) {
            isClosing = true
            dismiss()
        } else {
            showSaveError = true
        }
    }
}
