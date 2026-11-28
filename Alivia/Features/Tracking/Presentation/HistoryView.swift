import Observation
import SwiftUI

@MainActor @Observable
final class HistoryViewModel {
    private(set) var loading = true
    private(set) var error: String?
    private(set) var person: AssistedPerson?
    private(set) var events: [HistoryEvent] = []
    private(set) var devices: [Int64: HistoryDevice] = [:]
    private(set) var live = false
    var filter: HistoryCategory?
    private var task: Task<Void, Never>?

    var entries: [HistoryEntry] {
        events.map { $0.describe(device: $0.deviceId.flatMap { devices[$0] }) }.filter { filter == nil || $0.category == filter }
    }

    func start() {
        guard task == nil else { return }
        task = Task { await run() }
    }

    func stop() { task?.cancel(); task = nil; live = false }

    func refresh() async {
        guard let id = person?.id else { return }
        await reload(id)
    }

    private func run() async {
        guard case .success(let people) = await CareNetworkService.assistedPersons(), let selected = people.first else {
            loading = false; error = "No encontramos una persona asistida en tu red de cuidado."; return
        }
        person = selected
        var delay: UInt64 = 2
        while !Task.isCancelled {
            await reload(selected.id)
            do {
                live = true
                for try await event in HomeHistoryService.live(personId: selected.id) {
                    events = mergeHistory(current: events, incoming: [event])
                    delay = 2
                }
            } catch { live = false }
            live = false
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 30)
        }
    }

    private func reload(_ id: Int64) async {
        async let history = HomeHistoryService.recent(personId: id)
        async let knownDevices = HomeHistoryService.devices(personId: id)
        switch await history {
        case .success(let values): events = mergeHistory(current: events, incoming: values); error = nil
        case .error(let message, _): error = message
        }
        if case .success(let values) = await knownDevices { devices = Dictionary(uniqueKeysWithValues: values.map { ($0.id, $0) }) }
        loading = false
    }
}

struct HistoryView: View {
    let onOpenNotifications: () -> Void
    @State private var viewModel = HistoryViewModel()

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Historial", subtitle: viewModel.person.map { "Hogar de \($0.firstName)" }, onOpenProfile: onOpenNotifications)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Todos", selected: viewModel.filter == nil) { viewModel.filter = nil }
                    ForEach(HistoryCategory.allCases, id: \.self) { category in
                        chip(category.rawValue, selected: viewModel.filter == category) { viewModel.filter = category }
                    }
                    Pill(text: viewModel.live ? "En vivo" : "Reconectando", container: AliviaColor.surfaceMuted,
                         content: AliviaColor.inkMuted, dot: viewModel.live ? AliviaColor.tealDark : AliviaColor.inkMuted)
                }.padding(.horizontal, 16)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let error = viewModel.error { ErrorBanner(message: error) }
                    if viewModel.loading { LoadingView() }
                    else if viewModel.entries.isEmpty { emptyState }
                    else { ForEach(grouped, id: \.day) { group in
                        SectionLabel(text: group.day)
                        ForEach(group.entries) { row($0) }
                    }}
                }.padding(16)
            }.refreshable { await viewModel.refresh() }
        }
        .background(AliviaColor.background)
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var grouped: [(day: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: viewModel.entries) { entry -> String in
            if calendar.isDateInToday(entry.event.occurredAt) { return "HOY" }
            if calendar.isDateInYesterday(entry.event.occurredAt) { return "AYER" }
            return "ANTERIORES"
        }
        return ["HOY", "AYER", "ANTERIORES"].compactMap { key in groups[key].map { (key, $0) } }
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).font(AliviaFont.labelMedium).foregroundStyle(selected ? Color.white : AliviaColor.navy)
            .padding(.horizontal, 16).padding(.vertical, 9).background(selected ? AliviaColor.navy : AliviaColor.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AliviaColor.outline)) }.buttonStyle(.plain)
    }

    private func row(_ entry: HistoryEntry) -> some View {
        AliviaCard { HStack(spacing: 12) {
            Image(systemName: icon(entry)).foregroundStyle(tint(entry.tone)).frame(width: 40, height: 40)
                .background(tint(entry.tone).opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(AliviaFont.titleSmall).foregroundStyle(AliviaColor.navy)
                Text(entry.subtitle).font(AliviaFont.bodySmall).foregroundStyle(AliviaColor.inkMuted)
            }
            Spacer()
            Text(entry.event.occurredAt.formatted(date: .omitted, time: .shortened)).font(AliviaFont.labelSmall).foregroundStyle(AliviaColor.inkMuted)
        }}
    }

    private func icon(_ entry: HistoryEntry) -> String {
        switch entry.event.type { case "HELP_REQUESTED": "bell.badge"; case "LOW_BATTERY": "battery.25"; case "DEVICE_DISCONNECTED", "EDGE_DISCONNECTED": "wifi.slash"; case "DEVICE_RECOVERED", "EDGE_RECONNECTED": "wifi"; default: entry.device?.type == "LIGHT" ? "lightbulb" : "sensor" }
    }
    private func tint(_ tone: HistoryTone) -> Color { switch tone { case .success: AliviaColor.tealDark; case .warning: AliviaColor.warning; case .danger: AliviaColor.danger; case .neutral: AliviaColor.navy } }
    private var emptyState: some View { ComingSoonView(icon: "clock.arrow.circlepath", title: "Aún no hay acciones registradas", description: "Cada orden por voz y cada alerta del hogar aparecerá aquí al instante.") }
}
