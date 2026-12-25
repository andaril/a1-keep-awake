import SwiftUI

struct MainView: View {
    @ObservedObject var session: Session
    let refreshInterface: () -> Void
    var idle: Bool { session.phase == .idle }
    var running: Bool { session.phase == .running }
    var accent: Color { running ? .mint : .orange }
    var title: String {
        switch session.phase {
        case .idle: return "Работа с закрытой крышкой"
        case .waiting: return "Подтверди запуск"
        case .running: return "Можно закрыть крышку"
        case .stopping: return "Завершаю сеанс…"
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            displayControls
            lidProgress
            durationPicker
            lidControls
            Divider()
            footer
        }.padding(22).frame(width: 398, height: 610)
            .sheet(isPresented: $session.showingJournal) { JournalView(journal: session.journal) }
            .background(
                LinearGradient(colors: [accent.opacity(0.09), .clear], startPoint: .top, endPoint: .center)
            )
            .onChange(of: session.minutes) { _, v in UserDefaults.standard.set(v, forKey: "duration") }
    }

    private var displayControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { session.display != nil }, set: { _ in session.toggleDisplay() })) {
                Label("Не гасить дисплей", systemImage: "display").font(.headline)
            }.toggleStyle(.switch)
            HStack {
                if session.paused {
                    Text("Пауза до открытия крышки")
                } else if let end = session.display?.deadline {
                    Text("До \(end, style: .time)")
                } else if session.display != nil {
                    Text("Бессрочно")
                } else if !session.displayMessage.isEmpty {
                    Text(session.displayMessage)
                } else {
                    Text("Дисплей гаснет как обычно")
                }
                Spacer()
                Button("Настроить") { session.settings = true }.buttonStyle(.link)
            }.font(.callout).foregroundStyle(.secondary)
        }.padding(14).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var lidProgress: some View {
        ZStack {
            Circle().stroke(accent.opacity(0.14), lineWidth: 5)
            Circle().trim(
                from: 0,
                to: running && session.minutes > 0
                    ? CGFloat(session.remaining) / CGFloat(session.minutes * 60) : 1
            )
            .stroke(accent.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .rotationEffect(.degrees(-90))
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 36)).foregroundStyle(accent.gradient)
        }.frame(width: 74, height: 74)
        VStack(spacing: 6) {
            Text(title).font(.system(size: 20, weight: .semibold, design: .rounded))
            Text(session.clock).font(.system(size: 48, weight: .medium, design: .rounded)).monospacedDigit()
            Text(session.minutes == 0 ? "Без ограничения времени" : running ? "Осталось" : "Длительность")
                .foregroundStyle(.secondary)
        }
    }

    private var durationPicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
            ForEach([30, 60, 120, 240, 480, 0], id: \.self) { m in
                Button {
                    session.minutes = m
                } label: {
                    Text(m == 0 ? "∞" : m == 30 ? "30 мин" : "\(m/60) ч")
                        .font(.system(size: m == 0 ? 21 : 14, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(
                            session.minutes == m ? accent.opacity(0.18) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10).stroke(session.minutes == m ? accent : .clear)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.disabled(!idle)
    }

    @ViewBuilder private var lidControls: some View {
        Button {
            if idle { session.startLid() } else { session.stopLid() }
        } label: {
            Text(idle ? "Включить работу с закрытой крышкой" : running ? "Завершить сеанс" : "Отменить")
                .fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 30)
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(session.phase == .stopping)
        if session.fallback { Button("Войти через системное окно…") { session.startLid(password: true) } }
        Text(session.message.isEmpty ? "Крестик скрывает окно. Для выхода нажми ⌘Q." : session.message)
            .foregroundStyle(.secondary).font(.callout).multilineTextAlignment(.center).frame(height: 38)
    }

    private var footer: some View {
        HStack {
            Image(systemName: session.plugged ? "bolt.fill" : "battery.50percent")
            Text(session.percent.map { "\($0) %" } ?? "—")
            Spacer()
            Button {
                session.showingJournal = true
            } label: {
                Label("Журнал", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                session.settings.toggle()
            } label: {
                Image(systemName: "gearshape").font(.title3)
            }
            .buttonStyle(.plain).help("Настройки").popover(isPresented: $session.settings, arrowEdge: .bottom)
            {
                SettingsView(session: session, refreshInterface: refreshInterface)
            }
        }.foregroundStyle(.secondary)
    }
}
