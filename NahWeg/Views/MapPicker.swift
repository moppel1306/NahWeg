import MapKit
import NahWegKit
import SwiftUI

/// Auswahl auf der Karte: Die Nadel steht fest, die Karte wird darunter verschoben.
struct MapPicker: View {
    private struct Point: Equatable {
        let lat: Double
        let lon: Double
    }

    let title: String
    let onSelect: (Location) -> Void

    @Environment(JourneySearch.self) private var search
    @State private var camera: MapCameraPosition
    @State private var mapSize = CGSize.zero
    /// Punkt unter der Nadel; `nil`, solange die Karte zu weit herausgezoomt ist.
    @State private var point: Point?
    @State private var nearby: NearbyPlaces?
    @State private var lookupFailed = false
    @State private var isLocating = false
    @State private var positionError: String?

    init(title: String, start: Endpoint?, onSelect: @escaping (Location) -> Void) {
        self.title = title
        self.onSelect = onSelect
        let region = if case .place(let location) = start {
            Self.closeUp(lat: location.lat, lon: location.lon)
        } else {
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 51.2, longitude: 10.4),
                span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9))
        }
        _camera = State(initialValue: .region(region))
    }

    var body: some View {
        VStack(spacing: 0) {
            map
            choices
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: point) { await lookUp() }
        .alert(
            "Standort nicht verfügbar",
            isPresented: Binding(get: { positionError != nil }, set: { if !$0 { positionError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(positionError ?? "")
        }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                UserAnnotation()
            }
            .mapStyle(.standard(pointsOfInterest: .including([.publicTransport])))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
            .onMapCameraChange(frequency: .onEnd) { context in
                // Über die Bildschirmmitte umgerechnet, damit es exakt der Punkt unter der Nadel ist.
                let middle = CGPoint(x: mapSize.width / 2, y: mapSize.height / 2)
                let center = proxy.convert(middle, from: .local) ?? context.region.center
                let isClose = context.region.span.latitudeDelta < 0.1
                point = isClose ? Point(lat: center.latitude, lon: center.longitude) : nil
            }
        }
        .overlay { pin }
        .overlay(alignment: .bottomTrailing) { positionButton }
    }

    private var pin: some View {
        ZStack {
            Circle()
                .fill(.red)
                .frame(width: 6, height: 6)
            Image(systemName: "mappin")
                .font(.system(size: 40))
                .foregroundStyle(.red)
                .frame(height: 44, alignment: .bottom)
                .offset(y: -22)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var positionButton: some View {
        Button {
            Task { await showCurrentPosition() }
        } label: {
            Group {
                if isLocating {
                    ProgressView()
                } else {
                    Image(systemName: "location.fill")
                }
            }
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
        }
        .disabled(isLocating)
        .accessibilityLabel("Zu meinem Standort")
        .padding()
    }

    private var choices: some View {
        List {
            if let point {
                let place = nearby?.point ?? .mapPoint(lat: point.lat, lon: point.lon)
                Section {
                    choice(place, systemImage: "mappin.and.ellipse", detail: "Punkt unter der Nadel")
                    ForEach(nearby?.stops ?? []) { stop in
                        choice(stop.location, systemImage: "tram.fill", detail: "\(stop.meters) m entfernt")
                    }
                } footer: {
                    if lookupFailed {
                        Text("Adresse und Haltestellen konnten nicht geladen werden. Den Punkt kannst du trotzdem verwenden.")
                    }
                }
            } else {
                Text("Zoome näher heran und schiebe die Karte, bis die Nadel auf dem gewünschten Punkt steht.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 280)
    }

    private func choice(_ location: Location, systemImage: String, detail: String) -> some View {
        Button {
            onSelect(location)
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(location.title)
                        .foregroundStyle(Color.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }

    /// Wird bei jeder neuen Kartenposition neu gestartet; die Pause spart
    /// Anfragen, solange noch geschoben wird.
    private func lookUp() async {
        nearby = nil
        lookupFailed = false
        guard let point else { return }
        do {
            try await Task.sleep(for: .milliseconds(400))
            let places = try await search.client.nearbyPlaces(lat: point.lat, lon: point.lon)
            try Task.checkCancellation()
            nearby = places
        } catch {
            guard !Task.isCancelled else { return }
            lookupFailed = true
        }
    }

    private func showCurrentPosition() async {
        isLocating = true
        defer { isLocating = false }
        do {
            let position = try await CurrentPosition.locate()
            withAnimation { camera = .region(Self.closeUp(lat: position.lat, lon: position.lon)) }
        } catch {
            positionError = error.localizedDescription
        }
    }

    private static func closeUp(lat: Double, lon: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            latitudinalMeters: 800, longitudinalMeters: 800)
    }
}
