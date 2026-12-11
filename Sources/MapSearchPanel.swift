import Combine
import CoreLocation
import MapKit
import SwiftUI
import UIKit

enum SearchCopy {
    static func text(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "MapSearch")
    }

    static func text(_ key: String, inserting value: String) -> String {
        String(format: text(key), locale: .current, value)
    }
}

enum RecentPeriod: String, CaseIterable, Identifiable {
    case today = "Hoje"
    case week = "Esta semana"
    case month = "Este mês"
    case earlier = "Anteriores"

    var id: Self { self }

    static func containing(_ date: Date?, relativeTo now: Date, calendar: Calendar) -> Self {
        guard let date else { return .earlier }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) { return .week }
        if calendar.isDate(date, equalTo: now, toGranularity: .month) { return .month }
        return .earlier
    }

    static func groups(from destinations: [Destination], now: Date, calendar: Calendar) -> [Self: [Destination]] {
        let sorted = destinations.enumerated().sorted { lhs, rhs in
            switch (lhs.element.lastVisited, rhs.element.lastVisited) {
            case let (left?, right?) where left != right: return left > right
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.offset < rhs.offset
            }
        }
        return Dictionary(grouping: sorted.prefix(20).map(\.element)) {
            containing($0.lastVisited, relativeTo: now, calendar: calendar)
        }
    }
}

struct MapSearchPanel: View {
    @Binding var query: String
    let container: CGRect
    let recent: [Destination]
    let plannedTrips: [PlannedTrip]
    let deletePlanned: (PlannedTrip) -> Void
    let previousQueries: [String]
    let resumable: Destination?
    let results: [MKMapItem]
    let origin: CLLocation
    let isBusy: Bool
    let message: String
    let onClose: () -> Void
    let onResume: (Destination) -> Void
    let onRecent: (Destination) -> Void
    let onResult: (MKMapItem) -> Void
    let onDelete: (Destination) -> Void

    @FocusState private var editing: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @State private var exampleIndex = 0
    @State private var shuffledPrompts: [String] = []
    @State private var keyboardFrame: CGRect?
    @State private var dismissDragOffset: CGFloat = 0

    private var compactForKeyboard: Bool { editing || keyboardOverlap > 0 }
    private var isDark: Bool { colorScheme == .dark }
    private var surfaceColor: Color { isDark ? .black : .white }
    private var sheetFill: Color {
        let base = isDark
            ? Color(red: 0.08, green: 0.11, blue: 0.10)
            : Color(red: 0.90, green: 0.93, blue: 0.91)
        return base.opacity(reduceTransparency ? 1 : (isDark ? 0.62 : 0.72))
    }
    private var isEmpty: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var rotatesExamples: Bool { query.isEmpty && !reduceMotion }
    private var promptRebuildKey: String {
        let titles = recent.prefix(10).map(\.recentTitle).joined(separator: "|")
        let cities = recent.prefix(10).compactMap { $0.details?.city ?? $0.details?.legacyCity }.joined(separator: "|")
        return previousQueries.joined(separator: "|") + "::" + titles + "::" + cities
    }
    private var prompt: String {
        guard rotatesExamples, !shuffledPrompts.isEmpty else {
            return SearchCopy.text("Buscar no mapa")
        }
        return shuffledPrompts[exampleIndex % shuffledPrompts.count]
    }

    private func rebuildPrompts() {
        let categoryKeys = [
            "Buscar por restaurantes",
            "Buscar por café",
            "Buscar por postos de combustível",
            "Buscar por farmácias",
            "Buscar por mercados",
            "Buscar por padarias",
            "Buscar por estacionamento",
            "Buscar por hotéis",
            "Buscar por hospitais",
            "Buscar por parques",
            "Buscar por praias",
            "Buscar por lojas",
            "Buscar por bancos",
            "Buscar por cinemas",
            "Buscar por academias"
        ]
        var candidates = categoryKeys.map { SearchCopy.text($0) }
        let historyTerms = previousQueries
            + recent.prefix(10).map(\.recentTitle)
            + recent.prefix(10).compactMap { $0.details?.city ?? $0.details?.legacyCity }
        for raw in historyTerms {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                candidates.append(SearchCopy.text("Buscar por %@", inserting: trimmed))
            }
        }
        var seen = Set<String>()
        let unique = candidates.filter { item in
            let key = item.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return seen.insert(key).inserted
        }
        shuffledPrompts = unique.shuffled()
    }

    private var keyboardOverlap: CGFloat {
        guard let keyboardFrame, keyboardFrame.intersects(container) else { return 0 }
        return max(0, container.maxY - keyboardFrame.minY)
    }

    var body: some View {
        let availableHeight = max(0, container.height - keyboardOverlap)
        let fillsAvailableHeight = keyboardOverlap > 0 || verticalSizeClass == .compact
        resultsList
            .safeAreaInset(edge: .top, spacing: 0) {
                headerBar
            }
            .frame(height: fillsAvailableHeight ? availableHeight : availableHeight * 0.82)
            .frame(maxWidth: 640)
            .padding(.bottom, keyboardOverlap)
            .background(alignment: .top) {
                panelBackdrop
            }
            .offset(y: dismissDragOffset)
            .onAppear { rebuildPrompts() }
            .onChange(of: promptRebuildKey) { _ in rebuildPrompts() }
        .task {
            if !reduceMotion {
                try? await Task.sleep(nanoseconds: 140_000_000)
            } else {
                await Task.yield()
            }
            if !Task.isCancelled { editing = true }
        }
        .onReceive(Publishers.Merge(
            NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification),
            NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)
        )) { notification in
            let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            if reduceMotion {
                keyboardFrame = frame
            } else {
                withAnimation(.easeOut(duration: duration)) {
                    keyboardFrame = frame
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { notification in
            let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            if reduceMotion {
                keyboardFrame = nil
                editing = false
            } else {
                withAnimation(.easeOut(duration: duration)) {
                    keyboardFrame = nil
                    editing = false
                }
            }
        }
        .task(id: rotatesExamples) {
            guard rotatesExamples else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                } catch {
                    return
                }
                if !Task.isCancelled { exampleIndex += 1 }
            }
        }
        .tint(Color.primary)
    }

    private var panelBackdrop: some View {
        GeometryReader { geometry in
            let shape = SearchPanelShape()
            let frame = geometry.frame(in: .global)
            let bottom = max(frame.maxY, keyboardFrame?.maxY ?? frame.maxY)

            shape.fill(sheetFill)
                .mapGlass(shape)
                .overlay {
                    shape.stroke(Color.white.opacity(isDark ? 0.18 : 0.70), lineWidth: 1)
                }
                .clipShape(shape)
                .frame(height: max(frame.height, bottom - frame.minY))
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .allowsHitTesting(false)
    }

    private var headerBar: some View {
        VStack(spacing: compactForKeyboard ? 5 : 8) {
            Capsule()
                .fill(Color.primary.opacity(0.36))
                .frame(width: 36, height: 4)
                .accessibilityHidden(true)
            glassControlsGroup {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.primary)
                            .accessibilityHidden(true)
                        TextField(
                            SearchCopy.text("Buscar no mapa"),
                            text: $query,
                            prompt: Text(prompt).foregroundColor(.secondary)
                        )
                        .foregroundStyle(Color.primary)
                        .accessibilityLabel(SearchCopy.text("Buscar no mapa"))
                        .accessibilityIdentifier("map-search-field")
                        .focused($editing)
                        .submitLabel(.search)
                        .onSubmit { editing = false }

                        if !query.isEmpty {
                            Button {
                                query = ""
                                editing = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.secondary)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(SearchCopy.text("Limpar pesquisa"))
                        }
                        if editing {
                            Button {
                                editing = false
                            } label: {
                                Image(systemName: "keyboard.chevron.compact.down")
                                    .foregroundStyle(Color.primary)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(SearchCopy.text("Recolher teclado"))
                            .accessibilityIdentifier("dismiss-search-keyboard")
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, query.isEmpty && !editing ? 14 : 2)
                    .frame(minHeight: 47)
                    .contentShape(Capsule())
                    .searchControlGlass(Capsule(), reduceTransparency: reduceTransparency, fallback: surfaceColor)

                    Button {
                        editing = false
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.callout.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .foregroundStyle(Color.primary)
                            .contentShape(Circle())
                            .searchControlGlass(Circle(), reduceTransparency: reduceTransparency, fallback: surfaceColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(SearchCopy.text("Fechar busca"))
                }
            }
        }
        .padding(.top, compactForKeyboard ? 6 : 9)
        .padding(.bottom, compactForKeyboard ? 8 : 10)
        .padding(.horizontal, 15)
        .background {
            let shape = SearchPanelShape()
            ZStack(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        surfaceColor.opacity(reduceTransparency ? 1 : (isDark ? 0.52 : 0.72)),
                        surfaceColor.opacity(reduceTransparency ? 1 : (isDark ? 0.28 : 0.42))
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Rectangle()
                    .fill(Color.primary.opacity(isDark ? 0.14 : 0.08))
                    .frame(height: 0.5)
            }
            .background(.ultraThinMaterial.opacity(reduceTransparency ? 0 : 0.75))
            .clipShape(shape)
            .shadow(color: Color.black.opacity(isDark ? 0.22 : 0.06), radius: 6, y: 3)
        }
        .contentShape(Rectangle())
        .gesture(headerDismissGesture)
    }

    @ViewBuilder
    private func glassControlsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }

    private var headerDismissGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissDragOffset = value.translation.height
            }
            .onEnded { value in
                guard dismissDragOffset > 0
                    || (value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width)) else {
                    dismissDragOffset = 0
                    return
                }
                if value.translation.height >= 72 || value.predictedEndTranslation.height >= 130 {
                    editing = false
                    onClose()
                } else if reduceMotion {
                    dismissDragOffset = 0
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        dismissDragOffset = 0
                    }
                }
            }
    }

    @ViewBuilder
    private var resultsList: some View {
        let list = List {
            if isEmpty {
                recentSections
            } else if isBusy {
                ProgressView(SearchCopy.text("Buscando…"))
                    .listRowBackground(rowBackground)
            } else if !message.isEmpty {
                Text(message)
                    .listRowBackground(rowBackground)
            } else {
                Section {
                    ForEach(results, id: \.self) { item in
                        Button { onResult(item) } label: {
                            SearchResultRow(item: item, origin: origin)
                                .frame(minHeight: 55)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search-result")
                        .listRowBackground(rowBackground)
                    }
                } header: {
                    sectionTitle("Resultados")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("map-search-list")

        if #available(iOS 17.0, *) {
            list
                .contentMargins(.top, compactForKeyboard ? 2 : 10, for: .scrollContent)
                .listSectionSpacing(compactForKeyboard ? 8 : 17)
        } else {
            list
        }
    }

    @ViewBuilder
    private var recentSections: some View {
        if let resumable {
            Section {
                HStack(spacing: 12) {
                    Text(resumable.name)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { onResume(resumable) } label: {
                        Label(SearchCopy.text("Ir"), systemImage: "location.fill")
                            .font(.headline)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(.green)
                    .accessibilityLabel(SearchCopy.text("Retomar viagem para %@", inserting: resumable.name))
                }
                .listRowBackground(rowBackground)
            } header: {
                sectionTitle("Retomar viagem")
            }
        }

        let future = plannedTrips.filter { $0.departure > Date() }
        if !future.isEmpty {
            Section {
                ForEach(future) { plan in
                    HStack(spacing: 12) {
                        Image(systemName: plan.destination.details?.categoryIcon ?? "mappin.circle")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(plan.destination.name).font(.subheadline.weight(.semibold))
                            if let subtitle = plan.destination.recentSubtitle {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                            let time = plan.time.formatted(date: Calendar.current.isDateInToday(plan.time) ? .omitted : .abbreviated, time: .shortened)
                            Text(plan.byArrival ? "Programado para chegar às \(time)" : "Programado para sair às \(time)").font(.caption)
                        }
                    }
                    .modifier(HistoryCard(fill: rowBackground) { deletePlanned(plan) })
                }
            } header: {
                VStack(alignment: .leading, spacing: compactForKeyboard ? 4 : 8) {
                    recentHeading
                    sectionTitle("Futuras")
                }
            }
        }
        if recent.isEmpty && future.isEmpty {
            Section {
                Text(SearchCopy.text("Nenhum destino recente."))
                    .foregroundStyle(.secondary)
                    .listRowBackground(rowBackground)
            } header: {
                recentHeading
            }
        }

        let groups = recentGroups(calendar: calendar)
        ForEach(RecentPeriod.allCases) { period in
            if let entries = groups[period] {
                Section {
                    ForEach(entries) { entry in
                        recentRow(entry)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: compactForKeyboard ? 4 : 8) {
                        if future.isEmpty && period == RecentPeriod.allCases.first(where: { groups[$0] != nil }) {
                            recentHeading
                        }
                        sectionTitle(period.rawValue)
                    }
                }
            }
        }
    }

    private func recentGroups(calendar: Calendar) -> [RecentPeriod: [Destination]] {
        var localCalendar = calendar
        localCalendar.timeZone = timeZone
        return RecentPeriod.groups(from: recent, now: Date(), calendar: localCalendar)
    }

    private var recentHeading: some View {
        Text(SearchCopy.text("Recentes"))
            .font(.title3.bold())
            .foregroundStyle(.primary)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }

    private var rowBackground: Color {
        isDark
            ? Color.white.opacity(reduceTransparency ? 0.18 : 0.12)
            : Color.white.opacity(reduceTransparency ? 1.0 : 0.88)
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(SearchCopy.text(key))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }

    private func recentRow(_ entry: Destination) -> some View {
        let savedCategory = entry.details?.pointOfInterestCategory.map {
            MKPointOfInterestCategory(rawValue: $0)
        }
        let rawColor = MKMapItem.categoryColor(for: savedCategory)
        let badgeColor: Color = (rawColor == .white || rawColor == .gray) ? .primary : rawColor

        return Button { onRecent(entry) } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.details?.categoryIcon ?? "mappin")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(badgeColor)
                    .frame(width: 32, height: 32)
                    .background(badgeColor.opacity(isDark ? 0.24 : 0.15), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.recentTitle).font(.subheadline.weight(.semibold))
                    if let subtitle = entry.recentSubtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, compactForKeyboard ? 2 : 5)
            .frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("recent-destination")
        .modifier(HistoryCard(fill: rowBackground) { onDelete(entry) })
    }
}

private struct HistoryCard: ViewModifier {
    let fill: Color
    let delete: () -> Void

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive, action: delete) {
                    Label(SearchCopy.text("Apagar"), systemImage: "trash.fill")
                }
                .tint(.red)
            }
    }
}

private extension View {
    @ViewBuilder
    func searchControlGlass<S: Shape>(_ shape: S, reduceTransparency: Bool, fallback: Color) -> some View {
        if reduceTransparency {
            self.background { shape.fill(fallback) }
        } else {
            self.mapGlass(shape, interactive: true)
        }
    }
}

private struct SearchPanelShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: 33, height: 33)
        ).cgPath)
    }
}
