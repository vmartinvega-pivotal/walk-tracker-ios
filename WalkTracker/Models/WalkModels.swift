import Foundation
import CoreLocation

struct RouteSummaryDTO: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let notes: String?
    let started_at: String
    let ended_at: String?
    let duration_sec: Int
    let distance_m: Double
    let avg_speed_kmh: Double
    let status: String
    let parent_route_id: Int?
    let created_at: String?
    let points_count: Int?
    let parent_route_name: String?

    var formattedDistance: String {
        if distance_m >= 1000 {
            return String(format: "%.2f km", distance_m / 1000.0)
        }
        return "\(Int(distance_m.rounded())) m"
    }

    var formattedDuration: String {
        let h = duration_sec / 3600
        let m = (duration_sec % 3600) / 60
        let s = duration_sec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    var paceMinPerKm: String {
        guard distance_m >= 50, duration_sec > 0 else { return "—" }
        let secPerKm = Double(duration_sec) / (distance_m / 1000.0)
        let mins = Int(secPerKm) / 60
        let secs = Int(secPerKm) % 60
        return String(format: "%d:%02d /km", mins, secs)
    }

    var formattedStartDate: String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: started_at) ?? ISO8601DateFormatter().date(from: started_at) {
            let df = DateFormatter()
            df.locale = Locale(identifier: "es_ES")
            df.dateStyle = .medium
            df.timeStyle = .short
            return df.string(from: d)
        }
        return String(started_at.prefix(16)).replacingOccurrences(of: "T", with: " ")
    }
}

struct RoutePointDTO: Codable, Identifiable, Hashable {
    var id: String { client_uuid ?? "\(seq)-\(lat)-\(lon)" }
    let client_uuid: String?
    let route_id: Int?
    let seq: Int
    let lat: Double
    let lon: Double
    let altitude_m: Double?
    let accuracy_m: Double?
    let speed_ms: Double?
    let label: String?
    let recorded_at: String?
    let segment_id: Int?
    let break_before: Bool?

    init(point: PointItemPayload, routeID: Int) {
        client_uuid = point.client_uuid
        route_id = routeID
        seq = point.seq
        lat = point.lat
        lon = point.lon
        altitude_m = point.altitude_m
        accuracy_m = point.accuracy_m
        speed_ms = point.speed_ms
        label = point.label
        recorded_at = point.recorded_at
        segment_id = point.segment_id
        break_before = nil
    }

    func startsNewSegment(after previous: RoutePointDTO) -> Bool {
        break_before == true || segment_id != previous.segment_id || seq > previous.seq + 1
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct RouteDetailDTO: Codable {
    let route: RouteSummaryDTO
    let points: [RoutePointDTO]
    let parent_points: [RoutePointDTO]?
}

struct StatsSummaryDTO: Codable {
    let total_routes: Int
    let completed_routes: Int
    let total_distance_m: Double
    let total_duration_sec: Int
    let avg_speed_kmh: Double
    let longest_distance_m: Double
    let longest_route_name: String?
    let longest_duration_sec: Int
    let recent_routes: [RouteSummaryDTO]?
}

struct PointItemPayload: Codable {
    let client_uuid: String
    let seq: Int
    let lat: Double
    let lon: Double
    let altitude_m: Double?
    let accuracy_m: Double?
    let speed_ms: Double?
    let label: String?
    let recorded_at: String
    let segment_id: Int?
}

struct PointsBatchPayload: Codable {
    let points: [PointItemPayload]
    let duration_sec: Int?
    let distance_m: Double?
}

struct OfflineBatchOperation: Codable, Identifiable {
    let id: String
    let routeId: Int
    let operationType: String?
    let payload: PointsBatchPayload?
    let finishName: String?
    let finishDurationSec: Int?
    let finishDistanceM: Double?
    let createdAt: Date
}

extension Array where Element == RoutePointDTO {
    func orderedCanonical() -> [RoutePointDTO] {
        var seen = Set<String>()
        let unique = self.filter { pt in
            if let uuid = pt.client_uuid, !uuid.isEmpty {
                if seen.contains(uuid) { return false }
                seen.insert(uuid)
            }
            return true
        }
        return unique.sorted { a, b in
            if a.seq != b.seq { return a.seq < b.seq }
            let aDate = TrackMetrics.parseTimestamp(a.recorded_at)
            let bDate = TrackMetrics.parseTimestamp(b.recorded_at)
            return (aDate ?? .distantPast) < (bDate ?? .distantPast)
        }
    }
}

enum TrackMetrics {
    static func parseTimestamp(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let radians = Double.pi / 180
        let latDelta = (b.latitude - a.latitude) * radians
        let lonDelta = (b.longitude - a.longitude) * radians
        let h = pow(sin(latDelta / 2), 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lonDelta / 2), 2)
        return 6_371_000 * 2 * atan2(sqrt(h), sqrt(max(0, 1 - h)))
    }
}

struct TrackGeometry {
    var segments: [[CLLocationCoordinate2D]] = []
    var gaps: [[CLLocationCoordinate2D]] = []

    init(points: [RoutePointDTO]) {
        var previous: RoutePointDTO?
        for point in points {
            if let last = previous {
                if point.startsNewSegment(after: last) {
                    gaps.append([last.coordinate, point.coordinate])
                    segments.append([])
                }
            } else {
                segments.append([])
            }
            segments[segments.count - 1].append(point.coordinate)
            previous = point
        }
        segments.removeAll { $0.count < 2 }
    }
}
