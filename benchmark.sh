#!/bin/zsh
set -eu
if [[ $# -gt 1 || ( $# -eq 1 && ${1:-} != <1-2147483647> ) ]]; then
    print -u2 "Использование: zsh benchmark.sh [PID]"
    exit 2
fi

# Собираем тот же код с оптимизацией, но с отдельной точкой входа без миграции настроек.
mkdir -p .build
swiftc -O -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/{Core,Views}/*.swift Sources/App/{AppDelegate,BackgroundScheduler,StatusMenu}.swift \
    Tests/Benchmarks/main.swift -o .build/ResourceCheck
.build/ResourceCheck "$@"
