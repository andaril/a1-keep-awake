import SwiftUI

private final class CurrentPower: ObservableObject {
    @Published var snapshot: PowerSnapshot?
}

struct SystemComparison: View {
    @ObservedObject var session: Session
    @StateObject private var current = CurrentPower()
    private var idle: Bool { session.display == nil && session.phase == .idle }
    private var before: PowerSnapshot? { idle ? current.snapshot : session.baseline }
    private var displayOn: Bool { session.display != nil && !session.paused }
    private var lidOn: Bool { session.phase == .running }

    private func timeout(_ value: Int?) -> String {
        guard let value else { return "—" }
        return value == 0 ? tr("Never", "Никогда") : "\(value) " + tr("min", "мин")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Label(
                    session.plugged ? tr("AC power", "От сети") : tr("Battery", "Аккумулятор"),
                    systemImage: session.plugged ? "bolt" : "battery.50percent")
                Label(
                    session.lastLid.map {
                        $0 ? tr("Lid closed", "Крышка закрыта") : tr("Lid open", "Крышка открыта")
                    } ?? "—", systemImage: "laptopcomputer")
                Label(
                    tr("Thermal state · ", "Нагрев · ") + thermalName(session.thermalState),
                    systemImage: "thermometer.medium")
            }.font(.callout)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                GridRow {
                    Text(tr("Parameter", "Параметр")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(idle ? tr("Now", "Сейчас") : tr("Before", "До включения")).frame(
                        maxWidth: .infinity, alignment: .leading)
                    header(tr("Keep display on", "Не гасить дисплей"), active: displayOn)
                    header(tr("Closed lid", "Закрытая крышка"), active: lidOn)
                }.font(.caption.bold()).foregroundStyle(.secondary)
                GridRow {
                    Text(tr("Idle display", "Экран в простое"))
                    Text(timeout(before?.displayMinutes))
                    Text(tr("Stays on", "Не гаснет")).fontWeight(displayOn ? .semibold : .regular)
                    Text(tr("macOS timer", "Таймер macOS"))
                }
                GridRow {
                    Text(tr("Sleep lock", "Запрет сна"))
                    Text(before?.sleepDisabled.map { $0 == 1 ? tr("On", "Вкл.") : tr("Off", "Выкл.") } ?? "—")
                    Text(tr("Unchanged", "Без изменений"))
                    Text(
                        before?.sleepDisabled.map {
                            $0 == 1 ? tr("Unavailable", "Недоступно") : tr("On", "Вкл.")
                        } ?? "—"
                    )
                    .fontWeight(lidOn ? .semibold : .regular)
                }
                GridRow {
                    Text(tr("Lid closes", "При закрытии"))
                    Text(tr("macOS rules", "Решает macOS"))
                    Text(tr("Mode pauses", "Режим на паузе"))
                    Text(tr("Mac stays awake", "Mac не спит")).fontWeight(lidOn ? .semibold : .regular)
                }
            }.font(.callout).fixedSize(horizontal: false, vertical: true)
            Divider()
            if session.restorationFailed {
                Text(tr("Sleep restoration could not be verified.", "Восстановление сна не подтверждено."))
                    .foregroundStyle(.orange)
            } else {
                Text(
                    tr(
                        "When both modes end, macOS controls sleep and display timeouts again.",
                        "После завершения обоих режимов снова действуют настройки сна и экрана macOS."))
            }
            if let before, before.plugged != session.plugged {
                Text(
                    before.plugged
                        ? tr("Initial power source · AC", "До включения Mac работал от сети.")
                        : tr("Initial power source · Battery", "До включения Mac работал от аккумулятора."))
            }
            Button(Page.help.title) { session.page = .help }.buttonStyle(.link)
        }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
            .task(id: [idle, session.visible, session.plugged]) {
                guard idle, session.visible else { return }
                let plugged = session.plugged
                let snapshot = await Task.detached(priority: .utility) { PowerSnapshot(plugged: plugged) }
                    .value
                if !Task.isCancelled { current.snapshot = snapshot }
            }
    }

    private func header(_ title: String, active: Bool) -> some View {
        HStack(spacing: 3) {
            if active { Image(systemName: "checkmark.circle.fill") }
            Text(title)
        }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(
            active ? Color.accentColor : Color.secondary)
    }
}
