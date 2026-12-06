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
            return (a.recorded_at ?? "") < (b.recorded_at ?? "")
        }
    }
}
