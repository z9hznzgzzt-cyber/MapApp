import SwiftUI
import MapKit
import CoreLocation
import Network
import Combine
import AVFoundation
import UIKit.UIGestureRecognizerSubclass

@main
struct VouApp: App {
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            FirstLaunch()
                .onAppear { UIApplication.shared.isIdleTimerDisabled = phase == .active }
                .onChange(of: phase) { phase in
                    UIApplication.shared.isIdleTimerDisabled = phase == .active
                }
        }
    }
}

final class Position: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var status: CLAuthorizationStatus = .notDetermined
    @Published var fix: CLLocation?
    @Published var failed = false

    override init() {
        super.init()
        status = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        failed = false
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: manager.stopUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            start()
        } else {
            manager.stopUpdatingLocation()
            fix = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let latest = locations.last, latest.horizontalAccuracy >= 0 {
            fix = latest
            failed = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        failed = true
    }
}

struct Home: View {
    @StateObject private var position = Position()
    @Environment(\.openURL) private var openURL
    var body: some View {
        Group {
            switch position.status {
            case .authorizedAlways, .authorizedWhenInUse:
                if let fix = position.fix {
                    Explorer(fix: fix)
                } else if position.failed {
                    VStack {
                        Text("Não foi possível obter sua localização.")
                        Button("Tentar novamente") { position.start() }
                    }
                } else { ProgressView("Localizando você…") }
            case .denied, .restricted:
                VStack(spacing: 12) {
                    Text("Permita o acesso à localização para traçar uma rota a partir de onde você está.")
                    Button("Abrir Ajustes") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }.padding().multilineTextAlignment(.center)
            default: Text("Aguardando permissão de localização…")
            }
        }.onAppear { position.start() }
    }
}

struct Explorer: View {
    let fix: CLLocation
    @ScaledMetric(relativeTo: .title3) private var mapControlSize = 55.0
    @ScaledMetric(relativeTo: .title2) private var maneuverIconSize = 22.0 * 4 / 3
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("activeDestination.v1") private var activeDestination = ""
    @State private var attemptedRefresh = false
    @State private var showsSettings = false
    @State private var cameraHeading: CLLocationDirection = 0
    @State private var northReset = 0
    @State private var navigationNorthUp = false
    @State private var showRecenter = false
    @State private var bottomPanelHeight: CGFloat = 60
    @State private var cameraRequest = MapFocusRequest(target: .location)
    @AppStorage("speechEnabled") private var speechEnabled = true
    @StateObject private var voice = NavigationVoice()
    @StateObject private var network = Connection()
    @AppStorage("recentDestinations.v1") private var recentData = Data()
    @AppStorage("recentSearchQueries.v1") private var recentQueriesData = Data()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var searchColorScheme
    @State private var waitingForSearch = false
    private var recent: [Destination] {
        (try? JSONDecoder().decode([Destination].self, from: recentData)) ?? []
    }
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var place: MKMapItem?
    @State private var route: TripRoute?
    @State private var message = ""
    @State private var busy = false
    @State private var generation = 0
    @State private var search: MKLocalSearch?
    @State private var directions: MKDirections?
    @State private var etaRequest: MKDirections?
    @State private var lastETARequest = Date.distantPast
    @State private var trafficETA: TrafficETA?
    @AppStorage("showTrafficLayer") private var showTrafficLayer = false

    private struct TrafficETA {
        let route: ObjectIdentifier
        let seconds: TimeInterval
        let remaining: CLLocationDistance
        let updated: Date
    }
    @State private var guidance: Guidance?
    @State private var nextReroute = Date.distantPast
    @State private var geocoder: CLGeocoder?
    @State private var selectedStyle: MKIconStyle?
    @State private var visiblePOICoordinate: CLLocationCoordinate2D?
    @AppStorage("mapShowsPerspective") private var showsPerspective = true
    @State private var pinTitle: String?
    @State private var pinDetails: String?
    @State private var pinPlacemark: CLPlacemark?
    @State private var selectedHistoryID: String?
    private var selectedHistory: Destination? {
        guard let selectedHistoryID else { return nil }
        return recent.first { $0.id == selectedHistoryID }
    }
    @State private var panelExpanded = false
    @State private var placeExpanded = false
    @State private var isResolvingPlaceAddress = false
    @State private var hasMapKitPlaceItem = false
    @State private var isDroppedPin = false

    var body: some View {
        GeometryReader { bounds in
            ZStack(alignment: .bottom) {
                ZStack {
                    Satellite(
                        location: fix,
                        place: place,
                        route: route,
                        guidance: guidance,
                        focusRequest: cameraRequest,
                        visiblePOICoordinate: route == nil ? visiblePOICoordinate : nil,
                        showsPerspective: showsPerspective,
                        pinTitle: pinTitle,
                        showTrafficLayer: showTrafficLayer,
                        northReset: northReset,
                        navigationNorthUp: navigationNorthUp,
                        reduceMotion: reduceMotion,
                        attributionInset: bottomPanelHeight + bounds.safeAreaInsets.bottom + 10,
                        onRecenterVisibility: { showRecenter = $0 },
                        onHeadingChange: { cameraHeading = $0 },
                        onAutomaticRecenter: {
                            if route != nil { focusMap(.location) }
                        },
                        onPick: pickOnMap
                    )
                }
                .ignoresSafeArea()
                .sheet(isPresented: $showsSettings) { NavigationSettings() }
                .onChange(of: speechEnabled) { enabled in
                    if !enabled { voice.reset() }
                }
                .task(id: phase == .active && network.online == true) {
                    if phase == .active && network.online == true && !attemptedRefresh && activeDestination.isEmpty {
                        attemptedRefresh = true
                        await TripRoute.refreshIfNeeded()
                    } else if phase != .active {
                        attemptedRefresh = false
                    }
                }
                .onAppear { TripRoute.purgeExpired() }
                .onDisappear {
                    voice.reset()
                    cancelTrafficETA()
                }
                .onChange(of: fix.timestamp) { _ in trackPosition() }
                .onChange(of: network.online) { _ in
                    if place == nil && !query.isEmpty { lookup() }
                    if network.online == true {
                        lastETARequest = .distantPast
                        trackPosition()
                    } else {
                        cancelTrafficETA()
                    }
                }
                .task(id: network.online == true ? selectedHistoryID : nil) {
                    guard network.online == true, let entry = selectedHistory else { return }
                    await recoverDetails(for: entry)
                }
                .task(id: waitingForSearch) {
                    guard waitingForSearch else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
                        if network.available && waitingForSearch { lookup() }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .trailing, spacing: 12) {
                        if let guidance {
                            HStack(spacing: 14) {
                                VStack(spacing: 4) {
                                    Image(systemName: busy ? "arrow.triangle.2.circlepath" : guidance.maneuverSymbol)
                                        .font(.system(size: maneuverIconSize))
                                        .accessibilityHidden(true)
                                    let distance = guidance.distanceLabel
                                    if !distance.isEmpty {
                                        Text(distance.hasPrefix("Em ") ? String(distance.dropFirst(3)) : distance)
                                            .font(.title3.weight(.semibold))
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                Divider().frame(height: 40)
                                Text(busy ? "Recalculando rota…" : guidance.instruction)
                                    .font(.title3.weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(16).mapGlass(RoundedRectangle(cornerRadius: 26))
                        }
                        compassButton
                    }.padding(.horizontal, 16).padding(.top, 8)
                }
                Group {
                    if let trip = route, let guide = guidance {
                        VStack(alignment: .trailing, spacing: 10) {
                            mapViewControls.padding(.trailing, 16)
                            tripFooter(trip, guide)
                        }.padding(.bottom, 4)
                    } else if place == nil && !panelExpanded {
                        HStack(alignment: .bottom, spacing: 8) {
                            searchButton
                            VStack(spacing: 8) {
                                mapViewControls
                                Button {
                                    showsSettings = true
                                } label: {
                                    mapControlLabel {
                                        Image(systemName: "gearshape").font(.title3)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Configurações")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                        .transition(.opacity)
                    }
                }
                .background(GeometryReader { geometry in
                    Color.clear.preference(key: BottomPanelHeight.self, value: geometry.size.height)
                })
                .environment(\.colorScheme, .dark)
                .tint(.white)
                .zIndex(1)

                if route == nil, let place {
                    VStack(alignment: .trailing, spacing: 10) {
                        if !placeExpanded {
                            mapViewControls
                                .padding(.trailing, 16)
                                .environment(\.colorScheme, .dark)
                                .tint(.white)
                                .transition(.opacity)
                        }
                        PlaceDetailPanel(
                            item: place,
                            history: selectedHistory,
                            selectedStyle: selectedStyle,
                            pinTitle: pinTitle,
                            pinDetails: pinDetails,
                            pinPlacemark: pinPlacemark,
                            origin: fix,
                            container: bounds.frame(in: .global),
                            isResolvingAddress: isResolvingPlaceAddress,
                            isDroppedPin: isDroppedPin,
                            hasMapKitPlaceItem: hasMapKitPlaceItem,
                            isBusy: busy,
                            message: message,
                            isExpanded: $placeExpanded,
                            onNavigate: { navigate(to: place) },
                            onClose: {
                                setSearchPanelExpanded(false)
                                placeExpanded = false
                                query = ""
                                lookup()
                            }
                        )
                        .environment(\.colorScheme, searchColorScheme)
                        .tint(nil)
                    }
                    .background(GeometryReader { geometry in
                        Color.clear.preference(key: BottomPanelHeight.self, value: geometry.size.height)
                    })
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: placeExpanded)
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
                }

                if route == nil && place == nil && panelExpanded {
                    expandedSearch(in: bounds.frame(in: .global))
                        .environment(\.colorScheme, searchColorScheme)
                        .transition(.move(edge: .bottom))
                        .zIndex(3)
                }
            }
            .onPreferenceChange(BottomPanelHeight.self) { bottomPanelHeight = $0 }
        }
    }

    private var compassButton: some View {
        Button {
            if route != nil {
                navigationNorthUp.toggle()
            } else {
                northReset &+= 1
            }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: "location.north.fill")
                    .rotationEffect(.degrees(-cameraHeading))
                    .foregroundStyle(.red)
                Text("N").font(.caption2.bold())
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .mapGlass(Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(route != nil && navigationNorthUp ? "Orientar na direção do movimento" : "Voltar ao norte")
        .accessibilityValue(Text("\(Int(cameraHeading.rounded()) % 360) graus"))
    }

    private var mapViewControls: some View {
        VStack(spacing: 8) {
            if showRecenter { locationButton }
            Button { showsPerspective.toggle() } label: {
                mapControlLabel {
                    Text(showsPerspective ? "3D" : "2D").font(.headline)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Modo de visualização do mapa")
            .accessibilityValue(showsPerspective ? "3D" : "2D")
            .accessibilityHint(showsPerspective ? "Alterna para a vista de cima" : "Alterna para a vista em perspectiva")
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showRecenter)
    }

    private var locationButton: some View {
        Button { focusMap(.location) } label: {
            mapControlLabel {
                Image(systemName: "location.fill").font(.title3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Seguir minha localização")
    }

    private func mapControlLabel<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        label()
            .frame(width: 50, height: 50)
            .contentShape(Circle())
            .mapGlass(Circle(), interactive: true)
    }

    private func focusMap(_ target: MapFocusRequest.Target) {
        showRecenter = false
        cameraRequest = MapFocusRequest(target: target)
    }

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private func setSearchPanelExpanded(_ expanded: Bool) {
        if reduceMotion {
            panelExpanded = expanded
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                panelExpanded = expanded
            }
        }
    }

    private func setSelectedPlace(_ newPlace: MKMapItem?) {
        let visibilityChanged = (place == nil) != (newPlace == nil)
        if reduceMotion || !visibilityChanged {
            place = newPlace
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                place = newPlace
            }
        }
    }

    private var searchButton: some View {
        Button {
            setSearchPanelExpanded(true)
        } label: {
            Label(SearchCopy.text("Buscar no mapa"), systemImage: "magnifyingglass")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: mapControlSize, alignment: .leading)
                .padding(.horizontal, 16)
                .contentShape(Capsule())
                .mapGlass(Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("open-map-search")
    }

    private var recentQueries: [String] {
        (try? JSONDecoder().decode([String].self, from: recentQueriesData)) ?? []
    }

    private func expandedSearch(in container: CGRect) -> some View {
        let destinations = recent
        return MapSearchPanel(
            query: Binding(get: { query }, set: { value in
                guard value != query else { return }
                query = value
                lookup()
            }),
            container: container,
            recent: destinations,
            previousQueries: recentQueries,
            resumable: destinations.first { $0.id == activeDestination },
            results: results,
            origin: fix,
            isBusy: busy,
            message: message,
            onClose: {
                setSearchPanelExpanded(false)
                query = ""
                lookup()
            },
            onResume: resumeRecentTrip,
            onRecent: { entry in
                setSearchPanelExpanded(false)
                open(entry)
            },
            onResult: selectSearchResult,
            onDelete: removeFromHistory
        )
    }

    private func resumeRecentTrip(_ entry: Destination) {
        cancelRouteRequest()
        clearPinAddress()
        let destination = entry.item
        selectedHistoryID = entry.id
        setSelectedPlace(destination)
        focusMap(.place(destination.placemark.coordinate))
        setSearchPanelExpanded(false)
        restore(destination)
        if route == nil && network.online == true { navigate(to: destination) }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty {
            let remaining = recentQueries.filter {
                $0.compare(term, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame
            }
            if let data = try? JSONEncoder().encode(Array(([term] + remaining).prefix(10))) {
                recentQueriesData = data
            }
        }
        generation += 1
        search?.cancel()
        cancelRouteRequest()
        clearPinAddress()
        waitingForSearch = false
        setSearchPanelExpanded(false)
        setSelectedPlace(item)
        hasMapKitPlaceItem = true
        focusMap(.place(item.placemark.coordinate))
        results = []

        var entry = Destination(item, name: item.name ?? "Local selecionado", details: Destination.Details(item: item))
        entry.lastVisited = Date()
        saveRecent(entry)
    }

    private func tripFooter(_ trip: TripRoute, _ guide: Guidance) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if network.online == false {
                Text(guide.offRoute ? "Fora da rota. Aguardando conexão." : "Sem internet. Seguindo a rota carregada.")
            }
            if !message.isEmpty { Text(message) }
            HStack(spacing: 10) {
                VStack {
                    Text(guide.remainingDistanceLabel).font(.title2.bold())
                    Text("Distância").font(.subheadline)
                }.frame(maxWidth: .infinity)
                Divider().frame(height: 38)
                VStack {
                    let now = Date()
                    let remainingTime = travelTime(for: trip, guide: guide, now: now)
                    let duration = Int(ceil(remainingTime / 60))
                    Text(String(format: "%d:%02d", duration / 60, duration % 60)).font(.title2.bold())
                        .accessibilityLabel("Tempo restante: \(duration / 60) horas e \(duration % 60) minutos")
                    Text("Chegada às " + now.addingTimeInterval(remainingTime)
                        .formatted(date: .omitted, time: .shortened)).font(.subheadline)
                }.frame(maxWidth: .infinity)
                Button {
                    cancelRouteRequest()
                    activeDestination = ""
                    voice.reset()
                    cancelTrafficETA()
                    navigationNorthUp = false
                    route = nil
                    guidance = nil
                } label: {
                    Image(systemName: "xmark").font(.title3.bold()).foregroundStyle(.white)
                        .frame(width: 50, height: 50).background(Color.red, in: Circle())
                }.accessibilityLabel("Encerrar navegação")
            }.monospacedDigit()
        }.padding(14).mapGlass(RoundedRectangle(cornerRadius: 28)).padding(.horizontal, 12)
    }

    private func removeFromHistory(_ entry: Destination) {
        let remaining = recent.filter { $0.id != entry.id }
        guard let data = try? JSONEncoder().encode(remaining) else { return }
        recentData = data
        if activeDestination == entry.id { activeDestination = "" }
    }

    private func pickOnMap(_ point: CLLocationCoordinate2D, _ feature: MKMapFeatureAnnotation?) {
        guard route == nil else { return }
        setSearchPanelExpanded(false)
        generation += 1
        let ticket = generation
        search?.cancel()
        cancelRouteRequest()
        waitingForSearch = false
        query = ""
        results = []
        clearPinAddress()
        selectedStyle = feature?.iconStyle
        let pin = MKMapItem(placemark: MKPlacemark(coordinate: point))
        pin.name = feature?.title ?? "Pino marcado"
        setSelectedPlace(pin)
        if let feature {
            isDroppedPin = false
            isResolvingPlaceAddress = true
            visiblePOICoordinate = point
            MKMapItemRequest(mapFeatureAnnotation: feature).getMapItem { item, _ in
                guard ticket == generation, place === pin, directions == nil, route == nil else { return }
                isResolvingPlaceAddress = false
                if let item {
                    place = item
                    hasMapKitPlaceItem = true
                }
            }
        } else {
            isDroppedPin = true
            isResolvingPlaceAddress = true
            focusMap(.place(point))
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            let service = CLGeocoder()
            geocoder = service
            pinDetails = "Buscando endereço…"
            service.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "pt_BR")) { marks, _ in
                guard ticket == generation, place === pin else { return }
                geocoder = nil
                isResolvingPlaceAddress = false
                let mark = marks?.first
                pinPlacemark = mark
                let pinAddress = mark?.historyAddress
                if let mark, pinAddress != nil {
                    let entry = Destination(pin, name: "")
                    if var saved = recent.first(where: { $0.id == entry.id && $0.details?.address == nil }) {
                        var details = Destination.Details(categoryName: "Pino no mapa", categoryIcon: "mappin.circle")
                        details.captureAddress(from: mark)
                        saved.details = details
                        updateHistoryDetails(saved)
                    }
                }
                let street = [mark?.thoroughfare, mark?.subThoroughfare].compactMap { $0 }.joined(separator: ", ")
                let region = [mark?.locality, mark?.administrativeArea].compactMap { $0 }.joined(separator: " – ")
                let parts = [street, mark?.subLocality, region, mark?.country].compactMap { $0 }.filter { !$0.isEmpty }
                if pinAddress != nil, let first = parts.first {
                    pinTitle = first
                    let rest = parts.dropFirst().joined(separator: ", ")
                    pinDetails = rest.isEmpty ? point.displayCoordinates : rest
                } else {
                    pinDetails = point.displayCoordinates
                }
            }
        }
    }

    private func clearPinAddress() {
        visiblePOICoordinate = nil
        selectedStyle = nil
        geocoder?.cancelGeocode()
        geocoder = nil
        pinTitle = nil
        pinDetails = nil
        pinPlacemark = nil
        selectedHistoryID = nil
        placeExpanded = false
        isResolvingPlaceAddress = false
        hasMapKitPlaceItem = false
        isDroppedPin = false
    }

    private func lookup() {
        generation += 1
        clearPinAddress()
        let ticket = generation
        search?.cancel()
        cancelRouteRequest()
        setSelectedPlace(nil)
        navigationNorthUp = false
        route = nil
        guidance = nil
        results = []
        message = ""
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = !term.isEmpty
        waitingForSearch = false
        guard busy else { return }
        if network.online == false {
            pauseSearch()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard ticket == generation else { return }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = term
            request.resultTypes = [.address, .pointOfInterest]
            request.region = MKCoordinateRegion(center: fix.coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
            let job = MKLocalSearch(request: request)
            search = job
            job.start { response, error in
                guard ticket == generation else { return }
                busy = false
                if network.online == false || (error as? URLError)?.code == .notConnectedToInternet {
                    pauseSearch()
                    return
                }
                results = response?.mapItems ?? []
                if results.isEmpty {
                    message = error == nil || (error as? MKError)?.code == .placemarkNotFound
                        ? SearchCopy.text("Nenhum lugar encontrado.")
                        : SearchCopy.text("Falha na busca. Verifique a conexão e tente novamente.")
                }
            }
        }
    }

    private func pauseSearch() {
        busy = false
        waitingForSearch = true
        message = SearchCopy.text("Impossível buscar endereços sem internet")
    }

    private func open(_ entry: Destination) {
        generation += 1
        search?.cancel()
        cancelRouteRequest()
        clearPinAddress()
        query = ""
        results = []
        waitingForSearch = false
        let item = entry.item
        selectedHistoryID = entry.id
        setSelectedPlace(item)
        focusMap(.place(entry.point.coordinate))
    }

    private func saveRecent(_ destination: Destination) {
        var entry = destination
        let previous = recent
        if let details = previous.first(where: { $0.id == entry.id && $0.name == entry.name })?.details {
            if entry.details == nil {
                entry.details = details
            } else {
                entry.details?.fillMissing(from: details)
            }
        }
        let history = [entry] + previous.filter { $0.id != entry.id }
        if let data = try? JSONEncoder().encode(history) { recentData = data }
    }

    private func updateHistoryDetails(_ entry: Destination) {
        var history = recent
        guard let index = history.firstIndex(where: { $0.id == entry.id }) else { return }
        history[index].details = entry.details
        if let data = try? JSONEncoder().encode(history) { recentData = data }
    }

    private func recoverDetails(for entry: Destination) async {
        if entry.details?.address != nil, entry.details?.categoryName != nil, entry.details?.city != nil { return }
        let ticket = generation
        let point = entry.point.coordinate
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        var details = entry.details ?? Destination.Details()
        var matchedItem: MKMapItem?
        if details.categoryName == nil {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = entry.name
            request.region = MKCoordinateRegion(center: point, latitudinalMeters: 500, longitudinalMeters: 500)
            request.resultTypes = [.address, .pointOfInterest]
            let search = MKLocalSearch(request: request)
            if let response = try? await search.start() {
                let match = response.mapItems
                    .filter { $0.name?.compare(entry.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                    .compactMap { candidate -> (MKMapItem, CLLocationDistance)? in
                        guard let candidateLocation = candidate.placemark.location else { return nil }
                        let distance = candidateLocation.distance(from: location)
                        return distance <= 100 ? (candidate, distance) : nil
                    }
                    .min { $0.1 < $1.1 }?.0
                if let match, match.pointOfInterestCategory != nil || match.placemark.historyAddress != nil {
                    matchedItem = match
                    let matchedDetails = Destination.Details(item: match)
                    details.captureAddress(from: match.placemark)
                    details.categoryName = matchedDetails.categoryName
                    details.categoryIcon = matchedDetails.categoryIcon
                    details.pointOfInterestCategory = matchedDetails.pointOfInterestCategory
                    details.phoneNumber = matchedDetails.phoneNumber ?? details.phoneNumber
                    details.websiteURL = matchedDetails.websiteURL ?? details.websiteURL
                }
            }
        }
        guard ticket == generation, !Task.isCancelled, entry.id == selectedHistoryID else { return }
        if let matchedItem {
            await MainActor.run {
                guard ticket == generation, !Task.isCancelled, entry.id == selectedHistoryID, route == nil else { return }
                place = matchedItem
                hasMapKitPlaceItem = true
            }
        }
        if details.address == nil || details.city == nil {
            let geocoder = CLGeocoder()
            let marks = try? await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "pt_BR"))
            if let mark = marks?.first { details.captureAddress(from: mark) }
        }
        guard ticket == generation, !Task.isCancelled, entry.id == selectedHistoryID,
              details.address != nil || details.categoryName != nil else { return }
        var enriched = entry
        enriched.details = details
        updateHistoryDetails(enriched)
    }

    private func restore(_ item: MKMapItem, offline: Bool = false) {
        let unavailable = offline || network.online == false ? "Não é possível criar rotas sem internet" : "Não foi possível retomar a rota salva."
        guard let cached = TripRoute.cached(for: item),
              (0...30).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSinceNow) < 30 else {
            message = unavailable
            return
        }
        var guide = Guidance(route: cached)
        guide.update(fix, restoring: true)
        guard !guide.offRoute else {
            message = unavailable
            return
        }
        var entry = selectedHistory ?? recent.first { $0.id == cached.destination.id } ?? cached.destination
        entry.lastVisited = Date()
        saveRecent(entry)
        activeDestination = cached.destination.id
        lastETARequest = .distantPast
        route = cached
        guidance = guide
        focusMap(.location)
        voice.begin(guide, announcement: "Viagem retomada.")
        message = ""
    }

    private func cancelRouteRequest() {
        let pending = directions
        directions = nil
        pending?.cancel()
        busy = false
        message = ""
        nextReroute = .distantPast
    }

    private func trackPosition() {
        guard guidance != nil, let destination = place,
              (0...60).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSinceNow) < 30 else { return }
        guidance?.update(fix)
        if let guidance { voice.update(guidance) }
        if guidance?.arrived == true {
            activeDestination = ""
            cancelTrafficETA()
        }
        guard guidance?.offRoute == true else {
            if directions != nil || !message.isEmpty { cancelRouteRequest() }
            refreshTrafficETA(to: destination)
            return
        }
        cancelTrafficETA()
        guard network.online != false, guidance?.confirmedDeviation == true, directions == nil,
              Date() >= nextReroute else { return }
        nextReroute = Date().addingTimeInterval(20)
        navigate(to: destination)
    }

    private func travelTime(for trip: TripRoute, guide: Guidance, now: Date) -> TimeInterval {
        if let trafficETA, trafficETA.route == ObjectIdentifier(trip),
           network.online == true, !guide.offRoute,
           now.timeIntervalSince(trafficETA.updated) < 300 {
            return trafficETA.seconds * min(1, guide.remaining / trafficETA.remaining)
        }
        return guide.estimatedTravelTime(for: trip)
    }

    private func cancelTrafficETA() {
        let pending = etaRequest
        etaRequest = nil
        pending?.cancel()
        trafficETA = nil
    }

    private func refreshTrafficETA(to destination: MKMapItem) {
        guard phase == .active, network.online == true, let route, let guidance,
              !guidance.arrived, guidance.remaining >= 100, etaRequest == nil, directions == nil,
              Date().timeIntervalSince(lastETARequest) >= 120 else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: fix.coordinate))
        request.destination = destination
        request.transportType = .automobile
        let job = MKDirections(request: request)
        let remaining = guidance.remaining
        lastETARequest = Date()
        etaRequest = job
        job.calculateETA { response, _ in
            DispatchQueue.main.async {
                guard etaRequest === job else { return }
                etaRequest = nil
                guard self.route === route, network.online == true,
                      let response, response.expectedTravelTime.isFinite,
                      response.expectedTravelTime > 0,
                      abs(response.distance - remaining) <= max(150, remaining * 0.10) else { return }
                trafficETA = TrafficETA(route: ObjectIdentifier(route), seconds: response.expectedTravelTime,
                                        remaining: remaining, updated: Date())
            }
        }
    }

    private func navigate(to item: MKMapItem) {
        let replacingRoute = route != nil
        if network.online == false {
            if !replacingRoute { restore(item, offline: true) }
            return
        }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: fix.coordinate))
        request.destination = item
        request.transportType = .automobile
        let ticket = generation
        let job = MKDirections(request: request)
        directions = job
        busy = true
        message = ""
        job.calculate { response, error in
            guard ticket == generation, directions === job else { return }
            directions = nil
            busy = false
            guard let replacement = response?.routes.first else {
                if !replacingRoute && (network.online == false || (error as? URLError)?.code == .notConnectedToInternet) {
                    restore(item, offline: true)
                    return
                }
                message = replacingRoute ? "Falha ao recalcular. Tentaremos novamente." : "Não foi possível traçar uma rota de carro até esse lugar."
                return
            }
            var details = Destination.Details(item: item)
            if pinDetails != nil {
                details = Destination.Details(categoryName: "Pino no mapa", categoryIcon: "mappin.circle")
                if let pinPlacemark { details.captureAddress(from: pinPlacemark) }
            }
            var entry = selectedHistory ?? Destination(item, name: pinTitle ?? item.name ?? "Local selecionado",
                                                       details: details)
            if replacingRoute {
                entry = recent.first { $0.id == entry.id } ?? entry
            } else {
                entry.lastVisited = Date()
            }
            saveRecent(entry)
            let trip = TripRoute(replacement, destination: entry)
            let saved = trip.save()
            activeDestination = saved ? entry.id : ""
            if !saved { message = "Rota disponível nesta sessão. Não foi possível salvá-la para retomada." }
            cancelTrafficETA()
            lastETARequest = Date()
            route = trip
            if let route {
                guidance = Guidance(route: route)
                guidance?.update(fix)
                if !replacingRoute { focusMap(.location) }
                if let guidance {
                    voice.begin(guidance, announcement: replacingRoute ? "Rota recalculada." : "Navegação iniciada.")
                }
            }
        }
    }
}

extension MKMapItem {
    var categoryColor: Color { Self.categoryColor(for: pointOfInterestCategory) }

    static func categoryColor(for category: MKPointOfInterestCategory?) -> Color {
        switch category {
        case .restaurant, .bakery, .cafe, .brewery, .foodMarket: return .orange
        case .park, .nationalPark, .fitnessCenter: return .green
        case .hospital, .pharmacy: return .red
        case .beach, .airport, .parking, .publicTransport: return .white
        case .museum, .movieTheater, .nightlife: return .purple
        case .hotel, .store: return .indigo
        case .bank, .atm: return .teal
        default: return .gray
        }
    }

    var displayCategory: (name: String, icon: String) {
        switch pointOfInterestCategory {
        case .restaurant: return ("Restaurante", "fork.knife")
        case .cafe: return ("Café", "cup.and.saucer")
        case .bakery: return ("Padaria", "basket")
        case .brewery, .nightlife: return ("Bar e vida noturna", "wineglass")
        case .foodMarket: return ("Mercado", "cart")
        case .store: return ("Loja", "bag")
        case .pharmacy: return ("Farmácia", "pills")
        case .hospital: return ("Hospital", "cross.case")
        case .gasStation: return ("Posto de combustível", "fuelpump")
        case .parking: return ("Estacionamento", "parkingsign.circle")
        case .hotel: return ("Hotel", "bed.double")
        case .bank, .atm: return ("Serviço bancário", "banknote")
        case .airport: return ("Aeroporto", "airplane")
        case .publicTransport: return ("Transporte público", "bus")
        case .park, .nationalPark: return ("Parque", "leaf")
        case .school, .university: return ("Educação", "graduationcap")
        case .museum: return ("Museu", "building.columns")
        case .library: return ("Biblioteca", "books.vertical")
        case .beach: return ("Praia", "sun.max")
        case .movieTheater: return ("Cinema", "film")
        case .fitnessCenter: return ("Academia", "figure.walk")
        case .some: return ("Ponto de interesse", "mappin.circle")
        case nil:
            let place = placemark
            if place.thoroughfare != nil { return ("Endereço", "signpost.right") }
            if let name = self.name, let city = place.locality,
               name.localizedCaseInsensitiveCompare(city) == .orderedSame {
                return ("Cidade", "building.2")
            }
            return ("Localidade", "map")
        }
    }

}

struct SearchResultRow: View {
    let item: MKMapItem
    let origin: CLLocation

    var body: some View {
        let info = item.displayCategory
        let point = item.placemark.coordinate
        let meters = origin.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
        let distance = meters < 1000 ? "\(Int(meters.rounded())) m" :
            String(format: "%.1f km", locale: Locale.current, meters / 1000)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: info.icon).foregroundStyle(item.categoryColor).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name ?? SearchCopy.text("Local")).bold()
                if let address = item.placemark.title {
                    Text(address).font(.caption)
                }
                Text("\(SearchCopy.text(info.name)) · \(distance)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private extension CLLocation {
    var reliableTravelCourse: CLLocationDirection? {
        guard speed >= 1, (0..<360).contains(course), (0...30).contains(courseAccuracy),
              abs(timestamp.timeIntervalSinceNow) < 5 else { return nil }
        return course
    }
}

private struct MapFocusRequest {
    enum Target {
        case location
        case place(CLLocationCoordinate2D)

        var placeCoordinate: CLLocationCoordinate2D? {
            if case let .place(coordinate) = self { return coordinate }
            return nil
        }
    }
    let id = UUID()
    let target: Target
}

private struct Satellite: UIViewRepresentable {
    let location: CLLocation
    private var origin: CLLocationCoordinate2D { location.coordinate }
    let place: MKMapItem?
    let route: TripRoute?
    let guidance: Guidance?
    let focusRequest: MapFocusRequest
    private var focus: MapFocusRequest.Target { focusRequest.target }
    let visiblePOICoordinate: CLLocationCoordinate2D?
    let showsPerspective: Bool

    private static let navigationDistance: CLLocationDistance = 200
    private static let maximumNavigationDistance: CLLocationDistance = 300
    private static let navigationPitch: CGFloat = 55

    private func navigationCamera(at coordinate: CLLocationCoordinate2D, heading: CLLocationDirection) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: coordinate, fromDistance: Self.navigationDistance,
                    pitch: showsPerspective ? Self.navigationPitch : 0, heading: heading)
    }

    let pinTitle: String?
    let showTrafficLayer: Bool
    let northReset: Int
    let navigationNorthUp: Bool
    let reduceMotion: Bool
    let attributionInset: CGFloat
    let onRecenterVisibility: (Bool) -> Void
    let onHeadingChange: (CLLocationDirection) -> Void
    let onAutomaticRecenter: () -> Void
    let onPick: (CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onPick: ((CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void)?
        var pin: MKPointAnnotation?
        var place: MKMapItem?
        var route: TripRoute?
        var following = false
        var isFirstUpdate = true
        private var locationAnchor: CLLocation?
        var showingTraffic: Bool?
        var showsPerspective = true
        var manuallyExploring = false
        var visibility = false
        var origin: CLLocationCoordinate2D?
        var onVisibility: ((Bool) -> Void)?
        var onHeadingChange: ((CLLocationDirection) -> Void)?
        var lastNorthReset: Int?
        var lastFocusRequestID: UUID?
        var navigationNorthUp = false
        private var reportedHeading: CLLocationDirection?
        var onAutomaticRecenter: (() -> Void)?
        private var automaticReturn: Task<Void, Never>?
        private var cameraAnimationDeadline: CFTimeInterval = 0
        var isAnimatingCamera: Bool { CACurrentMediaTime() < cameraAnimationDeadline }
        private var touchingMap = false
        private var completedLine: MKPolyline?
        private var remainingLine: MKPolyline?
        private var travelledFraction: CGFloat = 0
        var guidance: Guidance?
        private struct NavigationPose {
            let point: MKMapPoint
            let heading: CLLocationDirection
            let distance: CLLocationDistance
        }

        private var filteredSpeed: Double?
        private var stoppedSince: Date?
        private var lastNavigationFix: CLLocation?
        private var navigationHeading: CLLocationDirection?
        private var navigationPose: NavigationPose?
        private var transition: (from: NavigationPose, to: NavigationPose, start: CFTimeInterval, duration: TimeInterval)?
        private weak var navigationMap: MKMapView?
        private var navigationLink: CADisplayLink?
        private var navigationFramingOffset: Double?
        private var navigationFramingDistance: CLLocationDistance?
        private var navigationViewport: CGRect = .null
        private var navigationBottomInset: CGFloat = 0
        var navigationControlsInset: CGFloat = 0
        private var lastFramingSample: CFTimeInterval = 0
        private var applyingNavigationPose = false
        private var lastCompassUpdate: CFTimeInterval = 0
        let navigationMarker: UIView = {
            let marker = UIView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
            marker.backgroundColor = .systemBlue
            marker.layer.cornerRadius = 10
            marker.layer.borderColor = UIColor.white.cgColor
            marker.layer.borderWidth = 2.5
            marker.layer.shadowColor = UIColor.black.cgColor
            marker.layer.shadowOpacity = 0.30
            marker.layer.shadowRadius = 2
            marker.layer.shadowOffset = CGSize(width: 0, height: 1)
            marker.isUserInteractionEnabled = false
            marker.isAccessibilityElement = true
            marker.accessibilityLabel = "Sua localização"
            marker.isHidden = true
            return marker
        }()

        private var followedCoordinate: CLLocationCoordinate2D? {
            guard following else { return nil }
            return navigationPose?.point.coordinate
        }

        func updateNavigationMarker(on map: MKMapView) {
            map.view(for: map.userLocation)?.alpha = route == nil ? 1 : 0
            guard route != nil, let coordinate = followedCoordinate ?? map.userLocation.location?.coordinate,
                  let host = navigationMarker.superview else {
                navigationMarker.isHidden = true
                return
            }
            positionNavigationMarker(at: map.convert(coordinate, toPointTo: host), in: host.bounds)
        }

        private func positionNavigationMarker(at point: CGPoint, in bounds: CGRect) {
            if navigationMarker.center != point { navigationMarker.center = point }
            let hidden = !bounds.contains(point)
            if navigationMarker.isHidden != hidden { navigationMarker.isHidden = hidden }
        }

        func stopNavigationCamera() {
            navigationLink?.invalidate()
            navigationLink = nil
            transition = nil
        }

        private func movementHeading(from previous: CLLocation?, to position: CLLocation) -> CLLocationDirection? {
            if let course = position.reliableTravelCourse { return course }
            guard let previous, position.timestamp.timeIntervalSince(previous.timestamp) <= 3,
                  position.distance(from: previous) >= 2, position.speed < 0 || position.speed >= 1 else { return nil }
            let start = MKMapPoint(previous.coordinate)
            let end = MKMapPoint(position.coordinate)
            let degrees = atan2(end.x - start.x, start.y - end.y) * 180 / .pi
            return (degrees + 360).truncatingRemainder(dividingBy: 360)
        }

        private func showNavigationPose(_ pose: NavigationPose, on map: MKMapView) {
            let camera = map.camera
            let delta = abs((pose.heading - camera.heading + 540).truncatingRemainder(dividingBy: 360) - 180)
            let pitch = showsPerspective ? Satellite.navigationPitch : 0
            let needsCameraUpdate = delta >= 0.75 || abs(camera.pitch - pitch) > 0.5 ||
                abs(camera.centerCoordinateDistance - pose.distance) >= 0.5
            camera.centerCoordinate = pose.point.coordinate
            camera.pitch = pitch
            camera.centerCoordinateDistance = pose.distance
            camera.heading = pose.heading
            frameLocation(camera, on: map)
            applyingNavigationPose = true
            defer { applyingNavigationPose = false }
            if needsCameraUpdate {
                map.setCamera(camera, animated: false)
            } else {
                map.setCenter(camera.centerCoordinate, animated: false)
            }
            navigationPose = pose
            if needsCameraUpdate { reportHeading(camera.heading, throttled: true) }

            guard let host = navigationMarker.superview else { return }
            let coordinate = pose.point.coordinate
            let dot = map.convert(coordinate, toPointTo: host)
            let viewport = host.bounds.inset(by: UIEdgeInsets(top: 16, left: 12,
                                                             bottom: navigationControlsInset + 12, right: 12))
            guard !viewport.isEmpty else {
                positionNavigationMarker(at: dot, in: host.bounds)
                return
            }
            let offset = navigationFramingOffset ?? 0
            guard viewport.contains(dot) else {
                // Recover the framing using the same position as the marker.
                navigationFramingOffset = offset * 0.6
                map.setCenter(coordinate, animated: false)
                positionNavigationMarker(at: map.convert(coordinate, toPointTo: host), in: host.bounds)
                return
            }

            positionNavigationMarker(at: dot, in: host.bounds)
            let now = CACurrentMediaTime()
            guard now - lastFramingSample >= 0.25 else { return }
            lastFramingSample = now
            let error = userScreenPoint(in: map).y - dot.y
            if abs(error) > 18 {
                let distance = camera.centerCoordinateDistance
                let correction = max(-1.5, min(1.5, Double(error / viewport.height) * distance * 0.18))
                navigationFramingOffset = max(0, min(distance * 0.28, offset + correction))
            }
        }

        @objc private func animateNavigationCamera(_ link: CADisplayLink) {
            guard let map = navigationMap, following, !touchingMap, route != nil, let transition else {
                stopNavigationCamera()
                return
            }
            let fraction = min(1, max(0, (link.targetTimestamp - transition.start) / transition.duration))
            let from = transition.from
            let to = transition.to
            let world = MKMapRect.world.size.width
            let dx = (to.point.x - from.point.x + world * 1.5).truncatingRemainder(dividingBy: world) - world / 2
            let x = (from.point.x + dx * fraction + world).truncatingRemainder(dividingBy: world)
            let y = from.point.y + (to.point.y - from.point.y) * fraction
            let angle = (to.heading - from.heading + 540).truncatingRemainder(dividingBy: 360) - 180
            let heading = (from.heading + angle * fraction + 360).truncatingRemainder(dividingBy: 360)
            let distance = from.distance + (to.distance - from.distance) * fraction
            showNavigationPose(NavigationPose(point: MKMapPoint(x: x, y: y), heading: heading, distance: distance), on: map)
            if fraction >= 1 {
                reportHeading(map.camera.heading)
                stopNavigationCamera()
            }
        }

        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard route != nil, following, !touchingMap, !isAnimatingCamera, !mapView.bounds.isEmpty,
                  navigationViewport != mapView.bounds || navigationFramingOffset == nil else { return }
            if let navigationPose {
                showNavigationPose(navigationPose, on: mapView)
            } else {
                updateNavigationCamera(on: mapView)
            }
        }

        private func userScreenPoint(in map: MKMapView) -> CGPoint {
            let inset = route == nil ? map.layoutMargins.bottom : navigationControlsInset
            let lowerLimit = map.bounds.maxY - inset - 12
            let fraction: CGFloat = route == nil ? 0.8 : 0.75
            let y = max(map.bounds.midY, min(map.bounds.minY + map.bounds.height * fraction, lowerLimit))
            return CGPoint(x: map.bounds.midX, y: y)
        }

        private func frameLocation(_ camera: MKMapCamera, on map: MKMapView) {
            guard !map.bounds.isEmpty else { return }

            let flatView = camera.pitch < 0.1
            if flatView && route == nil { return }

            let distance = camera.centerCoordinateDistance
            if navigationViewport != map.bounds || abs(navigationBottomInset - navigationControlsInset) > 1 {
                navigationViewport = map.bounds
                navigationBottomInset = navigationControlsInset
                navigationFramingOffset = nil
            }
            if let offset = navigationFramingOffset, let previousDistance = navigationFramingDistance, previousDistance > 0 {
                navigationFramingOffset = offset * distance / previousDistance
            }
            // A pitched camera's fallback can put the location outside the flat map.
            let navigationFallback = flatView ? 0 : distance * 0.15
            var offset = route == nil ? distance * 0.34 : navigationFramingOffset ?? navigationFallback
            if route == nil || navigationFramingOffset == nil {
                let currentCamera = map.camera
                let screenCenter = map.convert(currentCamera.centerCoordinate, toPointTo: map)
                let lowerPoint = userScreenPoint(in: map)
                if map.bounds.contains(screenCenter), map.bounds.contains(lowerPoint), lowerPoint.y > screenCenter.y,
                   abs(currentCamera.centerCoordinateDistance - distance) < distance * 0.15,
                   abs(currentCamera.pitch - camera.pitch) < 6 {
                    let targetBelowCenter = map.convert(lowerPoint, toCoordinateFrom: map)
                    if CLLocationCoordinate2DIsValid(targetBelowCenter) {
                        let projected = MKMapPoint(currentCamera.centerCoordinate).distance(to: MKMapPoint(targetBelowCenter))
                        let maxOffset = distance * (route == nil ? 0.7 : 0.28)
                        if (distance * 0.04...maxOffset).contains(projected) { offset = projected }
                    }
                }
            }
            if route != nil {
                navigationFramingOffset = offset
                navigationFramingDistance = distance
            }
            let target = camera.centerCoordinate
            let point = MKMapPoint(target)
            let bearing = camera.heading * .pi / 180
            let scale = MKMapPointsPerMeterAtLatitude(target.latitude)
            let width = MKMapRect.world.size.width
            let x = (point.x + offset * scale * sin(bearing) + width).truncatingRemainder(dividingBy: width)
            let y = max(0, min(width, point.y - offset * scale * cos(bearing)))
            camera.centerCoordinate = MKMapPoint(x: x, y: y).coordinate
        }

        func cancelAutomaticReturn() {
            automaticReturn?.cancel()
            automaticReturn = nil
        }

        func clearCameraAnimation(on map: MKMapView? = nil) {
            cameraAnimationDeadline = 0
            if let map, !showsPerspective {
                map.isPitchEnabled = false
            }
        }

        func resetNavigationState() {
            stopNavigationCamera()
            cancelAutomaticReturn()
            filteredSpeed = nil
            stoppedSince = nil
            lastNavigationFix = nil
            navigationHeading = nil
            navigationPose = nil
            navigationFramingOffset = nil
            navigationFramingDistance = nil
        }

        private func applyCamera(_ camera: MKMapCamera, on map: MKMapView, animated: Bool) {
            let targetCamera = (camera.copy() as? MKMapCamera) ?? camera
            if targetCamera.pitch > 0.1 || showsPerspective {
                map.isPitchEnabled = true
            }
            if !animated {
                cameraAnimationDeadline = 0
                map.setCamera(targetCamera, animated: false)
                map.isPitchEnabled = showsPerspective
                return
            }
            cameraAnimationDeadline = CACurrentMediaTime() + 0.85
            map.setCamera(targetCamera, animated: true)
            if !showsPerspective {
                if abs(map.camera.pitch) < 0.1 {
                    map.isPitchEnabled = false
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self, weak map] in
                        guard let self, let map, !self.showsPerspective, !self.isAnimatingCamera else { return }
                        map.isPitchEnabled = false
                    }
                }
            }
        }

        func anchorCamera(on map: MKMapView, to camera: MKMapCamera, frameUser: Bool = true) {
            let target = camera.centerCoordinate
            if frameUser { frameLocation(camera, on: map) }
            map.setCamera(camera, animated: false)
            map.setCenter(camera.centerCoordinate, animated: false)
            locationAnchor = CLLocation(latitude: target.latitude, longitude: target.longitude)
        }

        func moveCamera(on map: MKMapView, to camera: MKMapCamera, frameUser: Bool, animated: Bool) {
            let target = camera.centerCoordinate
            if frameUser {
                frameLocation(camera, on: map)
                locationAnchor = CLLocation(latitude: target.latitude, longitude: target.longitude)
                if route != nil {
                    navigationPose = NavigationPose(point: MKMapPoint(target),
                                                    heading: camera.heading,
                                                    distance: camera.centerCoordinateDistance)
                    navigationHeading = camera.heading
                }
            }
            applyCamera(camera, on: map, animated: animated)
        }

        func animatePerspectiveChange(on map: MKMapView, animated: Bool) {
            stopNavigationCamera()
            navigationFramingOffset = nil
            navigationFramingDistance = nil

            let camera = (map.camera.copy() as? MKMapCamera) ?? map.camera
            camera.pitch = showsPerspective ? Satellite.navigationPitch : 0
            if following {
                if route != nil, let pose = navigationPose {
                    camera.centerCoordinate = pose.point.coordinate
                    camera.centerCoordinateDistance = pose.distance
                    camera.heading = pose.heading
                } else if let location = map.userLocation.location ?? locationAnchor {
                    camera.centerCoordinate = location.coordinate
                    if route == nil { locationAnchor = location }
                } else if let origin {
                    camera.centerCoordinate = origin
                }
                frameLocation(camera, on: map)
            }
            applyCamera(camera, on: map, animated: animated)
        }

        func resetNorth(on map: MKMapView) {
            stopNavigationCamera()
            cancelAutomaticReturn()
            let camera = (map.camera.copy() as? MKMapCamera) ?? map.camera
            camera.heading = 0
            if following, let target = locationAnchor?.coordinate {
                camera.centerCoordinate = target
                frameLocation(camera, on: map)
            }
            navigationHeading = 0
            if let navigationPose {
                self.navigationPose = NavigationPose(point: navigationPose.point, heading: 0, distance: navigationPose.distance)
            }
            applyCamera(camera, on: map, animated: true)
            reportedHeading = 0
            DispatchQueue.main.async { [weak self] in
                guard let self, self.reportedHeading == 0 else { return }
                self.onHeadingChange?(0)
            }
        }

        func updateNavigationOrientation(on map: MKMapView) {
            let heading = navigationNorthUp ? 0 : (navigationHeading ?? map.camera.heading)
            guard following, let pose = navigationPose else {
                let camera = (map.camera.copy() as? MKMapCamera) ?? map.camera
                camera.heading = heading
                applyCamera(camera, on: map, animated: true)
                return
            }

            let target = NavigationPose(point: transition?.to.point ?? pose.point, heading: heading,
                                        distance: transition?.to.distance ?? pose.distance)
            animateNavigationCamera(on: map, from: pose, to: target, duration: 0.35)
        }

        func followLocation(on map: MKMapView, to camera: MKMapCamera) {
            guard !touchingMap, !isAnimatingCamera else { return }
            let point = camera.centerCoordinate
            let target = CLLocation(latitude: point.latitude, longitude: point.longitude)
            guard locationAnchor.map({ target.distance(from: $0) >= 5 }) ?? true else { return }
            locationAnchor = target
            frameLocation(camera, on: map)
            map.setCamera(camera, animated: true)
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            updateNavigationCamera(on: mapView)
            updateNavigationMarker(on: mapView)
        }

        func updateNavigationCamera(on map: MKMapView) {
            guard !isFirstUpdate, following, !touchingMap, !isAnimatingCamera, route != nil, !map.bounds.isEmpty else { return }
            guard let position = map.userLocation.location,
                  (0...45).contains(position.horizontalAccuracy),
                  abs(position.timestamp.timeIntervalSinceNow) < 5,
                  lastNavigationFix.map({ position.timestamp > $0.timestamp }) ?? true else { return }
            let previous = lastNavigationFix
            lastNavigationFix = position
            let course = movementHeading(from: previous, to: position)
            var point = MKMapPoint(position.coordinate)
            var heading = course ?? navigationHeading ?? map.camera.heading

            if let guidance, let progress = guidance.cameraProgress,
               abs(progress.timestamp.timeIntervalSince(position.timestamp)) <= 1.5,
               let pose = guidance.cameraPose(at: progress.distance) {
                let routePoint = MKMapPoint(pose.coordinate)
                if point.distance(to: routePoint) <= 8 {
                    heading = course ?? navigationHeading ?? pose.heading
                    let bearing = heading * .pi / 180
                    let sideways = (routePoint.x - point.x) * cos(bearing) +
                                   (routePoint.y - point.y) * sin(bearing)
                    point.x += sideways * cos(bearing)
                    point.y += sideways * sin(bearing)
                }
            }

            let interval = previous.map { position.timestamp.timeIntervalSince($0.timestamp) } ?? 0
            let duration = max(0.15, min(1, interval))
            let currentDistance = navigationPose?.distance ?? Satellite.navigationDistance
            let desiredDistance = desiredNavigationDistance(at: position, interval: interval)
            let distanceChange = desiredDistance - currentDistance
            let distance = currentDistance + max(-20 * duration, min(45 * duration, distanceChange))
            let target = NavigationPose(point: point, heading: navigationNorthUp ? 0 : heading,
                                        distance: distance)
            navigationHeading = heading
            locationAnchor = CLLocation(latitude: position.coordinate.latitude, longitude: position.coordinate.longitude)
            guard let from = navigationPose, previous != nil else {
                showNavigationPose(target, on: map)
                return
            }
            let angle = abs((target.heading - from.heading + 540).truncatingRemainder(dividingBy: 360) - 180)
            guard from.point.distance(to: point) >= 0.35 || angle >= 1 || abs(distance - from.distance) >= 0.5 else { return }
            if from.point.distance(to: point) > 65 {
                stopNavigationCamera()
                showNavigationPose(target, on: map)
                return
            }

            animateNavigationCamera(on: map, from: from, to: target, duration: duration)
        }

        private func desiredNavigationDistance(at position: CLLocation, interval: TimeInterval) -> CLLocationDistance {
            if position.speed >= 0 {
                let sample = min(80, position.speed * 3.6)
                if sample < 5 {
                    if stoppedSince == nil { stoppedSince = position.timestamp }
                } else {
                    stoppedSince = nil
                }
                let briefStop = stoppedSince.map { position.timestamp.timeIntervalSince($0) < 4 } ?? false
                if let filteredSpeed {
                    if !briefStop {
                        let weight = 1 - exp(-min(2, interval) / 1.5)
                        self.filteredSpeed = filteredSpeed + (sample - filteredSpeed) * weight
                    }
                } else {
                    filteredSpeed = sample
                }
            }

            let speed = filteredSpeed ?? 0
            let distance = Satellite.navigationDistance + 30 * max(0, min(1, (speed - 40) / 20))
                + 70 * max(0, min(1, (speed - 60) / 20))
            guard let guidance, let progress = guidance.cameraProgress,
                  abs(progress.timestamp.timeIntervalSince(position.timestamp)) <= 3 else { return distance }
            return max(distance, Satellite.navigationDistance
                       + (Satellite.maximumNavigationDistance - Satellite.navigationDistance) * guidance.maneuverFraming)
        }

        private func animateNavigationCamera(on map: MKMapView, from: NavigationPose, to target: NavigationPose,
                                             duration: TimeInterval) {
            transition = (from, target, CACurrentMediaTime(), duration)
            navigationMap = map
            if navigationLink == nil {
                let link = CADisplayLink(target: self, selector: #selector(animateNavigationCamera(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
                navigationLink = link
            }
        }

        func observeTouch(in map: MKMapView, touching: Bool, moved: Bool) {
            touchingMap = touching
            cancelAutomaticReturn()

            if touching {
                clearCameraAnimation(on: map)
                stopNavigationCamera()
                if moved && !manuallyExploring {
                    following = false
                    manuallyExploring = true
                    if route != nil { updateNavigationMarker(on: map) }
                    updateVisibility(map)
                }
            } else if manuallyExploring, route != nil {
                automaticReturn = Task { @MainActor [weak self, weak map] in
                    do { try await Task.sleep(nanoseconds: 6_000_000_000) } catch { return }
                    guard let self, self.manuallyExploring, self.route != nil, !self.touchingMap,
                          map?.window?.windowScene?.activationState == .foregroundActive else { return }
                    self.onAutomaticRecenter?()
                }
            }
        }

        func disconnect() {
            stopNavigationCamera()
            cancelAutomaticReturn()
            cameraAnimationDeadline = 0
            onVisibility = nil
            onHeadingChange = nil
            onAutomaticRecenter = nil
            onPick = nil
        }

        func updateVisibility(_ map: MKMapView) {
            let visible: Bool
            if !following, let origin {
                let userCoordinate = map.userLocation.location?.coordinate ?? origin
                let point = map.convert(userCoordinate, toPointTo: map)
                let anchor = userScreenPoint(in: map)
                let offset = hypot(point.x - anchor.x, point.y - anchor.y)
                visible = offset > (visibility ? 10 : 20)
            } else {
                visible = false
            }
            guard visible != visibility else { return }
            visibility = visible
            DispatchQueue.main.async { [weak self] in
                guard let self, self.visibility == visible else { return }
                self.onVisibility?(visible)
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            guard !applyingNavigationPose else { return }
            if route != nil { updateNavigationMarker(on: mapView) }
            reportHeading(mapView.camera.heading)
            updateVisibility(mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            cameraAnimationDeadline = 0
            if !showsPerspective && mapView.isPitchEnabled {
                mapView.isPitchEnabled = false
            }
            if route != nil { updateNavigationMarker(on: mapView) }
            reportHeading(mapView.camera.heading)
            updateVisibility(mapView)
        }

        private func reportHeading(_ heading: CLLocationDirection, throttled: Bool = false) {
            let now = CACurrentMediaTime()
            guard !throttled || now - lastCompassUpdate >= 0.1 else { return }
            let delta = reportedHeading.map {
                abs((heading - $0 + 540).truncatingRemainder(dividingBy: 360) - 180)
            }
            if delta.map({ $0 >= 1 }) ?? true {
                lastCompassUpdate = now
                reportedHeading = heading
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.reportedHeading == heading else { return }
                    self.onHeadingChange?(heading)
                }
            }
        }


        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            guard route == nil, let feature = annotation as? MKMapFeatureAnnotation else { return }
            mapView.deselectAnnotation(feature, animated: false)
            onPick?(feature.coordinate, feature)
        }

        @objc func dropPin(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, route == nil, let map = gesture.view as? MKMapView else { return }
            onPick?(map.convert(gesture.location(in: map), toCoordinateFrom: map), nil)
        }

        func replaceRouteLines(on map: MKMapView, with trip: TripRoute?, fraction: CGFloat) {
            let previous = [completedLine, remainingLine].compactMap { $0 }
            map.removeOverlays(previous)
            completedLine = nil
            remainingLine = nil
            travelledFraction = fraction
            guard let trip else { return }

            let base = trip.polyline
            let ahead = MKPolyline(points: base.points(), count: base.pointCount)
            completedLine = base
            remainingLine = ahead
            map.addOverlay(base, level: .aboveLabels)
            map.insertOverlay(ahead, above: base)
        }

        func updateRouteProgress(on map: MKMapView, fraction: CGFloat) {
            guard travelledFraction != fraction else { return }
            travelledFraction = fraction
            if let remainingLine, let renderer = map.renderer(for: remainingLine) as? MKPolylineRenderer {
                renderer.strokeStart = fraction
                renderer.setNeedsDisplay()
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let polyline = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let line = MKPolylineRenderer(polyline: polyline)
            let isRemaining = polyline === remainingLine
            line.strokeColor = isRemaining ? .systemCyan : UIColor(red: 0.10, green: 0.34, blue: 0.40, alpha: 1)
            if isRemaining { line.strokeStart = travelledFraction }
            line.lineWidth = 6
            line.lineJoin = .round
            return line
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ host: UIView, coordinator: Coordinator) {
        coordinator.disconnect()
        (host.subviews.first as? MKMapView)?.delegate = nil
    }

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        let map = MKMapView()
        map.translatesAutoresizingMaskIntoConstraints = false
        map.insetsLayoutMarginsFromSafeArea = false
        host.addSubview(map)
        host.addSubview(context.coordinator.navigationMarker)
        NSLayoutConstraint.activate([
            map.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            map.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            map.topAnchor.constraint(equalTo: host.topAnchor),
            map.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
        updateMapStyle(map, state: context.coordinator)
        map.showsCompass = false
        map.showsUserLocation = true
        let touchObserver = MapTouchObserver(target: nil, action: nil)
        touchObserver.cancelsTouchesInView = false
        touchObserver.delaysTouchesBegan = false
        touchObserver.delaysTouchesEnded = false
        touchObserver.onChange = { [weak coordinator = context.coordinator, weak map] touching, moved in
            guard let map else { return }
            coordinator?.observeTouch(in: map, touching: touching, moved: moved)
        }
        map.addGestureRecognizer(touchObserver)
        map.delegate = context.coordinator
        context.coordinator.lastNorthReset = northReset
        context.coordinator.lastFocusRequestID = focusRequest.id
        context.coordinator.navigationNorthUp = navigationNorthUp
        map.selectableMapFeatures = [.pointsOfInterest]
        map.addGestureRecognizer(UILongPressGestureRecognizer(target: context.coordinator,
            action: #selector(Coordinator.dropPin(_:))))
        map.camera = requestedCamera()
        return host
    }

    private func updateMapStyle(_ map: MKMapView, state: Coordinator) {
        let trafficChanged = state.showingTraffic != showTrafficLayer
        let perspectiveChanged = state.showsPerspective != showsPerspective
        guard trafficChanged || perspectiveChanged else { return }
        if state.showingTraffic == nil {
            state.showsPerspective = showsPerspective
            map.isPitchEnabled = showsPerspective
            if showTrafficLayer {
                let configuration = MKHybridMapConfiguration(elevationStyle: .realistic)
                configuration.showsTraffic = true
                map.preferredConfiguration = configuration
            } else {
                map.mapType = .hybridFlyover
            }
            state.showingTraffic = showTrafficLayer
            return
        }
        let previousCamera = (map.camera.copy() as? MKMapCamera) ?? map.camera
        state.showsPerspective = showsPerspective
        if trafficChanged {
            if showTrafficLayer {
                let configuration = MKHybridMapConfiguration(elevationStyle: .realistic)
                configuration.showsTraffic = true
                map.preferredConfiguration = configuration
            } else {
                map.mapType = .hybridFlyover
            }
            map.setCamera(previousCamera, animated: false)
        }
        state.showingTraffic = showTrafficLayer
        if perspectiveChanged {
            state.animatePerspectiveChange(on: map, animated: !reduceMotion)
        }
    }

    private func camera(at point: CLLocationCoordinate2D, distance: CLLocationDistance = 750) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: point, fromDistance: distance, pitch: showsPerspective ? Self.navigationPitch : 0, heading: 0)
    }

    private func requestedCamera() -> MKMapCamera {
        if let target = focus.placeCoordinate, place != nil { return camera(at: target) }
        if route != nil {
            let routeHeading: CLLocationDirection?
            if let guidance, let sample = guidance.cameraProgress {
                routeHeading = guidance.cameraPose(at: sample.distance)?.heading
            } else {
                routeHeading = nil
            }
            let heading = navigationNorthUp ? 0 : (location.reliableTravelCourse ?? routeHeading ?? 0)
            return navigationCamera(at: origin, heading: heading)
        }
        return camera(at: origin, distance: 450)
    }

    func updateUIView(_ host: UIView, context: Context) {
        guard let map = host.subviews.first as? MKMapView else { return }
        let state = context.coordinator
        let firstUpdate = state.isFirstUpdate
        let hasNewFocusRequest = !firstUpdate && state.lastFocusRequestID != focusRequest.id
        state.lastFocusRequestID = focusRequest.id
        let perspectiveChanged = !firstUpdate && state.showsPerspective != showsPerspective
        let navigationOrientationChanged = state.navigationNorthUp != navigationNorthUp
        state.navigationNorthUp = navigationNorthUp
        updateMapStyle(map, state: state)
        let bottomInset = attributionInset
        state.navigationControlsInset = attributionInset
        // Changing MapKit's margins can shift the camera even without a camera request.
        let marginsChanged = visiblePOICoordinate == nil && abs(map.layoutMargins.bottom - bottomInset) > 1
        if marginsChanged {
            var margins = map.layoutMargins
            margins.bottom = bottomInset
            map.layoutMargins = margins
            map.layoutIfNeeded()
        }
        state.onVisibility = onRecenterVisibility
        state.onHeadingChange = onHeadingChange
        let shouldResetNorth = state.lastNorthReset.map { $0 != northReset } ?? false
        state.lastNorthReset = northReset
        state.onAutomaticRecenter = onAutomaticRecenter
        state.origin = origin
        state.guidance = guidance
        state.onPick = onPick
        if state.place !== place {
            state.place = place
            if let oldPin = state.pin { map.removeAnnotation(oldPin) }
            state.pin = nil
            if let place {
                let pin = MKPointAnnotation()
                pin.coordinate = visiblePOICoordinate ?? focus.placeCoordinate ?? place.placemark.coordinate
                pin.title = place.name
                state.pin = pin
                map.addAnnotation(pin)
            }
        } else if hasNewFocusRequest, let pin = state.pin, let place {
            let coordinate = visiblePOICoordinate ?? focus.placeCoordinate ?? place.placemark.coordinate
            if pin.coordinate.latitude != coordinate.latitude || pin.coordinate.longitude != coordinate.longitude {
                pin.coordinate = coordinate
            }
        }
        if let pin = state.pin, pin.title != (pinTitle ?? place?.name) {
            pin.title = pinTitle ?? place?.name
        }
        let endingNavigation = state.route != nil && route == nil
        let startingNavigation = state.route == nil && route != nil
        if endingNavigation {
            state.following = false
            state.resetNavigationState()
        } else if startingNavigation {
            state.resetNavigationState()
        }
        if state.route !== route {
            state.route = route
            state.updateNavigationMarker(on: map)
            state.replaceRouteLines(on: map, with: route, fraction: guidance?.travelledFraction ?? 0)
        }
        state.updateRouteProgress(on: map, fraction: guidance?.travelledFraction ?? 0)

        if firstUpdate {
            state.isFirstUpdate = false
            state.anchorCamera(on: map, to: requestedCamera(), frameUser: focus.placeCoordinate == nil)
            if case .location = focus {
                state.following = true
            }
        } else if hasNewFocusRequest {
            state.cancelAutomaticReturn()
            state.stopNavigationCamera()
            state.manuallyExploring = false
            if case .location = focus {
                state.following = true
                state.moveCamera(on: map, to: requestedCamera(), frameUser: true, animated: !reduceMotion)
            } else if case let .place(target) = focus {
                state.following = false
                state.moveCamera(on: map, to: camera(at: target), frameUser: false, animated: !reduceMotion)
            }
        } else if marginsChanged, route == nil, place != nil, !state.manuallyExploring,
                  let target = focus.placeCoordinate {
            if state.isAnimatingCamera {
                state.moveCamera(on: map, to: camera(at: target), frameUser: false, animated: !reduceMotion)
            } else if MKMapPoint(map.camera.centerCoordinate).distance(to: MKMapPoint(target)) > 1 {
                map.setCenter(target, animated: !reduceMotion)
            }
        }

        if shouldResetNorth {
            state.resetNorth(on: map)
        } else if !firstUpdate, navigationOrientationChanged, route != nil {
            state.updateNavigationOrientation(on: map)
        } else if !firstUpdate, !hasNewFocusRequest, !perspectiveChanged, state.following, visiblePOICoordinate == nil {
            if route != nil {
                state.updateNavigationCamera(on: map)
            } else {
                state.followLocation(on: map, to: requestedCamera())
            }
        }
        state.updateVisibility(map)
    }
}

// Observes touches before a drag is recognized without competing with MapKit's gestures.
private final class MapTouchObserver: UIGestureRecognizer {
    var onChange: ((Bool, Bool) -> Void)?
    private var startPoints: [UITouch: CGPoint] = [:]
    private var moved = false

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { startPoints[touch] = touch.location(in: view) }
        onChange?(true, moved)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !moved else { return }
        moved = touches.contains { touch in
            guard let start = startPoints[touch] else { return false }
            let point = touch.location(in: view)
            return hypot(point.x - start.x, point.y - start.y) >= 3
        }
        if moved { onChange?(true, true) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches)
    }

    override func reset() {
        if !startPoints.isEmpty { onChange?(false, moved) }
        startPoints.removeAll()
        moved = false
        super.reset()
    }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches { startPoints.removeValue(forKey: touch) }
        guard startPoints.isEmpty else { return }
        onChange?(false, moved)
        state = .failed
    }
}

private struct Guidance {
    private struct Segment {
        let a: MKMapPoint
        let b: MKMapPoint
        let start: Double
        let length: Double
    }
    private var segments: [Segment] = []
    private var maneuvers: [(position: Double, instruction: String, symbol: String)] = []
    private var framingManeuvers: [Double] = []
    private var length = 0.0
    private var progress = 0.0
    private var lastFix: CLLocation?
    private(set) var arrived = false
    private(set) var offRoute = false
    private var deviationSince: Date?
    private var previousSample: Date?
    private(set) var confirmedDeviation = false

    init(route: TripRoute) {
        for step in route.steps {
            let line = step.polyline
            if line.pointCount > 1 {
                let points = line.points()
                for index in 1..<line.pointCount {
                    let a = points[index - 1], b = points[index]
                    let distance = a.distance(to: b)
                    guard distance > 0 else { continue }
                    segments.append(Segment(a: a, b: b, start: length, length: distance))
                    length += distance
                }
            }

            // The maneuver describes what to do at the end of this approach.
            guard !step.instructions.isEmpty, line.pointCount > 0 else { continue }
            let symbol = Self.maneuverSymbol(for: step.instructions)
            maneuvers.append((length, step.instructions, symbol))
            switch symbol {
            case "arrow.turn.up.right", "arrow.turn.up.left", "arrow.triangle.2.circlepath", "arrow.uturn.down":
                framingManeuvers.append(length)
            default:
                break
            }
        }
    }

    mutating func update(_ fix: CLLocation, restoring: Bool = false) {
        guard !arrived, (0...60).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSinceNow) < 30 else { return }
        let p = MKMapPoint(fix.coordinate)
        let advance = restoring ? Double.infinity : max(90, (lastFix.map { fix.distance(from: $0) } ?? 0) * 2 + fix.horizontalAccuracy)
        var best = Double.infinity
        var matched = progress
        for segment in segments {
            guard segment.start + segment.length >= progress - 25,
                  segment.start <= progress + advance else { continue }
            let dx = segment.b.x - segment.a.x, dy = segment.b.y - segment.a.y
            let t = max(0, min(1, ((p.x - segment.a.x) * dx + (p.y - segment.a.y) * dy) / (dx * dx + dy * dy)))
            let along = segment.start + segment.length * t
            guard along <= progress + advance else { continue }
            let distance = p.distance(to: MKMapPoint(x: segment.a.x + dx*t, y: segment.a.y + dy*t))
            if distance < best {
                best = distance
                matched = along
            }
        }
        offRoute = best > (restoring ? 20 : max(35, fix.horizontalAccuracy * 1.5))
        if offRoute {
            if deviationSince == nil || previousSample.map({ fix.timestamp.timeIntervalSince($0) > 10 }) == true {
                deviationSince = fix.timestamp
            }
            previousSample = fix.timestamp
            confirmedDeviation = deviationSince.map { fix.timestamp.timeIntervalSince($0) >= 5 } ?? false
            return
        }
        deviationSince = nil
        previousSample = nil
        confirmedDeviation = false
        lastFix = fix
        progress = max(progress, matched)
        if let end = segments.last?.b {
            arrived = length - progress <= 15 && p.distance(to: end) <= 20
        }
    }

    var travelledFraction: CGFloat {
        guard length > 0 else { return 0 }
        return arrived ? 1 : CGFloat(min(1, max(0, progress / length)))
    }

    var cameraProgress: (distance: Double, timestamp: Date)? {
        guard !offRoute, let lastFix, !segments.isEmpty else { return nil }
        return (progress, lastFix.timestamp)
    }

    func cameraPose(at distance: Double) -> (coordinate: CLLocationCoordinate2D, heading: CLLocationDirection)? {
        guard !segments.isEmpty else { return nil }
        let distance = min(length, max(0, distance))
        var lower = 0
        var upper = segments.count - 1
        while lower < upper {
            let index = (lower + upper) / 2
            let segment = segments[index]
            if distance < segment.start + segment.length { upper = index }
            else { lower = index + 1 }
        }
        let segment = segments[lower]
        let fraction = min(1, max(0, (distance - segment.start) / segment.length))
        let dx = segment.b.x - segment.a.x
        let dy = segment.b.y - segment.a.y
        let point = MKMapPoint(x: segment.a.x + dx * fraction, y: segment.a.y + dy * fraction)
        let degrees = atan2(dx, -dy) * 180 / .pi
        return (point.coordinate, degrees < 0 ? 360 + degrees : degrees)
    }

    private var next: (position: Double, instruction: String, symbol: String)? {
        // Keep the current instruction through the junction instead of advancing on approach.
        maneuvers.first { $0.position + 3 >= progress }
    }
    var maneuverSymbol: String {
        if arrived { return "flag.checkered" }
        if offRoute { return "location.slash" }
        return next?.symbol ?? "flag.checkered"
    }

    private static func maneuverSymbol(for instruction: String) -> String {
        let text = instruction.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                            locale: Locale(identifier: "pt_BR")).lowercased()
        if text.contains("rotatoria") || text.contains("rotunda") || text.contains("roundabout") {
            return "arrow.triangle.2.circlepath"
        }
        if text.hasPrefix("faca o retorno") || text.hasPrefix("faca um retorno") ||
            text.contains("meia-volta") || text.contains("u-turn") {
            return "arrow.uturn.down"
        }
        let slight = text.contains("leve") || text.contains("ligeira") || text.contains("slight") ||
            text.hasPrefix("mantenha") || text.hasPrefix("keep")
        if text.contains("a direita") || text.contains("pela direita") || text.contains("turn right") ||
            text.contains("keep right") || text.contains("slight right") {
            return slight ? "arrow.up.right" : "arrow.turn.up.right"
        }
        if text.contains("a esquerda") || text.contains("pela esquerda") || text.contains("turn left") ||
            text.contains("keep left") || text.contains("slight left") {
            return slight ? "arrow.up.left" : "arrow.turn.up.left"
        }
        if text.contains("em frente") || text.contains("straight") { return "arrow.up" }
        return "signpost.right"
    }

    var maneuverFraming: Double {
        guard !arrived, !offRoute, let maneuver = framingManeuvers.first(where: { $0 >= progress - 20 }),
              maneuver < length - 2 else { return 0 }
        return max(0, min(1, (150 - (maneuver - progress)) / 90))
    }

    var upcomingManeuverPosition: Double { next?.position ?? length }
    var metersToInstruction: Double { max(0, upcomingManeuverPosition - progress) }

    var instruction: String {
        if arrived { return "Você chegou ao destino" }
        if offRoute { return "Fora da rota" }
        if let next { return next.instruction }
        return "Siga até o destino"
    }
    var remaining: Double { arrived ? 0 : max(0, length - progress) }
    var remainingDistanceLabel: String {
        let meters = Self.roundedDistance(remaining)
        return Self.distanceText(remaining > 0 ? max(50, meters) : 0)
    }
    func estimatedTravelTime(for route: TripRoute) -> TimeInterval {
        length > 0 ? route.expectedTravelTime * remaining / length : 0
    }

    private static func roundedDistance(_ distance: Double) -> Int {
        if distance >= 2000 { return Int(distance / 1000) * 1000 }
        let step = distance >= 100 ? 100 : 50
        return Int((distance / Double(step)).rounded()) * step
    }

    private static func distanceText(_ meters: Int) -> String {
        guard meters >= 1000 else { return "\(meters) m" }
        let km = meters / 1000
        let tenths = (meters % 1000) / 100
        return tenths == 0 ? "\(km) km" : "\(km),\(tenths) km"
    }

    var instructionIsNow: Bool { Self.roundedDistance(metersToInstruction) == 0 }

    func maneuverDistance(spoken: Bool) -> String {
        let meters = Self.roundedDistance(metersToInstruction)
        if meters == 0 { return "Agora" }
        if !spoken { return Self.distanceText(meters) }
        if meters < 1000 { return "Em \(meters) metros" }
        if meters == 1000 { return "Em um quilômetro" }
        if meters < 2000 { return "Em um quilômetro e \(meters - 1000) metros" }
        return "Em \(meters / 1000) quilômetros"
    }

    var distanceLabel: String {
        arrived || offRoute ? "" : maneuverDistance(spoken: false)
    }
}

final class Connection: ObservableObject {
    private let monitor = NWPathMonitor()
    @Published private(set) var online: Bool?
    var available: Bool { monitor.currentPath.status == .satisfied }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.online = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "mapapp.connectivity"))
    }
    deinit { monitor.cancel() }
}

struct TripPoint: Codable {
    let latitude: Double
    let longitude: Double
    init(_ point: CLLocationCoordinate2D) {
        latitude = point.latitude
        longitude = point.longitude
    }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension CLLocationCoordinate2D {
    var displayCoordinates: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }
}

extension CLPlacemark {
    var streetAddress: String? {
        let street = [thoroughfare, subThoroughfare].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return street.isEmpty ? nil : street
    }

    var historyAddress: String? {
        let street = streetAddress
        let cityAndState = [locality, administrativeArea].compactMap { $0 }.joined(separator: " – ")
        let parts = [street, subLocality, cityAndState, postalCode].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return (parts + [country].compactMap { $0 }).joined(separator: ", ")
    }
}

struct Destination: Codable, Identifiable {
    struct Details: Codable {
        var address: String?
        var categoryName: String?
        var categoryIcon: String?
        var pointOfInterestCategory: String?
        var street: String?
        var neighborhood: String?
        var city: String?
        var state: String?
        var postalCode: String?
        var country: String?
        var phoneNumber: String?
        var websiteURL: String?

        init(address: String? = nil, categoryName: String? = nil, categoryIcon: String? = nil,
             pointOfInterestCategory: String? = nil) {
            self.address = address
            self.categoryName = categoryName
            self.categoryIcon = categoryIcon
            self.pointOfInterestCategory = pointOfInterestCategory
        }

        init(item: MKMapItem) {
            let category = item.displayCategory
            self.init(categoryName: category.name, categoryIcon: category.icon,
                      pointOfInterestCategory: item.pointOfInterestCategory?.rawValue)
            phoneNumber = item.phoneNumber
            websiteURL = item.url?.absoluteString
            captureAddress(from: item.placemark)
        }

        mutating func captureAddress(from placemark: CLPlacemark) {
            address = placemark.historyAddress ?? address
            street = placemark.streetAddress ?? street
            neighborhood = placemark.subLocality ?? neighborhood
            city = placemark.locality ?? city
            state = placemark.administrativeArea ?? state
            postalCode = placemark.postalCode ?? postalCode
            country = placemark.country ?? country
        }

        mutating func fillMissing(from saved: Self) {
            address = address ?? saved.address
            categoryName = categoryName ?? saved.categoryName
            categoryIcon = categoryIcon ?? saved.categoryIcon
            pointOfInterestCategory = pointOfInterestCategory ?? saved.pointOfInterestCategory
            street = street ?? saved.street
            neighborhood = neighborhood ?? saved.neighborhood
            city = city ?? saved.city
            state = state ?? saved.state
            postalCode = postalCode ?? saved.postalCode
            country = country ?? saved.country
            phoneNumber = phoneNumber ?? saved.phoneNumber
            websiteURL = websiteURL ?? saved.websiteURL
        }

        var legacyCity: String? {
            guard let address else { return nil }
            // Older records joined the city and state when both were available.
            for part in address.components(separatedBy: ", ").reversed() {
                let pair = part.components(separatedBy: " – ")
                if pair.count == 2, pair.allSatisfy({ !$0.isEmpty }) { return pair[0] }
            }
            return nil
        }
    }

    var details: Details?
    var lastVisited: Date?
    let point: TripPoint
    let name: String
    var id: String { String(format: "%.5f,%.5f", point.latitude, point.longitude) }
    init(_ item: MKMapItem, name: String, details: Details? = nil) {
        point = TripPoint(item.placemark.coordinate)
        self.name = name
        self.details = details
    }
    private var isStreetAddress: Bool {
        details?.categoryIcon == "signpost.right" ||
            details?.categoryName == "Endereço" ||
            (details?.categoryIcon == "mappin.circle" && details?.categoryName == "Pino no mapa")
    }

    var recentTitle: String { isStreetAddress ? (details?.street ?? name) : name }

    var recentSubtitle: String? {
        let category = isStreetAddress ? nil : details?.categoryName.map { SearchCopy.text($0) }
        let city = details?.city ?? details?.legacyCity
        var seen = Set([recentTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)])
        let pieces = [category, details?.neighborhood, city]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                          locale: .current)).inserted }
        return pieces.isEmpty ? nil : pieces.joined(separator: " · ")
    }

    var item: MKMapItem {
        let result = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
        result.name = name
        return result
    }
}

final class TripRoute: Codable {
    struct Step: Codable {
        let instructions: String
        let points: [TripPoint]
        var polyline: MKPolyline { TripRoute.line(points) }
    }
    let steps: [Step]
    let expectedTravelTime: TimeInterval
    let destination: Destination
    let created: Date
    let geometry: [TripPoint]
    var polyline: MKPolyline { Self.line(geometry) }

    init(_ route: MKRoute, destination: Destination) {
        self.destination = destination
        created = Date()
        expectedTravelTime = route.expectedTravelTime
        geometry = Self.points(route.polyline)
        steps = route.steps.map { Step(instructions: $0.instructions, points: Self.points($0.polyline)) }
    }
    private static func points(_ line: MKPolyline) -> [TripPoint] {
        (0..<line.pointCount).map { TripPoint(line.points()[$0].coordinate) }
    }
    fileprivate static func line(_ points: [TripPoint]) -> MKPolyline {
        let coordinates = points.map { $0.coordinate }
        return MKPolyline(coordinates: coordinates, count: coordinates.count)
    }

    // Keep only the last complete itinerary, in the system's purgeable cache.
    private static var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("recent-trip-v1.json")
    }
    private static let maxBytes = 100_000_000
    private static let lifetime: TimeInterval = 7 * 24 * 3600
    private static let refreshInterval: TimeInterval = 24 * 3600

    @discardableResult
    func save() -> Bool {
        do {
            let data = try JSONEncoder().encode(self)
            guard data.count <= Self.maxBytes else { return false }
            try data.write(to: Self.file, options: [.atomic, .completeFileProtection])
            return true
        } catch { return false }
    }
    static func purgeExpired() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber, size.intValue <= maxBytes,
              Date().timeIntervalSince(modified) < lifetime else {
            try? FileManager.default.removeItem(at: file)
            return
        }
    }
    private static func read() -> TripRoute? {
        purgeExpired()
        guard let data = try? Data(contentsOf: file),
              let trip = try? JSONDecoder().decode(TripRoute.self, from: data),
              Date().timeIntervalSince(trip.created) < lifetime,
              let first = trip.geometry.first, let last = trip.geometry.last else { return nil }
        var previous = MKMapPoint(first.coordinate)
        var count = 0
        for step in trip.steps where step.points.count > 1 {
            guard let start = step.points.first, let end = step.points.last,
                  previous.distance(to: MKMapPoint(start.coordinate)) <= 3 else { return nil }
            previous = MKMapPoint(end.coordinate)
            count += 1
        }
        guard count > 0, previous.distance(to: MKMapPoint(last.coordinate)) <= 3 else { return nil }
        return trip
    }

    static func cached(for item: MKMapItem) -> TripRoute? {
        guard let trip = read(), trip.destination.id == Destination(item, name: "").id else { return nil }
        return trip
    }

    @MainActor
    static func refreshIfNeeded() async {
        guard let old = read(), Date().timeIntervalSince(old.created) >= refreshInterval,
              let origin = old.geometry.first else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
        request.destination = old.destination.item
        request.transportType = .automobile
        let directions = MKDirections(request: request)
        guard let response = try? await directions.calculate(),
              let route = response.routes.first, !Task.isCancelled,
              read()?.created == old.created else { return }
        let renewed = TripRoute(route, destination: old.destination)
        guard renewed.geometry.count > 1, renewed.steps.contains(where: { $0.points.count > 1 }) else { return }
        renewed.save()
    }
}

private final class NavigationVoice: ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var maneuver: Double?
    private var nearestStage = -1
    private var arrived = false
    private var announcedDeviation = false

    init() {
        synthesizer.usesApplicationAudioSession = false
    }

    func reset() {
        synthesizer.stopSpeaking(at: .immediate)
        maneuver = nil
        nearestStage = -1
        arrived = false
        announcedDeviation = false
    }

    func begin(_ guide: Guidance, announcement: String) {
        reset()
        update(guide, prefix: announcement)
    }

    func update(_ guide: Guidance, prefix: String = "") {
        if guide.arrived {
            guard !arrived else { return }
            arrived = true
            speak("Você chegou ao destino.")
            return
        }
        if guide.offRoute {
            if guide.confirmedDeviation && !announcedDeviation {
                announcedDeviation = true
                speak("Você saiu da rota.")
            }
            return
        }
        if announcedDeviation || maneuver != guide.upcomingManeuverPosition {
            announcedDeviation = false
            maneuver = guide.upcomingManeuverPosition
            nearestStage = -1
        }
        let distance = guide.metersToInstruction
        let stage = guide.instructionIsNow ? 3 : (distance <= 35 ? 2 : (distance <= 200 ? 1 : 0))
        guard stage > nearestStage else { return }
        nearestStage = stage
        let cue = guide.maneuverDistance(spoken: true) + ", "
        speak([prefix, cue + guide.instruction].filter { !$0.isEmpty }.joined(separator: " "))
    }

    private func speak(_ text: String) {
        guard (UserDefaults.standard.object(forKey: "speechEnabled") as? Bool) ?? true else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let identifier = UserDefaults.standard.string(forKey: "guideVoiceID") ?? ""
        utterance.voice = AVSpeechSynthesisVoice(identifier: identifier) ?? AVSpeechSynthesisVoice(language: "pt-BR")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }
}

private struct NavigationSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speechEnabled") private var enabled = true
    @AppStorage("guideVoiceID") private var voiceID = ""
    @AppStorage("showTrafficLayer") private var showTrafficLayer = false
    private let voices = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == "pt-BR" }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Mostrar trânsito no mapa", isOn: $showTrafficLayer)
                } footer: {
                    Text("Usa o mapa de satélite híbrido para mostrar as condições de trânsito onde houver cobertura. Desative para voltar ao Flyover.")
                }
                Section("Navegação") {
                    Toggle("Guia de voz", isOn: $enabled)
                    Picker("Voz", selection: $voiceID) {
                        Text("Padrão do iPhone").tag("")
                        ForEach(voices, id: \.identifier) { voice in
                            Text(voice.name).tag(voice.identifier)
                        }
                    }.disabled(!enabled)
                }
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Versão \(version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Configurações")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Concluir") { dismiss() }
                }
            }
        }
    }
}

private struct BottomPanelHeight: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    @ViewBuilder func mapGlass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
        #else
        self.background(.regularMaterial, in: shape)
        #endif
    }
}
