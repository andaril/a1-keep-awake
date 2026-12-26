import SwiftUI

/// В настройках и на странице статуса меняется таймер одного и того же режима.
struct LidDurationPicker: View {
    @ObservedObject var lid: ClosedLidModeController

    var body: some View {
        Picker(tr("Duration", "Длительность"), selection: $lid.minutes) {
            ForEach([30, 60, 120, 240, 480, 0], id: \.self) { Text(durationLabel($0)).tag($0) }
        }.disabled(lid.phase != .idle)
    }
}
