import AppKit
import Charts
import SwiftUI

private struct CanvasLines: View {
    let traces: [HistoryTrace]
    let scale: HistoryScale

    var body: some View {
        Canvas { context, size in
            for trace in traces {
                guard let first = trace.points.first else { continue }
                let start = scale.position(first, in: size)
                var path = Path()
                path.move(to: start)
                for point in trace.points.dropFirst() {
                    path.addLine(to: scale.position(point, in: size))
                }
                context.stroke(
                    path, with: .color(trace.color),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

private struct ChartLines: View {
    let traces: [HistoryTrace]
    let scale: HistoryScale
    var body: some View {
        Chart {
            ForEach(traces.indices, id: \.self) { i in
                ForEach(traces[i].points, id: \.date) { p in
                    LineMark(
                        x: .value("Time", p.date.timeIntervalSince(scale.start)),
                        y: .value("°C", p.value), series: .value("Sensor", i)
                    )
                    .foregroundStyle(traces[i].color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .chartXScale(domain: 0...scale.duration).chartYScale(domain: scale.lower...scale.upper)
        .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
    }
}

private final class Cursor: ObservableObject {
    @Published var x = 0.0
}

private struct CursorLayer: View {
    @ObservedObject var cursor: Cursor
    var body: some View {
        Rectangle().fill(.secondary).frame(width: 1).offset(x: cursor.x)
    }
}

private func usage() -> (Double, Double) {
    var sample = rusage_info_v2()
    let result = withUnsafeMutablePointer(to: &sample) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
        }
    }
    precondition(result == 0)
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    return (
        Double(sample.ri_user_time + sample.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e6,
        Double(sample.ri_phys_footprint) / 1_048_576
    )
}

@MainActor private func benchmark() async {
    let engine = CommandLine.arguments[1]
    let count = Int(CommandLine.arguments[2])!
    let start = Date(timeIntervalSince1970: 0)
    let scale = HistoryScale(start: start, duration: 10079 * 60, lower: 20, upper: 90)
    let traces = (0..<count).map { j in
        let points = (0..<10080).map { i in
            let wave = 7 * sin(Double(i + j) / 87) + 2 * cos(Double(i) / 4)
            return HistoryPoint(
                date: start.addingTimeInterval(Double(i * 60)), value: 34 + 2 * Double(j) + wave)
        }
        return HistoryTrace(
            color: Color(hue: Double(j) / Double(count), saturation: 0.65, brightness: 0.8),
            points: HistorySeries(points).plot)
    }
    let win = NSWindow(
        contentRect: NSRect(x: -30000, y: -30000, width: 580, height: 210),
        styleMask: [.borderless], backing: .buffered, defer: false)
    let host = NSHostingView(
        rootView: AnyView(Text("History").frame(maxWidth: .infinity, maxHeight: .infinity)))
    host.sizingOptions = []
    win.contentView = host
    win.orderBack(nil)
    func flush() {
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        CATransaction.flush()
    }
    flush()
    try? await Task.sleep(for: .milliseconds(200))
    print(
        CommandLine.arguments[1], count, "points", traces.reduce(0) { $0 + $1.points.count }, "base MiB",
        usage().1)
    let cursor = Cursor()
    for cycle in 1...6 {
        let before = usage().0
        let startTime = ProcessInfo.processInfo.systemUptime
        autoreleasepool {
            let lines: AnyView
            switch engine {
            case "charts": lines = AnyView(ChartLines(traces: traces, scale: scale))
            case "canvas": lines = AnyView(CanvasLines(traces: traces, scale: scale))
            default: lines = AnyView(HistoryLines(traces: traces, scale: scale))
            }
            host.rootView = AnyView(lines.overlay(alignment: .leading) { CursorLayer(cursor: cursor) })
            flush()
        }
        let elapsed = (ProcessInfo.processInfo.systemUptime - startTime) * 1000
        let opened = usage().0
        try? await Task.sleep(for: .milliseconds(100))
        let ready = usage()
        for i in 1...60 {
            autoreleasepool {
                cursor.x = Double(i * 9)
                flush()
            }
        }
        let moved = usage().0
        host.rootView = AnyView(Color.clear)
        flush()
        try? await Task.sleep(for: .milliseconds(150))
        print(
            cycle,
            String(
                format:
                    "open %.1f ms CPU %.1f ms (settled %.1f) cursor60 CPU %.1f ms open %.2f MiB closed %.2f MiB",
                elapsed, opened - before, ready.0 - before, moved - ready.0, ready.1, usage().1))
        fflush(stdout)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    await benchmark()
    exit(0)
}
app.run()
