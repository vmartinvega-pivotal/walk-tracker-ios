import AppIntents
import Foundation

struct StartWalkIntent: AppIntent {
    static var title: LocalizedStringResource = "Iniciar caminata en WalkTracker"
    static var description = IntentDescription("Empieza a grabar una nueva ruta a pie con GPS.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Nombre de la ruta")
    var routeName: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = await WalkTrackerManager.shared.startNewWalk(customName: routeName)
        if ok {
            return .result(dialog: "Caminata iniciada en WalkTracker. Grabando recorrido GPS.")
        }
        return .result(dialog: "No se pudo iniciar la caminata. Revisa la conexión con el servidor.")
    }
}

struct AddWalkWaypointIntent: AppIntent {
    static var title: LocalizedStringResource = "Marcar hito en caminata"
    static var description = IntentDescription("Guarda un punto de interés o hito en la ruta activa.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Etiqueta del hito")
    var label: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let isRec = await MainActor.run { WalkTrackerManager.shared.isRecording }
        guard isRec else {
            return .result(dialog: "No hay ninguna caminata activa en este momento.")
        }
        let tag = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Hito por voz"
        guard await WalkTrackerManager.shared.addWaypoint(label: tag) else {
            return .result(dialog: "Aún no hay un punto de la ruta para marcar el hito.")
        }
        return .result(dialog: "Hito guardado: \(tag).")
    }
}

struct TogglePauseWalkIntent: AppIntent {
    static var title: LocalizedStringResource = "Pausar o reanudar caminata"
    static var description = IntentDescription("Pausa o reanuda el cronómetro y el GPS de la ruta activa.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let isRec = await MainActor.run { WalkTrackerManager.shared.isRecording }
        guard isRec else {
            return .result(dialog: "No hay ninguna caminata activa para pausar.")
        }
        await WalkTrackerManager.shared.togglePause()
        let paused = await MainActor.run { WalkTrackerManager.shared.isPaused }
        let msg = paused ? "Caminata en pausa." : "Caminata reanudada."
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct FinishWalkIntent: AppIntent {
    static var title: LocalizedStringResource = "Finalizar caminata"
    static var description = IntentDescription("Guarda y cierra la ruta a pie actual en el servidor.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let isRec = await MainActor.run { WalkTrackerManager.shared.isRecording }
        guard isRec else {
            return .result(dialog: "No hay ninguna caminata activa.")
        }
        if let finished = await WalkTrackerManager.shared.finishActiveWalk() {
            return .result(dialog: "Ruta \(finished.name) guardada. Distancia total: \(finished.formattedDistance).")
        }
        return .result(dialog: "No se pudo finalizar la ruta. Inténtalo desde la app.")
    }
}

struct WalkTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWalkIntent(),
            phrases: [
                "Iniciar caminata en \(.applicationName)",
                "Empezar ruta con \(.applicationName)",
                "Grabar paseo en \(.applicationName)"
            ],
            shortTitle: "Iniciar caminata",
            systemImageName: "figure.walk"
        )
        AppShortcut(
            intent: AddWalkWaypointIntent(),
            phrases: [
                "Marcar hito en \(.applicationName)",
                "Guardar punto en \(.applicationName)"
            ],
            shortTitle: "Marcar hito",
            systemImageName: "mappin.and.ellipse"
        )
        AppShortcut(
            intent: TogglePauseWalkIntent(),
            phrases: [
                "Pausar caminata en \(.applicationName)",
                "Reanudar caminata en \(.applicationName)"
            ],
            shortTitle: "Pausar / Reanudar",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: FinishWalkIntent(),
            phrases: [
                "Finalizar caminata en \(.applicationName)",
                "Guardar ruta en \(.applicationName)"
            ],
            shortTitle: "Finalizar caminata",
            systemImageName: "flag.checkered"
        )
    }
}
