import Foundation
import CoreLocation
import Combine
import UIKit

@MainActor
final class WalkTrackerManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WalkTrackerManager()

    // MARK: - Published State
    @Published var isOnline: Bool = false
    @Published var authRequired: Bool = false
    @Published var statusMessage: String?

    @Published var routes: [RouteSummaryDTO] = []
    @Published var stats: StatsSummaryDTO?

    // Active recording state
    @Published var activeRoute: RouteSummaryDTO?
    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var elapsedSeconds: Int = 0
    @Published var liveDistanceM: Double = 0.0
    @Published var recordedPoints: [RoutePointDTO] = []

    // Guide / Repeat route state
    @Published var selectedGuideRouteId: Int? = nil
    @Published var guideRouteSummary: RouteSummaryDTO?
    @Published var guidePoints: [RoutePointDTO] = []
    @Published var remainingDistanceM: Double? = nil
    @Published var offTrackDistanceM: Double? = nil

    // GPS Telemetry
    @Published var currentLocation: CLLocation?
    @Published var currentAccuracyM: Int?
    @Published var currentSpeedKmh: Double = 0.0

    // Offline Queue
    @Published var pendingBatches: [OfflineBatchOperation] = []

    private let locationManager = CLLocationManager()
    private var timer: Timer?
    private var flushTimer: Timer?
    private var lastAcceptedLocation: CLLocation?
    private var unsentPointsBuffer: [PointItemPayload] = []
    private var nextSeq: Int = 1

    private let offlineQueueFileURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("walk_tracker_offline_queue.json")
    }()

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 3.0
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        loadOfflineQueue()
    }

    // MARK: - Bootstrap & Sync
    func bootstrap() async {
        requestLocationPermissionIfNeeded()
        locationManager.startUpdatingLocation()
        await checkConnectionAndRefresh()
    }

    func requestLocationPermissionIfNeeded() {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            locationManager.requestAlwaysAuthorization()
        }
    }

    func checkConnectionAndRefresh() async {
        do {
            let ok = try await APIClient.shared.checkHealth()
            self.isOnline = ok
            self.authRequired = false
            await flushOfflineQueue()
            await refreshAllData()
        } catch APIError.cloudflareAuthRequired {
            self.isOnline = false
            self.authRequired = true
        } catch {
            self.isOnline = false
        }
    }

    func refreshAllData() async {
        await refreshRoutes()
        await refreshStats()
        if let active = activeRoute {
            await resumeExistingRecordingIfNeeded(routeId: active.id)
        } else if let openRecording = routes.first(where: { $0.status == "recording" }) {
            await resumeExistingRecordingIfNeeded(routeId: openRecording.id)
        }
    }

    func refreshRoutes() async {
        do {
            let list = try await APIClient.shared.fetchRoutes()
            self.routes = list
            self.isOnline = true
            self.authRequired = false
        } catch APIError.cloudflareAuthRequired {
            self.authRequired = true
            self.isOnline = false
        } catch {
            self.isOnline = false
        }
    }

    func refreshStats() async {
        do {
            self.stats = try await APIClient.shared.fetchStats()
        } catch {}
    }

    // MARK: - Guide Route Selection
    func selectGuideRoute(routeId: Int?) async {
        selectedGuideRouteId = routeId
        guard let rid = routeId else {
            guideRouteSummary = nil
            guidePoints = []
            remainingDistanceM = nil
            offTrackDistanceM = nil
            return
        }
        do {
            let detail = try await APIClient.shared.fetchRouteDetail(routeId: rid)
            self.guideRouteSummary = detail.route
            self.guidePoints = detail.points
            updateGuideMetrics()
        } catch {
            self.statusMessage = "No se pudo cargar la ruta guía."
        }
    }

    // MARK: - Recording Lifecycle
    func startNewWalk(customName: String?, notes: String = "", guideRouteId: Int? = nil) async -> Bool {
        requestLocationPermissionIfNeeded()
        if let gid = guideRouteId, guidePoints.isEmpty || selectedGuideRouteId != gid {
            await selectGuideRoute(routeId: gid)
        }

        let trimmedName = customName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameToSend = (trimmedName?.isEmpty == false) ? trimmedName : nil

        do {
            let created = try await APIClient.shared.createRoute(
                name: nameToSend,
                notes: notes,
                parentRouteId: guideRouteId
            )
            setupRecordingSession(with: created, existingPoints: [])
            await refreshRoutes()
            return true
        } catch APIError.cloudflareAuthRequired {
            self.authRequired = true
            self.statusMessage = "Autenticación Cloudflare requerida para crear ruta."
            return false
        } catch {
            self.statusMessage = "Error iniciando ruta: \(error.localizedDescription)"
            return false
        }
    }

    func resumeExistingRecordingIfNeeded(routeId: Int) async {
        do {
            let detail = try await APIClient.shared.fetchRouteDetail(routeId: routeId)
            guard detail.route.status == "recording" else { return }
            setupRecordingSession(with: detail.route, existingPoints: detail.points)
            if let pid = detail.route.parent_route_id, let parentPts = detail.parent_points, !parentPts.isEmpty {
                self.selectedGuideRouteId = pid
                self.guidePoints = parentPts
            }
        } catch {}
    }

    private func setupRecordingSession(with route: RouteSummaryDTO, existingPoints: [RoutePointDTO]) {
        self.activeRoute = route
        self.isRecording = true
        self.isPaused = false
        self.elapsedSeconds = route.duration_sec
        self.liveDistanceM = route.distance_m
        self.recordedPoints = existingPoints
        self.nextSeq = (existingPoints.map(\.seq).max() ?? 0) + 1
        self.unsentPointsBuffer = []

        if let last = existingPoints.last {
            self.lastAcceptedLocation = CLLocation(latitude: last.lat, longitude: last.lon)
        } else {
            self.lastAcceptedLocation = nil
        }

        enableBackgroundLocation(true)
        UIApplication.shared.isIdleTimerDisabled = true
        startTimers()

        if let loc = currentLocation, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 35 {
            recordLocationPoint(loc, label: existingPoints.isEmpty ? "Inicio" : nil, forceAccept: true)
        }
        updateGuideMetrics()
    }

    func togglePause() {
        guard isRecording else { return }
        isPaused.toggle()
        if isPaused {
            Task { await flushUnsentPoints() }
            statusMessage = "Caminata en pausa"
        } else {
            lastAcceptedLocation = nil
            statusMessage = "Caminata reanudada"
        }
    }

    func addWaypoint(label: String) {
        guard isRecording, let loc = currentLocation else {
            statusMessage = "Esperando señal GPS para marcar hito"
            return
        }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = cleanLabel.isEmpty ? "Hito #\(recordedPoints.count + 1)" : cleanLabel
        recordLocationPoint(loc, label: finalLabel, forceAccept: true)
        statusMessage = "Hito guardado: \(finalLabel)"
        Task { await flushUnsentPoints() }
    }

    func finishActiveWalk(finalName: String? = nil) async -> RouteSummaryDTO? {
        guard let route = activeRoute else { return nil }
        await flushUnsentPoints()
        await flushOfflineQueue()

        let cleanName = finalName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameToSend = (cleanName?.isEmpty == false) ? cleanName : route.name

        do {
            let finished = try await APIClient.shared.finishRoute(
                routeId: route.id,
                name: nameToSend,
                durationSec: elapsedSeconds
            )
            cleanupRecordingSession()
            await refreshAllData()
            return finished
        } catch {
            self.statusMessage = "Error al finalizar ruta: \(error.localizedDescription)"
            return nil
        }
    }

    func discardActiveWalk() async {
        guard let route = activeRoute else { return }
        let rid = route.id
        cleanupRecordingSession()
        do {
            try await APIClient.shared.deleteRoute(routeId: rid)
            await refreshAllData()
        } catch {}
    }

    private func cleanupRecordingSession() {
        timer?.invalidate()
        timer = nil
        flushTimer?.invalidate()
        flushTimer = nil
        enableBackgroundLocation(false)
        UIApplication.shared.isIdleTimerDisabled = false

        activeRoute = nil
        isRecording = false
        isPaused = false
        elapsedSeconds = 0
        liveDistanceM = 0.0
        recordedPoints = []
        unsentPointsBuffer = []
        lastAcceptedLocation = nil
        nextSeq = 1
    }

    private func enableBackgroundLocation(_ enabled: Bool) {
        locationManager.allowsBackgroundLocationUpdates = enabled
        locationManager.showsBackgroundLocationIndicator = enabled
        if enabled {
            locationManager.startUpdatingLocation()
        }
    }

    private func startTimers() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                self.elapsedSeconds += 1
            }
        }

        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.flushUnsentPoints()
            }
        }
    }

    // MARK: - CLLocationManagerDelegate
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.handleLocationUpdate(latest)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    private func handleLocationUpdate(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0 else { return }
        self.currentLocation = loc
        self.currentAccuracyM = Int(loc.horizontalAccuracy.rounded())
        self.currentSpeedKmh = loc.speed >= 0 ? loc.speed * 3.6 : 0.0

        if !isRecording && selectedGuideRouteId != nil {
            updateGuideMetrics()
        }

        guard isRecording, !isPaused else { return }
        guard loc.horizontalAccuracy <= 35.0 else { return }

        recordLocationPoint(loc, label: nil, forceAccept: false)
    }

    private func recordLocationPoint(_ loc: CLLocation, label: String?, forceAccept: Bool) {
        guard let route = activeRoute else { return }

        var stepDist = 0.0
        if let prev = lastAcceptedLocation {
            stepDist = loc.distance(from: prev)
            if !forceAccept && stepDist < 3.5 {
                return
            }
        }

        let seq = nextSeq
        nextSeq += 1
        let nowIso = ISO8601DateFormatter().string(from: Date())
        let uuid = UUID().uuidString.lowercased()

        let item = PointItemPayload(
            client_uuid: uuid,
            seq: seq,
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitude_m: loc.verticalAccuracy >= 0 ? loc.altitude : nil,
            accuracy_m: loc.horizontalAccuracy,
            speed_ms: loc.speed >= 0 ? loc.speed : nil,
            label: label,
            recorded_at: nowIso
        )

        let dto = RoutePointDTO(
            client_uuid: uuid,
            route_id: route.id,
            seq: seq,
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitude_m: item.altitude_m,
            accuracy_m: item.accuracy_m,
            speed_ms: item.speed_ms,
            label: label,
            recorded_at: nowIso
        )

        if lastAcceptedLocation != nil && stepDist >= 2.0 {
            liveDistanceM += stepDist
        }
        lastAcceptedLocation = loc
        recordedPoints.append(dto)
        unsentPointsBuffer.append(item)
        updateGuideMetrics()

        if unsentPointsBuffer.count >= 5 {
            Task { await flushUnsentPoints() }
        }
    }

    // MARK: - Guide Metrics (Remaining & Deviation)
    private func updateGuideMetrics() {
        guard !guidePoints.isEmpty, let loc = currentLocation else {
            remainingDistanceM = nil
            offTrackDistanceM = nil
            return
        }

        var nearestIdx = 0
        var minDist = Double.greatestFiniteMagnitude
        for (idx, pt) in guidePoints.enumerated() {
            let ptLoc = CLLocation(latitude: pt.lat, longitude: pt.lon)
            let d = loc.distance(from: ptLoc)
            if d < minDist {
                minDist = d
                nearestIdx = idx
            }
        }
        offTrackDistanceM = minDist

        var rem = minDist
        if nearestIdx + 1 < guidePoints.count {
            for i in (nearestIdx + 1)..<guidePoints.count {
                let p1 = CLLocation(latitude: guidePoints[i - 1].lat, longitude: guidePoints[i - 1].lon)
                let p2 = CLLocation(latitude: guidePoints[i].lat, longitude: guidePoints[i].lon)
                rem += p1.distance(from: p2)
            }
        }
        remainingDistanceM = rem
    }

    // MARK: - Batch Sync & Offline Persistence
    func flushUnsentPoints() async {
        guard let route = activeRoute, !unsentPointsBuffer.isEmpty else { return }
        let batchToSend = unsentPointsBuffer
        unsentPointsBuffer = []

        let payload = PointsBatchPayload(
            points: batchToSend,
            duration_sec: elapsedSeconds,
            distance_m: liveDistanceM
        )

        do {
            let updated = try await APIClient.shared.addPointsBatch(routeId: route.id, payload: payload)
            self.activeRoute = updated
            self.isOnline = true
        } catch {
            enqueueOfflineBatch(routeId: route.id, payload: payload)
            self.isOnline = false
        }
    }

    private func enqueueOfflineBatch(routeId: Int, payload: PointsBatchPayload) {
        let op = OfflineBatchOperation(
            id: UUID().uuidString,
            routeId: routeId,
            payload: payload,
            createdAt: Date()
        )
        pendingBatches.append(op)
        saveOfflineQueue()
    }

    func flushOfflineQueue() async {
        guard !pendingBatches.isEmpty else { return }
        var remaining: [OfflineBatchOperation] = []
        for op in pendingBatches {
            do {
                _ = try await APIClient.shared.addPointsBatch(routeId: op.routeId, payload: op.payload)
                self.isOnline = true
            } catch {
                remaining.append(op)
                self.isOnline = false
            }
        }
        pendingBatches = remaining
        saveOfflineQueue()
    }

    private func saveOfflineQueue() {
        if let data = try? JSONEncoder().encode(pendingBatches) {
            try? data.write(to: offlineQueueFileURL, options: .atomic)
        }
    }

    private func loadOfflineQueue() {
        if let data = try? Data(contentsOf: offlineQueueFileURL),
           let decoded = try? JSONDecoder().decode([OfflineBatchOperation].self, from: data) {
            self.pendingBatches = decoded
        }
    }

    // MARK: - Formatting Helpers
    var formattedLiveDistance: String {
        if liveDistanceM >= 1000 {
            return String(format: "%.2f km", liveDistanceM / 1000.0)
        }
        return "\(Int(liveDistanceM.rounded())) m"
    }

    var formattedElapsedTime: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    var livePaceFormatted: String {
        guard liveDistanceM >= 40, elapsedSeconds > 0 else { return "—" }
        let secPerKm = Double(elapsedSeconds) / (liveDistanceM / 1000.0)
        let mins = Int(secPerKm) / 60
        let secs = Int(secPerKm) % 60
        return String(format: "%d:%02d /km", mins, secs)
    }
}
