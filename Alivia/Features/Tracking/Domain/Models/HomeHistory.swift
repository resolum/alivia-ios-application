import Foundation

enum HistoryCategory: String, CaseIterable, Sendable {
    case actions = "Acciones", alerts = "Alertas", connection = "Conexión"
}

enum HistoryTone: Sendable { case neutral, success, warning, danger }

struct HistoryDevice: Sendable {
    let id: Int64
    let alias: String
    let type: String?
}

struct HistoryEvent: Identifiable, Sendable {
    let id: String
    let type: String
    let severity: String?
    let result: String?
    let action: String?
    let deviceId: Int64?
    let occurredAt: Date
    let batteryPct: Int?
    let detail: String?
    let commandId: String?

    func describe(device: HistoryDevice?) -> HistoryEntry {
        let name = device?.alias ?? "Dispositivo"
        switch type {
        case "COMMAND_REQUESTED":
            return HistoryEntry(event: self, title: "Comando de voz reconocido",
                                subtitle: [Self.verb(action), device?.alias].compactMap { $0 }.joined(separator: " · "),
                                category: .actions, tone: .neutral, device: device)
        case "COMMAND_RESULT" where result == "SUCCESS":
            return HistoryEntry(event: self, title: "\(name) \(Self.participle(action, device: device))",
                                subtitle: detail ?? "Por comando de voz", category: .actions, tone: .success, device: device)
        case "COMMAND_RESULT":
            return HistoryEntry(event: self, title: "No se pudo \(Self.verb(action)?.lowercased() ?? "accionar") \(name.lowercased())",
                                subtitle: result == "FAILED_TIMEOUT" ? "El actuador no respondió a tiempo" : "El actuador informó una falla",
                                category: .actions, tone: .warning, device: device)
        case "COMMAND_REJECTED":
            return HistoryEntry(event: self, title: "Orden no ejecutada", subtitle: detail ?? "El dispositivo no está disponible",
                                category: .actions, tone: .warning, device: device)
        case "LOW_BATTERY":
            return HistoryEntry(event: self, title: "Batería baja · \(name)", subtitle: batteryPct.map { "Queda \($0) %" } ?? "Conviene cargarlo",
                                category: .alerts, tone: .warning, device: device)
        case "DEVICE_FAILURE":
            return HistoryEntry(event: self, title: "Falla en \(name)", subtitle: detail ?? "Se avisó a la familia",
                                category: .alerts, tone: .danger, device: device)
        case "HELP_REQUESTED":
            return HistoryEntry(event: self, title: "Pedido de ayuda", subtitle: "Se avisó a la familia",
                                category: .alerts, tone: .danger, device: device)
        case "DEVICE_RECOVERED":
            return HistoryEntry(event: self, title: "\(name) volvió a responder", subtitle: "Conexión restablecida",
                                category: .connection, tone: .success, device: device)
        case "DEVICE_DISCONNECTED":
            return HistoryEntry(event: self, title: "\(name) sin conexión", subtitle: "Dejó de reportar",
                                category: .connection, tone: .warning, device: device)
        case "EDGE_DISCONNECTED":
            return HistoryEntry(event: self, title: "Se perdió la conexión del hogar", subtitle: "El equipo central dejó de reportar",
                                category: .connection, tone: .danger, device: device)
        case "EDGE_RECONNECTED":
            return HistoryEntry(event: self, title: "Conexión del hogar restablecida", subtitle: "El equipo central volvió a reportar",
                                category: .connection, tone: .success, device: device)
        default:
            return HistoryEntry(event: self, title: detail ?? "Evento del hogar", subtitle: name,
                                category: .actions, tone: .neutral, device: device)
        }
    }

    private static func verb(_ action: String?) -> String? {
        switch action?.lowercased() { case "on": "Encender"; case "off": "Apagar"; case "open": "Abrir"; case "close": "Cerrar"; default: nil }
    }

    private static func participle(_ action: String?, device: HistoryDevice?) -> String {
        let feminine = ["LIGHT", "DOOR", "WINDOW", "CURTAIN"].contains(device?.type ?? "")
        switch action?.lowercased() {
        case "on": return feminine ? "encendida" : "encendido"
        case "off": return feminine ? "apagada" : "apagado"
        case "open": return feminine ? "abierta" : "abierto"
        case "close": return feminine ? "cerrada" : "cerrado"
        default: return "actualizado"
        }
    }
}

struct HistoryEntry: Identifiable, Sendable {
    let event: HistoryEvent
    let title: String
    let subtitle: String
    let category: HistoryCategory
    let tone: HistoryTone
    let device: HistoryDevice?
    var id: String { "\(event.type)-\(event.id)" }
}

func mergeHistory(current: [HistoryEvent], incoming: [HistoryEvent], max: Int = 200) -> [HistoryEvent] {
    var seen = Set<String>()
    return (incoming + current).sorted { $0.occurredAt > $1.occurredAt }.filter {
        seen.insert("\($0.type)-\($0.id)").inserted
    }.prefix(max).map { $0 }
}
