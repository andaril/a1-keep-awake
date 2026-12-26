import Foundation

/// Единственная точка подготовки запуска с правами администратора.
/// Оба способа авторизации получают одинаковые аргументы, без данных из настроек окна.
enum HelperLaunch {
    #if HAS_HELPER
        private static let digest: String? = HelperIdentity.sha256
    #else
        private static let digest: String? = nil
    #endif

    // Проверяем именно ту копию, которую будем запускать. После копирования
    // пользователь не может заменить файл между проверкой и запуском.
    static let bootstrap = #"""
        set -eu
        umask 077
        [ -f "$1" ] && [ ! -L "$1" ] || exit 23
        dir=$(/usr/bin/mktemp -d /private/tmp/a1-helper.XXXXXXXX) || exit 23
        trap '/bin/rm -f "$dir/AwakeHelper"; /bin/rmdir "$dir"' EXIT
        /bin/dd if="$1" of="$dir/AwakeHelper" bs=1048576 count=8 2>/dev/null || exit 23
        result=$(/usr/bin/openssl dgst -sha256 -r "$dir/AwakeHelper") || exit 23
        [ "${result%% *}" = "$2" ] || exit 23
        /bin/chmod 700 "$dir/AwakeHelper"
        "$dir/AwakeHelper" "$3" "$4" "$5"
        """#

    static func process(password: Bool, socketPath: String, policy: AccessPolicy, recoveryOnly: Bool) throws
        -> Process
    {
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/AwakeHelper")
        guard let digest = Self.digest, FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let task = Process()
        let arguments = [
            bootstrap, "awake", binary.path, digest, socketPath, String(getpid()),
            recoveryOnly ? "--recover" : String(policy.rawValue),
        ]
        if password {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments =
                [
                    "-e",
                    """
                    on run argv
                        set cmd to "/bin/sh -c"
                        repeat with arg in argv
                            set cmd to cmd & " " & quoted form of (contents of arg)
                        end repeat
                        do shell script cmd with administrator privileges
                    end run
                    """,
                ] + arguments
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            task.arguments = ["-k", "-S", "/bin/sh", "-c"] + arguments
        }
        return task
    }
}
