# WalkTracker iOS (SwiftUI + MapKit + Siri + Offline)

Aplicación nativa para iPhone (`iOS 17+`) en SwiftUI que se conecta directamente al backend FastAPI de **Walk Tracker PWA** (`https://tracker.vicentemartinvega.com` o IP local), diseñada para grabar caminatas con GPS continuo en segundo plano, repetir rutas guardadas con guía visual en MapKit, reproducir recorridos paso a paso (ida y vuelta), marcar hitos por toque o voz con Siri, abrir recorridos en Google Maps y almacenar lotes de puntos offline si se pierde cobertura.

---

## Arquitectura del proyecto (`v11`)

- **`WalkTracker/App/WalkTrackerApp.swift`:** Punto de entrada `@main` e inicialización automática (`bootstrap()`).
- **`WalkTracker/Models/WalkModels.swift`:** DTOs (`RouteSummaryDTO`, `RoutePointDTO`, `RouteDetailDTO`, `StatsSummaryDTO`), ordenación/deduplicación canónica (`orderedCanonical()`) y cargas de lotes (`PointsBatchPayload`, `OfflineBatchOperation`).
- **`WalkTracker/Services/APIClient.swift`:** Cliente HTTP `async/await` compatible al 100 % con los endpoints de `walk-tracker-pwa` (`/api/health`, `/api/routes`, `/api/routes/{id}`, `/api/routes/{id}/points`, `/api/routes/{id}/finish`, `/api/routes/{id}/gpx`, `/api/stats/summary`), con soporte para **Cloudflare Access Service Token** (`CF-Access-Client-Id` y `CF-Access-Client-Secret`) y cookie `CF_Authorization`.
- **`WalkTracker/Services/KeychainStore.swift`:** Almacenamiento cifrado en Keychain de credenciales de Cloudflare.
- **`WalkTracker/Services/WalkTrackerManager.swift`:** Motor principal con `CLLocationManager` (`kCLLocationAccuracyBest`, background location updates, filtro anti-deriva estacionaria adaptado para no descartar tramos de vuelta en paralelo, verificación de integridad de puntos antes de cerrar la ruta en servidor, último punto válido al terminar en marcha), cálculo en tiempo real de distancia restante y desvío respecto a una ruta guía, envío por lotes cada 5 puntos o 12 segundos y cola offline persistente (`walk_tracker_offline_queue.json`).
- **`WalkTracker/Views/ContentView.swift`:** Interfaz SwiftUI en 4 pestañas (**En Ruta**, **Rutas**, **Estadísticas**, **Ajustes**) con mapa nativo `MapKit` (encuadre geográfico por bounding box real, trazado verde en vivo, ruta guía azul discontinua, reproductor paso a paso de recorridos guardados con control deslizante por puntos GPS, chinchetas de salida/meta/hitos), gestión directa de **Ruta en Activo**, apertura en Google Maps preservando el punto máximo de retorno en rutas de ida y vuelta y exportación/compartición GPX (`ShareLink`).
- **`WalkTracker/Views/CloudflareLoginSheet.swift`:** Inicio de sesión OTP con Gmail dentro de `WKWebView` para capturar `CF_Authorization` si no usas Service Token.
- **`WalkTracker/Intents/WalkSiriIntents.swift`:** Comandos de voz con Siri (`AppIntents`): *"Iniciar caminata en WalkTracker"*, *"Marcar hito en WalkTracker"*, *"Pausar caminata en WalkTracker"*, *"Finalizar caminata en WalkTracker"*.
- **`.github/workflows/build-ipa.yml` + `project.yml`:** Compilación automática en GitHub Actions (`macos-15` + `xcodegen`) que genera el artefacto `WalkTracker-unsigned.ipa` listo para instalar y firmar en tu iPhone con **SideStore**.

---

## Instalación y compilación sin Mac (GitHub Actions + SideStore)

1. Crea un repositorio nuevo en GitHub llamado `walk-tracker-ios` y clónalo en tu servidor.
2. Sincroniza este ZIP en el repositorio local y súbelo a GitHub:
   ```bash
   ./scripts/sync_from_zip.sh ~/Downloads/walk-tracker-ios-v11.zip /ruta/a/walk-tracker-ios \
     --commit "feat(v11): unificar diseño y versiones con Golf Caddy" \
     --push
   ```
3. Entra en la pestaña **Actions** de tu repositorio en GitHub → workflow **Build Unsigned iOS IPA (SideStore)** → descarga el artefacto **`WalkTracker-unsigned-ipa`**.
4. Descomprime `WalkTracker-unsigned.ipa` e instálalo desde **SideStore** en tu iPhone.
5. Abre **WalkTracker** en tu iPhone → pestaña **Ajustes** → configura la URL (`https://tracker.vicentemartinvega.com`) y tu Service Token de Cloudflare (o pulsa *Iniciar sesión con Gmail*) → pulsa **Guardar Token y Probar Conexión**.

## Tiempo activo y reproducción

El tiempo activo se acumula entre lecturas GPS válidas mientras se graba. Una pausa manual corta el tramo y deja el cronómetro fijo. Un intervalo superior a 30 segundos entre lecturas válidas también corta el tramo y se excluye del tiempo activo. Estar quieto con señal GPS sigue contando como tiempo activo.

iOS sigue grabando en segundo plano mientras recibe posiciones válidas de Core Location. Si se recupera una grabación tras cerrar la app, la primera lectura válida empieza un tramo. Una pausa manual se conserva al volver a abrir la app. Despliega primero el servidor PWA v11 para guardar y compartir los cortes.

En el mapa, el trazado continuo es el recorrido registrado. Los puntos grises señalan una interrupción entre dos posiciones conocidas. Si están a menos de 10 m se marca también el lugar con un círculo gris. Los enlaces entre tramos aportan cero metros al total. El reproductor avanza por los puntos GPS en su orden original y salta de un tramo a otro. El GPX exporta cada tramo por separado. Google Maps genera sus propias indicaciones a partir de una muestra de los puntos.

Las rutas antiguas conservan las métricas guardadas. Se señalan en el mapa y el GPX los huecos detectables por secuencia o, si no hay metadatos de tramo, por un salto de al menos 30 m tras al menos 60 segundos. Si faltan posiciones GPS, el camino intermedio de una ruta antigua sigue siendo desconocido.

## Ajustes y versiones

En **Ajustes**, la primera sección muestra **iOS instalada** y **PWA desplegada (servidor)**. Pulsa **Actualizar versiones** para consultar el servidor configurado. Si la consulta falla, aparece **Sin verificar**.
