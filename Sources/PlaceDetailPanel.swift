import CoreLocation
import MapKit
import SafariServices
import SwiftUI
import UIKit

enum PlaceCopy {
    static func text(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "PlaceDetail")
    }

    static func text(_ key: String, inserting value: String) -> String {
        String(format: text(key), locale: .current, value)
    }
}

struct PlaceDetailPresentation {
    let title: String
    let categoryName: String
    let categoryIcon: String
    let categoryColor: Color
    let compactPrimary: String
    let compactSecondary: String?
    let expandedAddressLines: [String]
    let copyableAddress: String
    let coordinates: String
    let distanceLabel: String
    let phoneDisplay: String?
    let phoneURL: URL?
    let websiteURL: URL?
    let websiteHost: String?
    let canShowNativeDetailSheet: Bool

    init(
        item: MKMapItem,
        history: Destination?,
        selectedStyle: MKIconStyle?,
        pinTitle: String?,
        pinDetails: String?,
        pinPlacemark: CLPlacemark?,
        origin: CLLocation,
        isDroppedPin: Bool,
        hasMapKitPlaceItem: Bool
    ) {
        let info = (isDroppedPin && history == nil)
            ? (name: "Pino no mapa", icon: "mappin.circle")
            : item.displayCategory
        let details = history?.details

        let resolvedTitle = Self.nonEmpty(pinTitle)
            ?? Self.nonEmpty(item.name)
            ?? PlaceCopy.text("Local selecionado")
        self.title = resolvedTitle

        if let history {
            if let savedName = Self.nonEmpty(history.details?.categoryName) {
                self.categoryName = SearchCopy.text(savedName)
            } else {
                self.categoryName = PlaceCopy.text("Destino salvo")
            }
        } else {
            self.categoryName = SearchCopy.text(info.name)
        }

        self.categoryIcon = history == nil ? info.icon : (details?.categoryIcon ?? "mappin.circle")
        if let history {
            let savedCategory = history.details?.pointOfInterestCategory.map {
                MKPointOfInterestCategory(rawValue: $0)
            }
            self.categoryColor = MKMapItem.categoryColor(for: savedCategory)
        } else {
            self.categoryColor = item.categoryColor
        }

        let placemark: CLPlacemark = pinPlacemark ?? item.placemark
        let street = Self.nonEmpty(placemark.streetAddress) ?? Self.nonEmpty(details?.street)
        let neighborhood = Self.nonEmpty(placemark.subLocality) ?? Self.nonEmpty(details?.neighborhood)
        let city = Self.nonEmpty(placemark.locality)
            ?? Self.nonEmpty(details?.city)
            ?? Self.nonEmpty(details?.legacyCity)
        let state = Self.nonEmpty(placemark.administrativeArea) ?? Self.nonEmpty(details?.state)
        let postalCode = Self.nonEmpty(placemark.postalCode) ?? Self.nonEmpty(details?.postalCode)
        let country = Self.nonEmpty(placemark.country) ?? Self.nonEmpty(details?.country)
        let coordinatesText = item.placemark.coordinate.displayCoordinates
        self.coordinates = coordinatesText

        let primary = street
            ?? neighborhood
            ?? city
            ?? Self.nonEmpty(details?.address)
            ?? Self.nonEmpty(item.placemark.title)
            ?? Self.nonEmpty(pinDetails)
            ?? coordinatesText
        self.compactPrimary = primary

        let titleKey = Self.normalized(resolvedTitle)
        let primaryKey = Self.normalized(primary)
        var compactSeen: Set<String> = [titleKey, primaryKey]
        let secondaryCandidates: [String?] = (neighborhood != nil && Self.normalized(neighborhood!) == primaryKey)
            ? [city, state]
            : [neighborhood, city]
        let secondaryParts = secondaryCandidates.compactMap { Self.nonEmpty($0) }.filter {
            compactSeen.insert(Self.normalized($0)).inserted
        }
        if !secondaryParts.isEmpty {
            self.compactSecondary = secondaryParts.joined(separator: " · ")
        } else if isDroppedPin,
                  let fallbackDetails = Self.nonEmpty(pinDetails),
                  Self.normalized(fallbackDetails) != primaryKey,
                  Self.normalized(fallbackDetails) != titleKey {
            self.compactSecondary = fallbackDetails
        } else {
            self.compactSecondary = nil
        }

        let line1 = street ?? primary
        var expandedLines: [String] = [line1]
        var expandedSeen: Set<String> = [Self.normalized(line1)]

        if let neighborhood, expandedSeen.insert(Self.normalized(neighborhood)).inserted {
            expandedLines.append(neighborhood)
        }

        let cityState: String?
        switch (city, state) {
        case let (city?, state?) where Self.normalized(city) != Self.normalized(state):
            cityState = "\(city), \(state)"
        case let (city?, _):
            cityState = city
        case let (nil, state?):
            cityState = state
        default:
            cityState = nil
        }
        let cityPostal = [cityState, postalCode].compactMap { $0 }.joined(separator: " · ")
        if !cityPostal.isEmpty, expandedSeen.insert(Self.normalized(cityPostal)).inserted {
            expandedLines.append(cityPostal)
        }

        if let country, expandedSeen.insert(Self.normalized(country)).inserted {
            expandedLines.append(country)
        }

        if expandedLines.count == 1 {
            let fullFallback = Self.nonEmpty(details?.address)
                ?? Self.nonEmpty(item.placemark.title)
                ?? Self.nonEmpty(pinDetails)
            if let fullFallback, expandedSeen.insert(Self.normalized(fullFallback)).inserted {
                expandedLines.append(fullFallback)
            }
        }
        self.expandedAddressLines = expandedLines

        if let full = Self.nonEmpty(details?.address)
            ?? Self.nonEmpty(placemark.historyAddress)
            ?? Self.nonEmpty(item.placemark.title) {
            self.copyableAddress = full
        } else {
            let joinedPin = [pinTitle, pinDetails].compactMap { Self.nonEmpty($0) }.joined(separator: ", ")
            self.copyableAddress = joinedPin.isEmpty ? coordinatesText : joinedPin
        }

        let point = item.placemark.coordinate
        let meters = origin.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
        self.distanceLabel = meters < 1000
            ? "\(Int(meters.rounded())) m"
            : String(format: "%.1f km", locale: Locale.current, meters / 1000)

        let rawPhone = Self.nonEmpty(item.phoneNumber) ?? Self.nonEmpty(details?.phoneNumber)
        self.phoneDisplay = rawPhone
        if let rawPhone {
            let allowed = Set("+0123456789")
            let dialable = String(rawPhone.filter { allowed.contains($0) })
            let hasDigit = dialable.contains { $0.isNumber }
            self.phoneURL = hasDigit ? URL(string: "tel:\(dialable)") : nil
        } else {
            self.phoneURL = nil
        }

        let candidateURL = item.url ?? Self.nonEmpty(details?.websiteURL).flatMap(URL.init(string:))
        if let candidateURL,
           let scheme = candidateURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            self.websiteURL = candidateURL
            if let host = candidateURL.host, !host.isEmpty {
                let lower = host.lowercased()
                self.websiteHost = lower.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            } else {
                self.websiteHost = candidateURL.absoluteString
            }
        } else {
            self.websiteURL = nil
            self.websiteHost = nil
        }

        self.canShowNativeDetailSheet = !isDroppedPin && hasMapKitPlaceItem
        _ = selectedStyle
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct PlaceDetailPanel: View {
    let item: MKMapItem
    let history: Destination?
    let selectedStyle: MKIconStyle?
    let pinTitle: String?
    let pinDetails: String?
    let pinPlacemark: CLPlacemark?
    let origin: CLLocation
    let container: CGRect
    let isResolvingAddress: Bool
    let isDroppedPin: Bool
    let hasMapKitPlaceItem: Bool
    let isBusy: Bool
    let message: String
    @Binding var isExpanded: Bool
    let onNavigate: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openURL) private var openURL

    @State private var dragOffset: CGFloat = 0
    @State private var safariURL: IdentifiableURL?
    @State private var showsNativeDetailSheet = false
    @State private var copiedAddress = false

    private var isDark: Bool { colorScheme == .dark }
    private var roadYellow: Color { Color(red: 1.0, green: 0.780, blue: 0.259) }
    private var roadInk: Color { Color(red: 0.141, green: 0.106, blue: 0.031) }
    private var phoneGreen: Color { Color(red: 0.067, green: 0.392, blue: 0.255) }
    private var siteBlue: Color { Color(red: 0.094, green: 0.357, blue: 0.667) }
    private var sheetFill: Color {
        let base = isDark
            ? Color(red: 0.137, green: 0.188, blue: 0.165)
            : Color(red: 0.965, green: 0.980, blue: 0.953)
        return base.opacity(reduceTransparency ? 1 : (isDark ? 0.72 : 0.78))
    }
    private var sheetBorder: Color {
        Color.white.opacity(isDark ? 0.20 : 0.75)
    }
    private var wellFill: Color {
        isDark
            ? Color.white.opacity(reduceTransparency ? 0.14 : 0.09)
            : Color.white.opacity(reduceTransparency ? 0.94 : 0.62)
    }
    private var wellBorder: Color {
        isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.85)
    }
    private var badgeFill: Color {
        isDark
            ? Color(red: 0.212, green: 0.282, blue: 0.235)
            : Color(red: 0.859, green: 0.906, blue: 0.863)
    }

    private var itemResetKey: String {
        let coord = item.placemark.coordinate
        return "\(coord.latitude),\(coord.longitude),\(item.name ?? ""),\(pinTitle ?? "")"
    }

    var body: some View {
        let presentation = PlaceDetailPresentation(
            item: item,
            history: history,
            selectedStyle: selectedStyle,
            pinTitle: pinTitle,
            pinDetails: pinDetails,
            pinPlacemark: pinPlacemark,
            origin: origin,
            isDroppedPin: isDroppedPin,
            hasMapKitPlaceItem: hasMapKitPlaceItem
        )
        let maxCompactHeight = max(240, container.height * (verticalSizeClass == .compact ? 0.86 : 0.62))
        let maxExpandedHeight = max(260, container.height * (verticalSizeClass == .compact ? 0.90 : 0.80))

        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    grabberButton
                    header(presentation)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
                .contentShape(Rectangle())
                .gesture(sheetDragGesture)

                closeButton
                    .padding(.top, 10)
                    .padding(.trailing, 12)
            }

            if isExpanded {
                ViewThatFits(in: .vertical) {
                    expandedBody(presentation)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        expandedBody(presentation)
                    }
                    .frame(maxHeight: max(180, maxExpandedHeight - 130))
                }
            } else {
                ViewThatFits(in: .vertical) {
                    compactBody(presentation)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        compactBody(presentation)
                    }
                    .frame(maxHeight: max(160, maxCompactHeight - 130))
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            panelBackdrop
        }
        .offset(y: dragOffset)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: isExpanded)
        .onChange(of: itemResetKey) { _ in
            copiedAddress = false
            dragOffset = 0
        }
        .sheet(item: $safariURL) { target in
            SafariView(url: target.url)
                .ignoresSafeArea()
        }
        .nativePlaceDetailSheet(isPresented: $showsNativeDetailSheet, item: item)
    }

    private var panelBackdrop: some View {
        GeometryReader { geometry in
            let shape = PlacePanelShape()
            let frame = geometry.frame(in: .global)
            let extraHeight = max(140, container.maxY - frame.maxY + 140)

            shape.fill(sheetFill)
                .mapGlass(shape)
                .overlay {
                    shape.stroke(sheetBorder, lineWidth: 1)
                }
                .clipShape(shape)
                .frame(height: frame.height + extraHeight)
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .allowsHitTesting(false)
    }

    private var grabberButton: some View {
        Button {
            toggleExpanded(!isExpanded)
        } label: {
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? PlaceCopy.text("Recolher ficha") : PlaceCopy.text("Expandir ficha"))
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 38, height: 38)
                .mapGlass(Circle(), interactive: true)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaceCopy.text("Fechar local selecionado"))
        .accessibilityIdentifier("place-close-button")
    }

    private func header(_ presentation: PlaceDetailPresentation) -> some View {
        VStack(spacing: 6) {
            categoryBadge(presentation)
                .accessibilityHidden(true)

            Text(presentation.title)
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 36)

            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor(for: presentation.categoryColor))
                    .frame(width: 6, height: 6)
                Text(presentation.categoryName)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func categoryBadge(_ presentation: PlaceDetailPresentation) -> some View {
        let badgeShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if let style = selectedStyle {
            Image(uiImage: style.image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .frame(width: 38, height: 38)
                .background(Color(style.backgroundColor), in: badgeShape)
        } else {
            let iconColor = (presentation.categoryColor == .white || presentation.categoryColor == .gray)
                ? Color.primary
                : presentation.categoryColor
            Image(systemName: presentation.categoryIcon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 38, height: 38)
                .background(badgeFill, in: badgeShape)
        }
    }

    private func dotColor(for color: Color) -> Color {
        color == .white ? Color.secondary : color
    }

    private func compactBody(_ presentation: PlaceDetailPresentation) -> some View {
        VStack(spacing: 9) {
            addressAndGoCard(presentation, expanded: false)
            contactRow(presentation)
            statusSection
            expandToggleButton(expanded: false)
        }
        .padding(.horizontal, 16)
    }

    private func expandedBody(_ presentation: PlaceDetailPresentation) -> some View {
        VStack(spacing: 12) {
            addressAndGoCard(presentation, expanded: true)
            contactRow(presentation)
            infoSection(presentation)
            nativeDetailSection(presentation)
            statusSection
            expandToggleButton(expanded: true)
        }
        .padding(.horizontal, 16)
    }

    private func addressAndGoCard(_ presentation: PlaceDetailPresentation, expanded: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if isResolvingAddress {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text(PlaceCopy.text("Buscando endereço…"))
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                } else if expanded {
                    ForEach(Array(presentation.expandedAddressLines.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(index == 0 ? .subheadline.weight(.semibold) : .footnote)
                            .foregroundStyle(index == 0 ? Color.primary : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(presentation.compactPrimary)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let secondary = presentation.compactSecondary {
                        Text(secondary)
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

            Button(action: onNavigate) {
                HStack(spacing: 6) {
                    if isBusy {
                        ProgressView()
                            .tint(roadInk)
                    } else {
                        Image(systemName: "location.fill")
                            .font(.subheadline.weight(.bold))
                        Text(PlaceCopy.text("Ir"))
                            .font(.headline.weight(.bold))
                    }
                }
                .foregroundStyle(roadInk)
                .padding(.horizontal, 16)
                .frame(minWidth: 84, minHeight: 48)
                .background(roadYellow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityLabel(PlaceCopy.text("Ir para %@", inserting: presentation.title))
            .accessibilityIdentifier("place-go-button")
        }
        .padding(.vertical, expanded ? 12 : 9)
        .padding(.leading, 12)
        .padding(.trailing, 9)
        .frame(minHeight: 68)
        .background { wellBackground() }
    }

    @ViewBuilder
    private func contactRow(_ presentation: PlaceDetailPresentation) -> some View {
        if presentation.phoneURL != nil || presentation.websiteURL != nil {
            HStack(spacing: 8) {
                if let phoneURL = presentation.phoneURL {
                    Button {
                        openURL(phoneURL)
                    } label: {
                        Label(PlaceCopy.text("Ligar"), systemImage: "phone.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(phoneGreen, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("place-phone-button")
                }

                if let websiteURL = presentation.websiteURL {
                    Button {
                        safariURL = IdentifiableURL(url: websiteURL)
                    } label: {
                        Label(PlaceCopy.text("Site"), systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(siteBlue, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("place-site-button")
                }
            }
        }
    }

    private func infoSection(_ presentation: PlaceDetailPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(PlaceCopy.text("Informações"))
                .font(.headline)
                .foregroundStyle(Color.primary)

            infoRow(label: PlaceCopy.text("Distância"), value: presentation.distanceLabel, monospacedDigits: true)

            if let phone = presentation.phoneDisplay, let phoneURL = presentation.phoneURL {
                Button {
                    openURL(phoneURL)
                } label: {
                    infoRow(label: PlaceCopy.text("Telefone"), value: phone, tintValue: true)
                }
                .buttonStyle(.plain)
            }

            if let host = presentation.websiteHost, let websiteURL = presentation.websiteURL {
                Button {
                    safariURL = IdentifiableURL(url: websiteURL)
                } label: {
                    infoRow(label: PlaceCopy.text("Site"), value: host, tintValue: true)
                }
                .buttonStyle(.plain)
            }

            infoRow(label: PlaceCopy.text("Coordenadas"), value: presentation.coordinates, monospacedDigits: true)

            Divider()

            Button {
                UIPasteboard.general.string = presentation.copyableAddress
                copiedAddress = true
            } label: {
                Label(
                    PlaceCopy.text(copiedAddress ? "Endereço copiado" : "Copiar endereço"),
                    systemImage: copiedAddress ? "checkmark" : "doc.on.doc"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(copiedAddress ? phoneGreen : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("place-copy-address-button")
        }
        .padding(12)
        .background { wellBackground() }
    }

    private func infoRow(
        label: String,
        value: String,
        monospacedDigits: Bool = false,
        tintValue: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Color.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.footnote.weight(.medium))
                .foregroundStyle(tintValue ? siteBlue : Color.primary)
                .multilineTextAlignment(.trailing)
                .modifier(MonospacedDigitsModifier(enabled: monospacedDigits))
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func nativeDetailSection(_ presentation: PlaceDetailPresentation) -> some View {
        if #available(iOS 18.0, *), presentation.canShowNativeDetailSheet {
            Button {
                showsNativeDetailSheet = true
            } label: {
                HStack(spacing: 10) {
                    Text(PlaceCopy.text("Abrir ficha completa do Apple Mapas"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background { wellBackground() }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("place-native-detail-button")
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if !message.isEmpty {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
        }
    }

    private func expandToggleButton(expanded: Bool) -> some View {
        Button {
            toggleExpanded(!expanded)
        } label: {
            HStack(spacing: 6) {
                Text(PlaceCopy.text(expanded ? "Menos informações" : "Mais informações"))
                Image(systemName: expanded ? "chevron.down" : "chevron.up")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(expanded ? "place-less-info-button" : "place-more-info-button")
    }

    private func wellBackground() -> some View {
        let wellShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return wellShape.fill(wellFill)
            .overlay {
                wellShape.strokeBorder(wellBorder, lineWidth: 1)
            }
    }

    private var sheetDragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                let raw = value.translation.height
                guard dragOffset != 0 || abs(raw) > abs(value.translation.width) else { return }
                if isExpanded {
                    dragOffset = max(-20, min(180, raw))
                } else {
                    dragOffset = max(-120, raw)
                }
            }
            .onEnded { value in
                let raw = value.translation.height
                let predicted = value.predictedEndTranslation.height
                guard dragOffset != 0 || abs(raw) > abs(value.translation.width) else {
                    dragOffset = 0
                    return
                }

                if !isExpanded && (raw >= 72 || predicted >= 130) {
                    onClose()
                    return
                }

                let shouldExpand = !isExpanded && (raw <= -42 || predicted <= -70)
                let shouldCollapse = isExpanded && (raw >= 42 || predicted >= 70)

                if reduceMotion {
                    if shouldExpand { isExpanded = true }
                    else if shouldCollapse { isExpanded = false }
                    dragOffset = 0
                } else {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        if shouldExpand { isExpanded = true }
                        else if shouldCollapse { isExpanded = false }
                        dragOffset = 0
                    }
                }
            }
    }

    private func toggleExpanded(_ newValue: Bool) {
        if reduceMotion {
            isExpanded = newValue
            dragOffset = 0
        } else {
            withAnimation(.easeInOut(duration: 0.24)) {
                isExpanded = newValue
                dragOffset = 0
            }
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

private struct MonospacedDigitsModifier: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.monospacedDigit()
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func nativePlaceDetailSheet(isPresented: Binding<Bool>, item: MKMapItem) -> some View {
        if #available(iOS 18.0, *) {
            self.mapItemDetailSheet(isPresented: isPresented, item: item, displaysMap: false)
        } else {
            self
        }
    }
}

private struct PlacePanelShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: 33, height: 33)
        ).cgPath)
    }
}
