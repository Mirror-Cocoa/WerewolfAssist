import SwiftUI
import Foundation

@MainActor
struct PlayerSetupView: View {
    @ObservedObject var viewModel: PlayerSetupViewModel
    let onAddParticipant: () -> Void
    @State private var showBatchEditor = false

    /// 画面の縦横に応じて盤面と参加者選択を配置する。
    var body: some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 12
            let width = geometry.size.width
            let height = geometry.size.height

            if width >= 440 && width >= height {
                let panelWidth = max(0, (width - spacing) / 2)
                HStack(spacing: spacing) {
                    PlayerSetupBoard(seatNames: viewModel.state.seatNames)
                        .frame(width: panelWidth, height: height)
                    participantPanel
                        .frame(width: panelWidth, height: height)
                }
            } else {
                // 縦長・分割表示では盤面と一覧を上下に配置する。
                let boardHeight = min(width * 0.75, height * 0.45)
                VStack(spacing: spacing) {
                    PlayerSetupBoard(seatNames: viewModel.state.seatNames)
                        .frame(width: width, height: boardHeight)
                    participantPanel
                        .frame(width: width, height: max(0, height - boardHeight - spacing))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    /// 選択した人数と参加者一覧を表示し、追加操作を親画面へ伝える。
    private var participantPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let count = viewModel.state.seatCount {
                    Text("\(viewModel.state.selectedPlayerIDs.count) / \(count)人")
                        .font(.subheadline)
                        .monospacedDigit()
                        .accessibilityLabel("選択済み\(viewModel.state.selectedPlayerIDs.count)人、必要人数\(count)人")
                }
                Spacer()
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
            .padding(.horizontal, 8)

            List {
                ForEach(viewModel.state.registry.players, id: \.id) { player in
                    participantRow(player)
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("setup.list")
        }
    }

    /// 参加者の選択状態と操作可否を表示する。UUID で行を識別し、名前や選択順に依存しない。
    private func participantRow(_ player: Player) -> some View {
        let isSelected = viewModel.state.selectedPlayerIDs.contains(player.id)
        let isYourself = viewModel.state.registry.youPlayerId == player.id

        return Button {
            viewModel.togglePlayer(id: player.id)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.name)
                        .foregroundColor(.primary)
                    if isYourself {
                        Text("あなた")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else if viewModel.state.temporaryPlayerIDs.contains(player.id) {
                        Text("今回のみ")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.state.canToggle(id: player.id))
        .accessibilityLabel(Text(player.name))
        .accessibilityIdentifier("setup.row.\(player.id.uuidString)")
        .accessibilityValue(Text(isYourself ? "あなた、選択済み" : (isSelected ? "選択済み" : "未選択")))
    }
}

// 盤面専用の View。座席の相対位置は従来の TableDrawUtil と同じ計算を使用する。
private struct PlayerSetupBoard: View {
    let seatNames: [String?]

    private let tableColor = Color(red: 0.855, green: 0.847, blue: 1.0)
    private let seatColor = Color(red: 230.0 / 255, green: 1.0, blue: 230.0 / 255)

    var body: some View {
        GeometryReader { geometry in
            // 元の長方形の机に近い4:3を維持し、使える領域の中央に配置する。
            let width = min(geometry.size.width, geometry.size.height * 4 / 3)
            let height = width * 3 / 4
            let outerRect = CGRect(x: (geometry.size.width - width) / 2,
                                   y: (geometry.size.height - height) / 2,
                                   width: width, height: height)
            let frames = TableDrawUtil.seatFrames(positionCount: seatNames.count, outerRect: outerRect)

            ZStack(alignment: .topLeading) {
                Color.clear
                    .accessibilityHidden(true)
                Rectangle()
                    .fill(tableColor)
                    .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                    .frame(width: outerRect.width, height: outerRect.height)
                    .position(x: outerRect.midX, y: outerRect.midY)
                    .accessibilityHidden(true)

                ForEach(frames.indices, id: \.self) { index in
                    let frame = frames[index]
                    let fullName = seatNames[index]
                    Text(fullName.map { PlayerNameDisplay.compact($0) } ?? "")
                        .font(.caption)
                        .foregroundColor(.black)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(width: frame.width, height: frame.height)
                        .background(seatColor)
                        .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityLabel(Text("席 \(index + 1)、\(fullName ?? "未選択")"))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

