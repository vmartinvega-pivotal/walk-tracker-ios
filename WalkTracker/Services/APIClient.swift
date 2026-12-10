import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case cloudflareAuthRequired
    case httpError(Int, String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL del servidor no válida."
        case .cloudflareAuthRequired:
            return "Cloudflare Access requiere Service Token o código OTP por Gmail."
        case .httpError(let code, let msg):
            return "Error HTTP \(code): \(msg)"
        case .decodingError(let msg):
            return "Error leyendo JSON del servidor: \(msg)"
        }
    }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        self.session = URLSession(configuration: config)
    }

    var baseURLString: String {
        UserDefaults.standard.string(forKey: "walk_server_base_url") ?? "https://tracker.vicentemartinvega.com"
    }

    var cfClientId: String {
        KeychainStore.load(key: "cf_access_client_id") ?? ""
    }

    var cfClientSecret: String {
        KeychainStore.load(key: "cf_access_client_secret") ?? ""
    }

    var cfAuthorizationCookie: String {
        KeychainStore.load(key: "cf_authorization_cookie") ?? ""
    }

    func saveCredentials(baseURL: String, clientId: String, clientSecret: String) {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !trimmed.isEmpty {
            UserDefaults.standard.set(trimmed, forKey: "walk_server_base_url")
        }
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let csec = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        if cid.isEmpty { KeychainStore.delete(key: "cf_access_client_id") } else { KeychainStore.save(cid, key: "cf_access_client_id") }
        if csec.isEmpty { KeychainStore.delete(key: "cf_access_client_secret") } else { KeychainStore.save(csec, key: "cf_access_client_secret") }
    }

    func saveCloudflareCookie(_ cookieValue: String) {
        let clean = cookieValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            KeychainStore.delete(key: "cf_authorization_cookie")
        } else {
            KeychainStore.save(clean, key: "cf_authorization_cookie")
        }
    }

    func buildRequest(path: String, method: String = "GET", body: Data? = nil, acceptHeader: String = "application/json") throws -> URLRequest {
        guard let url = URL(string: "\(baseURLString)\(path)") else {
            throw APIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(acceptHeader, forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }

        if !cfClientId.isEmpty && !cfClientSecret.isEmpty {
            req.setValue(cfClientId, forHTTPHeaderField: "CF-Access-Client-Id")
            req.setValue(cfClientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }

        if !cfAuthorizationCookie.isEmpty {
            req.setValue("CF_Authorization=\(cfAuthorizationCookie)", forHTTPHeaderField: "Cookie")
        }

        return req
    }

    func sendRaw(_ request: URLRequest, allowXML: Bool = false) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.httpError(0, "Sin respuesta HTTP")
        }
        if let host = http.url?.host, host.contains("cloudflareaccess.com") {
            throw APIError.cloudflareAuthRequired
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw APIError.cloudflareAuthRequired
        }
        let ct = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        if ct.contains("text/html") && !allowXML {
            throw APIError.cloudflareAuthRequired
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "Error HTTP"
            throw APIError.httpError(http.statusCode, msg)
        }
        return data
    }

    private func perform<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let data = try await sendRaw(request)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
    }

    func checkHealth() async throws -> (ok: Bool, version: String?) {
        struct HealthResp: Decodable {
            let status: String
            let version: String?
        }
        var req = try buildRequest(path: "/api/health")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let res = try await perform(req, as: HealthResp.self)
        return (res.status == "ok", res.version)
    }

    func fetchRoutes() async throws -> [RouteSummaryDTO] {
        let req = try buildRequest(path: "/api/routes")
        return try await perform(req, as: [RouteSummaryDTO].self)
    }

    func fetchRouteDetail(routeId: Int) async throws -> RouteDetailDTO {
        let req = try buildRequest(path: "/api/routes/\(routeId)")
        return try await perform(req, as: RouteDetailDTO.self)
    }

    func createRoute(name: String?, notes: String = "", parentRouteId: Int? = nil) async throws -> RouteSummaryDTO {
        struct Body: Encodable {
            let name: String?
            let notes: String
            let parent_route_id: Int?
        }
        let data = try JSONEncoder().encode(Body(name: name, notes: notes, parent_route_id: parentRouteId))
        let req = try buildRequest(path: "/api/routes", method: "POST", body: data)
        return try await perform(req, as: RouteSummaryDTO.self)
    }

    func updateRoute(routeId: Int, name: String? = nil, notes: String? = nil, durationSec: Int? = nil, distanceM: Double? = nil, status: String? = nil) async throws -> RouteSummaryDTO {
        struct Body: Encodable {
            let name: String?
            let notes: String?
            let duration_sec: Int?
            let distance_m: Double?
            let status: String?
        }
        let data = try JSONEncoder().encode(Body(name: name, notes: notes, duration_sec: durationSec, distance_m: distanceM, status: status))
        let req = try buildRequest(path: "/api/routes/\(routeId)", method: "PATCH", body: data)
        return try await perform(req, as: RouteSummaryDTO.self)
    }

    func addPointsBatch(routeId: Int, payload: PointsBatchPayload) async throws -> RouteSummaryDTO {
        let data = try JSONEncoder().encode(payload)
        let req = try buildRequest(path: "/api/routes/\(routeId)/points", method: "POST", body: data)
        return try await perform(req, as: RouteSummaryDTO.self)
    }

    func finishRoute(routeId: Int, name: String? = nil, durationSec: Int? = nil) async throws -> RouteSummaryDTO {
        struct Body: Encodable {
            let name: String?
            let duration_sec: Int?
        }
        let data = try JSONEncoder().encode(Body(name: name, duration_sec: durationSec))
        let req = try buildRequest(path: "/api/routes/\(routeId)/finish", method: "POST", body: data)
        return try await perform(req, as: RouteSummaryDTO.self)
    }

    func deleteRoute(routeId: Int) async throws {
        let req = try buildRequest(path: "/api/routes/\(routeId)", method: "DELETE")
        _ = try await sendRaw(req)
    }

    func downloadGPX(routeId: Int) async throws -> Data {
        let req = try buildRequest(path: "/api/routes/\(routeId)/gpx", method: "GET", acceptHeader: "application/gpx+xml")
        return try await sendRaw(req, allowXML: true)
    }

    func fetchStats() async throws -> StatsSummaryDTO {
        let req = try buildRequest(path: "/api/stats/summary")
        return try await perform(req, as: StatsSummaryDTO.self)
    }
}
