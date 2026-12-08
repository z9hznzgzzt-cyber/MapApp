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
    @State private var keyboardFrame: CGRect?
    @State private var dismissDragOffset: CGFloat = 0

    private var compactForKeyboard: Bool { editing || keyboardOverlap > 0 }
    private var isDark: Bool { colorScheme == .dark }
    private var surfaceColor: Color { isDark ? .black : .white }
    private var isEmpty: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var rotatesExamples: Bool { query.isEmpty && !editing && !reduceMotion }
    private var examples: [String] {
        let common = ["Buscar por restaurantes", "Buscar por café", "Buscar por McDonald’s"].map {
            SearchCopy.text($0)
        }
        let previous = previousQueries.map { SearchCopy.text("Buscar por %@", inserting: $0) }
        return Array(Set(common + previous)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    private var prompt: String {
        let suggestions = examples
        return rotatesExamples ? suggestions[exampleIndex % suggestions.count] : SearchCopy.text("Buscar no mapa")
    }

    private var keyboardOverlap: CGFloat {
        guard let keyboardFrame, keyboardFrame.intersects(container) else { return 0 }
        return max(0, container.maxY - keyboardFrame.minY)
    }

    var body: some View {
        let availableHeight = max(0, container.height - keyboardOverlap)
        let fillsAvailableHeight = keyboardOverlap > 0 || verticalSizeClass == .compact
        VStack(spacing: 0) {
            header
            resultsList
        }
        .frame(height: fillsAvailableHeight ? availableHeight : availableHeight * 0.82)
        .frame(maxWidth: 640)
        .padding(.bottom, keyboardOverlap)
        .background(alignment: .top) {
            panelBackdrop
        }
        .offset(y: dismissDragOffset)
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

            shape.fill(surfaceColor.opacity(reduceTransparency ? 1 : (isDark ? 0.48 : 0.68)))
                .mapGlass(shape)
                .frame(height: max(frame.height, bottom - frame.minY))
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .allowsHitTesting(false)
    }

    private var header: some View {
        VStack(spacing: compactForKeyboard ? 5 : 8) {
            Capsule()
                .fill(Color.primary.opacity(0.36))
                .frame(width: 36, height: 4)
                .accessibilityHidden(true)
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
                .background { controlSurface(Capsule()) }

                Button {
                    editing = false
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.callout.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(Color.primary)
                        .background { controlSurface(Circle()) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SearchCopy.text("Fechar busca"))
            }
        }
        .padding(.top, compactForKeyboard ? 6 : 9)
        .padding(.bottom, 5)
        .padding(.horizontal, 15)
        .contentShape(Rectangle())
        .gesture(headerDismissGesture)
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
    private func controlSurface<S: Shape>(_ shape: S) -> some View {
        if compactForKeyboard || reduceTransparency {
            shape.fill(surfaceColor.opacity(reduceTransparency ? 1 : (isDark ? 0.68 : 0.88)))
        } else {
            shape.fill(surfaceColor.opacity(0.42))
                .mapGlass(shape, interactive: true)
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
                .contentMargins(.top, compactForKeyboard ? 4 : 12, for: .scrollContent)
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

        if recent.isEmpty {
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
                        if period == RecentPeriod.allCases.first(where: { groups[$0] != nil }) {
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

    private var rowBackground: Color { surfaceColor.opacity(reduceTransparency ? 1 : 0.42) }

    private func sectionTitle(_ key: String) -> some View {
        Text(SearchCopy.text(key))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }

    private func recentRow(_ entry: Destination) -> some View {
        Button { onRecent(entry) } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.details?.categoryIcon ?? "mappin")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(0.12), in: Circle())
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
        .listRowInsets(EdgeInsets(top: compactForKeyboard ? 0 : 4, leading: 16,
                                 bottom: compactForKeyboard ? 0 : 4, trailing: 16))
        .accessibilityIdentifier("recent-destination")
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { onDelete(entry) } label: {
                Label(SearchCopy.text("Apagar"), systemImage: "trash")
            }
        }
        .listRowBackground(rowBackground)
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
