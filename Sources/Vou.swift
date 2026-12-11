import SwiftUI
import MapKit
import CoreLocation
import Network
import Combine
import AVFoundation
import UserNotifications
import UIKit.UIGestureRecognizerSubclass

@main
struct VouApp: App {
    @UIApplicationDelegateAdaptor(ReminderPresentation.self) private var reminderPresentation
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

final class ReminderPresentation: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .sound])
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
    @State private var maneuverBannerHeight: CGFloat = 0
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
    @State private var showRouteOptions = false
    @StateObject private var planner = TripPlanner()
    @State private var showTripSchedule = false
    @AppStorage("routeAvoidTolls") private var avoidTolls = false
    @AppStorage("routeAvoidHighways") private var avoidHighways = false
    @State private var draftTolls = false
    @State private var draftHighways = false
    @State private var alternatives: [TripRoute] = []
    @State private var preview: TripRoute?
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
                        alternatives: alternatives,
                        choosePreview: { preview = $0 },
                        preview: preview,
                        route: route,
                        guidance: guidance,
                        focusRequest: cameraRequest,
                        visiblePOICoordinate: route == nil ? visiblePOICoordinate : nil,
                        showsPerspective: showsPerspective,
                        pinTitle: pinTitle,
                        showTrafficLayer: preview != nil || showTrafficLayer,
                        northReset: northReset,
                        navigationNorthUp: navigationNorthUp,
                        reduceMotion: reduceMotion,
                        attributionInset: bottomPanelHeight + bounds.safeAreaInsets.bottom + 10,
                        maneuverBannerInset: bounds.safeAreaInsets.top + maneuverBannerHeight + 20,
                        onRecenterVisibility: { showRecenter = $0 },
                        onHeadingChange: { cameraHeading = $0 },
                        onAutomaticRecenter: {
                            if route != nil { focusMap(.location) }
                        },
                        onPick: pickOnMap
                    )
                }
                .ignoresSafeArea()
                .alert("Viagem programada", isPresented: Binding(get: { planner.notice != nil }, set: { if !$0 { planner.notice = nil } })) {
                    Button("OK") { planner.notice = nil }
                } message: { Text(planner.notice ?? "") }
                .sheet(isPresented: $showTripSchedule) {
                    if let preview {
                        TripScheduleSheet(trip: preview) { planned in
                            guard planner.save(planned) else { return }
                            showTripSchedule = false
                            self.preview = nil
                            query = ""
                            lookup()
                            setSearchPanelExpanded(true)
                        }
                    }
                }
                .sheet(isPresented: $showRouteOptions) { routeOptions }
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
                                        Text(distance)
                                            .font(.title3.weight(.semibold))
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                Divider().frame(height: 40)
                                Text(busy ? "Recalculando rota…" : guidance.instruction)
                                    .font(.title3.weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(16).mapGlass(RoundedRectangle(cornerRadius: 26))
                                .background(GeometryReader { geometry in
                                    Color.clear.preference(key: ManeuverBannerHeight.self, value: geometry.size.height)
                                })
                        }
                        compassButton
                    }.padding(.horizontal, 16).padding(.top, 8)
                }
                Group {
                    if let preview {
                        previewPanel(preview)
                    } else if let trip = route, let guide = guidance {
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
                .onPreferenceChange(ManeuverBannerHeight.self) { maneuverBannerHeight = $0 }
                .environment(\.colorScheme, .dark)
                .tint(.white)
                .zIndex(1)

                if preview == nil, route == nil, let place {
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

    private func previewPanel(_ trip: TripRoute) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                previewActionButton(systemImage: "gearshape", accessibilityLabel: "Opções de rota") {
                    draftTolls = avoidTolls
                    draftHighways = avoidHighways
                    showRouteOptions = true
                }
                Spacer()
                previewActionButton(systemImage: "xmark", accessibilityLabel: "Fechar prévia") {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                        cancelRouteRequest()
                        preview = nil
                    }
                    focusMap(.place(visiblePOICoordinate ?? trip.destination.item.placemark.coordinate))
                }
            }
            previewEndpoint("Saída", value: "Localização atual", icon: "location.fill")
            previewEndpoint("Chegada", value: trip.destination.name,
                            icon: trip.destination.details?.categoryIcon ?? "mappin")
            if !message.isEmpty { Text(message).font(.caption) }
            HStack(spacing: 10) {
                Button {
                    preview = nil
                    activate(trip, replacingRoute: false)
                } label: {
                    Text("Iniciar viagem")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.black)
                .modifier(PreviewStartGlass())

                Button {
                    showTripSchedule = true
                } label: {
                    Text("Programar viagem")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .modifier(PreviewStartGlass(color: .blue))
            }
            .disabled(busy)
        }
        .padding()
        .mapGlass(RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 12)
    }

    private func previewActionButton(systemImage: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .mapGlass(Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func previewEndpoint(_ title: LocalizedStringKey, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var routeOptions: some View {
        VStack(spacing: 16) {
            Text("Opções de rota").font(.title2.bold())
            Toggle("Evitar pedágios", isOn: $draftTolls)
            Toggle("Evitar rodovias", isOn: $draftHighways)
            Button("Concluir") {
                showRouteOptions = false
                guard let place, draftTolls != avoidTolls || draftHighways != avoidHighways else { return }
                avoidTolls = draftTolls
                avoidHighways = draftHighways
                navigate(to: place)
            }.buttonStyle(.borderedProminent)
        }.padding(24).presentationDetents([.height(250)])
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
            plannedTrips: planner.trips,
            deletePlanned: planner.remove,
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
        guard route == nil, preview == nil else { return }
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
        if offline {
            alternatives = [cached]
            preview = cached
            message = ""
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
        request.tollPreference = avoidTolls ? .avoid : .any
        request.highwayPreference = avoidHighways ? .avoid : .any
        request.requestsAlternateRoutes = !replacingRoute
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
            let trip = TripRoute(replacement, destination: entry)
            if replacingRoute { activate(trip, replacingRoute: true) }
            else {
                alternatives = [trip] + (response?.routes.dropFirst().prefix(2).map { TripRoute($0, destination: entry) } ?? [])
                preview = trip
            }
        }
    }

    private func activate(_ trip: TripRoute, replacingRoute: Bool) {
        saveRecent(trip.destination)
        let saved = trip.save()
        activeDestination = saved ? trip.destination.id : ""
        if !saved { message = "Rota disponível nesta sessão. Não foi possível salvá-la para retomada." }
        cancelTrafficETA()
        lastETARequest = Date()
        route = trip
        var guide = Guidance(route: trip)
        guide.update(fix)
        guidance = guide
        if !replacingRoute { focusMap(.location) }
        voice.begin(guide, announcement: replacingRoute ? "Rota recalculada." : "Navegação iniciada.")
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

private struct NavigationCameraZoom {
    static let stoppedDistance = 200.0
    static let maximumDistance = 800.0
    static let roundaboutMaximumDistance = 600.0
    static let maximumPreviewDistance = 10_000.0
    private static let maximumSpeedKmh = 110.0

    private var filteredSpeedKmh: Double?
    private var stationary = false

    mutating func update(speedMetersPerSecond: Double, timestamp: Date, interval: TimeInterval) {
        guard speedMetersPerSecond >= 0 else { return }
        let speedKmh = min(Self.maximumSpeedKmh, speedMetersPerSecond * 3.6)
        if stationary {
            if speedKmh < 6 {
                filteredSpeedKmh = 0
                return
            }
            stationary = false
        }

        if let current = filteredSpeedKmh {
            let timeConstant = speedKmh >= current ? 2.0 : 1.2
            let weight = 1 - exp(-min(2, max(0, interval)) / timeConstant)
            let next = current + (speedKmh - current) * weight
            if next < 4 && speedKmh < 5 {
                filteredSpeedKmh = 0
                stationary = true
            } else {
                filteredSpeedKmh = next
            }
        } else if speedKmh < 4 {
            filteredSpeedKmh = 0
            stationary = true
        } else {
            filteredSpeedKmh = speedKmh
        }
    }

    var speedDistance: Double {
        let speedKmh = filteredSpeedKmh ?? 0
        if speedKmh <= 30 {
            return Self.stoppedDistance + speedKmh * (70.0 / 30)
        }
        if speedKmh <= 60 {
            return 270 + (speedKmh - 30) * (130.0 / 30)
        }
        if speedKmh <= 80 {
            return 400 + (speedKmh - 60) * (160.0 / 20)
        }
        return min(Self.maximumDistance, 560 + (speedKmh - 80) * (240.0 / 30))
    }

    private var previewActivationDistance: Double {
        let speedKmh = filteredSpeedKmh ?? 0
        if speedKmh <= 60 { return 500 }
        if speedKmh <= 80 {
            return 500 + (speedKmh - 60) * (1_500.0 / 20)
        }
        return min(5_000, 2_000 + (speedKmh - 80) * (3_000.0 / 30))
    }

    var previewBlendLength: Double {
        min(250, max(80, previewActivationDistance * 0.15))
    }

    func previewWeight(at distance: Double) -> Double {
        min(1, max(0, (previewActivationDistance - distance) / previewBlendLength))
    }

    static func limitedDistance(from current: Double, toward target: Double, duration: TimeInterval) -> Double {
        guard duration > 0 else { return current }
        let safeCurrent = max(stoppedDistance, current)
        if target >= current {
            let maxStep = max(45 * duration, safeCurrent * (exp(0.35 * duration) - 1))
            return min(target, current + maxStep)
        }
        let maxDrop = max(35 * duration, safeCurrent * (1 - exp(-0.40 * duration)))
        return max(target, current - maxDrop)
    }
}

private struct ManeuverCameraPreview {
    let position: Double
    let entryRemaining: Double
    let entryWeight: Double
    let blendLength: Double
    var target: (distance: Double, rotation: Double)

    func weight(remaining: Double) -> Double {
        let entry = min(1, entryWeight + max(0, entryRemaining - remaining) / blendLength)
        let release = min(1, max(0, (remaining - 20) / 40))
        return entry * release
    }
}

private struct ManeuverCameraFraming {
    private let edges: [(vector: SIMD2<Double>, originArea: Double)]

    init?(footprint: [SIMD2<Double>]) {
        let edges = zip(footprint, footprint.dropFirst() + footprint.prefix(1)).map { start, end in
            let vector = end - start
            return (vector: vector, originArea: Self.cross(vector, start))
        }
        // A valid projection surrounds the user anchor. Reject footprints that include the horizon.
        guard edges.count == 4, let first = edges.first?.originArea,
              edges.allSatisfy({ abs($0.originArea) > 0.000_001 && $0.originArea.sign == first.sign }) else { return nil }
        self.edges = edges
    }

    private static func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        a.x * b.y - a.y * b.x
    }

    static func local(_ eastNorth: SIMD2<Double>, heading: Double) -> SIMD2<Double> {
        let radians = heading * .pi / 180
        return SIMD2(eastNorth.x * cos(radians) - eastNorth.y * sin(radians),
                     eastNorth.x * sin(radians) + eastNorth.y * cos(radians))
    }

    private func distanceToFit(_ points: [SIMD2<Double>], heading: Double) -> Double {
        var distance = 0.0
        for point in points {
            let local = Self.local(point, heading: heading)
            for edge in edges {
                distance = max(distance, Self.cross(edge.vector, local) / edge.originArea)
            }
        }
        return distance
    }

    func target(for points: [SIMD2<Double>], heading: Double, appliedHeading: Double,
                baseDistance: Double, weight: Double, allowsRotation: Bool) -> (distance: Double, rotation: Double) {
        let rotationThreshold = max(500.0, baseDistance)
        let straight = distanceToFit(points, heading: heading)
        var distance = straight
        var rotation = 0.0
        if allowsRotation && straight > rotationThreshold {
            let center = points.reduce(SIMD2<Double>.zero, +)
            let direction = Self.local(center, heading: heading)
            let offset = atan2(direction.x, direction.y) * 180 / .pi
            let limit = min(30, max(-30, offset))
            for fraction in [0.5, 1.0] {
                let candidate = limit * fraction
                let required = distanceToFit(points, heading: heading + candidate)
                if required < distance {
                    distance = required
                    rotation = candidate
                    if required <= rotationThreshold { break }
                }
            }
        }
        // Keep the exit in view while the actual camera is still turning toward the target.
        let visibleDistance = max(distance, distanceToFit(points, heading: appliedHeading))
        guard visibleDistance.isFinite else { return (baseDistance, 0) }
        let framedDistance = min(NavigationCameraZoom.maximumPreviewDistance, max(baseDistance, visibleDistance))
        return (baseDistance + (framedDistance - baseDistance) * weight, rotation * weight)
    }

    static func limitedRotation(from current: Double, toward target: Double, duration: TimeInterval) -> Double {
        let limit = 25 * duration
        return current + min(limit, max(-limit, target - current))
    }
}

private enum NavigationMarkerFraming {
    static func targetY(top: CGFloat, bottom: CGFloat, controlsInset: CGFloat) -> CGFloat {
        let height = bottom - top
        let attributionHeight = bottom - controlsInset - 20
        return max(top + height / 2, min(bottom - height * 0.20, attributionHeight))
    }

    static func correctedOffset(_ offset: Double, displacement: Double, cameraDistance: Double) -> Double {
        let step = cameraDistance * 0.16
        let adjustment = min(step, max(-step, displacement))
        return min(cameraDistance * 0.75, max(0, offset + adjustment))
    }
}

private struct PreviewStartGlass: ViewModifier {
    var color: Color = .yellow
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(color).interactive(), in: Capsule())
        } else {
            content.background(color, in: Capsule())
        }
        #else
        content.background(color, in: Capsule())
        #endif
    }
}

private struct Satellite: UIViewRepresentable {
    let location: CLLocation
    private var origin: CLLocationCoordinate2D { location.coordinate }
    let place: MKMapItem?
    let alternatives: [TripRoute]
    let choosePreview: (TripRoute) -> Void
    let preview: TripRoute?
    let route: TripRoute?
    let guidance: Guidance?
    let focusRequest: MapFocusRequest
    private var focus: MapFocusRequest.Target { focusRequest.target }
    let visiblePOICoordinate: CLLocationCoordinate2D?
    let showsPerspective: Bool

    private static let navigationPitch: CGFloat = 55

    private func navigationCamera(at coordinate: CLLocationCoordinate2D, heading: CLLocationDirection) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: coordinate, fromDistance: NavigationCameraZoom.stoppedDistance,
                    pitch: showsPerspective ? Self.navigationPitch : 0, heading: heading)
    }

    let pinTitle: String?
    let showTrafficLayer: Bool
    let northReset: Int
    let navigationNorthUp: Bool
    let reduceMotion: Bool
    let attributionInset: CGFloat
    let maneuverBannerInset: CGFloat
    let onRecenterVisibility: (Bool) -> Void
    let onHeadingChange: (CLLocationDirection) -> Void
    let onAutomaticRecenter: () -> Void
    let onPick: (CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onPick: ((CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void)?
        var pin: MKPointAnnotation?
        var place: MKMapItem?
        weak var previewTap: UITapGestureRecognizer?
        let previewRoutes = PreviewRoutes()
        var preview: TripRoute?
        var previewSize = CGSize.zero
        var previewInset: CGFloat = 0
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
            let pitch: CGFloat
            var roundaboutCenter: MKMapPoint? = nil
            var roundaboutWeight = 0.0
        }

        private struct CachedManeuverFraming {
            let viewport: CGRect
            let top: CGFloat
            let bottom: CGFloat
            let pitch: CGFloat
            let framing: ManeuverCameraFraming
        }

        private var navigationZoom = NavigationCameraZoom()
        private var maneuverPreview: ManeuverCameraPreview?
        private var cachedManeuverFraming: CachedManeuverFraming?
        private var maneuverHeadingOffset = 0.0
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
        var navigationBannerInset: CGFloat = 0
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
            let pitch = pose.pitch
            let needsCameraUpdate = delta >= 0.75 || abs(camera.pitch - pitch) > 0.5 ||
                abs(camera.centerCoordinateDistance - pose.distance) >= 0.5
            camera.centerCoordinate = pose.point.coordinate
            camera.pitch = pitch
            camera.centerCoordinateDistance = pose.distance
            camera.heading = pose.heading
            let isRoundaboutView = pose.roundaboutWeight > 0
            if !isRoundaboutView && (navigationPose?.roundaboutWeight ?? 0) > 0 {
                navigationFramingOffset = nil
            }
            let shouldCalibrate = !isRoundaboutView && needsNavigationFraming(in: map)
            frameLocation(camera, on: map)
            if let center = pose.roundaboutCenter, isRoundaboutView {
                let start = MKMapPoint(camera.centerCoordinate)
                var adjustedCenter = center
                let bounds = map.bounds
                if !bounds.isEmpty && pose.distance > 0 {
                    let topInset = max(0, navigationBannerInset)
                    let bottomInset = max(0, navigationControlsInset)
                    let usableMidY = bounds.minY + (topInset + (bounds.height - bottomInset)) / 2
                    let deltaY = max(-bounds.height * 0.2, min(bounds.height * 0.2, bounds.midY - usableMidY))
                    let metersPerPoint = (0.5359 * pose.distance) / Double(bounds.height)
                    let scale = MKMapPointsPerMeterAtLatitude(center.coordinate.latitude)
                    let world = MKMapRect.world.size.width
                    adjustedCenter = MKMapPoint(
                        x: center.x,
                        y: max(0, min(world, center.y + Double(deltaY) * metersPerPoint * scale))
                    )
                }
                camera.centerCoordinate = MKMapPoint(x: start.x + (adjustedCenter.x - start.x) * pose.roundaboutWeight,
                                                      y: start.y + (adjustedCenter.y - start.y) * pose.roundaboutWeight).coordinate
            }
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
            if isRoundaboutView {
                positionNavigationMarker(at: dot, in: host.bounds)
                return
            }
            let viewport = host.bounds.inset(by: UIEdgeInsets(top: 16, left: 12,
                                                             bottom: navigationControlsInset + 12, right: 12))
            guard !viewport.isEmpty else {
                positionNavigationMarker(at: dot, in: host.bounds)
                return
            }
            let now = CACurrentMediaTime()
            let targetY = userScreenPoint(in: map).y
            let outsideViewport = !viewport.contains(dot)
            if shouldCalibrate || outsideViewport || (abs(targetY - dot.y) > 8 && now - lastFramingSample >= 0.25) {
                lastFramingSample = now
                correctNavigationFraming(around: pose, on: map, passes: shouldCalibrate || outsideViewport ? 3 : 1)
            }
            positionNavigationMarker(at: map.convert(coordinate, toPointTo: host), in: host.bounds)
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
            let pitch = from.pitch + (to.pitch - from.pitch) * CGFloat(fraction)
            let weight = from.roundaboutWeight + (to.roundaboutWeight - from.roundaboutWeight) * fraction
            showNavigationPose(NavigationPose(point: MKMapPoint(x: x, y: y), heading: heading, distance: distance,
                                              pitch: pitch, roundaboutCenter: to.roundaboutCenter ?? from.roundaboutCenter,
                                              roundaboutWeight: weight), on: map)
            if fraction >= 1 {
                reportHeading(map.camera.heading)
                stopNavigationCamera()
            }
        }

        func refreshNavigationFramingIfNeeded(on map: MKMapView) {
            guard route != nil, following, !touchingMap, !isAnimatingCamera, !applyingNavigationPose,
                  !map.bounds.isEmpty, needsNavigationFraming(in: map) else { return }
            if let navigationPose { showNavigationPose(navigationPose, on: map) }
        }

        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard route != nil, following, !touchingMap, !isAnimatingCamera, !applyingNavigationPose, !mapView.bounds.isEmpty else { return }
            guard let pose = navigationPose else {
                updateNavigationCamera(on: mapView)
                return
            }
            guard pose.roundaboutWeight == 0 else { return }

            let markerY = mapView.convert(pose.point.coordinate, toPointTo: mapView).y
            let canCorrect = transition == nil && CACurrentMediaTime() - lastFramingSample >= 0.25
                && abs(userScreenPoint(in: mapView).y - markerY) > 8
            if needsNavigationFraming(in: mapView) || canCorrect {
                showNavigationPose(pose, on: mapView)
            }
        }

        private func userScreenPoint(in map: MKMapView) -> CGPoint {
            let bounds = map.bounds
            let y: CGFloat
            if route == nil {
                y = max(bounds.midY, min(bounds.minY + bounds.height * 0.8, bounds.maxY - map.layoutMargins.bottom - 12))
            } else {
                y = NavigationMarkerFraming.targetY(top: bounds.minY, bottom: bounds.maxY,
                                                    controlsInset: navigationControlsInset)
            }
            return CGPoint(x: bounds.midX, y: y)
        }

        private func needsNavigationFraming(in map: MKMapView) -> Bool {
            navigationFramingOffset == nil || navigationViewport != map.bounds ||
            abs(navigationBottomInset - navigationControlsInset) > 1
        }

        private func projectedFramingOffset(on map: MKMapView, maximum: CLLocationDistance) -> CLLocationDistance? {
            let center = map.camera.centerCoordinate
            let centerOnScreen = map.convert(center, toPointTo: map)
            let targetOnScreen = userScreenPoint(in: map)
            guard map.bounds.contains(centerOnScreen), map.bounds.contains(targetOnScreen) else { return nil }
            guard targetOnScreen.y > centerOnScreen.y else { return 0 }
            let target = map.convert(targetOnScreen, toCoordinateFrom: map)
            guard CLLocationCoordinate2DIsValid(target) else { return nil }
            let projected = MKMapPoint(center).distance(to: MKMapPoint(target))
            return projected <= maximum ? projected : nil
        }

        private func correctNavigationFraming(around pose: NavigationPose, on map: MKMapView, passes: Int) {
            let anchor = userScreenPoint(in: map)
            let coordinate = pose.point.coordinate
            for _ in 0..<passes {
                let projected = map.convert(coordinate, toPointTo: map)
                guard abs(anchor.y - projected.y) > 4 else { return }
                let ground = map.convert(anchor, toCoordinateFrom: map)
                guard CLLocationCoordinate2DIsValid(ground) else { return }

                let camera = map.camera
                let distance = camera.centerCoordinateDistance
                guard distance.isFinite, distance > 0 else { return }
                // Move the camera on its forward axis by the measured ground error at the marker.
                let displacement = ManeuverCameraFraming.local(
                    Self.groundVector(from: MKMapPoint(ground), to: pose.point), heading: camera.heading
                ).y
                guard displacement.isFinite else { return }

                let offset = navigationFramingOffset ?? 0
                let next = NavigationMarkerFraming.correctedOffset(offset, displacement: displacement, cameraDistance: distance)
                guard abs(next - offset) >= 0.4 else { return }
                navigationFramingOffset = next
                navigationFramingDistance = distance
                setFramedCenter(of: camera, at: coordinate, offset: next)
                map.setCenter(camera.centerCoordinate, animated: false)
            }
        }

        private func frameLocation(_ camera: MKMapCamera, on map: MKMapView) {
            guard !map.bounds.isEmpty else { return }

            let flatView = camera.pitch < 0.1
            if flatView && route == nil { return }

            let distance = camera.centerCoordinateDistance
            var offset: CLLocationDistance
            if route == nil {
                let currentCamera = map.camera
                offset = distance * 0.34
                if abs(currentCamera.centerCoordinateDistance - distance) < distance * 0.15,
                   abs(currentCamera.pitch - camera.pitch) < 6,
                   let projected = projectedFramingOffset(on: map, maximum: distance * 0.7),
                   projected >= distance * 0.04 {
                    offset = projected
                }
            } else {
                if needsNavigationFraming(in: map) {
                    navigationViewport = map.bounds
                    navigationBottomInset = navigationControlsInset
                    navigationFramingOffset = nil
                }
                if let previousOffset = navigationFramingOffset,
                   let previousDistance = navigationFramingDistance, previousDistance > 0 {
                    offset = previousOffset * distance / previousDistance
                } else {
                    offset = flatView ? 0 : distance * 0.35
                }
                navigationFramingOffset = offset
                navigationFramingDistance = distance
            }
            setFramedCenter(of: camera, at: camera.centerCoordinate, offset: offset)
        }

        private func setFramedCenter(of camera: MKMapCamera, at target: CLLocationCoordinate2D,
                                     offset: CLLocationDistance) {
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
            navigationZoom = NavigationCameraZoom()
            maneuverPreview = nil
            cachedManeuverFraming = nil
            maneuverHeadingOffset = 0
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
                                                    distance: camera.centerCoordinateDistance,
                                                    pitch: camera.pitch)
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
            maneuverHeadingOffset = 0
            if let navigationPose {
                self.navigationPose = NavigationPose(point: navigationPose.point, heading: 0,
                                                     distance: navigationPose.distance, pitch: navigationPose.pitch,
                                                     roundaboutCenter: navigationPose.roundaboutCenter,
                                                     roundaboutWeight: navigationPose.roundaboutWeight)
            }
            applyCamera(camera, on: map, animated: true)
            reportedHeading = 0
            DispatchQueue.main.async { [weak self] in
                guard let self, self.reportedHeading == 0 else { return }
                self.onHeadingChange?(0)
            }
        }

        func updateNavigationOrientation(on map: MKMapView) {
            if (navigationPose?.roundaboutWeight ?? 0) > 0 { return }
            let heading = navigationNorthUp ? 0 : (navigationHeading ?? map.camera.heading) + maneuverHeadingOffset
            guard following, let pose = navigationPose else {
                let camera = (map.camera.copy() as? MKMapCamera) ?? map.camera
                camera.heading = heading
                applyCamera(camera, on: map, animated: true)
                return
            }

            let target = NavigationPose(point: transition?.to.point ?? pose.point, heading: heading,
                                        distance: transition?.to.distance ?? pose.distance, pitch: pose.pitch)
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
            navigationZoom.update(speedMetersPerSecond: position.speed, timestamp: position.timestamp, interval: interval)
            let baseDistance = navigationZoom.speedDistance
            let driveHeading = navigationNorthUp ? 0 : heading
            let currentDistance = navigationPose?.distance ?? NavigationCameraZoom.stoppedDistance
            let target: NavigationPose
            if showsPerspective, let roundabout = guidance?.cameraRoundabout {
                maneuverPreview = nil
                maneuverHeadingOffset = 0
                let usableHeight = Double(map.bounds.height - navigationBannerInset - navigationControlsInset)
                let shortSide = max(1, min(Double(map.bounds.width) - 48, usableHeight))
                let viewportScale = max(1, Double(map.bounds.height) / shortSide)
                let distance = min(NavigationCameraZoom.roundaboutMaximumDistance, max(300, (roundabout.radius * 3 + 70) * viewportScale))
                target = NavigationPose(point: point, heading: 0, distance: distance, pitch: 0,
                                        roundaboutCenter: roundabout.center, roundaboutWeight: 1)
            } else {
                let preview = maneuverCameraTarget(on: map, from: point, heading: driveHeading, at: position.timestamp,
                                                   baseDistance: baseDistance)
                let desiredDistance = max(baseDistance, preview?.distance ?? baseDistance)
                let distance = navigationPose == nil && preview != nil ? desiredDistance :
                    NavigationCameraZoom.limitedDistance(from: currentDistance, toward: desiredDistance, duration: duration)
                maneuverHeadingOffset = navigationNorthUp ? 0 : ManeuverCameraFraming.limitedRotation(
                    from: maneuverHeadingOffset, toward: preview?.rotation ?? 0, duration: duration)
                let cameraHeading = (driveHeading + maneuverHeadingOffset + 360).truncatingRemainder(dividingBy: 360)
                target = NavigationPose(point: point, heading: cameraHeading, distance: distance,
                                        pitch: showsPerspective ? Satellite.navigationPitch : 0)
            }
            navigationHeading = heading
            locationAnchor = CLLocation(latitude: position.coordinate.latitude, longitude: position.coordinate.longitude)
            guard let from = navigationPose, previous != nil else {
                showNavigationPose(target, on: map)
                return
            }
            let angle = abs((target.heading - from.heading + 540).truncatingRemainder(dividingBy: 360) - 180)
            let weightChange = abs(target.roundaboutWeight - from.roundaboutWeight)
            guard from.point.distance(to: point) >= 0.35 || angle >= 1 || abs(target.distance - from.distance) >= 0.5 ||
                  abs(target.pitch - from.pitch) > 0.5 || weightChange > 0.001 else { return }
            if from.point.distance(to: point) > 65 && weightChange <= 0.001 {
                stopNavigationCamera()
                showNavigationPose(target, on: map)
                return
            }

            let cameraDuration = weightChange > 0.001 ? max(0.15, 0.6 * weightChange) : duration
            animateNavigationCamera(on: map, from: from, to: target, duration: cameraDuration)
        }

        func resetManeuverCameraPreview() {
            maneuverPreview = nil
            cachedManeuverFraming = nil
        }

        private func maneuverCameraTarget(on map: MKMapView, from user: MKMapPoint, heading: Double,
                                          at timestamp: Date, baseDistance: Double) -> (distance: Double, rotation: Double)? {
            guard let guidance, let progress = guidance.cameraProgress, let preview = guidance.cameraManeuver else {
                maneuverPreview = nil
                return nil
            }
            guard abs(progress.timestamp.timeIntervalSince(timestamp)) <= 3 else { return maneuverPreview?.target }

            if maneuverPreview?.position != preview.position {
                maneuverPreview = nil
                let weight = navigationZoom.previewWeight(at: preview.distance)
                guard weight > 0 else { return nil }
                maneuverPreview = ManeuverCameraPreview(position: preview.position, entryRemaining: preview.distance,
                                                        entryWeight: weight,
                                                        blendLength: navigationZoom.previewBlendLength,
                                                        target: (baseDistance, 0))
            }
            guard let active = maneuverPreview else { return nil }

            let anchor = userScreenPoint(in: map)
            let bounds = map.bounds
            let top = max(bounds.minY + bounds.height * (showsPerspective ? 0.28 : 0.15),
                          bounds.minY + navigationBannerInset)
            let bottom = min(bounds.maxY - navigationControlsInset - 12, anchor.y + 10)
            let weight = active.weight(remaining: preview.distance)
            guard top < anchor.y, anchor.y < bottom, bounds.width > 48 else {
                let fallbackDistance = min(NavigationCameraZoom.maximumPreviewDistance, max(baseDistance, preview.distance * 1.45))
                let target = (baseDistance + (fallbackDistance - baseDistance) * weight, 0.0)
                maneuverPreview?.target = target
                return target
            }

            func groundPoint(at pixel: CGPoint) -> MKMapPoint? {
                let coordinate = map.convert(pixel, toCoordinateFrom: map)
                return CLLocationCoordinate2DIsValid(coordinate) ? MKMapPoint(coordinate) : nil
            }

            let camera = map.camera
            let measured: ManeuverCameraFraming?
            if camera.centerCoordinateDistance > 0, let origin = groundPoint(at: anchor) {
                let left = bounds.minX + 24
                let right = bounds.maxX - 24
                let corners = [CGPoint(x: left, y: top), CGPoint(x: right, y: top),
                               CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom)]
                let footprint = corners.compactMap { pixel in
                    groundPoint(at: pixel).map {
                        ManeuverCameraFraming.local(Self.groundVector(from: origin, to: $0), heading: camera.heading)
                            / camera.centerCoordinateDistance
                    }
                }
                measured = ManeuverCameraFraming(footprint: footprint)
            } else {
                measured = nil
            }

            let cacheMatches = cachedManeuverFraming.map { cached in
                abs(cached.viewport.width - bounds.width) <= 2 &&
                abs(cached.viewport.height - bounds.height) <= 2 &&
                abs(cached.top - top) <= 2 &&
                abs(cached.bottom - bottom) <= 2 &&
                abs(cached.pitch - camera.pitch) <= 2
            } ?? false

            if let measured, camera.centerCoordinateDistance <= 2_000 || !cacheMatches {
                cachedManeuverFraming = CachedManeuverFraming(viewport: bounds, top: top, bottom: bottom,
                                                              pitch: camera.pitch, framing: measured)
            }

            let framing = measured ?? (cacheMatches ? cachedManeuverFraming?.framing : nil)
            let target: (distance: Double, rotation: Double)
            if let framing {
                let points = preview.coordinates.map { Self.groundVector(from: user, to: MKMapPoint($0)) }
                target = framing.target(for: points, heading: heading, appliedHeading: camera.heading,
                                        baseDistance: baseDistance, weight: weight, allowsRotation: !navigationNorthUp)
            } else {
                let fallbackDistance = min(NavigationCameraZoom.maximumPreviewDistance, max(baseDistance, preview.distance * 1.45))
                target = (baseDistance + (fallbackDistance - baseDistance) * weight, 0)
            }
            maneuverPreview?.target = target
            return target
        }

        private static func groundVector(from origin: MKMapPoint, to point: MKMapPoint) -> SIMD2<Double> {
            let world = MKMapRect.world.size.width
            let east = (point.x - origin.x + world * 1.5).truncatingRemainder(dividingBy: world) - world / 2
            return SIMD2(east, origin.y - point.y) / MKMapPointsPerMeterAtLatitude(origin.coordinate.latitude)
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
            previewRoutes.layout(mapView)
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
            map.addOverlay(base, level: preview == nil ? .aboveLabels : .aboveRoads)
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
            if let renderer = previewRoutes.renderer(polyline) { return renderer }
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
        let previewTap = UITapGestureRecognizer(target: context.coordinator.previewRoutes, action: #selector(PreviewRoutes.tap(_:)))
        context.coordinator.previewTap = previewTap
        previewTap.isEnabled = false
        previewTap.cancelsTouchesInView = false
        map.addGestureRecognizer(previewTap)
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
        state.previewTap?.isEnabled = preview != nil
        let firstUpdate = state.isFirstUpdate
        let hasNewFocusRequest = !firstUpdate && state.lastFocusRequestID != focusRequest.id
        state.lastFocusRequestID = focusRequest.id
        let perspectiveChanged = !firstUpdate && state.showsPerspective != showsPerspective
        let navigationOrientationChanged = state.navigationNorthUp != navigationNorthUp
        state.navigationNorthUp = navigationNorthUp
        updateMapStyle(map, state: state)
        let bottomInset = attributionInset
        state.navigationControlsInset = attributionInset
        state.navigationBannerInset = maneuverBannerInset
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
        if let preview {
            let changed = state.preview !== preview
            if changed {
                state.preview = preview
                state.following = false
                state.stopNavigationCamera()
                state.cancelAutomaticReturn()
            }
            state.previewRoutes.choose = choosePreview
            let rect = state.previewRoutes.update(alternatives, selection: preview, map: map, bottom: bottomInset)
            if !rect.isNull, changed || state.previewSize != map.bounds.size || state.previewInset != bottomInset {
                state.previewSize = map.bounds.size
                state.previewInset = bottomInset
                map.setVisibleMapRect(rect,
                    edgePadding: UIEdgeInsets(top: 96, left: 40, bottom: bottomInset + 20, right: 40),
                    animated: !reduceMotion)
            }
            return
        }
        if state.preview != nil {
            state.previewRoutes.clear(map)
            state.preview = nil
            state.replaceRouteLines(on: map, with: nil, fraction: 0)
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
            state.resetManeuverCameraPreview()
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
        if marginsChanged { state.refreshNavigationFramingIfNeeded(on: map) }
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

private struct RoundaboutGeometry {
    let center: SIMD2<Double>
    let radius: Double
    let exitOffset: Double

    static func fit(samples: [SIMD2<Double>], spacing: Double, allowArcEndAsExit: Bool = false) -> RoundaboutGeometry? {
        guard samples.count >= 5 else { return nil }
        for i in 0...min(3, samples.count - 5) {
            let origin = samples[i]
            let a = samples[i + 2] - origin
            let b = samples[i + 4] - origin
            let determinant = 2 * (a.x * b.y - a.y * b.x)
            guard abs(determinant) > 4 else { continue }
            let aa = a.x * a.x + a.y * a.y
            let bb = b.x * b.x + b.y * b.y
            let offset = SIMD2((aa * b.y - bb * a.y) / determinant,
                               (bb * a.x - aa * b.x) / determinant)
            let radius = hypot(offset.x, offset.y)
            guard (8...95).contains(radius) else { continue }
            let center = origin + offset
            let tolerance = max(3, radius * 0.08)
            guard abs(hypot(center.x, center.y) - radius) <= tolerance else { continue }
            let firstOutside = samples.indices.dropFirst(i + 5).first {
                let relative = samples[$0] - center
                return abs(hypot(relative.x, relative.y) - radius) > tolerance
            }
            let exitIndex: Int
            if let firstOutside {
                exitIndex = firstOutside
            } else if allowArcEndAsExit && samples.count >= i + 5 {
                exitIndex = samples.count - 1
            } else {
                continue
            }
            return RoundaboutGeometry(center: center, radius: radius, exitOffset: Double(exitIndex) * spacing)
        }
        return nil
    }

    static func isInside(_ progress: Double, entry: Double, exit: Double, leadIn: Double = 25) -> Bool {
        max(0, entry - leadIn) <= progress && progress < exit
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
    private struct Roundabout {
        let entry: Double
        let exit: Double
        let center: MKMapPoint
        let radius: Double
    }
    private var roundabouts: [Roundabout] = []
    private var length = 0.0
    private var progress = 0.0
    private var lastFix: CLLocation?
    private(set) var arrived = false
    private(set) var offRoute = false
    private var deviationSince: Date?
    private var previousSample: Date?
    private(set) var confirmedDeviation = false

    init(route: TripRoute) {
        var roundaboutSpecs: [(entry: Double, explicitExit: Double?)] = []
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
            case "arrow.triangle.2.circlepath":
                let instruction = Self.normalizedInstruction(step.instructions)
                let isExplicitExitPrefix = ["saia ", "deixe ", "exit ", "leave "].contains(where: { instruction.hasPrefix($0) })
                let isFollowingExitStep = instruction.contains("saida") || instruction.contains("exit")
                if let lastIndex = roundaboutSpecs.indices.last,
                   roundaboutSpecs[lastIndex].explicitExit == nil,
                   (5...350).contains(length - roundaboutSpecs[lastIndex].entry),
                   isExplicitExitPrefix || isFollowingExitStep {
                    roundaboutSpecs[lastIndex].explicitExit = length
                } else if !isExplicitExitPrefix {
                    roundaboutSpecs.append((entry: length, explicitExit: nil))
                    framingManeuvers.append(length)
                }
            case "arrow.turn.up.right", "arrow.turn.up.left", "arrow.up.right", "arrow.up.left", "arrow.uturn.down":
                framingManeuvers.append(length)
            case "signpost.right":
                let instruction = Self.normalizedInstruction(step.instructions)
                if instruction.contains("saida") || instruction.contains("exit") ||
                   instruction.contains("alca") || instruction.contains("ramp") {
                    framingManeuvers.append(length)
                }
            default:
                break
            }
        }
        for spec in roundaboutSpecs {
            if let roundabout = makeRoundabout(at: spec.entry, explicitExit: spec.explicitExit) {
                roundabouts.append(roundabout)
            }
        }
    }

    private func makeRoundabout(at entry: Double, explicitExit: Double?) -> Roundabout? {
        guard let coordinate = cameraPose(at: entry)?.coordinate, entry < length - 2 else { return nil }
        let origin = MKMapPoint(coordinate)
        let scale = MKMapPointsPerMeterAtLatitude(coordinate.latitude)
        let next = framingManeuvers.first { $0 > entry + 1 } ?? length
        let sampleLimit = explicitExit.map { min(350, max(0, $0 - entry)) } ?? min(320, next - entry)
        let spacing = 5.0
        let samples = stride(from: 0.0, through: sampleLimit, by: spacing).compactMap { offset -> SIMD2<Double>? in
            guard let coordinate = cameraPose(at: entry + offset)?.coordinate else { return nil }
            let point = MKMapPoint(coordinate)
            return SIMD2(point.x - origin.x, origin.y - point.y) / scale
        }
        if let ring = RoundaboutGeometry.fit(samples: samples, spacing: spacing, allowArcEndAsExit: explicitExit != nil) {
            let center = MKMapPoint(x: origin.x + ring.center.x * scale, y: origin.y - ring.center.y * scale)
            let exit = explicitExit ?? min(next, entry + ring.exitOffset)
            return Roundabout(entry: entry, exit: exit, center: center, radius: ring.radius)
        }
        // The route can omit most of the ring when the exit is close to the entrance.
        let exit = explicitExit ?? min(next, entry + 40)
        guard let midpoint = cameraPose(at: (entry + exit) / 2)?.coordinate else { return nil }
        return Roundabout(entry: entry, exit: exit, center: MKMapPoint(midpoint), radius: 35)
    }

    var cameraRoundabout: (center: MKMapPoint, radius: Double)? {
        guard !arrived, !offRoute, let ring = roundabouts.first(where: {
            RoundaboutGeometry.isInside(progress, entry: $0.entry, exit: $0.exit)
        }) else { return nil }
        return (ring.center, ring.radius)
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

    private static func normalizedInstruction(_ instruction: String) -> String {
        instruction.folding(options: [.caseInsensitive, .diacriticInsensitive],
                            locale: Locale(identifier: "pt_BR")).lowercased()
    }

    private static func maneuverSymbol(for instruction: String) -> String {
        let text = normalizedInstruction(instruction)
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

    var cameraManeuver: (position: Double, distance: Double, coordinates: [CLLocationCoordinate2D])? {
        guard !arrived, !offRoute,
              let index = framingManeuvers.firstIndex(where: { $0 >= progress && $0 < length - 2 }) else { return nil }
        let maneuver = framingManeuvers[index]
        let next = index + 1 < framingManeuvers.count ? framingManeuvers[index + 1] : length
        let remaining = max(0, maneuver - progress)
        let exitFraction = min(1, max(0, (remaining - 60) / 190))
        let exitLookahead = 12 + 43 * exitFraction
        let exit = min(maneuver + exitLookahead, next)
        let positions = [maneuver, (maneuver + exit) / 2, exit]
        let coordinates = positions.compactMap { cameraPose(at: $0)?.coordinate }
        guard !coordinates.isEmpty else { return nil }
        return (maneuver, remaining, coordinates)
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
    let distance: CLLocationDistance?
    var previewDistance: CLLocationDistance {
        distance ?? zip(geometry, geometry.dropFirst()).reduce(0) {
            $0 + MKMapPoint($1.0.coordinate).distance(to: MKMapPoint($1.1.coordinate))
        }
    }
    let expectedTravelTime: TimeInterval
    let destination: Destination
    let created: Date
    let geometry: [TripPoint]
    var polyline: MKPolyline { Self.line(geometry) }

    init(_ route: MKRoute, destination: Destination) {
        self.destination = destination
        created = Date()
        distance = route.distance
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

private struct ManeuverBannerHeight: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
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
