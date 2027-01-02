#!/bin/zsh
set -eu

# Проверки ядра не запускают окно и не требуют прав администратора.
mkdir -p .build
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/PrivilegedAccess/GuardProtocol.swift Sources/Helper/PrivilegedHelperService.swift Tests/MockHelper/main.swift -o .build/mock-helper
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/**/*.swift Tests/*.swift -o .build/tests
.build/tests

# Отдельный процесс для каждой локали. Окно невидимо, сеть подменена через URLProtocol.
swiftc -whole-module-optimization -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/**/*.swift Sources/Views/*.swift Sources/App/{AppDelegate,BackgroundScheduler,StatusMenu}.swift \
    Tests/UpdateUI/main.swift -o .build/update-ui
.build/update-ui ru
.build/update-ui en

# Графики в окне минимального размера с подставными показаниями.
swiftc -whole-module-optimization -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/**/*.swift Sources/Views/*.swift Sources/App/{AppDelegate,BackgroundScheduler,StatusMenu}.swift \
    Tests/HistoryUI/main.swift -o .build/history-ui
.build/history-ui
zsh Tests/Distribution.zsh
