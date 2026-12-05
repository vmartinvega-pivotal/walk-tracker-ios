# Registro de Iteraciones y Decisiones de Diseño (WalkTracker iOS)

---

## Iteración 1 — Aplicación nativa completa en SwiftUI (`v1`)
- **Qué se hizo:**
  1. **Arquitectura gemela a GolfCaddy iOS (`v8`):** Proyecto `XcodeGen` (`project.yml`, bundle `com.vicentemartinvega.walktracker`, `iOS 17.0+`) con workflow `.github/workflows/build-ipa.yml` para compilar `WalkTracker-unsigned.ipa` en `macos-15` e instalarlo vía SideStore.
  2. **Cliente API y Cloudflare Zero Trust (`APIClient.swift` + `KeychainStore.swift` + `CloudflareLoginSheet.swift`):** Conectividad completa con los endpoints de `walk-tracker-pwa` (`/api/health`, `/api/routes`, `/api/routes/{id}`, `/api/routes/{id}/points`, `/api/routes/{id}/finish`, `/api/routes/{id}/gpx`, `/api/stats/summary`), soporte para Service Token sin caducidad y login OTP por Gmail en `WKWebView`.
  3. **GPS continuo en segundo plano y cola offline (`WalkTrackerManager.swift`):** Seguimiento `CLLocationManager` con `allowsBackgroundLocationUpdates = true`, bloqueo de suspensión de pantalla (`isIdleTimerDisabled`), filtrado de rebotes (`accuracy <= 35m`, distancia mínima `3.5m`), sincronización por lotes (`client_uuid` idempotente) y cola offline persistente en JSON (`walk_tracker_offline_queue.json`).
  4. **MapKit nativo, Modo Guía, Google Maps y GPX (`ContentView.swift`):** Vista en 4 pestañas (**En Ruta**, **Rutas**, **Estadísticas**, **Ajustes**), mapa `MapKit` con trazado verde en vivo y ruta guía azul discontinua con cálculo de distancia restante y desvío, marcación de hitos con etiqueta, apertura de ruta peatonal en Google Maps y descarga/compartición de archivo `.gpx` mediante `ShareLink`.
  5. **Siri AppIntents (`WalkSiriIntents.swift`):** Comandos de voz para iniciar caminata, marcar hito, pausar/reanudar y finalizar ruta sin tocar el teléfono.

---

## Iteración 2 — Corrección de compilación Swift 5.10 en `WalkSiriIntents.swift` (`v2`)
- **Qué se hizo:**
  1. Corregido el error de tipo en `TogglePauseWalkIntent.perform()` (`WalkTracker/Intents/WalkSiriIntents.swift:52`), instanciando explícitamente `IntentDialog(stringLiteral: msg)` en lugar de pasar una expresión ternaria `String` directamente a `.result(dialog:)`.
  2. Incrementado `CURRENT_PROJECT_VERSION` a `"2"` en `project.yml`.
