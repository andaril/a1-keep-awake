import SwiftUI

private struct UpdateCheckAction: EnvironmentKey {
    static let defaultValue: @MainActor (GitHubUpdateChecker) -> Void = { $0.start() }
}

extension EnvironmentValues {
    var checkForUpdates: @MainActor (GitHubUpdateChecker) -> Void {
        get { self[UpdateCheckAction.self] }
        set { self[UpdateCheckAction.self] = newValue }
    }
}

struct UpdateCheckView: View {
    var inHeader = false
    @Environment(\.checkForUpdates) private var checkForUpdates
    @StateObject private var checker = GitHubUpdateChecker()

    var body: some View {
        Group {
            if inHeader {
                HStack(spacing: 10) {
                    feedback.font(.callout).lineLimit(1)
                    button
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    button
                    feedback
                }
            }
        }.onDisappear { checker.cancel() }
    }

    private var button: some View {
        Button(tr("Check for Updates", "Проверить обновления")) {
            checkForUpdates(checker)
        }.disabled(checker.task != nil).fixedSize()
    }

    @ViewBuilder private var feedback: some View {
        if checker.task != nil {
            HStack {
                ProgressView().controlSize(.small)
                Text(tr("Checking GitHub…", "Проверяем GitHub…")).foregroundStyle(.secondary)
            }
        } else {
            switch checker.result {
            case .available(let tag, let url):
                let title = tr("View update \(tag) on GitHub", "Открыть обновление \(tag) на GitHub")
                Link(
                    inHeader ? tr("\(tag) on GitHub ↗", "\(tag) на GitHub ↗") : title,
                    destination: url
                ).help(title)
            case .upToDate:
                Text(tr("No updates available.", "Новых версий нет.")).foregroundStyle(.secondary)
            case .failed:
                let message = tr(
                    "Couldn’t check GitHub for updates. Try again later.",
                    "Не удалось проверить обновления на GitHub. Повторите попытку позже.")
                Text(inHeader ? tr("Check failed", "Проверка не удалась") : message)
                    .foregroundStyle(.secondary).help(message)
            case nil: EmptyView()
            }
        }
    }
}
