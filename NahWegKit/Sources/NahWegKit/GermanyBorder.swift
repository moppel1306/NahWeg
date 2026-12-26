import Foundation

/// Grobe Prüfung, ob ein Punkt in Deutschland liegt. Der Toleranzstreifen
/// gleicht die vereinfachte Grenzlinie aus, damit Grenzbahnhöfe nicht
/// fälschlich als Ausland gelten.
enum GermanyBorder {
    private static let toleranceKm = 1.5

    static func contains(lat: Double, lon: Double) -> Bool {
        rings.contains { isInside($0, lat, lon) || distanceKm($0, lat, lon) <= toleranceKm }
    }

    private static func isInside(_ ring: [Double], _ lat: Double, _ lon: Double) -> Bool {
        var inside = false
        forEachEdge(ring) { ax, ay, bx, by in
            if (ay > lat) != (by > lat), lon < (bx - ax) * (lat - ay) / (by - ay) + ax {
                inside.toggle()
            }
        }
        return inside
    }

    private static func distanceKm(_ ring: [Double], _ lat: Double, _ lon: Double) -> Double {
        let kmPerLat = 111.2
        let kmPerLon = kmPerLat * cos(lat * .pi / 180)
        var best = Double.infinity
        forEachEdge(ring) { ax, ay, bx, by in
            let x1 = (ax - lon) * kmPerLon, y1 = (ay - lat) * kmPerLat
            let dx = (bx - ax) * kmPerLon, dy = (by - ay) * kmPerLat
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0 ? 0 : max(0, min(1, -(x1 * dx + y1 * dy) / lengthSquared))
            best = min(best, hypot(x1 + t * dx, y1 + t * dy))
        }
        return best
    }

    private static func forEachEdge(_ ring: [Double], _ body: (Double, Double, Double, Double) -> Void) {
        var j = ring.count - 2
        for i in stride(from: 0, to: ring.count, by: 2) {
            body(ring[j], ring[j + 1], ring[i], ring[i + 1])
            j = i
        }
    }
}
