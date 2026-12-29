import SwiftUI

struct ModeDurationPicker: View {
    let mode: ModeDuration
    let title: String
    @AppStorage private var minutes: Int

    init(_ mode: ModeDuration, title: String = tr("Duration", "Длительность")) {
        self.mode = mode
        self.title = title
        _minutes = AppStorage(wrappedValue: mode.defaultMinutes, mode.rawValue)
    }

    var body: some View {
        let selected = mode.validated(minutes)
        LabeledContent(title) {
            Menu(ModeDuration.label(selected)) {
                Picker(title, selection: Binding(get: { selected }, set: { minutes = $0 })) {
                    ForEach(mode.choices(including: selected), id: \.self) {
                        Text(ModeDuration.label($0)).tag($0)
                    }
                }.pickerStyle(.inline)
                Divider()
                Button(tr("Custom…", "Своя длительность…")) {
                    DurationPrompt().run(for: mode)
                }
            }.fixedSize()
        }
    }
}

/// Один диалог для окна и чашки. При скрытом запуске главное окно не требуется.
final class DurationPrompt: NSObject, NSTextFieldDelegate {
    private let alert = NSAlert()
    private let field = NSTextField()
    private let preview = NSTextField(labelWithString: "")

    func run(for mode: ModeDuration) {
        alert.messageText =
            mode == .display
            ? tr("Next display session", "Следующий сеанс дисплея")
            : tr("Next closed-lid session", "Следующий сеанс с закрытой крышкой")
        alert.informativeText = tr(
            "Enter minutes or hours:minutes (e.g. 75 or 1:15). From 1 minute to 7 days.",
            "Введите минуты или часы и минуты (например, 75 или 1:15). От 1 минуты до 7 суток.")
        alert.addButton(withTitle: tr("Set", "Задать"))
        alert.addButton(withTitle: tr("Cancel", "Отмена")).keyEquivalent = "\u{1b}"

        let current = mode.selected()
        field.stringValue = current == 0 ? "" : String(current)
        field.placeholderString = tr("Minutes or h:mm", "Минуты или ч:мм")
        field.setAccessibilityLabel(tr("Duration", "Длительность"))
        field.frame = NSRect(x: 0, y: 22, width: 290, height: 24)
        preview.frame = NSRect(x: 0, y: 0, width: 290, height: 18)
        preview.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 290, height: 46))
        content.addSubview(field)
        content.addSubview(preview)
        alert.accessoryView = content
        alert.window.initialFirstResponder = field
        alert.window.appearance = appAppearance
        validate()

        NSApp.activate()
        // Поле хранит слабую ссылку на делегата до закрытия диалога.
        let response = withExtendedLifetime(self) {
            field.delegate = self
            return alert.runModal()
        }
        guard response == .alertFirstButtonReturn,
            let minutes = ModeDuration.parse(field.stringValue)
        else { return }
        UserDefaults.standard.set(minutes, forKey: mode.rawValue)
    }

    func controlTextDidChange(_ notification: Notification) { validate() }

    private func validate() {
        let minutes = ModeDuration.parse(field.stringValue)
        alert.buttons[0].isEnabled = minutes != nil
        let invalid = minutes == nil && !field.stringValue.isEmpty
        preview.textColor = invalid ? .systemRed : .secondaryLabelColor
        preview.stringValue =
            invalid
            ? tr("Check the format and range.", "Проверьте формат и диапазон.")
            : minutes.map(ModeDuration.label) ?? ""
    }
}
