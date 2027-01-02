import SwiftUI

let lavender = Color(red: 0.43, green: 0.39, blue: 0.86)

/// Оболочка приложения отвечает за навигацию. Модели экранов живут только в открытом разделе.
struct MainView: View {
    @ObservedObject var controller: SleepModeController
    let refreshInterface: () -> Void
    @AppStorage("language") var language = "auto"
    @AppStorage("theme") var theme = "auto"

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                Text(AppIdentity.name).font(.system(size: 18, weight: .semibold, design: .rounded))
                    .padding(.leading, 6).padding(.bottom, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Page.allCases) { page in
                            if let title = page.groupTitle {
                                Text(title).font(.caption.bold()).foregroundStyle(.secondary).padding(
                                    .leading, 10
                                ).padding(.top, 9)
                            }
                            let selected = page == controller.page
                            Button {
                                controller.page = page
                            } label: {
                                HStack(spacing: 11) {
                                    Image(systemName: page.symbol).frame(width: 20).font(
                                        .system(size: 15, weight: .medium))
                                    Text(page.title).fontWeight(selected ? .semibold : .regular)
                                    Spacer()
                                }.padding(.horizontal, 11).frame(height: 32)
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .background(
                                        selected ? lavender : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 10)
                                    )
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Image(systemName: controller.plugged ? "bolt.fill" : "battery.50percent")
                    Text(controller.percent.map { "\($0)%" } ?? "—")
                    Spacer()
                    Text(AppIdentity.version)
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8)
            }.padding(.horizontal, 14).padding(.top, 40).padding(.bottom, 18).frame(width: 214)
                .background(.ultraThinMaterial)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(controller.page.title).font(.system(size: 24, weight: .bold, design: .rounded))
                    if controller.page == .status && controller.visible {
                        Spacer()
                        UpdateCheckView(inHeader: true)
                    }
                }.padding(.leading, 24).padding(.trailing, 20).padding(.top, 28).padding(.bottom, 10)
                switch controller.page {
                case .status: StatusView(controller: controller)
                case .settings, .modes, .temperature, .logging:
                    SettingsView(controller: controller, refreshInterface: refreshInterface).id(
                        controller.page)
                case .recovery: RecoveryView(controller: controller)
                case .guide: GuideView()
                case .history:
                    if controller.visible {
                        JournalView(journal: controller.journal, currentBattery: controller.currentBattery)
                    }
                case .help, .blockers, .commands, .about:
                    if controller.visible { HelpView(page: controller.page).id(controller.page) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor))
        }.ignoresSafeArea().tint(lavender)
            .environment(\.locale, Locale(identifier: russian ? "ru" : "en"))
            .preferredColorScheme(theme == "auto" ? nil : theme == "dark" ? .dark : .light)
            .id(language)
    }
}
