import SwiftUI

struct StatusView: View {
    @ObservedObject var session: Session
    @AppStorage("displayMinutes") var displayMinutes = 0
    @AppStorage("systemProtection") var protection = true
    @AppStorage("sensors") var sensors = false
    @AppStorage("onlyAC") var onlyAC = false
    var running: Bool { session.phase == .running }
    var modeTitle: String {
        switch session.phase {
        case .running: return tr("Ready to close the lid", "Можно закрыть крышку")
        case .waiting: return tr("Waiting for authorization", "Ожидание подтверждения")
        case .stopping: return tr("Restoring sleep settings", "Восстановление настроек сна")
        case .idle:
            return session.display == nil
                ? tr("No active modes", "Оба режима выключены")
                : tr("Display mode on", "Режим дисплея включён")
        }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: session.active ? "checkmark.circle.fill" : "moon.stars.fill")
                        .font(.system(size: 30)).foregroundStyle(session.active ? Color.mint : lavender)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(modeTitle).font(.headline)
                        Text(
                            tr("Active modes", "Активных режимов")
                                + " · \( (running ? 1:0) + (session.display == nil ? 0:1))"
                        ).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(tr("Stop all", "Завершить всё")) {
                        session.endDisplay()
                        session.stopLid()
                    }.disabled(!session.active)
                }.padding(.vertical, 6)
                if !session.sensorWarning.isEmpty {
                    Label(session.sensorWarning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                Toggle(isOn: Binding(get: { session.display != nil }, set: { _ in session.toggleDisplay() }))
                {
                    Label(tr("Keep display on", "Не гасить дисплей"), systemImage: "display").font(.headline)
                }
                if session.display == nil {
                    Picker(tr("Duration", "Длительность"), selection: $displayMinutes) {
                        ForEach(displayDurations, id: \.self) { Text(durationLabel($0)).tag($0) }
                    }
                } else {
                    if session.paused {
                        Text(
                            tr(
                                "Resumes when the lid opens if time remains.",
                                "Возобновится при открытии крышки, если таймер ещё действует."))
                    }
                    clock(session.display?.deadline, session.displayStarted)
                }
                if !session.displayMessage.isEmpty {
                    Text(session.displayMessage).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle(
                    isOn: Binding(
                        get: { running || session.phase == .waiting },
                        set: { on in if on { session.startLid() } else { session.stopLid() } })
                ) {
                    Label(
                        tr("Run with lid closed", "Работа с закрытой крышкой"), systemImage: "laptopcomputer"
                    ).font(.headline)
                }.disabled(session.phase == .stopping || session.preparingAccess || session.recovering)
                if session.preparingAccess { Text(tr("Waiting for authorization", "Ожидание подтверждения")) }
                if running {
                    clock(session.until, session.started)
                } else {
                    Picker(tr("Duration", "Длительность"), selection: $session.minutes) {
                        ForEach([30, 60, 120, 240, 480, 0], id: \.self) { Text(durationLabel($0)).tag($0) }
                    }.disabled(session.phase != .idle)
                }
                if !session.message.isEmpty { Text(session.message).foregroundStyle(.secondary) }
                if session.fallback {
                    Button(tr("Authorize with macOS…", "Войти через системное окно…")) {
                        session.retryAuthorization()
                    }
                }
            }
            Section(tr("This Mac", "Состояние системы")) {
                SystemComparison(session: session)
                if sensors {
                    ForEach(session.readings.keys.sorted(), id: \.self) { key in
                        LabeledContent(key, value: String(format: "%.1f °C", session.readings[key] ?? 0))
                    }
                }
            }
        }.formStyle(.grouped).toggleStyle(.switch)
            .onChange(of: session.minutes) { _, value in UserDefaults.standard.set(value, forKey: "duration")
            }
    }

    // Секундное обновление ограничено видимым счётчиком. Сроками управляет Background.
    @ViewBuilder func clock(_ end: Date?, _ start: Date?) -> some View {
        if let start, session.visible {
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
