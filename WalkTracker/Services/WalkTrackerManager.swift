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
    let iosAppVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
        .map { "v\($0)" } ?? "No informada"
    @Published private(set) var isServerVerified = false

    var pwaVersionText: String {
        guard isServerVerified else { return "Sin verificar" }
        guard let version = pwaServerVersion, !version.isEmpty else { return "No informada" }
        return version
    }

    @Published private var pwaServerVersion: String?
    @Published var statusMessage: String?

    @Published var routes: [RouteSummaryDTO] = []
    @Published var stats: StatsSummaryDTO?
    @Published var isLoadingStats: Bool = false
    @Published var statsErrorMessage: String?

    // Active recording state
    @Published var activeRoute: RouteSummaryDTO?
    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var isFinishing: Bool = false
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
    private let maxFixGap: TimeInterval = 30
    private var elapsedActiveTime: TimeInterval = 0
    private var lastFixTime: Date?
    private var earliestFixTime = Date()
    private var segmentID = 0
    private var isFlushingQueue = false
    private var isStarting = false
    private var lastCheckpointSeconds = 0
    private let pointTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()
    private var flushTimer: Timer?
    private var lastAcceptedLocation: CLLocation?
    private var recentStationaryFixes: [CLLocation] = []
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
        locationManager.distanceFilter = kCLDistanceFilterNone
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

    func refreshServerStatus() async {
        isServerVerified = false
        pwaServerVersion = nil
        do {
            let health = try await APIClient.shared.checkHealth()
            isServerVerified = health.ok
            pwaServerVersion = health.ok ? health.version : nil
            isOnline = health.ok
            authRequired = false
        } catch APIError.cloudflareAuthRequired {
            isOnline = false
            authRequired = true
        } catch {
            isOnline = false
        }
    }

    func checkConnectionAndRefresh() async {
        await refreshServerStatus()
        guard isServerVerified else { return }
        await flushOfflineQueue()
        await refreshAllData()
    }

    func refreshAllData() async {
        await refreshRoutes()
        await refreshStats()
        if isFinishing || isRecording { return }
        if let openRecording = routes.first(where: { route in
            route.status == "recording" && !pendingBatches.contains {
                $0.routeId == route.id && $0.operationType == "finish"
            }
        }) {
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
        isLoadingStats = true
        statsErrorMessage = nil
        defer { isLoadingStats = false }
        do {
            let fetched = try await APIClient.shared.fetchStats()
            self.stats = fetched
            self.isOnline = true
            self.authRequired = false
        } catch APIError.cloudflareAuthRequired {
            self.authRequired = true
            self.isOnline = false
            self.statsErrorMessage = "Autenticación Cloudflare Access requerida."
        } catch {
            self.statsErrorMessage = error.localizedDescription
        }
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
            self.guidePoints = detail.points.orderedCanonical()
            updateGuideMetrics()
        } catch {
            self.statusMessage = "No se pudo cargar la ruta guía."
        }
    }

    // MARK: - Recording Lifecycle
    func startNewWalk(customName: String?, notes: String = "", guideRouteId: Int? = nil) async -> Bool {
        guard !isStarting, !isRecording, !isFinishing else { return false }
        isStarting = true
        defer { isStarting = false }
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
            setupRecordingSession(with: created, existingPoints: [], restoring: false)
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
            guard !isStarting, !isRecording, !isFinishing, detail.route.status == "recording" else { return }
            let pending = pendingBatches.filter { $0.routeId == routeId }
            guard !pending.contains(where: { $0.operationType == "finish" }) else { return }
            let localPoints = pending.flatMap { operation in
                (operation.payload?.points ?? []).map { RoutePointDTO(point: $0, routeID: routeId) }
            }
            let canonical = (detail.points + localPoints).orderedCanonical()
            setupRecordingSession(with: detail.route, existingPoints: canonical, restoring: true)
            if let savedSeconds = pending.compactMap({ $0.payload?.duration_sec }).max() {
                elapsedActiveTime = max(elapsedActiveTime, Double(savedSeconds))
                elapsedSeconds = Int(elapsedActiveTime)
            }
            if !localPoints.isEmpty {
                liveDistanceM = max(detail.route.distance_m, pending.compactMap { $0.payload?.distance_m }.max() ?? 0)
            }
            if let pid = detail.route.parent_route_id, let parentPts = detail.parent_points, !parentPts.isEmpty {
                self.selectedGuideRouteId = pid
                self.guidePoints = parentPts.orderedCanonical()
            }
        } catch {}
    }

    private func pausePreferenceKey(_ routeID: Int) -> String {
        "walk_paused_\(APIClient.shared.baseURLString)_\(routeID)"
    }

    private func setupRecordingSession(with route: RouteSummaryDTO, existingPoints: [RoutePointDTO], restoring: Bool) {
        activeRoute = route
        isRecording = true
        isPaused = restoring && UserDefaults.standard.bool(forKey: pausePreferenceKey(route.id))
        elapsedActiveTime = Double(route.duration_sec)
        elapsedSeconds = route.duration_sec
        lastCheckpointSeconds = route.duration_sec
        liveDistanceM = route.distance_m
        recordedPoints = existingPoints
        nextSeq = (existingPoints.map(\.seq).max() ?? 0) + 1
        unsentPointsBuffer = []
        lastFixTime = nil
        interruptTrack()

        enableBackgroundLocation(!isPaused)
        UIApplication.shared.isIdleTimerDisabled = !isPaused
        startFlushTimer()
        updateGuideMetrics()
    }

    private func interruptTrack(at time: Date = Date()) {
        lastFixTime = nil
        earliestFixTime = time
        elapsedSeconds = Int(elapsedActiveTime)
        startNewSegment()
    }

    private func startNewSegment() {
        segmentID = (recordedPoints.last?.segment_id ?? (recordedPoints.isEmpty ? -1 : 0)) + 1
        lastAcceptedLocation = nil
        recentStationaryFixes = []
    }

    func togglePause() {
        guard let route = activeRoute, isRecording, !isFinishing else { return }
        interruptTrack()
        isPaused.toggle()
        UserDefaults.standard.set(isPaused, forKey: pausePreferenceKey(route.id))
        enableBackgroundLocation(!isPaused)
        UIApplication.shared.isIdleTimerDisabled = !isPaused
        if isPaused {
            stageUnsentPoints(checkpoint: true)
            Task { await flushOfflineQueue() }
        }
        statusMessage = isPaused ? "Caminata en pausa" : "Caminata reanudada"
    }

    @discardableResult
    func addWaypoint(label: String) -> Bool {
        guard let route = activeRoute, !isFinishing, let last = recordedPoints.last else {
            statusMessage = "Esperando señal GPS para marcar hito"
            return false
        }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = cleanLabel.isEmpty ? "Hito #\(recordedPoints.count + 1)" : cleanLabel
        if !isPaused, let loc = currentLocation,
           loc.timestamp == lastFixTime, loc.timestamp >= earliestFixTime,
           abs(loc.timestamp.timeIntervalSinceNow) <= 12, loc.horizontalAccuracy <= 20,
           let previous = lastAcceptedLocation,
           TrackMetrics.distance(previous.coordinate, loc.coordinate)
                <= max(1, loc.timestamp.timeIntervalSince(previous.timestamp)) * 7.5 {
            recordLocationPoint(loc, label: finalLabel, forceAccept: true)
        } else {
            // A waypoint can label the last known track position while paused.
            let item = PointItemPayload(
                client_uuid: UUID().uuidString.lowercased(), seq: nextSeq,
                lat: last.lat, lon: last.lon, altitude_m: last.altitude_m,
                accuracy_m: last.accuracy_m, speed_ms: 0, label: finalLabel,
                recorded_at: last.recorded_at ?? pointTimestampFormatter.string(from: Date()),
                segment_id: last.segment_id
            )
            appendPoint(item, routeID: route.id)
        }
        stageUnsentPoints()
        statusMessage = "Hito guardado: \(finalLabel)"
        Task { await flushOfflineQueue() }
        return true
    }

    func finishActiveWalk(finalName: String? = nil) async -> RouteSummaryDTO? {
        guard let route = activeRoute, !isFinishing else { return nil }
        isFinishing = true
        defer { isFinishing = false }

        let cleanName = finalName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameToSend: String = (cleanName?.isEmpty == false) ? (cleanName ?? route.name) : route.name

        // Asegurar punto final exacto si el usuario se ha desplazado respecto al último punto grabado
        if !isPaused, let loc = currentLocation,
           loc.timestamp == lastFixTime, loc.timestamp >= earliestFixTime,
           loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 20,
           abs(loc.timestamp.timeIntervalSinceNow) <= 12 {
            let needsFinalFix: Bool
            if let last = lastAcceptedLocation {
                let distance = TrackMetrics.distance(last.coordinate, loc.coordinate)
                let interval = loc.timestamp.timeIntervalSince(last.timestamp)
                needsFinalFix = distance >= 4 && interval > 0 && distance / interval <= 7.5
            } else {
                needsFinalFix = true
            }
            if needsFinalFix {
                recordLocationPoint(loc, label: "Fin", forceAccept: true)
            }
        }

        interruptTrack()
        let finalDuration = elapsedSeconds
        let finalDistance = liveDistanceM
        await flushUnsentPoints()

        // Reenviar por UUID cualquier punto local que falte antes de cerrar la ruta.
        let hasPendingForThisRoute = pendingBatches.contains { $0.routeId == route.id }
        if !hasPendingForThisRoute && !recordedPoints.isEmpty {
            if let serverDetail = try? await APIClient.shared.fetchRouteDetail(routeId: route.id) {
                let savedIDs = Set(serverDetail.points.map(\.id))
                let recoveryItems = recordedPoints.filter { !savedIDs.contains($0.id) }.compactMap { pt -> PointItemPayload? in
                    guard let uuid = pt.client_uuid else { return nil }
                    return PointItemPayload(
                        client_uuid: uuid,
                        seq: pt.seq,
                        lat: pt.lat,
                        lon: pt.lon,
                        altitude_m: pt.altitude_m,
                        accuracy_m: pt.accuracy_m,
                        speed_ms: pt.speed_ms,
                        label: pt.label,
                        recorded_at: pt.recorded_at ?? pointTimestampFormatter.string(from: Date()),
                        segment_id: pt.segment_id
                    )
                }
                let recoveryPayload = PointsBatchPayload(
                    points: recoveryItems,
                    duration_sec: finalDuration,
                    distance_m: finalDistance
                )
                if !recoveryItems.isEmpty,
                   (try? await APIClient.shared.addPointsBatch(routeId: route.id, payload: recoveryPayload)) == nil {
                    enqueueOfflineBatch(routeId: route.id, payload: recoveryPayload)
                }
            }
        }

        do {
            guard !pendingBatches.contains(where: { $0.routeId == route.id }) else {
                throw APIError.httpError(0, "Puntos pendientes de sincronización")
            }
            let finished = try await APIClient.shared.finishRoute(
                routeId: route.id,
                name: nameToSend,
                durationSec: finalDuration
            )
            cleanupRecordingSession(clearGuide: true)
            self.statusMessage = "Ruta «\(finished.name)» guardada (\(finished.formattedDistance))"
            await refreshAllData()
            return finished
        } catch {
            // Si falla la red o el endpoint /finish en este instante, intentamos PATCH de respaldo
            // y, si tampoco hay conexión, encolamos el cierre offline y cerramos la sesión local
            // para no dejar la app bloqueada en estado de grabación.
            if !pendingBatches.contains(where: { $0.routeId == route.id }),
               let patched = try? await APIClient.shared.updateRoute(
                routeId: route.id,
                name: nameToSend,
                durationSec: finalDuration,
                status: "completed"
            ) {
                cleanupRecordingSession(clearGuide: true)
                self.statusMessage = "Ruta «\(patched.name)» guardada (\(patched.formattedDistance))"
                await refreshAllData()
                return patched
            }

            enqueueOfflineFinish(
                routeId: route.id,
                name: nameToSend,
                durationSec: finalDuration,
                distanceM: finalDistance
            )
            let localCompleted = RouteSummaryDTO(
                id: route.id,
                name: nameToSend,
                notes: route.notes,
                started_at: route.started_at,
                ended_at: ISO8601DateFormatter().string(from: Date()),
                duration_sec: finalDuration,
                distance_m: finalDistance,
                avg_speed_kmh: finalDuration > 0 ? (finalDistance / 1000.0) / (Double(finalDuration) / 3600.0) : 0.0,
                status: "completed",
                parent_route_id: route.parent_route_id,
                created_at: route.created_at,
                points_count: recordedPoints.count,
                parent_route_name: route.parent_route_name
            )
            cleanupRecordingSession(clearGuide: true)
            self.statusMessage = "Sin conexión: ruta guardada en cola offline y lista para sincronizar."
            return localCompleted
        }
    }

    func discardActiveWalk() async {
        guard let route = activeRoute else { return }
        let rid = route.id
        cleanupRecordingSession(clearGuide: true)
        do {
            try await APIClient.shared.deleteRoute(routeId: rid)
            await refreshAllData()
        } catch {}
    }

    func deleteRouteById(_ routeId: Int) async {
        if activeRoute?.id == routeId {
            cleanupRecordingSession(clearGuide: true)
        }
        do {
            try await APIClient.shared.deleteRoute(routeId: routeId)
            await refreshAllData()
            statusMessage = "Ruta eliminada"
        } catch {
            statusMessage = "No se pudo eliminar la ruta: \(error.localizedDescription)"
        }
    }

    private func cleanupRecordingSession(clearGuide: Bool = false) {
        if let route = activeRoute {
            UserDefaults.standard.removeObject(forKey: pausePreferenceKey(route.id))
        }
        lastFixTime = nil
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
        recentStationaryFixes = []
        nextSeq = 1

        if clearGuide {
            selectedGuideRouteId = nil
            guideRouteSummary = nil
            guidePoints = []
            remainingDistanceM = nil
            offTrackDistanceM = nil
        }
    }

    private func enableBackgroundLocation(_ enabled: Bool) {
        locationManager.allowsBackgroundLocationUpdates = enabled
        locationManager.showsBackgroundLocationIndicator = enabled
        if enabled {
            locationManager.startUpdatingLocation()
        }
    }

    private func startFlushTimer() {
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isFinishing else { return }
                let checkpoint = self.isRecording && !self.isPaused
                    && self.elapsedSeconds > self.lastCheckpointSeconds
                self.stageUnsentPoints(checkpoint: checkpoint)
                await self.flushOfflineQueue()
            }
        }
    }

    // MARK: - CLLocationManagerDelegate
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
                self.handleLocationUpdate(location)
            }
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
        if let currentLocation, loc.timestamp < currentLocation.timestamp { return }
        guard loc.timestamp.timeIntervalSinceNow <= 1 else { return }

        self.currentLocation = loc
        self.currentAccuracyM = Int(loc.horizontalAccuracy.rounded())
        self.currentSpeedKmh = loc.speed >= 0 ? loc.speed * 3.6 : 0.0

        if !isRecording && selectedGuideRouteId != nil {
            updateGuideMetrics()
        }

        guard isRecording, !isPaused, !isFinishing, loc.horizontalAccuracy <= 20,
              loc.timestamp >= earliestFixTime else { return }

        if let lastFixTime {
            let interval = loc.timestamp.timeIntervalSince(lastFixTime)
            guard interval > 0 else { return }
            if interval > maxFixGap {
                startNewSegment()
            } else {
                elapsedActiveTime += interval
            }
        }
        lastFixTime = loc.timestamp
        elapsedSeconds = Int(elapsedActiveTime)
        recordLocationPoint(loc, label: recordedPoints.isEmpty ? "Inicio" : nil, forceAccept: false)
    }

    private func recordLocationPoint(_ loc: CLLocation, label: String?, forceAccept: Bool) {
        guard let route = activeRoute else { return }

        var stepDist = 0.0
        if let prev = lastAcceptedLocation {
            stepDist = TrackMetrics.distance(loc.coordinate, prev.coordinate)
            let interval = loc.timestamp.timeIntervalSince(prev.timestamp)
            let dt = max(1.0, interval)
            let impliedSpeedMs = stepDist / dt

            if !forceAccept {
                // 1. Filtrar saltos irreales (> 7.5 m/s = 27 km/h andando)
                if impliedSpeedMs > 7.5 {
                    return
                }

                // 2. Umbral dinámico según incertidumbre GPS (mínimo 5m o 0.55 * horizontalAccuracy)
                let minMovementThreshold = max(5.0, loc.horizontalAccuracy * 0.55)
                if stepDist < minMovementThreshold {
                    recentStationaryFixes.append(loc)
                    if recentStationaryFixes.count > 4 {
                        recentStationaryFixes.removeFirst()
                    }
                    return
                }

                // 3. Si el sensor reporta velocidad casi nula (< 0.35 m/s) y el desplazamiento es menor de 10m,
                // es deriva GPS estando quieto en el sitio.
                if loc.speed >= 0 && loc.speed < 0.35 && stepDist < 10.0 {
                    return
                }

                // 4. Si ya venimos en marcha (dt <= 8s y velocidad >= 0.6 m/s o paso >= 8m), aceptar directamente;
                // solo exigir 2 lecturas consistentes cuando llevamos parados (> 8s desde el último punto) con paso corto.
                let isResumingFromStop = dt > 8.0 && stepDist < 14.0
                if isResumingFromStop || loc.horizontalAccuracy > 12.0 {
                    recentStationaryFixes.append(loc)
                    let confirmedFixes = recentStationaryFixes.filter {
                        $0.distance(from: prev) >= minMovementThreshold
                    }
                    if confirmedFixes.count < 2 {
                        if recentStationaryFixes.count > 4 {
                            recentStationaryFixes.removeFirst()
                        }
                        return
                    }
                }
            }
        }

        recentStationaryFixes.removeAll()

        let nowIso = pointTimestampFormatter.string(from: loc.timestamp)
        let uuid = UUID().uuidString.lowercased()

        let item = PointItemPayload(
            client_uuid: uuid,
            seq: nextSeq,
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            altitude_m: loc.verticalAccuracy >= 0 ? loc.altitude : nil,
            accuracy_m: loc.horizontalAccuracy,
            speed_ms: loc.speed >= 0 ? loc.speed : nil,
            label: label,
            recorded_at: nowIso,
            segment_id: segmentID
        )
        if lastAcceptedLocation != nil && stepDist >= 2.0 {
            liveDistanceM += stepDist
        }
        lastAcceptedLocation = loc
        appendPoint(item, routeID: route.id)
        updateGuideMetrics()

        if unsentPointsBuffer.count >= 5 && !isFinishing {
            stageUnsentPoints()
            Task { await flushOfflineQueue() }
        }
    }

    private func appendPoint(_ item: PointItemPayload, routeID: Int) {
        nextSeq += 1
        recordedPoints.append(RoutePointDTO(point: item, routeID: routeID))
        unsentPointsBuffer.append(item)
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
                if !guidePoints[i].startsNewSegment(after: guidePoints[i - 1]) {
                    rem += TrackMetrics.distance(p1.coordinate, p2.coordinate)
                }
            }
        }
        remainingDistanceM = rem
    }

    // MARK: - Batch Sync & Offline Persistence
    func flushUnsentPoints() async {
        stageUnsentPoints()
        await flushOfflineQueue()
    }

    private func stageUnsentPoints(checkpoint: Bool = false) {
        guard let route = activeRoute, checkpoint || !unsentPointsBuffer.isEmpty else { return }
        let payload = PointsBatchPayload(
            points: unsentPointsBuffer,
            duration_sec: elapsedSeconds,
            distance_m: liveDistanceM
        )
        enqueueOfflineBatch(routeId: route.id, payload: payload)
        lastCheckpointSeconds = elapsedSeconds
        unsentPointsBuffer.removeAll()
    }

    private func enqueueOfflineBatch(routeId: Int, payload: PointsBatchPayload) {
        let op = OfflineBatchOperation(
            id: UUID().uuidString,
            routeId: routeId,
            operationType: "points",
            payload: payload,
            finishName: nil,
            finishDurationSec: nil,
            finishDistanceM: nil,
            createdAt: Date()
        )
        pendingBatches.append(op)
        saveOfflineQueue()
    }

    private func enqueueOfflineFinish(routeId: Int, name: String, durationSec: Int, distanceM: Double) {
        let op = OfflineBatchOperation(
            id: UUID().uuidString,
            routeId: routeId,
            operationType: "finish",
            payload: nil,
            finishName: name,
            finishDurationSec: durationSec,
            finishDistanceM: distanceM,
            createdAt: Date()
        )
        pendingBatches.append(op)
        saveOfflineQueue()
    }

    func flushOfflineQueue() async {
        guard !isFlushingQueue else { return }
        isFlushingQueue = true
        defer { isFlushingQueue = false }
        var blockedRoutes = Set<Int>()
        var attempted = Set<String>()
        while let op = pendingBatches.first(where: {
            !blockedRoutes.contains($0.routeId) && !attempted.contains($0.id)
        }) {
            attempted.insert(op.id)
            do {
                if (op.operationType ?? "points") == "finish" {
                    _ = try await APIClient.shared.finishRoute(
                        routeId: op.routeId,
                        name: op.finishName,
                        durationSec: op.finishDurationSec
                    )
                } else if let payload = op.payload {
                    _ = try await APIClient.shared.addPointsBatch(routeId: op.routeId, payload: payload)
                }
                isOnline = true
            } catch APIError.httpError(let code, _) where code == 404 {
                // A route deleted elsewhere cannot accept this write.
            } catch {
                blockedRoutes.insert(op.routeId)
                isOnline = false
                continue
            }
            pendingBatches.removeAll { $0.id == op.id }
            saveOfflineQueue()
        }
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
