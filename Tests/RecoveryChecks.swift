import Foundation

extension Tests {
    static func testRecoverySnapshot() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = dir.appending(path: "sleep-recovery.json")
        defer { try? FileManager.default.removeItem(at: dir) }
        var initial = SleepRecovery(file: file)
        initial.inspect(nil)
        precondition(initial.snapshot == nil && !initial.canRestore && !initial.begin())
        initial.inspect(false)
        let date = initial.snapshot?.captured
        precondition(date != nil && !initial.canRestore && initial.begin())

        // Перезапуск после аварии. Первая проверка не заменяется текущим запретом.
        var next = SleepRecovery(file: file)
        next.inspect(true)
        precondition(next.snapshot?.captured == date && next.pending && next.canRestore)
        next.finish(nil)
        precondition(next.pending && !next.canRestore)
        next.inspect(true)
        next.finish(false)
        precondition(!next.pending && !next.canRestore)
        var again = SleepRecovery(file: file)
        again.inspect(false)
        precondition(!again.pending && again.snapshot?.captured == date)
        precondition(again.begin())
        var autoRestored = SleepRecovery(file: file)
        autoRestored.inspect(false)
        precondition(!autoRestored.pending)

        // Запрет, существовавший до установки, не снимаем.
        var external = SleepRecovery()
        external.inspect(true)
        precondition(!external.canRestore && !external.begin())
        external.inspect(false)
        precondition(external.snapshot?.initiallyDisabled == true && external.begin())
        external.inspect(true)
        precondition(external.canRestore)

        let bad = Data("invalid".utf8)
        try bad.write(to: file)
        var damaged = SleepRecovery(file: file)
        damaged.inspect(false)
        precondition(damaged.storageError && !damaged.begin() && !damaged.canRestore)
        let preserved = try Data(contentsOf: file)
        precondition(preserved == bad)
        print("Проверены сохранение снимка, перезапуск, чужой запрет и повреждение данных")
    }
}
