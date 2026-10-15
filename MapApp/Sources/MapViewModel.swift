import Foundation
import MapKit
import CoreLocation
import SwiftUI

@MainActor
final class MapViewModel: NSObject, ObservableObject {

    // MARK: - Estado publicado para a UI

    @Published var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @Published var query = ""
    @Published var pois: [MKMapItem] = []
    @Published var selectedPOI: MKMapItem?
    @Published var route: MKRoute?
    @Published var transportType: MKDirectionsTransportType = .automobile
    @Published var isSearching = false
    @Published var errorMessage: String?
    @Published private(set) var userLocation: CLLocation?

    // MARK: - Localização

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestLocation() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locationManager.requestLocation()
        default:
            errorMessage = "Permissão de localização negada. Ative-a nos Ajustes."
        }
    }

    // MARK: - Busca de POIs

    func searchPOIs() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        isSearching = true
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let userLocation {
            request.region = MKCoordinateRegion(
                center: userLocation.coordinate,
                latitudinalMeters: 10_000,
                longitudinalMeters: 10_000
            )
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            pois = response.mapItems
            selectedPOI = nil
            clearRoute()
            errorMessage = pois.isEmpty ? "Nenhum resultado encontrado." : nil
            fitCamera(to: pois.map { $0.placemark.coordinate })
        } catch {
            pois = []
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Rota

    func calculateRoute(to destination: MKMapItem) async {
        clearRoute()

        let request = MKDirections.Request()
        request.source = MKMapItem.forCurrentLocation()
        request.destination = destination
        request.transportType = transportType
        request.requestsAlternateRoutes = false

        isSearching = true
        defer { isSearching = false }

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let first = response.routes.first else {
                errorMessage = "Não foi possível encontrar uma rota."
                return
            }
            route = first
            cameraPosition = .rect(first.polygon.boundingMapRect.insetBy(dx: -2_000, dy: -2_000))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearRoute() {
        route = nil
    }

    // MARK: - Helpers

    private func fitCamera(to coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else { return }

        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        let center = CLLocationCoordinate2D(
            latitude: (lats.min()! + lats.max()!) / 2,
            longitude: (lons.min()! + lons.max()!) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((lats.max()! - lats.min()!) * 1.4, 0.01),
            longitudeDelta: max((lons.max()! - lons.min()!) * 1.4, 0.01)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }
}

// MARK: - CLLocationManagerDelegate

extension MapViewModel: CLLocationManagerDelegate {

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedWhenInUse ||
               manager.authorizationStatus == .authorizedAlways {
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.userLocation = location
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = error.localizedDescription
        }
    }
}
