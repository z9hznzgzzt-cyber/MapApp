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
    @FocusState private var editing: Bool

    var body: some View {
        Satellite(origin: fix.coordinate, place: place, route: route)
            .ignoresSafeArea(edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Buscar um lugar", text: $query)
                        .textFieldStyle(.roundedBorder).focused($editing)
                        .submitLabel(.search).onSubmit { editing = false }
                        .onChange(of: query) { _ in lookup() }
                    if busy { ProgressView() }
                    if !message.isEmpty { Text(message).font(.footnote) }
                    if let place {
                        Text(place.name ?? "Local selecionado").font(.headline)
                        Text(place.placemark.title ?? "").font(.subheadline)
                        if let route {
                            Text(String(format: "%.1f km · %d min de carro", locale: Locale.current,
                                        route.distance / 1000, max(1, Int(ceil(route.expectedTravelTime / 60)))))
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

    private func lookup() {
        generation += 1
        let ticket = generation
        search?.cancel()
        directions?.cancel()
        place = nil
        route = nil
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
                    message = error == nil || (error as NSError?)?.code == MKError.placemarkNotFound.rawValue
                        ? "Nenhum lugar encontrado." : "Falha na busca. Verifique a conexão e tente novamente."
                }
            }
        }
    }

    private func navigate(to item: MKMapItem) {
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
            guard ticket == generation else { return }
            busy = false
            route = response?.routes.first
            if route == nil { message = "Não foi possível traçar uma rota de carro até esse lugar." }
        }
    }
}

struct Satellite: UIViewRepresentable {
    let origin: CLLocationCoordinate2D
    let place: MKMapItem?
    let route: MKRoute?

    final class Coordinator {
        let renderer = Renderer()
        var place: MKMapItem?
        var route: MKRoute?
    }

    final class Renderer: NSObject, MKMapViewDelegate {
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
        map.delegate = context.coordinator.renderer
        map.camera = camera(at: origin)
        return map
    }

    private func camera(at point: CLLocationCoordinate2D) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: point, fromDistance: 750, pitch: 55, heading: 0)
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let state = context.coordinator
        if state.place !== place {
            state.place = place
            map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })
            if let place {
                let pin = MKPointAnnotation()
                pin.coordinate = place.placemark.coordinate
                pin.title = place.name
                map.addAnnotation(pin)
            }
            map.setCamera(camera(at: place?.placemark.coordinate ?? origin), animated: true)
        }
        if state.route !== route {
            state.route = route
            map.removeOverlays(map.overlays)
            if let route {
                map.addOverlay(route.polyline, level: .aboveLabels)
                map.setVisibleMapRect(route.polyline.boundingMapRect,
                    edgePadding: UIEdgeInsets(top: 80, left: 40, bottom: 50, right: 40), animated: true)
            }
        }
    }
}