import Foundation

nonisolated private struct HistoryEventDto: Decodable {
    let eventId: String?
    let type: String?
    let severity: String?
    let result: String?
    let deviceId: Int64?
    let occurredAt: String?
    let commandId: String?
    let action: String?
    let batteryPct: Int?
    let detail: String?

    func domain() -> HistoryEvent? {
        guard let eventId, let type, let occurredAt,
              let date = ISO8601DateFormatter.aliviaFractional.date(from: occurredAt)
                ?? ISO8601DateFormatter.alivia.date(from: occurredAt) else { return nil }
        return HistoryEvent(id: eventId, type: type, severity: severity, result: result, action: action,
                            deviceId: deviceId, occurredAt: date, batteryPct: batteryPct, detail: detail, commandId: commandId)
    }
}

nonisolated private struct RecentEventsDto: Decodable { let items: [HistoryEventDto]? }
nonisolated private struct HomeStatusDto: Decodable {
    struct DeviceDto: Decodable { let deviceId: Int64?; let alias: String?; let type: String? }
    let devices: [DeviceDto]?
}
nonisolated private struct LiveMessageDto: Decodable { let kind: String?; let event: HistoryEventDto? }

private extension ISO8601DateFormatter {
    nonisolated(unsafe) static let alivia = ISO8601DateFormatter()
    nonisolated(unsafe) static let aliviaFractional: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }()
}

enum HomeHistoryService {
    static func recent(personId: Int64) async -> NetworkResult<[HistoryEvent]> {
        let result: NetworkResult<RecentEventsDto> = await BaseRepository.safeCall {
            try await SharedModule.apiClient.send("GET", "api/v1/assisted-persons/\(personId)/events/recent?limit=100")
        }
        return result.map { ($0.items ?? []).compactMap { $0.domain() } }
    }

    static func devices(personId: Int64) async -> NetworkResult<[HistoryDevice]> {
        let result: NetworkResult<HomeStatusDto> = await BaseRepository.safeCall {
            try await SharedModule.apiClient.send("GET", "api/v1/assisted-persons/\(personId)/devices/status")
        }
        return result.map { dto in (dto.devices ?? []).compactMap { item in
            guard let id = item.deviceId else { return nil }
            return HistoryDevice(id: id, alias: item.alias?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Dispositivo", type: item.type)
        }}
    }

    static func live(personId: Int64) -> AsyncThrowingStream<HistoryEvent, Error> {
        AsyncThrowingStream { continuation in
            var components = URLComponents(url: AppConfig.apiBaseURL, resolvingAgainstBaseURL: false)
            let secureWebSocket = components?.scheme == "https"
            components?.scheme = secureWebSocket ? "wss" : "ws"
            components?.path = "/ws/v1/assisted-persons/\(personId)/events"
            guard let url = components?.url else { continuation.finish(throwing: APIError.transport); return }
            var request = URLRequest(url: url)
            if let token = SharedModule.tokenStore.accessToken { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let task = URLSession.shared.webSocketTask(with: request)
            task.resume()
            let reader = Task {
                do {
                    while !Task.isCancelled {
                        let message = try await task.receive()
                        guard case .string(let text) = message, text != "pong", let data = text.data(using: .utf8),
                              let dto = try? JSONDecoder().decode(LiveMessageDto.self, from: data),
                              let event = dto.event?.domain() else { continue }
                        continuation.yield(event)
                    }
                } catch { if !Task.isCancelled { continuation.finish(throwing: error) } }
            }
            continuation.onTermination = { _ in reader.cancel(); task.cancel(with: .normalClosure, reason: nil) }
        }
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
