# Registro de Iteraciones y Decisiones de Diseño (WalkTracker iOS)

## Cómo interpretar y mantener este historial

Registro acumulativo. Conserva las entradas originales y ambos historiales cuando difieran. Las decisiones posteriores sustituyen a las anteriores cuando el cambio está documentado. Usa el código y los archivos de cada ZIP para verificar el estado real de su versión. Registra pruebas, motivos y resultados solo cuando consten.

### Contexto según el historial iOS disponible

- La última entrada registra **iOS v9** y menciona **PWA v8** como versión a desplegar. Son referencias históricas. Verifica las versiones de los ZIP y del servidor por separado.
- La iteración 3 endurece el filtro GPS inicial. La iteración 7 limita la confirmación de dos lecturas a la reanudación tras una parada real y refuerza el envío idempotente antes de finalizar. La iteración 4 documenta el respaldo offline y la iteración 5 corrige la compilación de ese flujo.
- La iteración 6 fija la URL por defecto y el respaldo de Estadísticas. Las iteraciones 8 y 9 documentan las versiones en Ajustes. La iteración 9 sustituye el formato de iOS de la 8 y vuelve a consultar el servidor al abrir Ajustes.
- A partir de esta revisión, `docs/NEXT_ITERATION_PROMPT.md` permanece fijo salvo autorización expresa. Los objetivos de cada iteración se indican en el chat.

### Formato para futuras entradas

```markdown
## Iteración N — Título (PWA vX / iOS vY)
- Objetivos:
- Qué se hizo:
- Por qué / decisiones y alternativas relevantes:
- Decisiones anteriores sustituidas (si aplica):
- Impacto en API, datos y compatibilidad:
- Validaciones realizadas y resultados:
- Validaciones no realizadas y limitaciones:
- Pendientes:
```

Si un apartado no aplica o no se conoce, indicarlo expresamente. Registrar también las iteraciones de sincronización sin cambios funcionales.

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

---

## Iteración 3 — Filtro anti-deriva GPS en reposo y gestión completa en pestaña Rutas (`v3`)
- **Qué se hizo:**
  1. **Eliminación de distancia fantasma estando quieto (`WalkTrackerManager.swift`):**
     - Endurecido el umbral de precisión horizontal de `35m` a `20m`, ignorando lecturas cacheadas antiguas (`> 12s`) y subiendo `distanceFilter` a `4.0m`.
     - Implementado umbral dinámico de desplazamiento mínimo (`max(6.0m, 0.65 * horizontalAccuracy)`), filtro de velocidad nula (`speed < 0.45 m/s` con `< 12m`), filtro de picos imposibles (`> 7.5 m/s`) y confirmación de movimiento real mediante 2 lecturas consistentes fuera del radio anterior antes de sumar metros.
     - Mantenido `lastAcceptedLocation` al reanudar tras una pausa y priorizada la distancia suavizada del cliente frente a recálculos intermedios del servidor para evitar oscilaciones (`30m → 7m`).
  2. **Gestión de ruta activa y acciones con confirmación en `RoutesHistoryTabView` (`ContentView.swift`):**
     - Añadida tarjeta destacada **«Ruta en Activo»** en la parte superior de la pestaña **Rutas** cuando existe una caminata grabando o en pausa, mostrando distancia/tiempo en vivo y botones directos para **Pausar / Reanudar**, **Finalizar** (previa confirmación) y **Eliminar** (previa confirmación).
     - Añadidos botones directos y swipe actions en cada ruta guardada para **Seguir ruta** (previa confirmación) y **Borrar** (previa confirmación), tanto en la lista principal como dentro de `RouteDetailSheetView`.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"3"` en `project.yml`.

---

## Iteración 4 — Corrección del flujo de Finalizar ruta, respaldo offline y reseteo limpio (`v4`)
- **Qué se hizo:**
  1. **Cierre fiable de la ruta activa (`WalkTrackerManager.swift`):**
     - Añadido estado `@Published var isFinishing` con bloqueo anti-doble pulsación e indicador visual (`Guardando...`) en los botones **Finalizar** tanto de la pestaña **En Ruta** como de la tarjeta **Ruta en Activo** en **Rutas**.
     - Añadido respaldo automático en `finishActiveWalk`: si `POST /api/routes/{id}/finish` falla por un microcorte o proxy, reintenta mediante `PATCH /api/routes/{id}` (`status: "completed"`) y, si el dispositivo está sin cobertura, encola una operación `"finish"` en `walk_tracker_offline_queue.json` cerrando igualmente la sesión activa local para devolver la pantalla **En Ruta** al estado inicial lista para iniciar una nueva caminata.
     - Ampliado `cleanupRecordingSession(clearGuide: true)` para limpiar también la ruta guía seleccionada, los puntos previos y los campos de entrada al finalizar o descartar una caminata.
  2. **Fiabilidad de botones y diálogos en iOS (`ContentView.swift`):**
     - Sustituido `.confirmationDialog` por `.alert` en la confirmación de finalizar ruta dentro de `RoutesHistoryTabView` (evitando bloqueos de presentación dentro de `List` en iOS) y cambiado `.buttonStyle(.plain)` a `.buttonStyle(.borderless)` en la fila de acciones de la ruta activa.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"4"` en `project.yml`.


---

## Iteración 5 — Corrección de compilación Swift (`String?` → `String`) en `WalkTrackerManager.swift` (`v5`)
- **Qué se hizo:**
  1. Corregido el inferido de tipo en `WalkTrackerManager.finishActiveWalk()` (`WalkTracker/Services/WalkTrackerManager.swift:252`), declarando `nameToSend: String` de forma explícita y no opcional (`(cleanName?.isEmpty == false) ? (cleanName ?? route.name) : route.name`) para cumplir con las firmas de `enqueueOfflineFinish` y `RouteSummaryDTO`.
  2. Incrementado `CURRENT_PROJECT_VERSION` a `"5"` en `project.yml`.


---

## Iteración 6 — URL por defecto `tracker.vicentemartinvega.com` y corrección de carga en Estadísticas (`v6`)
- **Qué se hizo:**
  1. **URL por defecto actualizada (`APIClient.swift` y `ContentView.swift`):** Cambiada la URL predeterminada en instalaciones limpias de `https://rutas.vicentemartinvega.com` a `https://tracker.vicentemartinvega.com`.
  2. **Fin del bloqueo «Cargando estadísticas...» (`WalkTrackerManager.swift` y `ContentView.swift`):**
     - Añadidos `@Published var isLoadingStats` y `@Published var statsErrorMessage` en `WalkTrackerManager.refreshStats()` para capturar fallos de red, errores HTTP o expiración de Cloudflare Access sin silenciarlos.
     - Actualizada `StatsTabView` para mostrar estado vacío claro o tarjeta de error con botón **Reintentar conexión** cuando la petición falla, calcular métricas locales de respaldo a partir de `tracker.routes` si ya están cargadas y renderizar el listado de **Últimas Caminatas**.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"6"` en `project.yml`.

---

## Iteración 7 — Preservación íntegra del tramo de vuelta, encuadre exacto y reproductor paso a paso (`v7`)
- **Qué se hizo:**
  1. **Garantía de envío íntegro de todos los puntos antes de finalizar (`WalkTrackerManager.swift`):**
     - Al pulsar **Finalizar**, ahora se fija el punto GPS final exacto si el usuario se ha desplazado respecto al último punto grabado, se vacían los buffers pendientes y se verifica contra `GET /api/routes/{id}` que el servidor tenga el mismo número de puntos que la grabación local; si algún lote intermedio del tramo de vuelta se perdió por un microcorte de red, se reenvía el trazado completo de forma idempotente (`client_uuid`) antes de cerrar la ruta.
     - Protegido `resumeExistingRecordingIfNeeded` para no sobrescribir una grabación activa local con una versión anterior del servidor mientras haya puntos pendientes de subida.
     - Ajustada la confirmación anti-deriva (`recordLocationPoint`) para exigir doble lectura únicamente al reanudar tras una parada real (`dt > 8s`), evitando descartar puntos legítimos al caminar de vuelta por la acera contraria.
  2. **Reproducción fiel de rutas de ida y vuelta y encuadre real en `MapKit` (`ContentView.swift` y `WalkModels.swift`):**
     - Añadida ordenación/deduplicación canónica (`orderedCanonical()`) por `seq` y `recorded_at` en los puntos de ruta y ruta guía.
     - Sustituido `position = .automatic` en `RouteMapView` por un cálculo explícito de región geográfica (`MKCoordinateRegion`) con margen del 35 % sobre el bounding box completo de todos los puntos, evitando recortes o distorsiones cuando la ida y la vuelta discurren en paralelo por aceras opuestas.
     - Añadido **Reproductor del Recorrido** interactivo dentro de `RouteDetailSheetView` con botón **Reproducir ruta / Pausar**, barra deslizante temporal (`Slider`), marcador móvil de posición y trazado completo de referencia para visualizar paso a paso el camino de ida y el regreso por la otra acera.
     - Mejorado `openInGoogleMaps` para incluir explícitamente el punto más alejado del origen (punto de giro/retorno) dentro de los waypoints muestreados, evitando que Google Maps colapse una ruta de ida y vuelta en una línea recta entre origen y destino.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"7"` en `project.yml`.


---

## Iteración 8 — Unificación de cabeceras inline y versiones desplegadas en Ajustes (`v8`)
- **Qué se hizo:**
  1. **Consistencia visual en cabeceras de navegación (`ContentView.swift`):**
     - Configurado `.navigationBarTitleDisplayMode(.inline)` en **Rutas** (`RoutesHistoryTabView`) y **Ajustes** (`SettingsTabView`) para mantener exactamente la misma franja compacta y centrada debajo de la barra superior (`WalkTracker` + estado `Online`/`Offline`) que tienen **En Ruta** y **Estadísticas**.
     - Cambiado el título de la pestaña de rutas de `"Mis Rutas (N)"` a `"Mis Rutas"` limpio (manteniendo el contador en el encabezado de sección `"Rutas Guardadas (N)"`).
  2. **Versiones desplegadas de iOS y PWA en Ajustes (`ContentView.swift`, `APIClient.swift`, `WalkTrackerManager.swift`):**
     - Añadida la sección **«Versiones Desplegadas»** en **Ajustes** mostrando la versión local de **WalkTracker iOS** (`v8 (1.0.0)` leída desde `Bundle.main`) y la versión remota de **Walk Tracker PWA** (`v7`) obtenida desde `/api/health`.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"8"` en `project.yml`.


---

## Iteración 9 — Formato limpio de versiones desplegadas (`v9`) y refresco automático en Ajustes
- **Qué se hizo:**
  1. **Formato limpio de versión iOS (`ContentView.swift`):** Simplificado `iosDeployedVersionText` para mostrar exclusivamente `v9` (`v\(CFBundleVersion)`) sin añadir `(1.0.0)` al lado, quedando alineado visualmente con el formato `v8` de **Walk Tracker PWA**.
  2. **Refresco automático de versión PWA al abrir Ajustes (`ContentView.swift`):** Actualizado el modificador `.task` de `SettingsTabView` para consultar siempre `checkConnectionAndRefresh()` al entrar en la pestaña **Ajustes**, garantizando que tras desplegar `walk-tracker-pwa-v8` se actualice inmediatamente de `"Conectado (pendiente desplegar PWA v8)"` a `"v8"` sin reiniciar la app.
  3. Incrementado `CURRENT_PROJECT_VERSION` a `"9"` en `project.yml`.

---

## Iteración 10 — Tiempo activo y reproducción por tramos (PWA v10 / iOS v10)

- **Objetivos.** Corregir el tiempo y los metros atribuidos a pausas o cortes de GPS y reproducir el recorrido guardado sin convertir huecos en tramos caminados.
- **Contrato compartido.** Los puntos aceptan `segment_id` opcional y el detalle devuelve `break_before` en la ruta y sus puntos guía. Se ordena por secuencia y captura, con el ID como último criterio en SQLite. El servidor omite enlaces entre tramos o entre números de secuencia no consecutivos al recalcular metros. El GPX usa un `trkseg` por tramo. Los reintentos conservan el UUID y un lote atrasado no reduce el tiempo acumulado ni sobrescribe la duración de una ruta cerrada.
- **Criterio de medición.** Se acumula tiempo entre lecturas válidas dentro de un bloque de grabación. Se excluyen pausas explícitas, tiempo sin proceso activo al recuperar y separaciones de más de 30 s entre lecturas válidas. Este umbral admite demoras cortas y evita colgar metros o tiempo de un intervalo largo sin evidencia. No es detección automática de reposo. Se usa Haversine con radio de 6.371 km y el filtrado de deriva se mantiene antes de registrar cada punto.
- **Compatibilidad.** Migración aditiva de SQLite con `segment_id` nullable. El detalle y GPX pueden señalar huecos históricos sin editar las métricas completadas. Sin metadatos, se considera indicio un salto de 30 m o más tras 60 s o más. Este criterio solo afecta a la visualización y el GPX. Los puntos sin capturar no son recuperables.
- **Versiones.** Los dos ZIP de entrada llevaban v9 en el nombre. El de PWA todavía devolvía v8 en la API, mostraba v8 en la web y usaba caché v8. Esta entrega alinea todo en v10. Ambos scripts de empaquetado toman la versión del código o de `project.yml` y rechazan una versión explícita distinta. El de PWA comprueba cabecera y caché. Los empaquetadores excluyen el `.env` local. El prompt permanente se conserva byte a byte.
- **iOS.** El motor lee todos los puntos entregados por Core Location y conserva su hora de captura. Al pausar, recuperar una ruta o detectar un silencio superior a 30 s, se marca un tramo nuevo y se descarta la posición anterior como referencia de distancia. Al finalizar en pausa no añade un punto final. Los hitos siguen disponibles y pueden marcar la última posición registrada durante la pausa. El mapa y el reproductor mantienen los tramos disjuntos y muestran los huecos en gris.
- **Decisión sustituida.** Conservar `lastAcceptedLocation` para unir la reanudación, según la iteración 3, podía sumar desplazamientos ocurridos en pausa. La primera lectura válida pasa a ser el ancla sin metros de un tramo nuevo. Se conserva el filtro de dos lecturas para cambios dudosos dentro del tramo. La cola escribe los lotes antes del envío y la comprobación de cierre compara UUID además de reenviar puntos pendientes.
- **Validación.** Pruebas HTTP con FastAPI y SQLite sobre migración de v9, trazados por tramos, guías, cálculo de distancia y velocidad, reintentos, lotes fuera de orden, recuperación de secuencias, estadísticas y GPX. Prueba de la lógica web en Node con GPS, DOM y Leaflet simulados y un servidor FastAPI real, incluyendo pausa, recarga, página oculta, corte del GPS, cierre offline y reproducción.
- **Pendientes.** Falta validar en Safari/iPhone con GPS real y compilar y ejecutar iOS con Xcode/MapKit. El servidor de producción y la distribución de iOS se actualizan después de aplicar los ZIP.

---

## Iteración 11 — Diseño compartido con Golf Caddy (PWA v11 / iOS v11)

- Se adapta Golf Caddy v32, referencia visual facilitada por el usuario en «IOS - GOLF». PWA clara, iOS oscura, acentos de verde bosque, superficies neutras y colores reservados para estados. Tipografía y estadísticas con cifras más visibles.
- Ajustes iOS abre con «Versiones», «iOS instalada», «PWA desplegada (servidor)» y «Actualizar versiones». La verificación usa solo `/api/health`, sin caché local. Se distingue «Sin verificar» de «No informada». Los controles de servidor, Cloudflare y Siri se mantienen disponibles.
- PWA añade una pestaña Ajustes con las mismas filas de Golf Caddy web. `/api/health` añade `ios_release` para identificar la versión iOS de la entrega. El valor real instalado sigue leyéndose de `CFBundleVersion` en la app nativa.
- Los flujos de grabación, reproducción, GPX y estadísticas conservan el contrato de v10. El prompt fijo se conserva sin cambios.
- Validación local con FastAPI, SQLite y JavaScript simulado para el flujo de grabación, el visor y la consulta de versiones en PWA. Pendiente comprobar la apariencia en Safari y compilar iOS con Xcode.
