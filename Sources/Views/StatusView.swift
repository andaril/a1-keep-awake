import SwiftUI

struct StatusView: View {
    @ObservedObject var controller: SleepModeController
    @AppStorage("displayMinutes") var displayMinutes = 0
    @AppStorage("systemProtection") var protection = true
    @AppStorage("sensors") var sensors = false
    @AppStorage("onlyAC") var onlyAC = false
    var running: Bool { controller.lid.phase == .running }
    var modeTitle: String {
        switch controller.lid.phase {
        case .running: return tr("Ready to close the lid", "Можно закрыть крышку")
        case .waiting: return tr("Waiting for authorization", "Ожидание подтверждения")
        case .stopping: return tr("Restoring sleep settings", "Восстановление настроек сна")
        case .idle:
            return !controller.display.isActive
                ? tr("No active modes", "Оба режима выключены")
                : tr("Display mode on", "Режим дисплея включён")
        }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: controller.active ? "checkmark.circle.fill" : "moon.stars.fill")
                        .font(.system(size: 30)).foregroundStyle(controller.active ? Color.mint : lavender)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(modeTitle).font(.headline)
                        Text(
                            tr("Active modes", "Активных режимов")
                                + " · \( (running ? 1:0) + (controller.display.isActive ? 1:0))"
                        ).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(tr("Stop all", "Завершить всё")) {
                        controller.display.stop()
                        controller.lid.stop()
                    }.disabled(!controller.active)
                }.padding(.vertical, 6)
                if !controller.temperature.warning.isEmpty {
                    Label(controller.temperature.warning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                Toggle(
                    isOn: Binding(
                        get: { controller.display.isActive }, set: { _ in controller.toggleDisplay() })
                ) {
                    Label(tr("Keep display on", "Не гасить дисплей"), systemImage: "display").font(.headline)
                }
                if !controller.display.isActive {
                    Picker(tr("Duration", "Длительность"), selection: $displayMinutes) {
                        ForEach(displayDurations, id: \.self) { Text(durationLabel($0)).tag($0) }
                    }
                } else {
                    if controller.display.paused {
                        Text(
                            tr(
                                "Resumes when the lid opens if time remains.",
                                "Возобновится при открытии крышки, если таймер ещё действует."))
                    }
                    clock(controller.display.current?.deadline, controller.display.started)
                }
                if !controller.display.message.isEmpty {
                    Text(controller.display.message).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle(
                    isOn: Binding(
                        get: { controller.lid.isActive },
                        set: { on in if on { controller.startLid() } else { controller.lid.stop() } })
                ) {
                    Label(
                        tr("Run with lid closed", "Работа с закрытой крышкой"), systemImage: "laptopcomputer"
                    ).font(.headline)
                }.disabled(
                    !controller.lid.canToggle)
                if controller.lid.preparingAccess {
                    Text(tr("Waiting for authorization", "Ожидание подтверждения"))
                }
                if running {
                    clock(controller.lid.until, controller.lid.started)
                } else {
                    LidDurationPicker(lid: controller.lid)
                }
                if !controller.lid.message.isEmpty {
                    Text(controller.lid.message).foregroundStyle(.secondary)
                }
                if controller.lid.fallback {
                    Button(tr("Authorize with macOS…", "Войти через системное окно…")) {
                        controller.retryAuthorization()
                    }
                }
            }
            Section(tr("This Mac", "Состояние системы")) {
                SystemComparison(controller: controller)
                if sensors {
                    ForEach(controller.temperature.readings.keys.sorted(), id: \.self) { key in
                        LabeledContent(
                            key, value: String(format: "%.1f °C", controller.temperature.readings[key] ?? 0))
                    }
                }
            }
        }.formStyle(.grouped).toggleStyle(.switch)
            .onChange(of: controller.lid.minutes) { _, value in
                UserDefaults.standard.set(value, forKey: "duration")
            }
    }

    // Секундное обновление ограничено видимым счётчиком. Сроками управляет BackgroundScheduler.
    @ViewBuilder func clock(_ end: Date?, _ start: Date?) -> some View {
        if let start, controller.visible {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(
                    0,
                    Int(
                        (end?.timeIntervalSince(context.date) ?? context.date.timeIntervalSince(start))
                            .rounded(.up)))
                VStack {
                    LabeledContent(
                        end == nil
                            ? tr("Indefinite · elapsed", "Бессрочно · прошло") : tr("Remaining", "Осталось"),
                        value: String(
                            format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                    ).monospacedDigit()
                    if let end {
                        ProgressView(
                            value: min(
                                1,
                                max(
                                    0,
                                    context.date.timeIntervalSince(start)
                                        / max(1, end.timeIntervalSince(start)))))
                    }
                }
            }
        }
    }
}

func thermalName(_ state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return tr("Normal", "Норма")
    case .fair: return tr("Elevated", "Повышенный")
    case .serious: return tr("High", "Сильный")
    case .critical: return tr("Critical", "Критический")
    @unknown default: return "—"
    }
}
