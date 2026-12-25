import Charts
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

private final class HistoryPage: ObservableObject {
    @Published var range = 24
    @Published var tab = 0
    @Published var search = "" { didSet { filterEvents() } }
    @Published var sensor = "" { didSet { selectSeries() } }
    @Published var kind = "" { didSet { filterEvents() } }
    @Published var clear = false
    @Published var error = ""
    private(set) var rows = [Event]()
    @Published private(set) var filtered = [Event]()
    @Published private(set) var series = HistorySeries()
    private var measurements = [String: [HistoryPoint]]()
    private(set) var sensors = [String]()
    private var sampleRevision = -1

    var selected: String { tab == 2 ? "%" : sensor }
    private func selectSeries() { series = HistorySeries(measurements[selected] ?? []) }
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
    func load(_ journal: Journal, onWrite: Bool = false) {
        // Записи о питании, открытии крышки и т. п. не меняют точки графика.
        if onWrite && tab != 0 && sampleRevision == journal.sampleRevision { return }
        defer { if !journal.enabled { journal.close() } }
        let since = Date().addingTimeInterval(-3600 * Double(range))
        if tab == 0 {
            measurements = [:]
            sensors = []
            series = HistorySeries()
            rows = journal.fetch(since: since, maxRows: 3000)
            filterEvents()
        } else {
            rows = []
            filtered = []
            sampleRevision = journal.sampleRevision
            measurements = journal.measurements(since: since, battery: tab == 2)
            sensors = tab == 1 ? measurements.keys.sorted() : []
            if tab == 1 && !sensors.contains(sensor) {
                sensor = sensors.first ?? ""
            } else {
                selectSeries()
            }
        }
    }
    func export() {
        let picker = NSSavePanel()
        picker.nameFieldStringValue = "a1-keep-awake.csv"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        let format = ISO8601DateFormatter()
        func escape(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var result = "time,category,detail,value\n"
        let sample = tr("Sample", "Измерение")
        if tab == 0 {
            for row in filtered {
                let category =
                    EventKind(rawValue: row.kind ?? "")?.title
                    ?? (row.readings == nil ? tr("Event", "Событие") : sample)
                let fields = [format.string(from: row.date), category, row.text, ""]
                result += fields.map(escape).joined(separator: ",") + "\n"
            }
        } else {
            for point in series.points {
                let fields = [format.string(from: point.date), sample, selected, String(point.value)]
                result += fields.map(escape).joined(separator: ",") + "\n"
            }
        }
        do { try result.write(to: url, atomically: true, encoding: .utf8) } catch {
            self.error = error.localizedDescription
        }
    }
}
struct JournalView: View {
    @ObservedObject var journal: Journal
    @StateObject private var model = HistoryPage()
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
                    model.load(journal)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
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
                if model.tab == 1 && !model.sensors.isEmpty {
                    Picker(tr("Sensor", "Датчик"), selection: $model.sensor) {
                        ForEach(model.sensors, id: \.self) { Text($0).tag($0) }
                    }
                }
                if model.series.points.isEmpty { empty } else { plot }
            }
            if !model.error.isEmpty || !journal.failure.isEmpty {
                Text(model.error + journal.failure).foregroundStyle(.red)
            }
            JournalPrivacyNote()
            HStack {
                Text(ByteCountFormatter.string(fromByteCount: Int64(journal.size), countStyle: .file))
                Spacer()
                Button(tr("Export CSV", "Экспорт CSV")) { model.export() }.disabled(
                    model.tab == 0 ? model.filtered.isEmpty : model.series.points.isEmpty)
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
            .onAppear { model.load(journal) }
            .onChange(of: model.tab) { _, _ in model.load(journal) }
            .onChange(of: model.range) { _, _ in model.load(journal) }
            .onChange(of: journal.revision) { _, _ in model.load(journal, onWrite: true) }
    }
    var empty: some View {
        ContentUnavailableView(
            tr("No records", "Нет записей"), systemImage: "chart.xyaxis.line",
            description: Text(
                tr("Check the time range and recording settings.", "Проверьте период и настройки записи.")))
    }
    var plot: some View {
        let series = model.series
        let unit = model.selected == "%" ? "%" : "°C"
        return VStack {
            Chart(series.plot, id: \.date) { point in
                LineMark(x: .value("Time", point.date), y: .value(unit, point.value)).foregroundStyle(
                    lavender)
                if series.plot.count < 90 {
                    PointMark(x: .value("Time", point.date), y: .value(unit, point.value)).foregroundStyle(
                        lavender)
                }
            }.padding()
            HStack {
                Text(tr("Min", "Мин") + String(format: " %.1f %@", series.minimum, unit))
                Spacer()
                Text(
                    tr("Avg", "Среднее")
                        + String(format: " %.1f %@", series.average, unit)
                )
                Spacer()
                Text(tr("Max", "Макс") + String(format: " %.1f %@", series.maximum, unit))
            }.monospacedDigit()
        }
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
