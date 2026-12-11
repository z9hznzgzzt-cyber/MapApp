import UIKit
import MapKit

final class PreviewRoutes {
    private var trips: [TripRoute] = []
    private var lines: [MKPolyline] = []
    private var badges: [UIButton] = []
    private var selected: TripRoute?
    private var inset: CGFloat = 0
    private let distanceFormatter = MKDistanceFormatter()
    var choose: ((TripRoute) -> Void)?

    func clear(_ map: MKMapView) {
        map.removeOverlays(lines)
        badges.forEach { $0.removeFromSuperview() }
        badges = []
        trips = []
        lines = []
        selected = nil
    }

    func update(_ routes: [TripRoute], selection: TripRoute, map: MKMapView, bottom: CGFloat) -> MKMapRect {
        if trips.map(ObjectIdentifier.init) != routes.map(ObjectIdentifier.init) {
            clear(map)
            trips = routes
            lines = routes.map { $0.polyline }
            for trip in routes {
                let button = UIButton(type: .system)
                var style = UIButton.Configuration.filled()
                style.cornerStyle = .capsule
                style.baseBackgroundColor = .secondarySystemBackground
                style.title = "\(max(1, Int((trip.expectedTravelTime / 60).rounded()))) min · \(distanceFormatter.string(fromDistance: trip.previewDistance))"
                button.configuration = style
                button.addAction(UIAction { [weak self] _ in self?.choose?(trip) }, for: .touchUpInside)
                map.addSubview(button)
                badges.append(button)
            }
        }
        if selected !== selection {
            selected = selection
            map.removeOverlays(lines)
            let indices = routes.indices.filter { routes[$0] !== selection } + routes.indices.filter { routes[$0] === selection }
            for i in indices {
                map.addOverlay(lines[i], level: .aboveRoads)
                badges[i].configuration?.baseForegroundColor = routes[i] === selection ? .systemBlue : .label
            }
        }
        inset = bottom
        layout(map)
        return lines.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
    }

    func renderer(_ line: MKPolyline) -> MKOverlayRenderer? {
        guard let i = lines.firstIndex(where: { $0 === line }) else { return nil }
        let renderer = MKPolylineRenderer(polyline: line)
        let active = trips[i] === selected
        renderer.strokeColor = active ? .systemBlue : UIColor(red: 0.47, green: 0.8, blue: 1, alpha: 1)
        renderer.lineWidth = active ? 7 : 4
        renderer.lineJoin = .round
        renderer.lineCap = .round
        return renderer
    }

    func layout(_ map: MKMapView) {
        guard !lines.isEmpty else { return }
        let area = map.bounds.inset(by: UIEdgeInsets(top: map.safeAreaInsets.top + 62, left: 8, bottom: inset + 8, right: 8))
        guard area.width > 0, area.height > 0 else { return }
        var occupied: [CGRect] = []
        let height = min(36, area.height / CGFloat(lines.count))
        for i in lines.indices {
            let line = lines[i]
            guard line.pointCount > 0 else { continue }
            let fractions = [0.5, 0.32, 0.68]
            let fraction = fractions[i % fractions.count]
            let anchor = map.convert(line.points()[Int(Double(line.pointCount - 1) * fraction)].coordinate, toPointTo: map)
            let width = min(area.width, badges[i].sizeThatFits(area.size).width + 2)
            let x = min(max(area.minX, anchor.x - width / 2), area.maxX - width)
            let slots = max(lines.count, Int(area.height / height))
            let candidates = (0..<slots).map { slot in
                CGRect(x: x, y: area.minY + CGFloat(slot) * area.height / CGFloat(slots), width: width, height: height)
            }
            if let frame = candidates.filter({ f in occupied.allSatisfy { $0.intersection(f).height <= 0 || $0.intersection(f).width <= 0 } }).min(by: { abs($0.midY-anchor.y) < abs($1.midY-anchor.y) }) {
                badges[i].frame = frame
                occupied.append(frame)
            }
        }
    }

    @objc func tap(_ gesture: UITapGestureRecognizer) {
        guard let map = gesture.view as? MKMapView else { return }
        let p = gesture.location(in: map)
        var best: (Int, CGFloat)?
        for (i, line) in lines.enumerated() where line.pointCount > 1 {
            var a = map.convert(line.points()[0].coordinate, toPointTo: map)
            for j in 1..<line.pointCount {
                let b = map.convert(line.points()[j].coordinate, toPointTo: map)
                let dx = b.x-a.x, dy = b.y-a.y
                let t = max(0, min(1, ((p.x-a.x)*dx + (p.y-a.y)*dy) / max(0.0001, dx*dx+dy*dy)))
                let d = hypot(p.x-a.x-t*dx, p.y-a.y-t*dy)
                if d < 20 && d < (best?.1 ?? .infinity) { best = (i,d) }
                a = b
            }
        }
        if let best { choose?(trips[best.0]) }
    }
}
