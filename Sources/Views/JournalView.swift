import SwiftUI

struct JournalPrivacyNote: View {
    var body: some View {
        Label(
            tr(
                "The log stays on this Mac. The app never sends your logs or collects telemetry.",
                "Журнал хранится на этом Mac. Приложение никуда не отправляет записи и не собирает телеметрию."
            ), systemImage: "lock.shield"
        ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
final class HistoryPage: ObservableObject {
    @Published var range = 24
    @Published var tab = 0
    @Published var search = "" { didSet { filterEvents() } }
    @Published var refresh = 0
    @Published var kind = "" { didSet { filterEvents() } }
    @Published var clear = false
    @Published var error = ""
    private(set) var rows = [Event]()
    @Published private(set) var filtered = [Event]()
    @Published private(set) var data = [String: HistorySeries]()
    @Published var selection = HistorySelection([])
    @Published private(set) var loading = false
    private var loadedRange: Int?
    private var loadedTab: Int?
    var selected: [String] {
        tab == 2 ? ["%"] : selection.names.filter(selection.selected.contains)
    }
    var canExport: Bool {
        tab == 0 ? !filtered.isEmpty : !loading && selected.contains { data[$0] != nil }
    }

    private func filterEvents() {
        guard !kind.isEmpty || !search.isEmpty else {
            filtered = rows
            return
        }
        filtered = rows.filter { row in
            (kind.isEmpty || row.kind == kind)
                && (search.isEmpty || row.text.localizedCaseInsensitiveContains(search))
        }
    }
    func load(_ journal: Journal) async {
        guard !Task.isCancelled else { return }
        let since = Date().addingTimeInterval(-3600 * Double(range))
        error = ""
        if tab == 0 {
            data = [:]
            loading = false
            rows = journal.fetch(since: since, maxRows: 3000)
            if !journal.enabled { journal.close() }
            filterEvents()
            return
        }
        rows = []
        filtered = []
        let battery = tab == 2
        let source = journal.chartSource()
        if !journal.enabled { journal.close() }
        // При очередной записи оставляем на экране график и позицию прокрутки.
        loading = loadedRange != range || loadedTab != tab || data.isEmpty
        do {
            let result = try await source.load(since: since, battery: battery)
            guard !Task.isCancelled else { return }
            loadedRange = range
            loadedTab = tab
            data = result
            if !battery {
                selection = HistorySelection(
                    result.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
            }
        } catch {
            guard !Task.isCancelled else { return }
            data = [:]
            self.error = tr("Unable to read measurements.", "Не удалось прочитать измерения.")
        }
        loading = false
    }

    func unload() {
        loading = false
        data = [:]
        rows = []
        filtered = []
    }

    func export() {
        guard canExport else { return }
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "a1-keep-awake.csv"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        let format = ISO8601DateFormatter()
        var result = "time,category,detail,value\n"
        let sample = tr("Sample", "Измерение")
        if tab == 0 {
            for row in filtered {
                let category =
                    EventKind(rawValue: row.kind ?? "")?.title
                    ?? (row.readings == nil ? tr("Event", "Событие") : sample)
                result += JournalCSV.row(
                    date: format.string(from: row.date), category: category, detail: row.text)
            }
        } else {
            for name in selected {
                for point in data[name]?.points ?? [] {
                    result += JournalCSV.row(
                        date: format.string(from: point.date), category: sample, detail: name,
                        value: point.value)
                }
            }
        }
        do { try result.write(to: url, atomically: true, encoding: .utf8) } catch {
            self.error = error.localizedDescription
        }
    }
}
struct JournalView: View {
    @ObservedObject var journal: Journal
    var currentBattery: BatteryReading?
    @StateObject var model = HistoryPage()
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Picker("", selection: $model.tab) {
                    Text(tr("Events", "События")).tag(0)
                    Text(tr("Temperature", "Температура")).tag(1)
                    Text(tr("Battery", "Заряд")).tag(2)
                }.pickerStyle(.segmented).labelsHidden()
                Picker("", selection: $model.range) {
                    ForEach([1, 6, 24, 168], id: \.self) { h in
                        Text(h == 168 ? tr("7 days", "7 дней") : "\(h) " + tr("h", "ч")).tag(h)
                    }
                }.labelsHidden().frame(width: 110)
                Button {
                    model.refresh += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            if model.tab == 2, let currentBattery {
                HStack {
                    Label(
                        tr("Now", "Сейчас"),
                        systemImage: currentBattery.plugged ? "bolt.fill" : "battery.50percent")
                    if let percent = currentBattery.percent { Text("\(percent) %").bold() }
                    if let power = currentBattery.power { Text(power.title) }
                    Spacer()
                }.monospacedDigit()
            }
            if !journal.enabled {
                Text(
                    tr(
                        "Recording is off. Saved history is still available.",
                        "Запись выключена. Старая история доступна.")
                ).foregroundStyle(.secondary)
            }
            if model.tab == 0 {
                HStack {
                    TextField(tr("Search", "Поиск"), text: $model.search).textFieldStyle(.roundedBorder)
                    Picker("", selection: $model.kind) {
                        Text(tr("All events", "Все события")).tag("")
                        ForEach(EventKind.allCases) { Text($0.title).tag($0.rawValue) }
                        Text(tr("Measurements", "Измерения")).tag("Измерения")
                    }.labelsHidden().frame(width: 160)
                }
                List(model.filtered) { event in
                    EventRow(event: event)
                }.overlay { if model.filtered.isEmpty { empty } }
                if model.rows.count == 3000 {
                    Text(tr("Showing the newest 3,000 rows.", "Показаны последние 3 000 записей.")).font(
                        .caption)
                }
            } else {
                if model.loading {
                    ProgressView(tr("Loading chart…", "Загрузка графика…"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.data.isEmpty {
                    empty
                } else {
                    HistoryChart(data: model.data, battery: model.tab == 2, selection: $model.selection)
                }
            }
            if !model.error.isEmpty || !journal.failure.isEmpty {
                Text(model.error + journal.failure).foregroundStyle(.red)
            }
            JournalPrivacyNote()
            HStack {
                Text(ByteCountFormatter.string(fromByteCount: Int64(journal.size), countStyle: .file))
                Spacer()
                Button(tr("Export CSV", "Экспорт CSV")) { model.export() }.disabled(!model.canExport)
                Button(tr("Clear all…", "Очистить всё…")) { model.clear = true }
                    .confirmationDialog(
                        tr(
                            "Delete all saved events and samples? This cannot be undone.",
                            "Удалить все события и измерения без возможности восстановления?"),
                        isPresented: $model.clear
                    ) {
                        Button(tr("Delete", "Удалить"), role: .destructive) { journal.clear() }
                    }
            }
        }.padding(22)
            .task(id: [
                model.tab, model.range, model.refresh,
                model.tab == 0 ? journal.revision : journal.sampleRevision,
            ]) {
                await model.load(journal)
            }
            .onDisappear { model.unload() }
    }
    var empty: some View {
        ContentUnavailableView(
            tr("No records", "Нет записей"), systemImage: "chart.xyaxis.line",
            description: Text(
                tr("Check the time range and recording settings.", "Проверьте период и настройки записи.")))
    }
}

private struct EventRow: View {
    let event: Event
    private var kind: EventKind? { EventKind(rawValue: event.kind ?? "") }
    private var color: Color {
        switch kind {
        case .mode: return .indigo
        case .power: return .green
        case .screen: return .blue
        case .lid: return .teal
        case .heat: return .orange
        case .protection: return .red
        case .sleep: return .purple
        case .diagnostic: return .brown
        case .app: return .secondary
        case nil: return .cyan
        }
    }
    var body: some View {
        let title =
            kind?.title ?? (event.readings == nil ? tr("Event", "Событие") : tr("Sample", "Измерение"))
        HStack(spacing: 10) {
            Text(event.date, format: .dateTime.day(.twoDigits).month(.twoDigits).hour().minute().second())
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(color)
                .padding(.horizontal, 7).padding(.vertical, 2).background(color.opacity(0.13), in: Capsule())
                .frame(width: 94, alignment: .leading)
            Text(event.text.replacingOccurrences(of: "\n", with: " ")).textSelection(.enabled)
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .help(event.date.formatted() + " · " + title + "\n" + event.text)
            .contextMenu {
                Button(tr("Copy message", "Скопировать сообщение")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(event.text, forType: .string)
                }
            }
    }
}
