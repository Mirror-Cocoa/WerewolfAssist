import SwiftUI

// どの画面へ遷移するかだけを通知する。実行は AppNavigationModel の責務。
@MainActor
struct TitleView: View {
    let onSelect: (TitleRoute) -> Void

    private let sky = Color(red: 0.462, green: 0.838, blue: 1.0)
    private let ink = Color(red: 0.16, green: 0.16, blue: 0.31)

    /// アプリのタイトルとメニューを描画する。ボタンの選択は onSelect に委譲し、この View は遷移状態を変更しない。
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 18) {
                    Text("人狼アシスタント")
                        .font(.custom("851MkPOP", size: 40, relativeTo: .largeTitle))
                        .foregroundColor(ink)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: 12) {
                        ForEach(TitleRoute.allCases, id: \.self) { route in
                            Button {
                                onSelect(route)
                            } label: {
                                Text(route.buttonTitle)
                            }
                            .buttonStyle(TitleMenuButtonStyle(isPrimary: route == .startGame))
                            .accessibilityIdentifier("title." + route.rawValue)
                        }
                    }
                    .frame(maxWidth: 320)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                // 通常は中央に配置し、小さい画面・大きな文字では縦スクロールできる。
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(sky.ignoresSafeArea())
    }
}

private struct TitleMenuButtonStyle: ButtonStyle {
    let isPrimary: Bool

    private let primary = Color(red: 0.25, green: 0.23, blue: 0.45)
    private let secondary = Color(red: 0.855, green: 0.847, blue: 1.0)
    private let ink = Color(red: 0.16, green: 0.16, blue: 0.31)

    /// タイトルのメニューボタンに共通の外観を適用する。
    /// - Parameter configuration: ボタンのラベルおよび押下状態。
    /// - Returns: 主操作・副操作の色分けと押下時の見た目を反映した View。
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundColor(isPrimary ? .white : ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isPrimary ? primary : secondary)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
