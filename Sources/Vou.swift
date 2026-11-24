import SwiftUI
import MapKit
import CoreLocation

@main
struct VouApp: App {
    var body: some Scene {
        WindowGroup { Home() }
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
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var place: MKMapItem?
    @State private var route: MKRoute?
    @State private var message = ""
    @State private var busy = false
    @State private var generation = 0
    @State private var search: MKLocalSearch?
    @State private var directions: MKDirections?
    @State private var guidance: Guidance?
    @State private var nextReroute = Date.distantPast
    @FocusState private var editing: Bool

    var body: some View {
        Satellite(origin: fix.coordinate, course: fix.speed > 1 ? fix.course : -1, place: place, route: route,
                  onPick: pickOnMap)
            .ignoresSafeArea(edges: .top)
            .onChange(of: fix.timestamp) { _ in trackPosition() }
            .safeAreaInset(edge: .top) {
                if let guidance {
                    VStack(alignment: .leading, spacing: 4) {
                        if !guidance.distanceLabel.isEmpty {
                            Text(guidance.distanceLabel).font(.subheadline)
                        }
                        Text(busy ? "Recalculando rota…" : guidance.instruction).font(.headline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding().background(.regularMaterial)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    if route == nil {
                        HStack(spacing: 4) {
                            TextField("Buscar um lugar", text: Binding(get: { query }, set: {
                                query = $0
                                lookup()
                            }))
                            .textFieldStyle(.roundedBorder).focused($editing)
                            .submitLabel(.search).onSubmit { editing = false }
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                    lookup()
                                    editing = true
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .frame(width: 44, height: 44)
                                }
                                .accessibilityLabel("Limpar pesquisa")
                            }
                        }
                    }
                    if busy { ProgressView() }
                    if !message.isEmpty { Text(message).font(.footnote) }
                    if let place {
                        Text(place.name ?? "Local selecionado").font(.headline)
                        Text(place.placemark.title ?? String(format: "%.5f, %.5f",
                            place.placemark.coordinate.latitude, place.placemark.coordinate.longitude))
                            .font(.subheadline)
                        if let route, let guidance {
                            Text(guidance.summary(for: route)).font(.subheadline)
                            Button("Encerrar navegação") {
                                cancelRouteRequest()
                                self.route = nil
                                self.guidance = nil
                            }
                        } else {
                            Button("Ir") { navigate(to: place) }
                                .buttonStyle(.borderedProminent).disabled(busy)
                        }
                    } else if !results.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(results.indices, id: \.self) { index in
                                    let item = results[index]
                                    Button {
                                        place = item
                                        results = []
                                        editing = false
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Text(item.name ?? "Local").bold()
                                            Text(item.placemark.title ?? "").font(.caption)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }.frame(maxHeight: 160)
                    }
                }.padding().background(.regularMaterial)
            }
    }

    private func pickOnMap(_ point: CLLocationCoordinate2D, _ feature: MKMapFeatureAnnotation?) {
        guard route == nil else { return }
        generation += 1
        let ticket = generation
        search?.cancel()
        cancelRouteRequest()
        editing = false
        query = ""
        results = []
        let pin = MKMapItem(placemark: MKPlacemark(coordinate: point))
        pin.name = feature?.title ?? "Pino marcado"
        place = pin
        if let feature {
            MKMapItemRequest(mapFeatureAnnotation: feature).getMapItem { item, _ in
                guard ticket == generation, place === pin, directions == nil, route == nil,
                      let item else { return }
                place = item
            }
        }
    }

    private func lookup() {
        generation += 1
        let ticket = generation
        search?.cancel()
        cancelRouteRequest()
        place = nil
        route = nil
        guidance = nil
        results = []
        message = ""
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = !term.isEmpty
        guard busy else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard ticket == generation else { return }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = term
            request.resultTypes = .pointOfInterest
            request.region = MKCoordinateRegion(center: fix.coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
            let job = MKLocalSearch(request: request)
            search = job
            job.start { response, error in
                guard ticket == generation else { return }
                busy = false
                results = response?.mapItems ?? []
                if results.isEmpty {
                    message = error == nil || (error as? MKError)?.code == .placemarkNotFound
                        ? "Nenhum lugar encontrado." : "Falha na busca. Verifique a conexão e tente novamente."
                }
            }
        }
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
        guard guidance?.offRoute == true else {
            if directions != nil || !message.isEmpty { cancelRouteRequest() }
            return
        }
        guard guidance?.confirmedDeviation == true, directions == nil,
              Date() >= nextReroute else { return }
        nextReroute = Date().addingTimeInterval(20)
        navigate(to: destination)
    }

    private func navigate(to item: MKMapItem) {
        let replacingRoute = route != nil
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: fix.coordinate))
        request.destination = item
        request.transportType = .automobile
        let ticket = generation
        let job = MKDirections(request: request)
        directions = job
        busy = true
        message = ""
        job.calculate { response, _ in
            guard ticket == generation, directions === job else { return }
            directions = nil
            busy = false
            guard let replacement = response?.routes.first else {
                message = replacingRoute ? "Falha ao recalcular. Tentaremos novamente." : "Não foi possível traçar uma rota de carro até esse lugar."
                return
            }
            route = replacement
            if let route {
                guidance = Guidance(route: route)
                guidance?.update(fix)
            }
        }
    }
}

struct Satellite: UIViewRepresentable {
    let origin: CLLocationCoordinate2D
    let course: CLLocationDirection
    let place: MKMapItem?
    let route: MKRoute?

    let onPick: (CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onPick: ((CLLocationCoordinate2D, MKMapFeatureAnnotation?) -> Void)?
        var pin: MKPointAnnotation?
        var place: MKMapItem?
        var route: MKRoute?
        var lastCenter: CLLocation?

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            guard route == nil, let feature = annotation as? MKMapFeatureAnnotation else { return }
            mapView.deselectAnnotation(feature, animated: false)
            onPick?(feature.coordinate, feature)
        }

        @objc func dropPin(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, route == nil, let map = gesture.view as? MKMapView else { return }
            onPick?(map.convert(gesture.location(in: map), toCoordinateFrom: map), nil)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let line = MKPolylineRenderer(overlay: overlay)
            line.strokeColor = .systemCyan
            line.lineWidth = 6
            return line
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.mapType = .hybridFlyover
        map.showsUserLocation = true
        map.delegate = context.coordinator
        map.selectableMapFeatures = [.pointsOfInterest]
        map.addGestureRecognizer(UILongPressGestureRecognizer(target: context.coordinator,
            action: #selector(Coordinator.dropPin(_:))))
        map.camera = camera(at: origin)
        return map
    }

    private func camera(at point: CLLocationCoordinate2D) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: point, fromDistance: 750, pitch: 55, heading: 0)
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let state = context.coordinator
        state.onPick = onPick
        if state.place !== place {
            state.place = place
            if let oldPin = state.pin { map.removeAnnotation(oldPin) }
            state.pin = nil
            if let place {
                let pin = MKPointAnnotation()
                pin.coordinate = place.placemark.coordinate
                pin.title = place.name
                state.pin = pin
                map.addAnnotation(pin)
            }
            map.setCamera(camera(at: place?.placemark.coordinate ?? origin), animated: true)
        }
        if state.route !== route {
            state.route = route
            map.removeOverlays(map.overlays)
            if let route {
                map.addOverlay(route.polyline, level: .aboveLabels)
                state.lastCenter = nil
            }
        }
        if route != nil {
            let center = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            if state.lastCenter.map({ center.distance(from: $0) >= 2 }) ?? true {
                state.lastCenter = center
                map.setCamera(MKMapCamera(lookingAtCenter: origin, fromDistance: 370,
                    pitch: 55, heading: course >= 0 ? course : map.camera.heading), animated: true)
            }
        }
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
    private var maneuvers: [(start: Double, instruction: String)] = []
    private var length = 0.0
    private var progress = 0.0
    private var lastFix: CLLocation?
    private var arrived = false
    private(set) var offRoute = false
    private var deviationSince: Date?
    private var previousSample: Date?
    private(set) var confirmedDeviation = false

    init(route: MKRoute) {
        for step in route.steps {
            if !step.instructions.isEmpty {
                maneuvers.append((length, step.instructions))
            }
            let line = step.polyline
            guard line.pointCount > 1 else { continue }
            let points = line.points()
            for index in 1..<line.pointCount {
                let a = points[index - 1], b = points[index]
                let distance = a.distance(to: b)
                guard distance > 0 else { continue }
                segments.append(Segment(a: a, b: b, start: length, length: distance))
                length += distance
            }
        }
    }

    mutating func update(_ fix: CLLocation) {
        guard !arrived, (0...60).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSinceNow) < 30 else { return }
        let p = MKMapPoint(fix.coordinate)
        let advance = max(90, (lastFix.map { fix.distance(from: $0) } ?? 0) * 2 + fix.horizontalAccuracy)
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
        offRoute = best > max(35, fix.horizontalAccuracy * 1.5)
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

    private var next: (start: Double, instruction: String)? {
        maneuvers.first { $0.start > progress + 4 && $0.start < length - 2 }
    }
    var instruction: String {
        if arrived { return "Você chegou ao destino" }
        if offRoute { return "Fora da rota" }
        if let next { return next.instruction }
        return "Siga até o destino"
    }
    func summary(for route: MKRoute) -> String {
        let remaining = arrived ? 0 : max(0, length - progress)
        let minutes = length > 0 ? Int(ceil(route.expectedTravelTime * remaining / length / 60)) : 0
        return String(format: "%.1f km · %d min restantes", locale: Locale.current, remaining / 1000, minutes)
    }

    var distanceLabel: String {
        guard !arrived && !offRoute else { return "" }
        let meters = max(0, (next?.start ?? length) - progress)
        if meters >= 1000 {
            return String(format: "Em %.1f km", locale: Locale.current, meters / 1000)
        }
        return "Em \(Int(meters.rounded())) m"
    }
}
