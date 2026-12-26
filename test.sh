#!/bin/zsh
set -eu

# Проверки ядра не запускают окно и не требуют прав администратора.
mkdir -p .build
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/PrivilegedAccess/GuardProtocol.swift Sources/Helper/PrivilegedHelperService.swift Tests/MockHelper/main.swift -o .build/mock-helper
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/**/*.swift Tests/*.swift -o .build/tests
.build/tests
