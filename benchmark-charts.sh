#!/bin/zsh
set -eu
mkdir -p .build
swiftc -O -module-cache-path .build/cache -target arm64-apple-macos14.0 \
    Sources/Core/Journal/HistorySeries.swift Sources/Views/HistoryLines.swift \
    Tests/ChartBenchmark/main.swift -o .build/ChartCheck
for count in 3 17; do
    for engine in canvas charts layers; do
        .build/ChartCheck "$engine" "$count"
    done
done
