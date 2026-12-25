import SwiftUI

struct JournalView: View {
    @ObservedObject var journal: Journal
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Журнал событий").font(.title2.bold())
                Spacer()
                Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            List(journal.entries) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.date.formatted(date: .abbreviated, time: .standard))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(event.text).textSelection(.enabled)
                }.padding(.vertical, 3)
            }.overlay {
                if journal.entries.isEmpty { Text("Событий пока нет").foregroundStyle(.secondary) }
            }
            HStack {
                Text("Последние 200 событий на этом Mac").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Очистить", role: .destructive) { journal.clear() }.disabled(journal.entries.isEmpty)
            }
        }.padding(18).frame(width: 460, height: 470)
    }
}
