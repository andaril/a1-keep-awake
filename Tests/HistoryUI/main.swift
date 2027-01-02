import AppKit
import SwiftUI

@MainActor private func checkHistory() async {
    let prefs = UserDefaults.standard
    var settings: [String: Any] = [
        "logEnabled": true, "activeHistory": false, "sensors": false,
        "batteryGraph": true, "historySeconds": 60, "historySensors": [String](),
    ]
    prefs.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
    let journal = Journal(store: nil)
    var reading: BatteryReading? = BatteryReading(percent: 80, plugged: true, charging: true)
    var reads = 0
    let controller = SleepModeController(
        journal: journal,
        readBattery: {
            reads += 1
            return reading
        })
    let scheduler = BackgroundScheduler(controller)
    scheduler.configure()
    controller.refreshBattery()
    precondition(controller.currentBattery?.power == .charging)
    scheduler.saveSample()
    reading?.charging = false
    controller.refreshBattery()
    precondition(controller.currentBattery?.power == .external && controller.currentBattery?.percent == 80)
    scheduler.saveSample()
    reading = nil
    scheduler.saveSample()
    precondition(journal.entries.compactMap(\.power) == [.external, .charging])
    let records = journal.entries.count
    settings["batteryGraph"] = false
    prefs.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
    scheduler.configure()
    let before = reads
    scheduler.saveSample()
    precondition(before == reads && journal.entries.count == records)

    let names = (1...17).map { "SOC MTR Temp \($0)" }
    let temperatures = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, 45.0 + Double($0)) })
    journal.sample(temperatures)
    journal.sample(temperatures.mapValues { $0 + 1 })
    let win = NSWindow(
        contentRect: NSRect(x: -30000, y: -30000, width: 535, height: 505),
        styleMask: [.borderless], backing: .buffered, defer: false)
    let page = HistoryPage()
    page.tab = 1
    let view = NSHostingView(
        rootView: AnyView(
            JournalView(journal: journal, currentBattery: controller.currentBattery, model: page)))
    view.sizingOptions = []
    win.contentView = view
    win.orderBack(nil)
    defer { win.orderOut(nil) }

    func wait(_ message: String, _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(4)
        while !condition() {
            precondition(ContinuousClock.now < deadline, message)
            try? await Task.sleep(for: .milliseconds(10))
            view.layoutSubtreeIfNeeded()
        }
    }

    func plot(in view: NSView) -> HistoryLines.PlotView? {
        if let chart = view as? HistoryLines.PlotView { return chart }
        for child in view.subviews {
            if let chart = plot(in: child) { return chart }
        }
        return nil
    }

    func checkbox(in view: NSView) -> NSButton? {
        if view.identifier?.rawValue == "history.allSensors" { return view as? NSButton }
        for child in view.subviews {
            if let button = checkbox(in: child) { return button }
        }
        return nil
    }

    await wait("Нет линий всех датчиков") {
        page.selected == names && plot(in: view)?.layer?.sublayers?.count == names.count
    }
    precondition(page.data[names[0]]?.average == 45.5)
    let suite = UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    page.selection = HistorySelection(names, prefs: store)
    page.selection.only(names[0])
    await wait("Нет частичного выбора") { checkbox(in: view)?.state == .mixed }
    checkbox(in: view)?.performClick(nil)
    await wait("Не выбраны все датчики") { page.selected == names && checkbox(in: view)?.state == .on }
    checkbox(in: view)?.performClick(nil)
    await wait("Не снято выделение") {
        page.selected.isEmpty && checkbox(in: view)?.state == .off && plot(in: view) == nil
    }
    precondition(!page.canExport && HistorySelection(names, prefs: store).selected.isEmpty)
    checkbox(in: view)?.performClick(nil)
    await wait("Повторный выбор не сработал") {
        page.canExport && page.selected == names && plot(in: view) != nil
    }
    page.tab = 2
    await wait("Не появились заряд и заливка") {
        page.data["%"]?.spans.count == 2 && plot(in: view)?.layer?.sublayers?.first is CAGradientLayer
    }
    page.tab = 1
    await wait("При возврате пропали данные") { page.data.count == 17 }
    journal.clear()
    await wait("После очистки остались данные") { page.data.isEmpty && plot(in: view) == nil }
    journal.sample(temperatures)
    await wait("Не показаны одиночные точки") { plot(in: view)?.layer?.sublayers?.count == 17 }
    view.rootView = AnyView(Color.clear)
    await wait("После закрытия остались данные") { page.data.isEmpty && plot(in: view) == nil }
    print("Проверены запись питания, переключение графиков, векторные линии и выгрузка данных")
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    await checkHistory()
    exit(0)
}
app.run()
