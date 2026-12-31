import SwiftUI
import Foundation
import UniformTypeIdentifiers

@MainActor
struct PlayerSetupView: View {
    @ObservedObject var viewModel: PlayerSetupViewModel
    let onAddParticipant: () -> Void
    @State private var showBatchEditor = false
    @State private var showFullNotice = false
    @State private var returnTargeted = false

    /// 画面の縦横に応じて盤面と参加者選択を配置する。
    var body: some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 12
            let width = geometry.size.width
            let height = geometry.size.height

            if width >= 440 && width >= height {
                let panelWidth = max(0, (width - spacing) / 2)
                HStack(spacing: spacing) {
                    PlayerSetupBoard(viewModel: viewModel)
                        .frame(width: panelWidth, height: height)
                    participantPanel
                        .frame(width: panelWidth, height: height)
                }
            } else {
                // 縦長・分割表示では盤面と一覧を上下に配置する。
                let boardHeight = min(width * 0.75, height * 0.45)
                VStack(spacing: spacing) {
                    PlayerSetupBoard(viewModel: viewModel)
                        .frame(width: width, height: boardHeight)
                    participantPanel
                        .frame(width: width, height: max(0, height - boardHeight - spacing))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .alert("空席がありません", isPresented: $showFullNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("配置済みの人をタップして戻すか、参加者を席へドラッグして交換できます。")
        }
    }

    /// 配置人数、参加者追加、スクロール可能な候補チップと一覧へのドロップ領域を表示する。
    private var participantPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let count = viewModel.state.seatCount {
                    Text("\(viewModel.state.selectedPlayerIDs.count) / \(count)人")
                        .font(.subheadline)
                        .monospacedDigit()
                        .accessibilityLabel("選択済み\(viewModel.state.selectedPlayerIDs.count)人、必要人数\(count)人")
                }
                Spacer(minLength: 0)
                Button("参加者追加", action: onAddParticipant)
                    .disabled(!viewModel.state.canAddParticipant)
                    .accessibilityIdentifier("setup.addParticipant")
                Button("一括追加") { showBatchEditor = true }
                    .disabled(!viewModel.state.canAddParticipant)
                    .accessibilityIdentifier("setup.bulkAdd")
                    .sheet(isPresented: $showBatchEditor) {
                        ParticipantBatchEditor(
                            registry: viewModel.state.registry,
                            availableSeats: (viewModel.state.seatCount ?? 0) - viewModel.state.selectedPlayerIDs.count
                        ) { names, saveToRegistry, selectForSeats in
                            viewModel.addParticipants(
                                names: names, saveToRegistry: saveToRegistry, selectForSeats: selectForSeats
                            )
                        }
                    }
            }
            .font(.subheadline)
            .padding(.horizontal, 4)

            if viewModel.state.returnedPlayerCount > 0 {
                Text("人数変更で\(viewModel.state.returnedPlayerCount)人を未配置に戻しました。座席を確認してください。")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .accessibilityIdentifier("setup.resizeNotice")
            }

            returnTarget
            Text("長押しして席へ移動・交換／タップでも配置・解除")
                .font(.caption)
                .foregroundColor(.secondary)

            // Listのセル独自の長押し・ドラッグ認識と競合しないよう、候補チップを直接スクロール領域に配置する。
            // 配置の前後で並び順・UUID・タップ操作を維持し、整列した候補を長押しで席へ移せるようにする。
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(viewModel.state.registry.players, id: \.id) { player in
                        participantRow(player)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
            }
            .accessibilityIdentifier("setup.list")
        }
    }

    /// 席から参加者を候補へ戻す専用領域。ドロップ先の意味を文字と枠の変化で示す。
    private var returnTarget: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.down.to.line")
                .accessibilityHidden(true)
            Text("ここへドロップして未配置に戻す")
                .font(.caption)
        }
        .foregroundColor(returnTargeted ? .accentColor : .secondary)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(returnTargeted ? Color.accentColor.opacity(0.12) : Color(.secondarySystemBackground))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
            returnTargeted ? Color.accentColor : Color.secondary.opacity(0.5),
            style: StrokeStyle(lineWidth: returnTargeted ? 2 : 1, dash: [4, 3])
        ).allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onDrop(of: [UTType.text], isTargeted: $returnTargeted) { providers in
            PlayerSetupDrag.receive(providers, scope: viewModel.dragScope, destination: "return") { id in
                viewModel.removePlayerFromSeat(id: id)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("setup.returnDrop")
    }

    /// 本人を固定し、他の参加者は満席時にもドラッグで置換できるようにする。
    @ViewBuilder
    private func participantRow(_ player: Player) -> some View {
        let isYourself = viewModel.state.registry.youPlayerId == player.id
        let row = participantChip(player)
        if isYourself || !viewModel.state.canAddParticipant {
            row
        } else {
            row.onDrag {
                PlayerSetupDrag.provider(for: player.id, scope: viewModel.dragScope)
            }
        }
    }

    /// タップ用の名前付きチップ。UUIDで識別し、フルネーム・配置済みかどうか・座席番号を読み上げで確認できる。
    private func participantChip(_ player: Player) -> some View {
        let seatIndex = viewModel.state.seatIndex(for: player.id)
        let isYourself = viewModel.state.registry.youPlayerId == player.id
        let isSelected = seatIndex != nil

        return Button {
            if !viewModel.togglePlayer(id: player.id), !isSelected, viewModel.state.canAddParticipant {
                showFullNotice = true
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isYourself ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                    .font(.title3)
                    .foregroundColor(.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.name)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if isYourself {
                        Text("あなた・席1固定")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text(seatIndex.map { "席\($0 + 1)" } ?? "未配置")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if viewModel.state.temporaryPlayerIDs.contains(player.id) {
                        Text("今回のみ")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                        .accessibilityHidden(true)
                }
                if !isYourself {
                    Image(systemName: "line.3.horizontal")
                        .foregroundColor(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.08) : Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isYourself || !viewModel.state.canAddParticipant)
        .accessibilityLabel(Text(player.name))
        .accessibilityIdentifier("setup.row.\(player.id.uuidString)")
        .accessibilityValue(Text(isYourself ? "あなた、選択済み" : (isSelected ? "選択済み" : "未選択")))
        .accessibilityHint(Text(isYourself ? "固定席" : seatIndex.map { "席\($0 + 1)。タップで未配置に戻す" } ?? "タップで空席に配置する"))
    }
}

// 盤面専用のView。座席の相対位置は従来のTableDrawUtilと同じ計算を使用する。
@MainActor
private struct PlayerSetupBoard: View {
    @ObservedObject var viewModel: PlayerSetupViewModel

    private let tableColor = Color(red: 0.855, green: 0.847, blue: 1.0)

    /// 座席ID（添字）に対応するドロップ先を描画する。割当の変更はViewModelへ委譲する。
    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height * 4 / 3)
            let height = width * 3 / 4
            let outerRect = CGRect(x: (geometry.size.width - width) / 2,
                                   y: (geometry.size.height - height) / 2,
                                   width: width, height: height)
            let frames = TableDrawUtil.seatFrames(positionCount: viewModel.state.seatNames.count, outerRect: outerRect)

            ZStack(alignment: .topLeading) {
                Color.clear
                    .accessibilityHidden(true)
                Rectangle()
                    .fill(tableColor)
                    .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                    .frame(width: outerRect.width, height: outerRect.height)
                    .position(x: outerRect.midX, y: outerRect.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                ForEach(frames.indices, id: \.self) { index in
                    let frame = frames[index]
                    PlayerSetupSeat(viewModel: viewModel, index: index, size: frame.size)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

@MainActor
private struct PlayerSetupSeat: View {
    @ObservedObject var viewModel: PlayerSetupViewModel
    let index: Int
    let size: CGSize
    @State private var isTargeted = false

    /// 座席の占有者は現在のUUID割当から取得し、名前や表示順で特定しない。
    private var playerID: UUID? {
        viewModel.state.seatPlayerIDs.indices.contains(index) ? viewModel.state.seatPlayerIDs[index] : nil
    }
    /// 盤面では省略名を、読み上げではフルネームを利用する。
    private var name: String? { playerID.flatMap { viewModel.state.registry.player(id: $0)?.name } }

    /// 固定本人席にはドラッグ元・ドロップ先を設けない。他の席の操作は同じモデルAPIへ接続する。
    var body: some View {
        Group {
            if index == 0 || !viewModel.state.canAddParticipant {
                tile
            } else {
                draggableTile
                    .onDrop(of: [UTType.text], isTargeted: $isTargeted) { providers in
                        PlayerSetupDrag.receive(providers, scope: viewModel.dragScope, destination: "seat.\(index)") { id in
                            viewModel.placePlayer(id: id, at: index)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("席 \(index + 1)")
        .accessibilityValue(Text(index == 0 ? "\(name ?? "未配置")、あなた、固定席" : (name ?? "未配置")))
        .accessibilityIdentifier("setup.seat.\(index)")
        .accessibilityHint(Text(index == 0 ? "移動できません" : "参加者をドロップして配置・交換"))
    }

    /// 配置済みの席だけをドラッグ元にし、空席からの誤ったドラッグを防ぐ。
    @ViewBuilder
    private var draggableTile: some View {
        if let playerID {
            tile.onDrag {
                PlayerSetupDrag.provider(for: playerID, scope: viewModel.dragScope)
            }
            .accessibilityAction(named: Text("未配置に戻す")) {
                viewModel.removePlayerFromSeat(id: playerID)
            }
        } else {
            tile
        }
    }

    /// 空席、本人固定席、占有済み席、ドロップ候補を枠・色・文言で区別する。
    private var tile: some View {
        VStack(spacing: 0) {
            Text(index == 0 ? "🔒 1" : "\(index + 1)")
                .font(.system(size: 9))
            Text(name.map { PlayerNameDisplay.compact($0) } ?? "空席")
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
        .foregroundColor(.black)
        .padding(2)
        .frame(width: size.width, height: size.height)
        .background(tileColor)
        .overlay(Rectangle().strokeBorder(isTargeted ? Color.accentColor : .black,
                                          lineWidth: isTargeted ? 3 : 1)
            .allowsHitTesting(false))
        .contentShape(Rectangle())
    }

    /// 操作中のドロップ先を優先して強調する。
    private var tileColor: Color {
        if isTargeted { return Color.accentColor.opacity(0.28) }
        if index == 0 { return Color(red: 0.82, green: 0.92, blue: 1) }
        if playerID == nil { return Color(.systemGray6) }
        return Color(red: 230.0 / 255, green: 1.0, blue: 230.0 / 255)
    }
}

/// 現在の初期配置だけで利用できるUUID入りの短いペイロードを受け渡す。座標や名前は永続識別に使わない。
@MainActor
private enum PlayerSetupDrag {
    /// 他アプリの通常の文字列と誤認しないよう、専用プレフィックスと画面内のスコープを含める。
    static func provider(for id: UUID, scope: UUID) -> NSItemProvider {
        #if DEBUG
        print("[初期配置] drag started")
        #endif
        return NSItemProvider(object: "werewolf-seat:\(scope.uuidString):\(id.uuidString)" as NSString)
    }

    /// 1件だけ受け取り、現在のスコープのUUIDとして解釈できる場合だけメインスレッド上でモデルに渡す。
    /// キャンセル・デコード失敗・未知のペイロードでは割当を変更しない。
    /// Debugでは個人名やUUIDを記録せず、ドロップ受付・デコード・モデルの受理を切り分ける。
    static func receive(_ providers: [NSItemProvider], scope: UUID, destination: String,
                        apply: @escaping @MainActor (UUID) -> Bool) -> Bool {
        #if DEBUG
        print("[初期配置] drop received destination=\(destination) count=\(providers.count)")
        #endif
        guard providers.count == 1, let provider = providers.first,
              provider.canLoadObject(ofClass: NSString.self) else {
            #if DEBUG
            print("[初期配置] drop rejected: unsupported provider")
            #endif
            return false
        }
        let prefix = "werewolf-seat:\(scope.uuidString):"
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let token = object as? NSString else {
                #if DEBUG
                print("[初期配置] drop rejected: decoding failed")
                #endif
                return
            }
            let value = String(token)
            guard value.hasPrefix(prefix),
                  let id = UUID(uuidString: String(value.dropFirst(prefix.count))) else {
                #if DEBUG
                print("[初期配置] drop rejected: invalid payload")
                #endif
                return
            }
            DispatchQueue.main.async {
                #if DEBUG
                let accepted = apply(id)
                print("[初期配置] drop applied destination=\(destination) accepted=\(accepted)")
                #else
                _ = apply(id)
                #endif
            }
        }
        return true
    }
}
