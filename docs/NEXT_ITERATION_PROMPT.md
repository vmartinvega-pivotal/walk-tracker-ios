# Prompt Maestro Compartido (Walk Tracker PWA + WalkTracker iOS)

Copia y pega el siguiente prompt en una nueva conversación adjuntando los últimos archivos ZIP de ambos proyectos (`walk-tracker-pwa-vX.zip` y `walk-tracker-ios-vY.zip`) para continuar el desarrollo sincronizado:

---

```markdown
Vamos a continuar con el desarrollo iterativo y sincronizado de dos proyectos complementarios adjuntos en esta conversación:
1. **Walk Tracker PWA** (`walk-tracker-pwa-vX.zip`): aplicación web progresiva autoalojada en Docker (FastAPI + SQLite + HTML/Tailwind/Vanilla JS + Leaflet) diseñada para registrar rutas a pie desde iPhone/Safari con una sola mano, repetir rutas guardadas con guía visual y exportar recorridos en Google Maps y GPX.
2. **WalkTracker iOS** (`walk-tracker-ios-vY.zip`): aplicación nativa en SwiftUI (`iOS 17+`) con MapKit nativo, GPS continuo en segundo plano, cola offline persistente, autenticación Cloudflare Zero Trust y comandos de voz con Siri (`AppIntents`), generada con XcodeGen (`project.yml`) y compilada en GitHub Actions (`WalkTracker-unsigned.ipa`) para instalar en iPhone con SideStore.

### Contexto y reglas de trabajo obligatorias

#### A. Fuente de verdad y sincronización entre repositorios
1. **Inspección obligatoria de ambos ZIPs:** Lee toda la arquitectura, modelos, endpoints, esquema de BD, vistas e historial directamente desde ambos archivos ZIP adjuntos antes de escribir código, revisando especialmente:
   - En **PWA**: `README.md`, `docs/ITERATIONS.md`, `docs/NEXT_ITERATION_PROMPT.md`, `backend/main.py`, `backend/seed_demo.py`, `frontend/index.html`, `frontend/manifest.json`, `frontend/sw.js`, `deploy.sh`, `docker-compose.yml` y `scripts/sync_from_zip.sh`.
   - En **iOS**: `README.md`, `docs/ITERATIONS.md`, `docs/NEXT_ITERATION_PROMPT.md`, `project.yml`, `.github/workflows/build-ipa.yml`, `scripts/sync_from_zip.sh` y todos los archivos dentro de `WalkTracker/`.
2. **Contrato API compartido:** Mantén compatibilidad estricta entre los endpoints de `walk-tracker-pwa` (`/api/health`, `/api/routes`, `/api/routes/{id}`, `/api/routes/{id}/points`, `/api/routes/{id}/finish`, `/api/routes/{id}/gpx`, `/api/stats/summary`) y los modelos/cliente HTTP (`APIClient.swift`, `WalkModels.swift`) de `walk-tracker-ios`. Si un cambio modifica la API en PWA, actualiza iOS en la misma iteración (y viceversa).

#### B. Reglas funcionales y de despliegue vigentes en Walk Tracker PWA (no romper)
- **Aislamiento Docker:** Mantener `name: walk-tracker`, puerto por defecto `8096`, red privada `frontend` y servicio `cloudflared` bajo `profiles: [public]` apuntando a `walk-tracker:8000`.
- **Migraciones SQLite:** Mantener compatibilidad hacia atrás (`ALTER TABLE` seguro en `init_db()`) para no perder rutas existentes al actualizar.
- **Sin API Keys de pago en mapas:** Mantener Leaflet + OpenStreetMap para visualización integrada en web y enlaces directos de direcciones (`https://www.google.com/maps/dir/...`) + descarga `.gpx` para Google Maps.
- **Idempotencia de puntos (`client_uuid`):** Mantener `INSERT OR IGNORE` por `client_uuid` en `route_points` para que los reintentos desde la cola offline (PWA e iOS) nunca dupliquen puntos ni distorsionen la distancia Haversine.

#### C. Reglas técnicas vigentes en WalkTracker iOS (no romper)
- **Sin firma en CI:** Mantener `CODE_SIGNING_ALLOWED=NO` en `project.yml` y `.github/workflows/build-ipa.yml` para que GitHub Actions empaquete `WalkTracker-unsigned.ipa` sin certificados de pago y SideStore lo firme con Apple ID gratuito.
- **GPS en segundo plano y pantalla activa:** Mantener `UIBackgroundModes` (`location`), `allowsBackgroundLocationUpdates = true` durante la grabación activa y `UIApplication.shared.isIdleTimerDisabled` para evitar cortes cuando el iPhone se bloquea en el bolsillo.
- **Siri (`AppIntents`):** Mantener y ampliar los intents de voz (`StartWalkIntent`, `AddWalkWaypointIntent`, `TogglePauseWalkIntent`, `FinishWalkIntent`) junto con `WalkTrackerShortcuts`.
- **Cloudflare Access y offline:** Mantener el soporte de Cloudflare Service Token (`CF-Access-Client-Id` / `CF-Access-Client-Secret` en Keychain), captura de cookie `CF_Authorization` vía `WKWebView` y la cola offline persistente en disco (`walk_tracker_offline_queue.json`).

#### D. Entregables obligatorios en tu respuesta (para AMBOS proyectos)
1. **Dos archivos ZIP autocontenidos listos para descargar** (con enlace de descarga directo generado con Python), incrementando la versión de cada uno (`walk-tracker-pwa-vX+1.zip` y `walk-tracker-ios-vY+1.zip`).
2. **Documentación actualizada dentro de cada ZIP:** Actualizar `README.md`, `docs/ITERATIONS.md` (registrando los cambios de esta iteración) y `docs/NEXT_ITERATION_PROMPT.md` en ambos repositorios.
3. **Comandos exactos de despliegue al final de la respuesta:** Devolver los dos comandos exactos usando `./scripts/sync_from_zip.sh` con sus flags correspondientes (`--commit`, `--push`, `--deploy` o `--clean` si aplica en PWA) para aplicar cada ZIP en su repositorio local.

---

### Objetivos de esta nueva iteración:

**En Walk Tracker PWA:**
- [Añade aquí los cambios de PWA, o escribe "Sin cambios funcionales en PWA salvo sincronización si aplica"]

**En WalkTracker iOS:**
- [Añade aquí los cambios para iOS]
```
