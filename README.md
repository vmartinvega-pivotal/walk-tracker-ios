# WalkTracker iOS (SwiftUI + MapKit + Siri + Offline)

Aplicación nativa para iPhone (`iOS 17+`) en SwiftUI que se conecta directamente al backend FastAPI de **Walk Tracker PWA** (`https://tracker.vicentemartinvega.com` o IP local), diseñada para grabar caminatas con GPS continuo en segundo plano, repetir rutas guardadas con guía visual en MapKit, reproducir recorridos paso a paso (ida y vuelta), marcar hitos por toque o voz con Siri, abrir recorridos en Google Maps y almacenar lotes de puntos offline si se pierde cobertura.

---

## Arquitectura del proyecto (`v8`)

- **`WalkTracker/App/WalkTrackerApp.swift`:** Punto de entrada `@main` e inicialización automática (`bootstrap()`).
- **`WalkTracker/Models/WalkModels.swift`:** DTOs (`RouteSummaryDTO`, `RoutePointDTO`, `RouteDetailDTO`, `StatsSummaryDTO`), ordenación/deduplicación canónica (`orderedCanonical()`) y cargas de lotes (`PointsBatchPayload`, `OfflineBatchOperation`).
- **`WalkTracker/Services/APIClient.swift`:** Cliente HTTP `async/await` compatible al 100 % con los endpoints de `walk-tracker-pwa` (`/api/health`, `/api/routes`, `/api/routes/{id}`, `/api/routes/{id}/points`, `/api/routes/{id}/finish`, `/api/routes/{id}/gpx`, `/api/stats/summary`), con soporte para **Cloudflare Access Service Token** (`CF-Access-Client-Id` y `CF-Access-Client-Secret`) y cookie `CF_Authorization`.
- **`WalkTracker/Services/KeychainStore.swift`:** Almacenamiento cifrado en Keychain de credenciales de Cloudflare.
- **`WalkTracker/Services/WalkTrackerManager.swift`:** Motor principal con `CLLocationManager` (`kCLLocationAccuracyBest`, background location updates, filtro anti-deriva estacionaria adaptado para no descartar tramos de vuelta en paralelo, verificación de integridad de puntos antes de cerrar la ruta en servidor, punto final exacto al terminar), cálculo en tiempo real de distancia restante y desvío respecto a una ruta guía, envío por lotes cada 5 puntos o 12 segundos y cola offline persistente (`walk_tracker_offline_queue.json`).
- **`WalkTracker/Views/ContentView.swift`:** Interfaz SwiftUI en 4 pestañas (**En Ruta**, **Rutas**, **Estadísticas**, **Ajustes**) con mapa nativo `MapKit` (encuadre geográfico por bounding box real, trazado verde en vivo, ruta guía azul discontinua, reproductor paso a paso de recorridos guardados con slider temporal, chinchetas de salida/meta/hitos), gestión directa de **Ruta en Activo**, apertura en Google Maps preservando el punto máximo de retorno en rutas de ida y vuelta y exportación/compartición GPX (`ShareLink`).
- **`WalkTracker/Views/CloudflareLoginSheet.swift`:** Inicio de sesión OTP con Gmail dentro de `WKWebView` para capturar `CF_Authorization` si no usas Service Token.
- **`WalkTracker/Intents/WalkSiriIntents.swift`:** Comandos de voz con Siri (`AppIntents`): *"Iniciar caminata en WalkTracker"*, *"Marcar hito en WalkTracker"*, *"Pausar caminata en WalkTracker"*, *"Finalizar caminata en WalkTracker"*.
- **`.github/workflows/build-ipa.yml` + `project.yml`:** Compilación automática en GitHub Actions (`macos-15` + `xcodegen`) que genera el artefacto `WalkTracker-unsigned.ipa` listo para instalar y firmar en tu iPhone con **SideStore**.

---

## Instalación y compilación sin Mac (GitHub Actions + SideStore)

1. Crea un repositorio nuevo en GitHub llamado `walk-tracker-ios` y clónalo en tu servidor.
2. Sincroniza este ZIP en el repositorio local y súbelo a GitHub:
   ```bash
   ./scripts/sync_from_zip.sh ~/Downloads/walk-tracker-ios-v8.zip /ruta/a/walk-tracker-ios \
     --commit "feat(v8): unify inline navigation headers across tabs and display deployed iOS/PWA versions in Settings" \
     --push
   ```
3. Entra en la pestaña **Actions** de tu repositorio en GitHub → workflow **Build Unsigned iOS IPA (SideStore)** → descarga el artefacto **`WalkTracker-unsigned-ipa`**.
4. Descomprime `WalkTracker-unsigned.ipa` e instálalo desde **SideStore** en tu iPhone.
5. Abre **WalkTracker** en tu iPhone → pestaña **Ajustes** → configura la URL (`https://tracker.vicentemartinvega.com`) y tu Service Token de Cloudflare (o pulsa *Iniciar sesión con Gmail*) → pulsa **Guardar y probar conexión**.
