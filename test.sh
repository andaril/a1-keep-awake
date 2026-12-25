#!/bin/zsh
set -eu

# Проверки ядра не запускают окно и не требуют прав администратора.
mkdir -p .build
swiftc -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/*.swift Tests/*.swift -o .build/tests
.build/tests
