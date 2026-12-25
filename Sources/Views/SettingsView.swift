import SwiftUI

struct SettingsView: View {
    @AppStorage("onlyAC") var onlyAC = false
    @ObservedObject var session: Session
    @AppStorage("top") var top = false
    @AppStorage("protect") var protect = true
    @AppStorage("auto") var auto = false
    @AppStorage("displayMinutes") var displayMinutes = 0
    @AppStorage("displayThreshold") var threshold = 15
    let refreshInterface: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Не гасить дисплей").font(.headline)
            Picker("Длительность", selection: $displayMinutes) {
                ForEach(displayDurations, id: \.self) { m in Text(durationLabel(m)).tag(m) }
            }.disabled(session.display != nil)
            Picker("Отключать без питания", selection: $threshold) {
                Text("Никогда").tag(0)
                ForEach(1...100, id: \.self) { n in Text("≤ \(n)%").tag(n) }
            }
            Divider()
            Text("Работа с закрытой крышкой").font(.headline)
            Toggle("Начинать сеанс при запуске", isOn: $auto)
            Toggle("Завершать при заряде ≤ 15% без сети", isOn: $protect)
            Divider()
            Text("Оба режима").font(.headline)
            Toggle("Только от сети", isOn: $onlyAC).onChange(of: onlyAC) { _, value in
                session.refreshBattery()
                session.checkProtection(onlyAC: value)
            }
            Text(
                "При сильном нагреве оба режима отключаются. Если включить «Только от сети», они также завершатся при отключении питания."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Поверх других окон", isOn: $top).onChange(of: top) { _, _ in refreshInterface() }
        }.frame(width: 310).padding(20)
    }
}
