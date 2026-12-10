import SwiftUI
import MapKit
import UIKit

private extension Color {
    static let wtBackground = Color(red: 0.055, green: 0.075, blue: 0.065)
    static let wtCard = Color(red: 0.105, green: 0.135, blue: 0.12)
    static let wtCardElevated = Color(red: 0.16, green: 0.20, blue: 0.18)
    static let wtGreen = Color(red: 0.56, green: 0.77, blue: 0.64)
    static let wtRed = Color(red: 0.88, green: 0.48, blue: 0.46)
    static let wtAction = Color(red: 0.157, green: 0.388, blue: 0.298)
    static let wtNeutral = Color(red: 0.68, green: 0.73, blue: 0.70)
    static let wtDanger = Color(red: 0.65, green: 0.24, blue: 0.24)
    static let wtWarning = Color(red: 0.91, green: 0.72, blue: 0.42)
}


struct ContentView: View {
    @EnvironmentObject var tracker: WalkTrackerManager
    @State private var selectedTab: Int = 0
    @State private var showCloudflareLogin = false

    var body: some View {
        VStack(spacing: 0) {
            topStatusBar

            TabView(selection: $selectedTab) {
                TrackTabView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("En Ruta", systemImage: "figure.walk.motion")
                    }
                    .tag(0)

                RoutesHistoryTabView(selectedTab: $selectedTab)
                    .tabItem {
                        Label("Rutas", systemImage: "map.fill")
                    }
                    .tag(1)

                StatsTabView()
                    .tabItem {
                        Label("Estadísticas", systemImage: "chart.bar.xaxis")
                    }
                    .tag(2)

                SettingsTabView(showCloudflareLogin: $showCloudflareLogin)
                    .tabItem {
                        Label("Ajustes", systemImage: "gearshape.fill")
                    }
                    .tag(3)
            }
            .tint(Color.wtGreen)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showCloudflareLogin) {
            CloudflareLoginSheet {
                Task { await tracker.checkConnectionAndRefresh() }
            }
        }
    }

    private var topStatusBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "figure.walk")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.wtGreen)
                    .frame(width: 28, height: 28)
                    .background(Color.wtGreen.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                Text("WalkTracker")
                    .font(.headline.weight(.semibold))
            }

            Spacer()

            if tracker.isRecording {
                HStack(spacing: 4) {
                    Circle()
                        .fill(tracker.isPaused ? Color.wtWarning : Color.wtRed)
                        .frame(width: 7, height: 7)
                    Text(tracker.isPaused ? "PAUSA" : "REC")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tracker.isPaused ? Color.wtWarning : Color.wtRed)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((tracker.isPaused ? Color.wtWarning : Color.wtRed).opacity(0.14))
                .clipShape(Capsule())
            }

            if !tracker.pendingBatches.isEmpty {
                Button {
                    Task { await tracker.flushOfflineQueue() }
                } label: {
                    Label("\(tracker.pendingBatches.count)", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.wtWarning.opacity(0.2))
                        .foregroundStyle(Color.wtWarning)
                        .clipShape(Capsule())
                }
            }

            if tracker.authRequired {
                Button {
                    showCloudflareLogin = true
                } label: {
                    Label("Login CF", systemImage: "lock.shield.fill")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.wtCardElevated)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            } else {
                Button {
                    Task { await tracker.checkConnectionAndRefresh() }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(tracker.isOnline ? Color.wtGreen : Color.wtRed)
                            .frame(width: 7, height: 7)
                        Text(tracker.isOnline ? "Online" : "Offline")
                            .font(.caption2.bold())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.wtCardElevated)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.wtCard)
        .overlay(Divider(), alignment: .bottom)
    }
}

// MARK: - Mapa Nativo SwiftUI (Recorrido Verde + Ruta Guía Azul + Reproducción + Hitos)

struct RouteMapView: View {
    let recordedPoints: [RoutePointDTO]
    let guidePoints: [RoutePointDTO]
    let userLocation: CLLocation?
    var followUser: Bool = true
    var height: CGFloat = 250
    var playbackIndex: Int? = nil
    var showFinishMarker: Bool = false

    @State private var position: MapCameraPosition = .automatic

    private var orderedRecorded: [RoutePointDTO] {
        recordedPoints.orderedCanonical()
    }

    private var orderedGuide: [RoutePointDTO] {
        guidePoints.orderedCanonical()
    }

    private var visibleRecordedPoints: [RoutePointDTO] {
        guard let idx = playbackIndex, !orderedRecorded.isEmpty else {
            return orderedRecorded
        }
        let clamped = max(0, min(idx, orderedRecorded.count - 1))
        return Array(orderedRecorded.prefix(clamped + 1))
    }

    private var recordedCoords: [CLLocationCoordinate2D] {
        visibleRecordedPoints.map(\.coordinate)
    }

    private var fullRecordedCoords: [CLLocationCoordinate2D] {
        orderedRecorded.map(\.coordinate)
    }

    private var guideCoords: [CLLocationCoordinate2D] {
        orderedGuide.map(\.coordinate)
    }

    private var labeledWaypoints: [RoutePointDTO] {
        let all = orderedRecorded + orderedGuide
        return all.filter { ($0.label ?? "").isEmpty == false }
    }

    var body: some View {
        let guide = TrackGeometry(points: orderedGuide)
        let fullTrack = TrackGeometry(points: orderedRecorded)
        let visibleTrack = playbackIndex == nil ? fullTrack : TrackGeometry(points: visibleRecordedPoints)
        let gaps = fullTrack.gaps + guide.gaps

        Map(position: $position) {
            UserAnnotation()

            ForEach(guide.segments.indices, id: \.self) { index in
                MapPolyline(coordinates: guide.segments[index])
                    .stroke(Color.wtNeutral, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [8, 6]))
            }

            if let gStart = guideCoords.first {
                Annotation("Inicio Guía", coordinate: gStart) {
                    Circle()
                        .fill(Color.wtNeutral)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }

            if let gEnd = guideCoords.last, guideCoords.count >= 2 {
                Annotation("Meta Guía", coordinate: gEnd) {
                    Image(systemName: "flag.checkered.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.wtNeutral)
                        .background(Circle().fill(.white))
                }
            }

            if playbackIndex != nil {
                ForEach(fullTrack.segments.indices, id: \.self) { index in
                    MapPolyline(coordinates: fullTrack.segments[index])
                        .stroke(Color.gray.opacity(0.35), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                }
            }

            ForEach(visibleTrack.segments.indices, id: \.self) { index in
                MapPolyline(coordinates: visibleTrack.segments[index])
                    .stroke(Color.wtAction, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
            }

            ForEach(gaps.indices, id: \.self) { index in
                let gap = gaps[index]
                MapPolyline(coordinates: gap)
                    .stroke(Color.gray, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 8]))
                if let from = gap.first, let to = gap.last, TrackMetrics.distance(from, to) < 10 {
                    Annotation("Interrupción del registro", coordinate: to) {
                        Circle()
                            .fill(.white)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(.gray, lineWidth: 2))
                    }
                }
            }

            if let rStart = fullRecordedCoords.first {
                Annotation("Salida", coordinate: rStart) {
                    Circle()
                        .fill(Color.wtGreen)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                }
            }

            if showFinishMarker, let rEnd = fullRecordedCoords.last, fullRecordedCoords.count >= 2 {
                Annotation("Meta", coordinate: rEnd) {
                    Image(systemName: "flag.checkered.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.wtRed)
                        .background(Circle().fill(.white))
                }
            }

            if playbackIndex != nil, let currentPlaybackCoord = recordedCoords.last {
                Annotation("Posición", coordinate: currentPlaybackCoord) {
                    ZStack {
                        Circle()
                            .fill(Color.wtNeutral.opacity(0.28))
                            .frame(width: 24, height: 24)
                        Circle()
                            .fill(Color.wtNeutral)
                            .frame(width: 13, height: 13)
                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                    }
                }
            }

            ForEach(labeledWaypoints) { wp in
                Annotation(wp.label ?? "Hito", coordinate: wp.coordinate) {
                    VStack(spacing: 2) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.wtWarning)
                            .background(Circle().fill(.white))
                    }
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottomLeading) {
            if !gaps.isEmpty {
                Text("Puntos grises · Sin registro GPS continuo")
                    .font(.caption2.weight(.semibold))
                    .padding(6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                    .padding(6)
            }
        }
        .onAppear {
            updateCamera()
        }
        .onChange(of: recordedPoints.count) { _, _ in
            updateCamera()
        }
        .onChange(of: guidePoints.count) { _, _ in
            updateCamera()
        }
    }

    private func updateCamera() {
        if followUser, let loc = userLocation {
            position = .region(MKCoordinateRegion(
                center: loc.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)
            ))
            return
        }
        let allCoords = fullRecordedCoords + guideCoords
        if !allCoords.isEmpty {
            let lats = allCoords.map(\.latitude)
            let lons = allCoords.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(),
               let minLon = lons.min(), let maxLon = lons.max() {
                let center = CLLocationCoordinate2D(
                    latitude: (minLat + maxLat) / 2.0,
                    longitude: (minLon + maxLon) / 2.0
                )
                let latDelta = max((maxLat - minLat) * 1.35, 0.0035)
                let lonDelta = max((maxLon - minLon) * 1.35, 0.0035)
                position = .region(MKCoordinateRegion(
                    center: center,
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                ))
            } else {
                position = .automatic
            }
        } else if let loc = userLocation {
            position = .region(MKCoordinateRegion(
                center: loc.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
            ))
        }
    }
}

// MARK: - Pestaña 1: En Ruta (Grabación GPS + Modo Guía)

struct TrackTabView: View {
    @EnvironmentObject var tracker: WalkTrackerManager
    @Binding var selectedTab: Int

    @State private var routeNameInput: String = ""
    @State private var routeNotesInput: String = ""
    @State private var waypointInput: String = ""
    @State private var showFinishAlert = false
    @State private var finalRouteName: String = ""
    @State private var showDiscardConfirm = false

    private var completedRoutes: [RouteSummaryDTO] {
        tracker.routes.filter { $0.status == "completed" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if tracker.isRecording {
                        activeRecordingView
                    } else {
                        idleSetupView
                    }

                    if let msg = tracker.statusMessage, !msg.isEmpty {
                        HStack {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(Color.wtGreen)
                            Text(msg)
                                .font(.caption.bold())
                            Spacer()
                            Button("✕") { tracker.statusMessage = nil }
                                .font(.caption.bold())
                        }
                        .padding(10)
                        .background(Color.wtCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding()
            }
            .background(Color.wtBackground)
            .navigationTitle("En Ruta")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Finalizar y guardar ruta", isPresented: $showFinishAlert) {
                TextField("Nombre de la ruta", text: $finalRouteName)
                Button("Guardar ruta") {
                    let nameCopy = finalRouteName
                    Task {
                        if await tracker.finishActiveWalk(finalName: nameCopy) != nil {
                            routeNameInput = ""
                            routeNotesInput = ""
                            finalRouteName = ""
                            selectedTab = 1
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se guardarán \(tracker.recordedPoints.count) puntos y \(tracker.formattedLiveDistance) en el servidor.")
            }
            .confirmationDialog("¿Descartar esta caminata?", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
                Button("Eliminar caminata sin guardar", role: .destructive) {
                    Task { await tracker.discardActiveWalk() }
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    // MARK: Estado Inactivo (Configurar nueva ruta o seguir una guardada)
    private var idleSetupView: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nueva Caminata")
                            .font(.headline.weight(.semibold))
                        Text("Graba tu recorrido GPS o repite una ruta guardada")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let acc = tracker.currentAccuracyM {
                        Text("GPS ±\(acc) m")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((acc <= 15 ? Color.wtGreen : Color.wtWarning).opacity(0.15))
                            .foregroundStyle(acc <= 15 ? Color.wtGreen : Color.wtWarning)
                            .clipShape(Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("NOMBRE DE LA RUTA (OPCIONAL)")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.secondary)
                    TextField("Ej. Paseo Bosque Metropolitano", text: $routeNameInput)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("¿REPETIR / SEGUIR UNA RUTA GUARDADA?")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.secondary)

                    Picker("Ruta guía", selection: Binding(
                        get: { tracker.selectedGuideRouteId ?? -1 },
                        set: { newVal in
                            let gid = newVal == -1 ? nil : newVal
                            Task { await tracker.selectGuideRoute(routeId: gid) }
                        }
                    )) {
                        Text("— Ruta libre (sin guía) —").tag(-1)
                        ForEach(completedRoutes) { r in
                            Text("\(r.name) (\(r.formattedDistance))").tag(r.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.wtCardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("NOTAS (OPCIONAL)")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.secondary)
                    TextField("Ej. Ritmo suave, terreno mixto...", text: $routeNotesInput)
                        .textFieldStyle(.roundedBorder)
                }

                Button {
                    let nameToUse = routeNameInput
                    let notesToUse = routeNotesInput
                    let guideId = tracker.selectedGuideRouteId
                    Task {
                        let ok = await tracker.startNewWalk(customName: nameToUse, notes: notesToUse, guideRouteId: guideId)
                        if ok {
                            routeNameInput = ""
                            routeNotesInput = ""
                        }
                    }
                } label: {
                    Label(
                        tracker.selectedGuideRouteId != nil ? "Iniciar Repetición de Ruta" : "Iniciar Caminata GPS",
                        systemImage: "play.fill"
                    )
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color.wtAction)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(14)
            .background(Color.wtCard)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            // Vista previa del mapa (con ruta guía si hay una elegida)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(tracker.guideRouteSummary != nil ? "VISTA PREVIA RUTA GUÍA" : "TU UBICACIÓN ACTUAL")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let g = tracker.guideRouteSummary {
                        Text(g.formattedDistance)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.wtNeutral)
                    }
                }

                RouteMapView(
                    recordedPoints: [],
                    guidePoints: tracker.guidePoints,
                    userLocation: tracker.currentLocation,
                    followUser: tracker.guidePoints.isEmpty,
                    height: 230
                )
            }
            .padding(12)
            .background(Color.wtCard)
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    // MARK: Estado Grabando (Marcador Deportivo + Mapa Vivo + Hitos + Controles)
    private var activeRecordingView: some View {
        VStack(spacing: 12) {
            // Marcador principal oscuro
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tracker.isPaused ? "CAMINATA EN PAUSA" : "GRABANDO RECORRIDO")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(tracker.isPaused ? Color.wtWarning : Color.wtGreen)
                        Text(tracker.activeRoute?.name ?? "Ruta en curso")
                            .font(.headline.weight(.semibold))
                            .lineLimit(1)
                    }
                    Spacer()
                    if let acc = tracker.currentAccuracyM {
                        Text("±\(acc)m")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 8) {
                    VStack(spacing: 2) {
                        Text("DISTANCIA")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color.wtGreen)
                        Text(tracker.formattedLiveDistance)
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.wtCardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    VStack(spacing: 2) {
                        Text("TIEMPO ACTIVO")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color.wtNeutral)
                        Text(tracker.formattedElapsedTime)
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.wtCardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                HStack(spacing: 8) {
                    liveMiniPill(title: "Ritmo medio", value: tracker.livePaceFormatted)
                    liveMiniPill(title: "Puntos GPS", value: "\(tracker.recordedPoints.count)")
                    liveMiniPill(title: "Velocidad", value: String(format: "%.1f km/h", tracker.currentSpeedKmh))
                }

                // Banner Modo Guía si se está repitiendo una ruta
                if tracker.selectedGuideRouteId != nil {
                    HStack(spacing: 10) {
                        Image(systemName: "location.north.line.fill")
                            .foregroundStyle(Color.wtNeutral)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MODO GUÍA ACTIVO")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(Color.wtNeutral)
                            HStack(spacing: 12) {
                                if let rem = tracker.remainingDistanceM {
                                    Text("Restante: \(rem >= 1000 ? String(format: "%.2f km", rem / 1000.0) : "\(Int(rem.rounded())) m")")
                                        .font(.caption.weight(.semibold))
                                }
                                if let off = tracker.offTrackDistanceM {
                                    Text("Desvío: \(Int(off.rounded())) m")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(off > 35 ? Color.wtWarning : Color.wtGreen)
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.wtNeutral.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(14)
            .background(Color.wtCard)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 20))

            // Mapa en vivo
            RouteMapView(
                recordedPoints: tracker.recordedPoints,
                guidePoints: tracker.guidePoints,
                userLocation: tracker.currentLocation,
                followUser: true,
                height: 255
            )

            // Marcar Hito / Waypoint
            VStack(alignment: .leading, spacing: 8) {
                Text("MARCAR HITO EN EL MAPA")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("Ej. Fuente, Mirador, Cruce...", text: $waypointInput)
                        .textFieldStyle(.roundedBorder)

                    Button {
                        if tracker.addWaypoint(label: waypointInput) {
                            waypointInput = ""
                        }
                    } label: {
                        Label("Hito", systemImage: "mappin.and.ellipse")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color.wtCardElevated)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(12)
            .background(Color.wtCard)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            // Botones Pausa / Reanudar y Finalizar
            HStack(spacing: 10) {
                Button {
                    tracker.togglePause()
                } label: {
                    Label(tracker.isPaused ? "Reanudar" : "Pausar", systemImage: tracker.isPaused ? "play.fill" : "pause.fill")
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(tracker.isPaused ? Color.wtAction : Color.wtCardElevated)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                }

                Button {
                    finalRouteName = tracker.activeRoute?.name ?? ""
                    showFinishAlert = true
                } label: {
                    if tracker.isFinishing {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(.white)
                            Text("Guardando...")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.wtAction.opacity(0.75))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    } else {
                        Label("Finalizar", systemImage: "flag.checkered")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.wtAction)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                    }
                }
                .disabled(tracker.isFinishing)
            }

            Button(role: .destructive) {
                showDiscardConfirm = true
            } label: {
                Text("Descartar caminata")
                    .font(.caption.bold())
                    .foregroundStyle(Color.wtRed)
                    .padding(.top, 4)
            }
        }
    }

    private func liveMiniPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Pestaña 2: Historial y Detalle de Rutas (Ruta Activa + Google Maps + GPX + Repetir + Borrar con Confirmación)

struct RoutesHistoryTabView: View {
    @EnvironmentObject var tracker: WalkTrackerManager
    @Binding var selectedTab: Int

    @State private var selectedRoute: RouteSummaryDTO?
    @State private var routePendingDelete: RouteSummaryDTO?
    @State private var routePendingRepeat: RouteSummaryDTO?
    @State private var showFinishActiveConfirm = false
    @State private var showDeleteActiveConfirm = false

    private var savedRoutes: [RouteSummaryDTO] {
        guard let activeId = tracker.activeRoute?.id else {
            return tracker.routes
        }
        return tracker.routes.filter { $0.id != activeId }
    }

    var body: some View {
        NavigationStack {
            List {
                // SECCIÓN RUTA EN ACTIVO (SI HAY UNA EN MARCHA O EN PAUSA)
                if let active = tracker.activeRoute, tracker.isRecording {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill((tracker.isPaused ? Color.wtWarning : Color.wtRed).opacity(0.18))
                                        .frame(width: 44, height: 44)
                                    Image(systemName: tracker.isPaused ? "pause.circle.fill" : "record.circle.fill")
                                        .font(.title3.bold())
                                        .foregroundStyle(tracker.isPaused ? Color.wtWarning : Color.wtRed)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(tracker.isPaused ? "EN PAUSA" : "EN CURSO")
                                            .font(.system(size: 9, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(tracker.isPaused ? Color.wtCardElevated : Color.wtDanger)
                                            .foregroundStyle(.white)
                                            .clipShape(Capsule())

                                        Text(active.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }

                                    HStack(spacing: 10) {
                                        Label(tracker.formattedLiveDistance, systemImage: "ruler")
                                        Label(tracker.formattedElapsedTime, systemImage: "clock")
                                        Label("\(tracker.recordedPoints.count) pts", systemImage: "mappin")
                                    }
                                    .font(.caption2.bold())
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()
                            }

                            // Botones directos: Pausar/Reanudar, Finalizar y Eliminar (previa confirmación)
                            HStack(spacing: 8) {
                                Button {
                                    tracker.togglePause()
                                } label: {
                                    Label(tracker.isPaused ? "Reanudar" : "Pausar", systemImage: tracker.isPaused ? "play.fill" : "pause.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(tracker.isPaused ? Color.wtAction : Color.wtCardElevated)
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    showFinishActiveConfirm = true
                                } label: {
                                    if tracker.isFinishing {
                                        HStack(spacing: 4) {
                                            ProgressView()
                                                .controlSize(.small)
                                                .tint(.white)
                                            Text("Guardando")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(Color.wtAction.opacity(0.75))
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    } else {
                                        Label("Finalizar", systemImage: "flag.checkered")
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .background(Color.wtAction)
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
                                .buttonStyle(.borderless)
                                .disabled(tracker.isFinishing)

                                Button {
                                    showDeleteActiveConfirm = true
                                } label: {
                                    Image(systemName: "trash.fill")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(Color.wtRed.opacity(0.15))
                                        .foregroundStyle(Color.wtRed)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Eliminar ruta activa")
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Ruta en Activo")
                    }
                }

                // SECCIÓN HISTORIAL DE RUTAS GUARDADAS
                Section {
                    if savedRoutes.isEmpty {
                        ContentUnavailableView(
                            "Sin rutas guardadas",
                            systemImage: "figure.walk",
                            description: Text("Inicia tu primera caminata en la pestaña En Ruta.")
                        )
                    } else {
                        ForEach(savedRoutes) { route in
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    selectedRoute = route
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(route.status == "recording" ? Color.wtWarning.opacity(0.18) : Color.wtGreen.opacity(0.16))
                                                .frame(width: 44, height: 44)
                                            Image(systemName: route.status == "recording" ? "record.circle" : "figure.walk")
                                                .font(.title3.bold())
                                                .foregroundStyle(route.status == "recording" ? Color.wtWarning : Color.wtGreen)
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(route.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)

                                            Text(route.formattedStartDate)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)

                                            HStack(spacing: 10) {
                                                Label(route.formattedDistance, systemImage: "ruler")
                                                Label(route.formattedDuration, systemImage: "clock")
                                                if let pts = route.points_count {
                                                    Label("\(pts) pts", systemImage: "mappin")
                                                }
                                            }
                                            .font(.caption2.bold())
                                            .foregroundStyle(.secondary)
                                        }

                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.bold())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .buttonStyle(.plain)

                                // Acciones rápidas visibles en cada tarjeta: Seguir/Repetir y Borrar (ambas con confirmación)
                                HStack(spacing: 8) {
                                    Button {
                                        selectedRoute = route
                                    } label: {
                                        Label("Ver mapa", systemImage: "map")
                                            .font(.caption2.weight(.bold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .background(Color.wtCardElevated)
                                            .foregroundStyle(.primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        routePendingRepeat = route
                                    } label: {
                                        Label("Seguir ruta", systemImage: "location.north.line.fill")
                                            .font(.caption2.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .background(Color.wtAction.opacity(0.14))
                                            .foregroundStyle(Color.wtAction)
                                            .clipShape(RoundedRectangle(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        routePendingDelete = route
                                    } label: {
                                        Label("Borrar", systemImage: "trash")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(Color.wtRed.opacity(0.12))
                                            .foregroundStyle(Color.wtRed)
                                            .clipShape(RoundedRectangle(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    routePendingDelete = route
                                } label: {
                                    Label("Borrar", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text("Rutas Guardadas (\(savedRoutes.count))")
                }
            }
            .navigationTitle("Mis Rutas")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await tracker.refreshRoutes()
            }
            .task {
                await tracker.refreshRoutes()
            }
            // Confirmación borrar ruta guardada
            .confirmationDialog(
                "¿Eliminar ruta guardada?",
                isPresented: Binding(
                    get: { routePendingDelete != nil },
                    set: { if !$0 { routePendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Eliminar definitivamente", role: .destructive) {
                    if let target = routePendingDelete {
                        routePendingDelete = nil
                        Task { await tracker.deleteRouteById(target.id) }
                    }
                }
                Button("Cancelar", role: .cancel) {
                    routePendingDelete = nil
                }
            } message: {
                if let target = routePendingDelete {
                    Text("Se borrará «\(target.name)» (\(target.formattedDistance)) del servidor. Esta acción no se puede deshacer.")
                }
            }
            // Confirmación seguir / repetir ruta guardada
            .confirmationDialog(
                "¿Seguir esta ruta como guía?",
                isPresented: Binding(
                    get: { routePendingRepeat != nil },
                    set: { if !$0 { routePendingRepeat = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Cargar ruta guía en En Ruta") {
                    if let target = routePendingRepeat {
                        routePendingRepeat = nil
                        Task {
                            await tracker.selectGuideRoute(routeId: target.id)
                            selectedTab = 0
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {
                    routePendingRepeat = nil
                }
            } message: {
                if let target = routePendingRepeat {
                    Text("Se cargará el trazado de «\(target.name)» (\(target.formattedDistance)) en el mapa para seguirla hoy.")
                }
            }
            // Confirmación finalizar ruta activa (.alert funciona de forma fiable incluso dentro de List en iOS)
            .alert("Finalizar y guardar ruta activa", isPresented: $showFinishActiveConfirm) {
                Button("Finalizar y guardar") {
                    Task {
                        _ = await tracker.finishActiveWalk()
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se guardarán \(tracker.recordedPoints.count) puntos y \(tracker.formattedLiveDistance) en el historial.")
            }
            // Confirmación eliminar ruta activa
            .confirmationDialog("¿Eliminar la ruta activa?", isPresented: $showDeleteActiveConfirm, titleVisibility: .visible) {
                Button("Eliminar ruta activa", role: .destructive) {
                    Task { await tracker.discardActiveWalk() }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se cancelará la grabación actual y se eliminará del servidor sin guardar.")
            }
            .sheet(item: $selectedRoute) { route in
                RouteDetailSheetView(
                    route: route,
                    onRepeatRoute: { guideRouteId in
                        selectedRoute = nil
                        Task {
                            await tracker.selectGuideRoute(routeId: guideRouteId)
                            selectedTab = 0
                        }
                    },
                    onDeleteRoute: { deletedId in
                        selectedRoute = nil
                        Task {
                            await tracker.deleteRouteById(deletedId)
                        }
                    }
                )
            }
        }
    }
}

struct RouteDetailSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var tracker: WalkTrackerManager

    let route: RouteSummaryDTO
    let onRepeatRoute: (Int) -> Void
    let onDeleteRoute: (Int) -> Void

    @State private var detail: RouteDetailDTO?
    @State private var isLoading = true
    @State private var gpxShareURL: URL?
    @State private var isExportingGPX = false
    @State private var editedName: String = ""
    @State private var showRenameAlert = false
    @State private var showRepeatConfirm = false
    @State private var showDeleteConfirm = false

    // Estado del reproductor paso a paso del trazado guardado
    @State private var isPlayingReplay = false
    @State private var replayIndex: Int? = nil
    @State private var replayTimer: Timer? = nil

    private var canonicalPoints: [RoutePointDTO] {
        (detail?.points ?? []).orderedCanonical()
    }

    private var canonicalParentPoints: [RoutePointDTO] {
        (detail?.parent_points ?? []).orderedCanonical()
    }

    private var replayProgressLabel: String {
        guard !canonicalPoints.isEmpty else { return "0 / 0 pts" }
        let current = (replayIndex ?? (canonicalPoints.count - 1)) + 1
        return "\(current) / \(canonicalPoints.count) pts"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Resumen métricas
                    HStack(spacing: 8) {
                        detailMetricBox(title: "Distancia", value: (detail?.route ?? route).formattedDistance, color: Color.wtGreen)
                        detailMetricBox(title: "Duración", value: (detail?.route ?? route).formattedDuration, color: Color.wtNeutral)
                        detailMetricBox(title: "Ritmo", value: (detail?.route ?? route).paceMinPerKm, color: Color.wtWarning)
                    }

                    if isLoading {
                        ProgressView("Cargando trazado GPS...")
                            .padding(.vertical, 40)
                    } else if detail != nil {
                        RouteMapView(
                            recordedPoints: canonicalPoints,
                            guidePoints: canonicalParentPoints,
                            userLocation: nil,
                            followUser: false,
                            height: 295,
                            playbackIndex: replayIndex,
                            showFinishMarker: true
                        )

                        // Controles de reproducción del recorrido grabado (ida y vuelta punto a punto)
                        if canonicalPoints.count >= 2 {
                            VStack(spacing: 8) {
                                HStack {
                                    Label("REPRODUCCIÓN DEL RECORRIDO", systemImage: "play.circle.fill")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(replayProgressLabel)
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(Color.wtNeutral)
                                }

                                HStack(spacing: 10) {
                                    Button {
                                        toggleReplay()
                                    } label: {
                                        Label(isPlayingReplay ? "Pausar" : (replayIndex != nil ? "Continuar" : "Reproducir ruta"), systemImage: isPlayingReplay ? "pause.fill" : "play.fill")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(Color.wtAction)
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }

                                    Slider(
                                        value: Binding(
                                            get: {
                                                Double(replayIndex ?? max(0, canonicalPoints.count - 1))
                                            },
                                            set: { newVal in
                                                stopReplayTimer()
                                                replayIndex = Int(newVal.rounded())
                                            }
                                        ),
                                        in: 0...Double(max(0, canonicalPoints.count - 1)),
                                        step: 1
                                    )

                                    if replayIndex != nil {
                                        Button("Todo") {
                                            resetReplay()
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color.wtCard)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        // Acciones principales: Repetir (con confirmación), Google Maps, Exportar GPX y Eliminar (con confirmación)
                        VStack(spacing: 10) {
                            Button {
                                showRepeatConfirm = true
                            } label: {
                                Label("Repetir / Seguir esta ruta con guía", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color.wtAction)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }

                            HStack(spacing: 10) {
                                Button {
                                    openInGoogleMaps(points: canonicalPoints)
                                } label: {
                                    Label("Google Maps", systemImage: "map.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Color.wtAction)
                                        .foregroundStyle(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                }

                                Button {
                                    Task { await exportGPXFile(routeId: route.id) }
                                } label: {
                                    Label(isExportingGPX ? "Generando..." : "Exportar GPX", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Color.wtCardElevated)
                                        .foregroundStyle(.primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                }
                                .disabled(isExportingGPX)
                            }

                            if let shareURL = gpxShareURL {
                                ShareLink(item: shareURL) {
                                    Label("Compartir archivo ruta_\(route.id).gpx", systemImage: "doc.badge.arrow.up")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Color.wtWarning.opacity(0.16))
                                        .foregroundStyle(Color.wtWarning)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                            }

                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("Eliminar esta ruta", systemImage: "trash")
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Color.wtRed.opacity(0.12))
                                    .foregroundStyle(Color.wtRed)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }

                        // Lista de hitos marcados
                        let waypoints = canonicalPoints.filter { ($0.label ?? "").isEmpty == false }
                        if !waypoints.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("HITOS MARCADOS (\(waypoints.count))")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(.secondary)

                                ForEach(waypoints) { wp in
                                    HStack {
                                        Image(systemName: "mappin.circle.fill")
                                            .foregroundStyle(Color.wtWarning)
                                        Text(wp.label ?? "Hito")
                                            .font(.subheadline.bold())
                                        Spacer()
                                        Text("#\(wp.seq)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                            .padding(12)
                            .background(Color.wtCard)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
                .padding()
            }
            .background(Color.wtBackground)
            .navigationTitle((detail?.route ?? route).name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Renombrar") {
                        editedName = (detail?.route ?? route).name
                        showRenameAlert = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") {
                        stopReplayTimer()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                stopReplayTimer()
            }
            .alert("Renombrar ruta", isPresented: $showRenameAlert) {
                TextField("Nombre", text: $editedName)
                Button("Guardar") {
                    Task {
                        if let updated = try? await APIClient.shared.updateRoute(routeId: route.id, name: editedName) {
                            if let oldDetail = detail {
                                detail = RouteDetailDTO(route: updated, points: oldDetail.points, parent_points: oldDetail.parent_points)
                            }
                            await tracker.refreshRoutes()
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Seguir esta ruta como guía?", isPresented: $showRepeatConfirm, titleVisibility: .visible) {
                Button("Cargar ruta guía") {
                    stopReplayTimer()
                    onRepeatRoute(route.id)
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se abrirá la pestaña En Ruta con el trazado de «\((detail?.route ?? route).name)» listo para seguir.")
            }
            .confirmationDialog("¿Eliminar esta ruta?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Eliminar definitivamente", role: .destructive) {
                    stopReplayTimer()
                    onDeleteRoute(route.id)
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se eliminará «\((detail?.route ?? route).name)» de forma permanente.")
            }
            .task {
                isLoading = true
                await tracker.flushOfflineQueue()
                detail = try? await APIClient.shared.fetchRouteDetail(routeId: route.id)
                isLoading = false
            }
        }
    }

    private func toggleReplay() {
        guard canonicalPoints.count >= 2 else { return }
        if isPlayingReplay {
            stopReplayTimer()
            return
        }
        if replayIndex == nil || (replayIndex ?? 0) >= canonicalPoints.count - 1 {
            replayIndex = 0
        }
        isPlayingReplay = true
        let total = canonicalPoints.count
        let interval = max(0.04, min(0.18, 6.0 / Double(total)))
        replayTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in
                guard isPlayingReplay else { return }
                let next = (replayIndex ?? 0) + 1
                if next >= total - 1 {
                    replayIndex = total - 1
                    stopReplayTimer()
                } else {
                    replayIndex = next
                }
            }
        }
    }

    private func stopReplayTimer() {
        isPlayingReplay = false
        replayTimer?.invalidate()
        replayTimer = nil
    }

    private func resetReplay() {
        stopReplayTimer()
        replayIndex = nil
    }

    private func detailMetricBox(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.wtCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func openInGoogleMaps(points: [RoutePointDTO]) {
        guard !points.isEmpty else { return }
        // Google Maps Directions soporta origin + destination + hasta 8 waypoints intermedios (10 puntos).
        // Si la ruta es de ida y vuelta (origen y destino muy cerca), forzamos incluir el punto más alejado
        // (punto de retorno) para que Google Maps trace la ida y la vuelta en lugar de una línea recta.
        let sampled: [RoutePointDTO]
        if points.count <= 10 {
            sampled = points
        } else {
            let originLoc = CLLocation(latitude: points[0].lat, longitude: points[0].lon)
            var turnaroundIdx = points.count / 2
            var maxDistFromOrigin = -1.0
            for (idx, pt) in points.enumerated() {
                let d = originLoc.distance(from: CLLocation(latitude: pt.lat, longitude: pt.lon))
                if d > maxDistFromOrigin {
                    maxDistFromOrigin = d
                    turnaroundIdx = idx
                }
            }

            var selectedIndices = Set<Int>([0, turnaroundIdx, points.count - 1])
            let step = Double(points.count - 1) / 9.0
            for i in 0..<10 {
                if selectedIndices.count >= 10 { break }
                let candidate = Int((Double(i) * step).rounded())
                selectedIndices.insert(candidate)
            }
            sampled = selectedIndices.sorted().map { points[$0] }
        }

        guard let origin = sampled.first, let dest = sampled.last else { return }
        var urlStr = "https://www.google.com/maps/dir/?api=1&travelmode=walking&origin=\(origin.lat),\(origin.lon)&destination=\(dest.lat),\(dest.lon)"
        if sampled.count > 2 {
            let mids = sampled.dropFirst().dropLast().map { "\($0.lat),\($0.lon)" }.joined(separator: "|")
            urlStr += "&waypoints=\(mids)"
        }
        if let encoded = urlStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: encoded) {
            UIApplication.shared.open(url)
        }
    }

    private func exportGPXFile(routeId: Int) async {
        isExportingGPX = true
        defer { isExportingGPX = false }
        do {
            let data = try await APIClient.shared.downloadGPX(routeId: routeId)
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("ruta_\(routeId).gpx")
            try data.write(to: tmpURL, options: .atomic)
            self.gpxShareURL = tmpURL
        } catch {
            tracker.statusMessage = "No se pudo descargar el GPX."
        }
    }
}

// MARK: - Pestaña 3: Estadísticas Acumuladas

struct StatsTabView: View {
    @EnvironmentObject var tracker: WalkTrackerManager

    private func formatTotalKm(_ meters: Double) -> String {
        String(format: "%.2f km", meters / 1000.0)
    }

    private func formatHours(_ sec: Int) -> String {
        let h = sec / 3600
        let m = (sec % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m) min"
    }

    private var computedFallbackStats: StatsSummaryDTO? {
        guard !tracker.routes.isEmpty else { return nil }
        let totalRoutes = tracker.routes.count
        let completed = tracker.routes.filter { $0.status == "completed" }.count
        let totalDist = tracker.routes.reduce(0.0) { $0 + $1.distance_m }
        let totalDur = tracker.routes.reduce(0) { $0 + $1.duration_sec }
        let avgSpeed = totalDur > 0 ? ((totalDist / 1000.0) / (Double(totalDur) / 3600.0)) : 0.0
        let longestRoute = tracker.routes.max(by: { $0.distance_m < $1.distance_m })
        let longestTimeRoute = tracker.routes.max(by: { $0.duration_sec < $1.duration_sec })
        return StatsSummaryDTO(
            total_routes: totalRoutes,
            completed_routes: completed,
            total_distance_m: totalDist,
            total_duration_sec: totalDur,
            avg_speed_kmh: avgSpeed,
            longest_distance_m: longestRoute?.distance_m ?? 0.0,
            longest_route_name: longestRoute?.name,
            longest_duration_sec: longestTimeRoute?.duration_sec ?? 0,
            recent_routes: Array(tracker.routes.prefix(10))
        )
    }

    private var displayedStats: StatsSummaryDTO? {
        tracker.stats ?? computedFallbackStats
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let err = tracker.statsErrorMessage {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color.wtWarning)
                                Text(err)
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                Spacer()
                            }

                            Button {
                                Task {
                                    await tracker.checkConnectionAndRefresh()
                                }
                            } label: {
                                Label("Reintentar conexión", systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(Color.wtCardElevated)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding(12)
                        .background(Color.wtCard)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    if let s = displayedStats {
                        // Tarjeta principal oscura
                        VStack(spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("TOTAL ACUMULADO")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(.white.opacity(0.7))
                                    Text("Historial de Caminatas")
                                        .font(.headline.weight(.semibold))
                                }
                                Spacer()
                                Text("\(s.completed_routes) completadas")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.14))
                                    .clipShape(Capsule())
                            }

                            HStack(spacing: 8) {
                                VStack(spacing: 3) {
                                    Text("DISTANCIA TOTAL")
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(Color.wtGreen)
                                    Text(formatTotalKm(s.total_distance_m))
                                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(Color.wtGreen)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.wtCardElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 14))

                                VStack(spacing: 3) {
                                    Text("TIEMPO TOTAL")
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(Color.wtNeutral)
                                    Text(formatHours(s.total_duration_sec))
                                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(Color.wtNeutral)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.wtCardElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            }

                            HStack(spacing: 8) {
                                statBadge(title: "Rutas totales", value: "\(s.total_routes)")
                                statBadge(title: "Velocidad media", value: String(format: "%.1f km/h", s.avg_speed_kmh))
                                statBadge(title: "Récord distancia", value: formatTotalKm(s.longest_distance_m))
                            }
                        }
                        .padding(14)
                        .background(Color.wtCard)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))

                        if let longestName = s.longest_route_name {
                            HStack {
                                Image(systemName: "trophy.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.wtWarning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("RUTA MÁS LARGA")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(.secondary)
                                    Text(longestName)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(formatTotalKm(s.longest_distance_m)) · \(formatHours(s.longest_duration_sec))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(14)
                            .background(Color.wtCard)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }

                        if let recents = s.recent_routes, !recents.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("ÚLTIMAS CAMINATAS")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(.secondary)

                                ForEach(recents) { r in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(r.name)
                                                .font(.subheadline.weight(.bold))
                                                .lineLimit(1)
                                            Text(r.formattedStartDate)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(r.formattedDistance)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(Color.wtGreen)
                                            Text(r.formattedDuration)
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .padding(14)
                            .background(Color.wtCard)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    } else if tracker.isLoadingStats {
                        ProgressView("Cargando estadísticas...")
                            .padding(.top, 40)
                    } else {
                        ContentUnavailableView(
                            "Sin estadísticas disponibles",
                            systemImage: "chart.bar.xaxis",
                            description: Text("Verifica la URL del servidor en Ajustes o desliza hacia abajo para actualizar.")
                        )
                        .padding(.top, 24)
                    }
                }
                .padding()
            }
            .background(Color.wtBackground)
            .navigationTitle("Estadísticas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await tracker.refreshStats() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(tracker.isLoadingStats)
                }
            }
            .refreshable {
                await tracker.refreshStats()
            }
            .task {
                await tracker.refreshStats()
            }
        }
    }

    private func statBadge(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Pestaña 4: Ajustes (Servidor, Cloudflare Zero Trust y Siri)

struct SettingsTabView: View {
    @EnvironmentObject var tracker: WalkTrackerManager
    @Binding var showCloudflareLogin: Bool

    @State private var serverURL: String = APIClient.shared.baseURLString
    @State private var clientId: String = APIClient.shared.cfClientId
    @State private var clientSecret: String = APIClient.shared.cfClientSecret
    @State private var testFeedback: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Versiones") {
                    LabeledContent("iOS instalada", value: tracker.iosAppVersion)
                    LabeledContent("PWA desplegada (servidor)", value: tracker.pwaVersionText)
                    Button("Actualizar versiones") {
                        Task { await tracker.refreshServerStatus() }
                    }
                    Text(tracker.isServerVerified ? "Consultado al servidor configurado." : "Servidor sin verificar. No se presupone su versión.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Servidor Walk Tracker (Docker + Tunnel)") {
                    TextField("https://tracker.vicentemartinvega.com", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    TextField("CF-Access-Client-Id", text: $clientId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("CF-Access-Client-Secret", text: $clientSecret)

                    Button {
                        showCloudflareLogin = true
                    } label: {
                        Label("Iniciar sesión con Gmail (OTP Cloudflare)", systemImage: "envelope.badge.shield.half.filled")
                    }
                } header: {
                    Text("Cloudflare Zero Trust")
                } footer: {
                    Text("Usa un Service Token (recomendado, no caduca) o inicia sesión una vez con tu Gmail para guardar la cookie CF_Authorization.")
                }

                Section {
                    Button("Guardar Token y Probar Conexión") {
                        APIClient.shared.saveCredentials(baseURL: serverURL, clientId: clientId, clientSecret: clientSecret)
                        Task {
                            await tracker.checkConnectionAndRefresh()
                            testFeedback = tracker.isOnline
                                ? "✅ Conectado correctamente con el backend"
                                : (tracker.authRequired ? "⚠️ Requiere autenticación Cloudflare" : "❌ No se pudo conectar")
                        }
                    }
                    .bold()

                    if let fb = testFeedback {
                        Text(fb)
                            .font(.caption)
                    }
                }

                Section("Comandos de voz con Siri") {
                    Label("\"Iniciar caminata en WalkTracker\"", systemImage: "mic.fill")
                    Label("\"Marcar hito en WalkTracker\"", systemImage: "mic.fill")
                    Label("\"Pausar caminata en WalkTracker\"", systemImage: "mic.fill")
                    Label("\"Finalizar caminata en WalkTracker\"", systemImage: "mic.fill")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.wtBackground)
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await tracker.refreshServerStatus()
            }
        }
    }
}
