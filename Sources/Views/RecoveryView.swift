import SwiftUI

private final class RecoveryDialog: ObservableObject {
    @Published var confirm = false
}

struct RecoveryView: View {
    @ObservedObject var controller: SleepModeController
    @StateObject private var dialog = RecoveryDialog()

    @Environment(\.locale) private var locale
    private var recovery: SleepRecovery { controller.lid.recovery }
    private func lock(_ disabled: Bool?) -> String {
        guard let disabled else { return tr("Unknown", "Неизвестно") }
        return disabled ? tr("On", "Включён") : tr("Off", "Выключен")
    }

    var body: some View {
        Form {
            Section(tr("System sleep lock", "Системный запрет сна")) {
                LabeledContent(
                    tr("At first check", "При первой проверке"),
                    value: lock(recovery.snapshot?.initiallyDisabled))
                if let date = recovery.snapshot?.captured {
                    LabeledContent(
                        tr("Saved", "Снимок сохранён"),
                        value: date.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)))
                }
                LabeledContent(
                    tr("Now", "Сейчас"), value: controller.lid.canCheckRecovery ? lock(recovery.current) : "—"
                )
                Button(tr("Check again", "Проверить снова")) { controller.lid.inspectRecovery() }
                    .disabled(!controller.lid.canCheckRecovery)
            }
            Section(tr("After an interruption", "После сбоя")) {
                if controller.lid.recovering {
                    ProgressView(tr("Restoring sleep…", "Восстановление сна…"))
                } else if !controller.lid.canCheckRecovery {
                    Text(
                        tr(
                            "End closed-lid mode and wait for authorization to finish.",
                            "Завершите режим крышки и дождитесь окончания авторизации."))
                } else if recovery.storageError {
                    Text(
                        tr(
                            "Cannot read or save the recovery file. Check disk space and permissions.",
                            "Не удалось прочитать или сохранить снимок. Проверьте свободное место и права доступа."
                        ))
                } else if recovery.current == nil {
                    Text(
                        tr(
                            "Could not read the sleep setting. Try again.",
                            "Не удалось прочитать настройку сна. Повторите проверку."))
                } else if recovery.current == false {
                    Label(
                        tr(
                            "Sleep lock is off. No action needed.",
                            "Запрет сна снят. Восстановление не требуется."), systemImage: "checkmark.circle")
                } else if recovery.canRestore {
                    if let date = recovery.snapshot?.pendingSince {
                        Text(
                            tr(
                                "Sleep was allowed before the interrupted session.",
                                "До прерванного сеанса сон был разрешён."))
                        LabeledContent(
                            tr("Session requested", "Запрос на запуск"),
                            value: date.formatted(
                                Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)))
                    } else {
                        Text(
                            tr(
                                "No interrupted session was recorded. Another app may be keeping your Mac awake.",
                                "Незавершённых сеансов нет. Запрет сна могла включить другая программа."))
                    }
                    Button(tr("Restore sleep…", "Восстановить сон…")) { dialog.confirm = true }
                        .confirmationDialog(
                            tr("Allow sleep on this Mac?", "Разрешить сон на этом Mac?"),
                            isPresented: $dialog.confirm
                        ) {
                            Button(tr("Allow sleep", "Разрешить сон")) { controller.lid.restoreSleep() }
                            Button(tr("Cancel", "Отмена"), role: .cancel) {}
                        } message: {
                            Text(
                                tr(
                                    "This clears the sleep lock for all power sources. Make sure no other app needs it. Your Mac may go to sleep.",
                                    "Запрет сна будет снят для сети и аккумулятора. Убедитесь, что он не нужен другим программам. Mac может уснуть."
                                ))
                        }
                    if controller.lid.recoveryFallback {
                        Button(tr("Authorize with macOS…", "Войти через системное окно…")) {
                            controller.lid.restoreSleep(password: true)
                        }
                    }
                } else {
                    Text(
                        tr(
                            "Sleep was already disabled at the first check. This app will leave that restriction alone.",
                            "При первой проверке сон уже был запрещён. Приложение сохранит этот запрет."))
                }
                if !controller.lid.recoveryMessage.isEmpty { Text(controller.lid.recoveryMessage) }
            }
            Section {
                Text(
                    tr(
                        "Recovery only removes the system sleep lock (SleepDisabled). It preserves display timers, power modes and app preferences. The first check is saved when you first run a version with recovery.",
                        "Восстановление только снимает системный запрет сна (SleepDisabled). Таймеры дисплея, режимы питания и настройки приложения сохраняются. Снимок создаётся при первом запуске версии с восстановлением."
                    )
                ).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
            .onAppear { controller.lid.inspectRecovery() }
            .onChange(of: controller.lid.phase) { _, phase in
                if phase == .idle { controller.lid.inspectRecovery() }
            }
    }
}
