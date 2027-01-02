import SwiftUI

extension BatteryPower {
    var title: String {
        switch self {
        case .battery: return tr("On battery", "От батареи")
        case .charging: return tr("Charging", "Заряжается")
        case .connected: return tr("On external power", "От сети")
        case .external: return tr("Plugged in, not charging", "От сети без зарядки")
        }
    }

    fileprivate var color: Color {
        switch self {
        case .battery: return .gray
        case .charging: return .green
        case .external: return .blue
        case .connected: return .mint
        }
    }
}

private struct ChartSensor: Identifiable {
    let id: String
    let series: HistorySeries
    let color: Color
    let title: String
}

private final class ChartCursor: ObservableObject {
    @Published var date: Date?

    func move(to target: Date?, sensors: [ChartSensor]) {
        let next = target.flatMap { time in
            sensors.compactMap { $0.series.nearest(to: time)?.date }.min {
                abs($0.timeIntervalSince(time)) < abs($1.timeIntervalSince(time))
            }
        }
        if date != next { date = next }
    }

    // При фильтрации по изменению температуры в одной записи есть не все датчики.
    func point(_ series: HistorySeries) -> HistoryPoint? {
        guard let date else { return series.points.last }
        guard let p = series.nearest(to: date), p.date == date else { return nil }
        return p
    }
}

private final class ChartInteraction: ObservableObject {
    let cursor = ChartCursor()
    @Published var highlighted: String?
}

struct HistoryChart: View {
    let data: [String: HistorySeries]
    let battery: Bool
    @Binding var selection: HistorySelection
    @StateObject private var interaction = ChartInteraction()
    private var cursor: ChartCursor { interaction.cursor }

    private var sensors: [ChartSensor] {
        let names = battery ? ["%"] : selection.names
        let colors: [Color] = [lavender, .teal, .orange, .pink, .blue, .green, .brown, .indigo, .red]
        return names.enumerated().compactMap { i, name in
            guard let series = data[name] else { return nil }
            let color =
                i < colors.count
                ? colors[i]
                : Color(
                    hue: (Double(i) * 0.618).truncatingRemainder(dividingBy: 1), saturation: 0.7,
                    brightness: 0.78)
            return ChartSensor(id: name, series: series, color: color, title: HistorySelection.title(name))
        }
    }

    var body: some View {
        let all = sensors
        let active = all.filter { battery || selection.selected.contains($0.id) }
        VStack(spacing: 10) {
            HStack {
                if battery {
                    Text(tr("Battery level", "Уровень заряда")).fontWeight(.semibold)
                } else {
                    AllSensorsCheckbox(selection: $selection).fixedSize()
                    Text("\(active.count) / \(all.count)").foregroundStyle(.secondary)
                }
                Spacer()
                CursorTime(cursor: cursor, end: active.compactMap { $0.series.points.last?.date }.max())
            }
            if let first = active.first {
                let scale = scale(for: active)
                VStack(spacing: 6) {
                    plot(active, scale: scale)
                    if battery { powerStrip(first.series.spans, scale: scale) }
                    timeAxis(scale)
                }
            } else {
                Label(
                    tr("Select sensors below", "Выберите датчики в списке"), systemImage: "chart.xyaxis.line"
                )
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity)
            }
            if battery {
                if let first = active.first { batterySummary(first.series) }
            } else {
                sensorList(all)
            }
        }.monospacedDigit()
            .onChange(of: selection.selected) { cursor.date = nil }
    }

    private func scale(for active: [ChartSensor]) -> HistoryScale {
        let start = active.compactMap { $0.series.points.first?.date }.min() ?? Date()
        let end = active.compactMap { $0.series.points.last?.date }.max() ?? start
        let low = active.map(\.series.minimum).min() ?? 0
        let high = active.map(\.series.maximum).max() ?? 100
        let lower = floor((low - 1) / 5) * 5
        let step = max(1, ceil((high + 1 - lower) / 4))
        let duration = max(60, end.timeIntervalSince(start))
        return HistoryScale(
            start: start.addingTimeInterval((end.timeIntervalSince(start) - duration) / 2),
            duration: duration, lower: battery ? 0 : lower, upper: battery ? 100 : lower + step * 4)
    }

    // MARK: - Область графика

    private func plot(_ active: [ChartSensor], scale: HistoryScale) -> some View {
        let focus = active.first { $0.id == interaction.highlighted }
        let ordered = active.filter { $0.id != focus?.id } + (focus.map { [$0] } ?? [])
        let traces = ordered.flatMap { sensor in
            sensor.series.segments.map {
                HistoryTrace(
                    color: focus == nil || focus?.id == sensor.id ? sensor.color : sensor.color.opacity(0.18),
                    points: $0)
            }
        }
        return GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                if battery, let spans = active.first?.series.spans {
                    powerBackground(spans, scale: scale, size: size)
                }
                ForEach(0...4, id: \.self) { i in
                    let value = Int(scale.upper - Double(i) * (scale.upper - scale.lower) / 4)
                    let y = size.height * CGFloat(i) / 4
                    Text("\(value)" + (battery ? "%" : "°")).font(.caption).foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing).position(x: -27, y: y)
                    Rectangle().fill(.secondary.opacity(0.20))
                        .frame(width: size.width, height: 0.5)
                        .position(x: size.width / 2, y: y)
                }
                HistoryLines(traces: traces, scale: scale, fill: active.count == 1)
                CursorMarks(cursor: cursor, sensors: active, scale: scale)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    cursor.move(
                        to: scale.start.addingTimeInterval(scale.duration * p.x / max(size.width, 1)),
                        sensors: active)
                case .ended: cursor.date = nil
                }
            }
        }.padding(.top, 8).padding(.leading, 46).padding(.trailing, 16)
            .frame(minHeight: 100, maxHeight: .infinity)
    }

    private func timeAxis(_ scale: HistoryScale) -> some View {
        GeometryReader { proxy in
            let ticks = scale.duration > 86400 ? 3 : 4
            ForEach(0...ticks, id: \.self) { i in
                let t = Double(i) / Double(ticks)
                let date = scale.start.addingTimeInterval(t * scale.duration)
                Text(date, format: timeFormat(scale.duration))
                    .font(.caption).foregroundStyle(.secondary).fixedSize()
                    .position(x: min(proxy.size.width - 26, proxy.size.width * t), y: 9)
            }
        }.frame(height: 18).padding(.leading, 46).padding(.trailing, 16)
    }

    private func timeFormat(_ seconds: Double) -> Date.FormatStyle {
        if seconds > 86400 { return .dateTime.day().month(.abbreviated).hour().minute() }
        if seconds < 240 { return .dateTime.hour().minute().second() }
        return .dateTime.hour().minute()
    }

    // MARK: - Температура

    private func sensorList(_ sensors: [ChartSensor]) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(tr("Sensor · °C", "Датчик · °C"))
                Spacer()
                Text(tr("Min", "Мин")).frame(width: 49)
                Text(tr("Avg", "Сред.")).frame(width: 49)
                Text(tr("Max", "Макс")).frame(width: 49)
                ReadingHeader(cursor: cursor).frame(width: 68)
                Color.clear.frame(width: 22, height: 1)
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(sensors) { sensor in sensorRow(sensor) }
                }
            }
        }.padding(6).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .frame(minHeight: 114, maxHeight: .infinity)
    }

    private func sensorRow(_ sensor: ChartSensor) -> some View {
        let active = selection.selected.contains(sensor.id)
        let values = [sensor.series.minimum, sensor.series.average, sensor.series.maximum]
        return HStack(spacing: 4) {
            Button {
                selection.toggle(sensor.id)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: active ? "checkmark.square.fill" : "square")
                        .foregroundStyle(active ? sensor.color : Color.secondary).font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(sensor.title).fontWeight(active ? .medium : .regular)
                        if sensor.title != sensor.id {
                            Text(sensor.id).font(.caption).foregroundStyle(.secondary)
                        }
                    }.lineLimit(1).help(sensor.id)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(active ? tr("Selected", "Выбран") : tr("Hidden", "Скрыт"))
            ForEach(values.indices, id: \.self) { i in
                Text(values[i], format: .number.precision(.fractionLength(1))).frame(width: 49)
            }
            SensorReading(cursor: cursor, series: sensor.series).frame(width: 68)
            Button {
                selection.only(sensor.id)
            } label: {
                Image(systemName: "scope").frame(width: 22, height: 24).contentShape(Rectangle())
            }.buttonStyle(.borderless).help(tr("Only this sensor", "Только этот датчик"))
                .accessibilityLabel(tr("Only ", "Только ") + sensor.title)
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(
            active ? sensor.color.opacity(interaction.highlighted == sensor.id ? 0.19 : 0.09) : .clear,
            in: RoundedRectangle(cornerRadius: 7)
        )
        .onHover { inside in
            if inside {
                interaction.highlighted = sensor.id
            } else if interaction.highlighted == sensor.id {
                interaction.highlighted = nil
            }
        }
    }

    // MARK: - Питание

    private func powerBackground(_ spans: [PowerSpan], scale: HistoryScale, size: CGSize) -> some View {
        ForEach(spans.indices, id: \.self) { i in
            let span = spans[i]
            if span.power != .battery && span.end > span.start {
                let x = span.start.timeIntervalSince(scale.start) / scale.duration * size.width
                let length = span.end.timeIntervalSince(span.start) / scale.duration * size.width
                Rectangle().fill(.green.opacity(0.18))
                    .frame(width: length, height: size.height).offset(x: x)
            }
        }
    }

    private func powerStrip(_ spans: [PowerSpan], scale: HistoryScale) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ForEach(spans.indices, id: \.self) { i in
                let span = spans[i]
                let x = span.start.timeIntervalSince(scale.start) / scale.duration * width
                let length = span.end.timeIntervalSince(span.start) / scale.duration * width
                RoundedRectangle(cornerRadius: 2).fill(span.power.color)
                    .frame(width: max(2, length))
                    .overlay {
                        if span.power != .battery && length >= 25 {
                            Image(systemName: "bolt.fill").font(.caption.bold())
                                .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        }
                    }.offset(x: min(width - 2, x))
            }
        }.frame(height: 8).background(.quaternary, in: Capsule())
            .padding(.leading, 46).padding(.trailing, 16)
    }

    private func batterySummary(_ series: HistorySeries) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                ForEach(
                    [BatteryPower.battery, .connected, .charging, .external].filter { power in
                        series.spans.contains { $0.power == power }
                    }, id: \.self
                ) { power in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3).fill(power.color).frame(width: 12, height: 9)
                        Text(power.title)
                    }
                }
            }.font(.callout)
            BatteryReadingLabel(cursor: cursor, series: series)
            HStack {
                Text(tr("Min", "Мин") + " \(Int(series.minimum)) %")
                Spacer()
                Text(
                    tr("Avg", "Среднее") + " "
                        + series.average.formatted(.number.precision(.fractionLength(1))) + " %")
                Spacer()
                Text(tr("Max", "Макс") + " \(Int(series.maximum)) %")
            }.foregroundStyle(.secondary).font(.callout)
        }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

// В смешанном состоянии первый щелчок выбирает все датчики.
private struct AllSensorsCheckbox: NSViewRepresentable {
    @Binding var selection: HistorySelection

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            checkboxWithTitle: "", target: context.coordinator, action: #selector(Coordinator.toggle))
        button.allowsMixedState = true
        button.identifier = NSUserInterfaceItemIdentifier("history.allSensors")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = { selection.toggleAll() }
        button.title = tr("All sensors", "Все датчики")
        button.state = selection.selected.isEmpty ? .off : selection.allSelected ? .on : .mixed
        button.toolTip =
            selection.allSelected
            ? tr("Deselect all", "Снять выделение со всех") : tr("Select all", "Выделить все")
    }

    final class Coordinator: NSObject {
        var action: (() -> Void)?
        @objc func toggle() { action?() }
    }
}

// Только эти представления подписаны на движение указателя.
private struct CursorMarks: View {
    @ObservedObject var cursor: ChartCursor
    let sensors: [ChartSensor]
    let scale: HistoryScale
    var body: some View {
        GeometryReader { proxy in
            if let date = cursor.date {
                let x = date.timeIntervalSince(scale.start) / scale.duration * proxy.size.width
                Rectangle().fill(.secondary).frame(width: 1).offset(x: x)
                ForEach(sensors) { sensor in
                    if let point = cursor.point(sensor.series) {
                        Circle().fill(sensor.color).frame(width: 8, height: 8)
                            .padding(1.5).background(Color(nsColor: .windowBackgroundColor), in: Circle())
                            .position(scale.position(point, in: proxy.size))
                    }
                }
            }
        }
    }
}

private struct CursorTime: View {
    @ObservedObject var cursor: ChartCursor
    let end: Date?
    var body: some View {
        if let date = cursor.date ?? end {
            Text(date, format: .dateTime.day().month(.abbreviated).hour().minute().second())
                .foregroundStyle(lavender).padding(.vertical, 3).padding(.horizontal, 8)
                .background(lavender.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

private struct ReadingHeader: View {
    @ObservedObject var cursor: ChartCursor
    var body: some View {
        Text(cursor.date == nil ? tr("Latest", "Послед.") : tr("At cursor", "В точке"))
    }
}

private struct SensorReading: View {
    @ObservedObject var cursor: ChartCursor
    let series: HistorySeries
    var body: some View {
        if let point = cursor.point(series) {
            Text(point.value, format: .number.precision(.fractionLength(1))).fontWeight(.semibold)
                .help(point.date.formatted())
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }
}

private struct BatteryReadingLabel: View {
    @ObservedObject var cursor: ChartCursor
    let series: HistorySeries
    var body: some View {
        if let point = cursor.point(series) {
            HStack {
                Text(
                    cursor.date == nil
                        ? tr("Last sample", "Последний замер") : tr("At cursor", "Под курсором")
                )
                .foregroundStyle(.secondary)
                Text("\(Int(point.value)) %").font(.title2.bold())
                Text(point.power?.title ?? tr("Power source not recorded", "Источник питания не записан"))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }
}
