import SwiftUI

struct FirstLaunch: View {
    @AppStorage("hasCompletedIntroduction") private var hasCompletedIntroduction = false

    var body: some View {
        if hasCompletedIntroduction {
            Home()
        } else {
            Introduction {
                hasCompletedIntroduction = true
            }
        }
    }
}

private struct Introduction: View {
    let onFinish: () -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showsOverview = false
    @AccessibilityFocusState private var overviewHeadingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView {
                    Group {
                        if showsOverview {
                            overview
                        } else {
                            welcome(in: geometry.size)
                        }
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }

            Button {
                if showsOverview {
                    onFinish()
                } else {
                    showsOverview = true
                }
            } label: {
                Text(showsOverview ? "Começar" : "Continuar")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .tint(.blue)
            .frame(maxWidth: 560)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    @ViewBuilder
    private func welcome(in size: CGSize) -> some View {
        if verticalSizeClass == .compact {
            HStack(spacing: 32) {
                icon(size: min(size.height * 0.68, 180))
                welcomeText
            }
        } else {
            VStack(spacing: 48) {
                icon(size: min(size.width * 0.55, size.height * 0.45, 224))
                welcomeText
            }
        }
    }

    private func icon(size: CGFloat) -> some View {
        Image("OverlaneWelcomeIcon")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 15, y: 10)
            .accessibilityHidden(true)
    }

    private var welcomeText: some View {
        VStack(spacing: 16) {
            Text("Bem-vindo ao Overlane")
                .font(.largeTitle.weight(.heavy))
                .accessibilityAddTraits(.isHeader)

            Text("Pensado em uma navegação elegante e intuitiva.")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Conheça o Overlane")
                .font(.largeTitle.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($overviewHeadingFocused)
                .onAppear { overviewHeadingFocused = true }

            feature("Explore o mapa em 2D e 3D",
                    detail: "Alterne entre a visão de cima e a visão em perspectiva.",
                    symbol: "map.fill")
            feature("Encontre seu destino",
                    detail: "Busque cidades, endereços e estabelecimentos.",
                    symbol: "magnifyingglass")
            feature("Siga a rota com guia de voz",
                    detail: "Acompanhe as instruções na tela e ouça as próximas conversões.",
                    symbol: "speaker.wave.2.fill")
        }
    }

    private func feature(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.body).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 34)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
