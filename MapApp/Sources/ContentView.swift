import SwiftUI
import MapKit

struct ContentView: View {
    @StateObject private var vm = MapViewModel()

    var body: some View {
        ZStack(alignment: .top) {
            mapLayer
            VStack(spacing: 12) {
                searchBar
                if let poi = vm.selectedPOI {
                    selectedPOIPanel(poi)
                }
                Spacer()
            }
            .padding()
        }
        .onAppear { vm.requestLocation() }
        .alert("Erro", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
    }

    // MARK: - Mapa

    private var mapLayer: some View {
        Map(position: $vm.cameraPosition, selection: $vm.selectedPOI) {
            UserAnnotation()

            ForEach(vm.pois, id: \.self) { item in
                Marker(item.name ?? "Local", systemImage: "mappin", coordinate: item.placemark.coordinate)
                    .tint(.red)
                    .tag(item)
            }

            if let route = vm.route {
                MapPolyline(route.polyline)
                    .stroke(.blue, lineWidth: 6)
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .ignoresSafeArea()
        .onChange(of: vm.selectedPOI) { _, _ in
            vm.clearRoute()
        }
    }

    // MARK: - Busca

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Buscar lugares (ex: café, posto, farmácia)", text: $vm.query)
                .submitLabel(.search)
                .onSubmit {
                    Task { await vm.searchPOIs() }
                }

            if vm.isSearching {
                ProgressView()
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Painel do POI selecionado

    private func selectedPOIPanel(_ poi: MKMapItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(poi.name ?? "Sem nome")
                .font(.headline)

            if let address = poi.placemark.title {
                Text(address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Picker("Transporte", selection: $vm.transportType) {
                Text("Carro").tag(MKDirectionsTransportType.automobile)
                Text("A pé").tag(MKDirectionsTransportType.walking)
            }
            .pickerStyle(.segmented)

            if let route = vm.route {
                Text("\(Int(route.expectedTravelTime / 60)) min · \(String(format: "%.1f", route.distance / 1000)) km")
                    .font(.subheadline.bold())
            }

            HStack {
                Button {
                    Task { await vm.calculateRoute(to: poi) }
                } label: {
                    Label("Traçar rota", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button("Limpar") {
                    vm.clearRoute()
                    vm.selectedPOI = nil
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    ContentView()
}
