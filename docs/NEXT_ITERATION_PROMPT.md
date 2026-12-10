# Instrucciones permanentes de desarrollo e iteración

Este documento contiene las instrucciones permanentes para el desarrollo iterativo y sincronizado de dos proyectos complementarios:
1. **Walk Tracker PWA** (`walk-tracker-pwa-vX.zip`): aplicación web progresiva autoalojada en Docker (FastAPI + SQLite + HTML/Tailwind/Vanilla JS + Leaflet) diseñada para registrar rutas a pie desde iPhone/Safari con una sola mano, repetir rutas guardadas con guía visual y exportar recorridos en Google Maps y GPX.
2. **WalkTracker iOS** (`walk-tracker-ios-vY.zip`): aplicación nativa en SwiftUI (`iOS 17+`) con MapKit nativo, GPS continuo en segundo plano, cola offline persistente, autenticación Cloudflare Zero Trust y comandos de voz con Siri (`AppIntents`), generada con XcodeGen (`project.yml`) y compilada en GitHub Actions (`WalkTracker-unsigned.ipa`) para instalar en iPhone con SideStore.

Cuando el usuario solicite una nueva iteración, deberán leerse y aplicarse íntegramente las instrucciones de este documento junto con los nuevos objetivos proporcionados en el chat.

Todas las reglas de trabajo definidas a continuación son obligatorias, salvo modificación expresa por parte del usuario.

## Contexto y reglas de trabajo obligatorias

### A. Fuente de verdad y sincronización entre repositorios
1. **Inspección obligatoria de ambos ZIPs:** Lee toda la arquitectura, modelos, endpoints, esquema de BD, vistas e historial directamente desde ambos archivos ZIP adjuntos antes de escribir código, revisando especialmente:
   - En **PWA**: `README.md`, `docs/ITERATIONS.md`, `docs/NEXT_ITERATION_PROMPT.md`, `backend/main.py`, `backend/seed_demo.py`, `frontend/index.html`, `frontend/manifest.json`, `frontend/sw.js`, `deploy.sh`, `docker-compose.yml` y `scripts/sync_from_zip.sh`.
   - En **iOS**: `README.md`, `docs/ITERATIONS.md`, `docs/NEXT_ITERATION_PROMPT.md`, `project.yml`, `.github/workflows/build-ipa.yml`, `scripts/sync_from_zip.sh` y todos los archivos dentro de `WalkTracker/`.
2. **Contrato API compartido:** Mantén compatibilidad estricta entre los endpoints de `walk-tracker-pwa` (`/api/health`, `/api/routes`, `/api/routes/{id}`, `/api/routes/{id}/points`, `/api/routes/{id}/finish`, `/api/routes/{id}/gpx`, `/api/stats/summary`) y los modelos/cliente HTTP (`APIClient.swift`, `WalkModels.swift`) de `walk-tracker-ios`. Si un cambio modifica la API en PWA, actualiza iOS en la misma iteración (y viceversa).

3. **Sincronización de instrucciones:** Lee el fichero `docs/NEXT_ITERATION_PROMPT.md` de ambos repositorios. Si existen discrepancias, identifícalas y resuélvelas antes de implementar cambios, sin descartar silenciosamente ningún requisito. Consulta al usuario cuando exista una contradicción que requiera una decisión funcional o técnica.

### B. Reglas funcionales y de despliegue vigentes en Walk Tracker PWA (no romper)
- **Aislamiento Docker:** Mantener `name: walk-tracker`, puerto por defecto `8096`, red privada `frontend` y servicio `cloudflared` bajo `profiles: [public]` apuntando a `walk-tracker:8000`.
- **Migraciones SQLite:** Mantener compatibilidad hacia atrás (`ALTER TABLE` seguro en `init_db()`) para no perder rutas existentes al actualizar.
- **Sin API Keys de pago en mapas:** Mantener Leaflet + OpenStreetMap para visualización integrada en web y enlaces directos de direcciones (`https://www.google.com/maps/dir/...`) + descarga `.gpx` para Google Maps.
- **Idempotencia de puntos (`client_uuid`):** Mantener `INSERT OR IGNORE` por `client_uuid` en `route_points` para que los reintentos desde la cola offline (PWA e iOS) nunca dupliquen puntos ni distorsionen la distancia Haversine.

### C. Reglas técnicas vigentes en WalkTracker iOS (no romper)
- **Sin firma en CI:** Mantener `CODE_SIGNING_ALLOWED=NO` en `project.yml` y `.github/workflows/build-ipa.yml` para que GitHub Actions empaquete `WalkTracker-unsigned.ipa` sin certificados de pago y SideStore lo firme con Apple ID gratuito.
- **GPS en segundo plano y pantalla activa:** Mantener `UIBackgroundModes` (`location`), `allowsBackgroundLocationUpdates = true` durante la grabación activa y `UIApplication.shared.isIdleTimerDisabled` para evitar cortes cuando el iPhone se bloquea en el bolsillo.
- **Siri (`AppIntents`):** Mantener y ampliar los intents de voz (`StartWalkIntent`, `AddWalkWaypointIntent`, `TogglePauseWalkIntent`, `FinishWalkIntent`) junto con `WalkTrackerShortcuts`.
- **Cloudflare Access y offline:** Mantener el soporte de Cloudflare Service Token (`CF-Access-Client-Id` / `CF-Access-Client-Secret` en Keychain), captura de cookie `CF_Authorization` vía `WKWebView` y la cola offline persistente en disco (`walk_tracker_offline_queue.json`).

### D. Entregables obligatorios en tu respuesta (para AMBOS proyectos)

1. **Dos archivos ZIP autocontenidos listos para descargar** (con enlace de descarga directo generado con Python), incrementando la versión de cada uno (`walk-tracker-pwa-vX+1.zip` y `walk-tracker-ios-vY+1.zip`).

2. **Documentación actualizada dentro de cada ZIP:** Revisar `README.md` en ambos proyectos y actualizarlo cuando corresponda y `docs/ITERATIONS.md` obligatoriamente en ambos repositorios. Conservar `docs/NEXT_ITERATION_PROMPT.md` sin modificaciones.

3. **Comandos exactos de despliegue al final de la respuesta:** Devolver los dos comandos exactos usando `./scripts/sync_from_zip.sh` con sus flags correspondientes (`--commit`, `--push`, `--deploy` o `--clean` si aplica en PWA) para aplicar cada ZIP en su repositorio local. Usar la ruta de descarga `/mnt/c/Users/vegav/Downloads/<fichero zip>`, el destino `.` y el formato `./scripts/sync_from_zip.sh /mnt/c/Users/vegav/Downloads/<fichero zip> . --commit "<mensaje>" --push`, ajustando los flags al script de cada repositorio y al despliegue solicitado.

### E. Mantenimiento y continuidad de las instrucciones permanentes

1. **Conservación de requisitos:** Mantener todas las reglas funcionales, técnicas y de trabajo establecidas en iteraciones anteriores. No eliminar, resumir, sustituir ni modificar requisitos existentes sin autorización expresa del usuario.

2. **Actualización acumulativa:** Incorporar exclusivamente a `docs/ITERATIONS.md` las nuevas decisiones funcionales y técnicas, sus motivos y las decisiones anteriores que sustituyen. Este prompt es fijo y solo podrá modificarse por petición expresa del usuario.

3. **Prevención de regresiones:** Revisar que los nuevos cambios no rompan funcionalidades existentes ni decisiones adoptadas en iteraciones anteriores. No modificar funcionalidades ajenas a los objetivos solicitados, salvo cuando sea necesario para mantener la compatibilidad o el funcionamiento correcto, explicando dichos cambios al usuario.

4. **Sincronización documental:** Mantener `docs/NEXT_ITERATION_PROMPT.md` idéntico en ambos repositorios y sin cambios respecto al original autorizado. Verificarlo antes de empaquetar. Si hay discrepancias, consultar al usuario.

5. **Historial de desarrollo:** Leer íntegramente `docs/ITERATIONS.md` de ambos proyectos antes de implementar. Registrar de forma acumulativa los objetivos, cambios, motivos, decisiones vigentes o sustituidas, impacto en API y datos, validaciones y pendientes. No reescribir el historial ni inventar información ausente. Si una decisión histórica contradice una posterior, identificar cuál la sustituye; si no está claro, consultar al usuario.

6. **Separación de objetivos e instrucciones:** El usuario indica los objetivos de cada iteración en el apartado «Nuevos objetivos» del mensaje de arranque. Ese apartado admite texto libre. No incluir plantillas de objetivos ni peticiones temporales en este documento.

7. **Independencia del historial del chat:** Los ZIP entregados deben contener el código, la documentación y las instrucciones necesarias para continuar el desarrollo en una conversación nueva, sin depender de conversaciones anteriores.

8. **Información incompleta:** Si falta alguno de los ZIP, algún fichero obligatorio o información imprescindible para completar la iteración, comunicarlo al usuario. No inventar código preexistente, funcionalidades ni decisiones anteriores.

9. **Validación y transparencia:** Antes de entregar los ZIP, realizar las comprobaciones técnicas posibles y verificar su contenido. Informar expresamente de las pruebas realizadas, las que no hayan podido ejecutarse y cualquier limitación detectada. No afirmar que una compilación o prueba ha sido satisfactoria si no se ha ejecutado.

10. **Integridad y versiones:** Partir de ambos ZIP completos, conservar archivos ocultos, workflows y recursos, auditar las diferencias e incrementar las versiones de forma independiente. Verificar los ZIP y los comandos contra los scripts reales. Contrastar el nombre de cada ZIP con la versión interna, la versión y caché del cliente web cuando corresponda, y los valores que leen Ajustes desde `CFBundleVersion` y `/api/health`. Si se dispone del entorno y se solicita el despliegue, comprobar la versión del servidor desplegado en `/api/health` y registrar qué se verificó.

11. **Protección de datos:** Preservar bases de datos, rutas, configuración local y credenciales. Solicitar autorización antes de operaciones destructivas.

12. **Seguimiento de objetivos:** Informar de objetivos completados, parciales y pendientes, y registrar su estado en el historial.

## Ejecución de una nueva iteración

Lee «Nuevos objetivos» en el mensaje que acompaña a los ZIP. Identifica qué cambios corresponden a PWA, a iOS o a ambos a partir del contenido y del código. Si los objetivos afectan funcionalmente a un solo proyecto, aplica en el otro la sincronización que corresponda y entrega ambos ZIP según la sección D.

Aplicar conjuntamente dichos objetivos y todas las instrucciones permanentes de este documento.

Al finalizar, entregar ambos proyectos actualizados conforme a la sección D, garantizando que las instrucciones permanentes permanecen intactas y que el historial actualizado permite continuar la siguiente iteración.
